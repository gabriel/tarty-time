// Keep the R2 bucket private. Expose only the signed feed and this app's DMGs.
const fresh = { "Cache-Control": "no-store, no-transform" };
const missing = () => new Response("Not found", { status: 404, headers: fresh });

function installer(name, app) {
  const prefix = app + "-";
  return name.startsWith(prefix) && /^\d+\.\d+\.\d+(-beta\.[1-9]\d*)?\.dmg$/.test(name.slice(prefix.length));
}

async function redirect(env, requested) {
  const feed = await env.UPDATES.get("appcast.xml");
  if (!feed) return missing();
  const latest = new Map();
  // Never follow links supplied by release notes or redirect to a different host.
  for (const [item] of (await feed.text()).matchAll(/<item>[\s\S]*?<\/item>/g)) {
    const build = Number(item.match(/<sparkle:version>(\d+)<\/sparkle:version>/)?.[1]);
    const url = item.match(/<enclosure\s[^>]*\burl="([^"]+)"/)?.[1];
    const prefix = env.ORIGIN + "/updates/";
    if (!Number.isSafeInteger(build) || build < 1 || !url?.startsWith(prefix)) continue;
    const name = url.slice(prefix.length);
    if (!installer(name, env.APP_NAME)) continue;
    const channel = name.includes("-beta.") ? "beta" : "release";
    if (build > (latest.get(channel)?.build ?? 0)) latest.set(channel, { name, build });
  }
  const target = requested ? latest.get(requested) : latest.get("release") ?? latest.get("beta");
  if (!target) return missing();
  return new Response(null, { status: 302, headers: { ...fresh, Location: "/updates/" + target.name } });
}

function rangeFor(value, size) {
  const parts = /^bytes=(\d*)-(\d*)$/.exec(value);
  if (!parts || (!parts[1] && !parts[2])) return null;
  const offset = parts[1] ? Number(parts[1]) : Math.max(0, size - Number(parts[2]));
  const end = parts[1] && parts[2] ? Math.min(size - 1, Number(parts[2])) : size - 1;
  return offset <= end ? { offset, length: end - offset + 1 } : null;
}

async function serve(request, bucket, key, feed) {
  const head = request.method === "HEAD";
  const headers = {
    "Content-Type": feed ? "application/xml; charset=utf-8" : "application/x-apple-diskimage",
    "X-Content-Type-Options": "nosniff",
    "Cache-Control": feed ? fresh["Cache-Control"] : "public, max-age=31536000, immutable, no-transform",
  };
  let range;
  if (!feed) {
    headers["Content-Disposition"] = 'attachment; filename="' + key.slice("updates/".length) + '"';
    headers["Accept-Ranges"] = "bytes";
    const requested = request.headers.get("Range");
    if (!head && requested) {
      const meta = await bucket.head(key);
      if (!meta) return missing();
      const validator = request.headers.get("If-Range");
      if (!validator || validator === meta.httpEtag) {
        range = rangeFor(requested, meta.size);
        if (!range) {
          return new Response(null, {
            status: 416, headers: { ...fresh, "Content-Range": "bytes */" + meta.size },
          });
        }
        headers["Content-Range"] = "bytes " + range.offset + "-" +
          (range.offset + range.length - 1) + "/" + meta.size;
      }
    }
  }
  const file = head ? await bucket.head(key) : await bucket.get(key, range ? { range } : undefined);
  if (!file) return missing();
  headers.ETag = file.httpEtag;
  headers["Content-Length"] = range?.length ?? file.size;
  return new Response(head ? null : file.body, { status: range ? 206 : 200, headers });
}

export default {
  async fetch(request, env) {
    if (!["GET", "HEAD"].includes(request.method)) {
      return new Response(null, { status: 405, headers: { Allow: "GET, HEAD" } });
    }
    const path = new URL(request.url).pathname;
    if (path === "/appcast.xml") return serve(request, env.UPDATES, "appcast.xml", true);
    const download = path.match(/^\/download(?:\/(beta|release))?\/?$/);
    if (download) return redirect(env, download[1]);
    if (path.startsWith("/updates/")) {
      return installer(path.slice("/updates/".length), env.APP_NAME)
        ? serve(request, env.UPDATES, path.slice(1), false)
        : missing();
    }
    if (path.startsWith("/download/")) return missing();
    return env.ASSETS.fetch(request);
  },
};
