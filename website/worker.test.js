import assert from "node:assert/strict";
import test from "node:test";
import worker from "./worker.js";

const origin = "https://updates.example.org";
const image = "Example-1.0.0.dmg";
const beta = "Example-1.1.0-beta.2.dmg";
const entry = (version, name, domain = origin) => '<item><sparkle:version>' + version +
  '</sparkle:version><enclosure url="' + domain + '/updates/' + name + '"/></item>';
const feed = "<rss><channel>" + entry(5, image) + entry(8, beta) + entry(6, "Example-1.1.0-beta.1.dmg") +
  entry(9, "Other-1.2.0.dmg") + entry(10, "Example-1.2.0.dmg", "https://other.example.org") +
  "</channel></rss>\n<!-- signature -->\n";

function serve(path, options, xml = feed) {
  const objects = { "appcast.xml": xml, ["updates/" + image]: "0123456789", "private": "secret" };
  const bucket = {
    async head(key) {
      const body = objects[key];
      return body ? { httpEtag: '"abc"', size: body.length } : null;
    },
    async get(key, { range } = {}) {
      const meta = await this.head(key);
      if (!meta) return null;
      const data = objects[key];
      return { ...meta, body: range ? data.slice(range.offset, range.offset + range.length) : data,
        text: async () => data };
    },
  };
  const assets = {
    fetch(request) {
      const path = new URL(request.url).pathname;
      return path === "/" ? new Response("Homepage") : new Response("Site 404", { status: 404 });
    },
  };
  return worker.fetch(new Request(origin + path, options), {
    APP_NAME: "Example", ORIGIN: origin, UPDATES: bucket, ASSETS: assets,
  });
}

test("the site stays available independently of the update feed", async () => {
  for (const xml of [null, feed]) {
    assert.equal(await (await serve("/", {}, xml)).text(), "Homepage");
    assert.equal(await (await serve("/missing", {}, xml)).text(), "Site 404");
  }
  for (const path of ["/appcast.xml", "/updates/private", "/download/other", "/download/beta"]) {
    const response = await serve(path, {}, null);
    assert.equal(response.status, 404);
    assert.equal(await response.text(), "Not found");
  }
});

test("the signed feed is unchanged and never cached", async () => {
  const response = await serve("/appcast.xml");
  assert.equal(await response.text(), feed);
  assert.match(response.headers.get("Cache-Control"), /no-store, no-transform/);
  assert.equal((await serve("/appcast.xml", {}, null)).status, 404);
});

test("download links stay on this origin and respect the latest build per channel", async () => {
  for (const [path, expected] of [["/download", image], ["/download/release", image], ["/download/beta", beta]]) {
    const result = await serve(path);
    assert.equal(result.status, 302);
    assert.equal(result.headers.get("Location"), "/updates/" + expected);
  }
  assert.equal((await serve("/download", {}, entry(1, beta))).headers.get("Location"), "/updates/" + beta);
  assert.equal((await serve("/download/release", {}, entry(1, beta))).status, 404);
});

test("only updates for this app can be read", async () => {
  for (const path of ["/private", "/updates/private", "/updates/Other-1.0.0.dmg", "/updates/Example-1.0.0.dmg/extra"]) {
    assert.equal((await serve(path)).status, 404);
  }
  assert.equal((await serve("/appcast.xml", { method: "PUT" })).status, 405);
});

test("disk images support HEAD, resumable downloads and expired validators", async () => {
  const path = "/updates/" + image;
  const head = await serve(path, { method: "HEAD" });
  assert.equal(head.body, null);
  assert.equal(head.headers.get("Content-Length"), "10");
  assert.match(head.headers.get("Cache-Control"), /immutable/);
  for (const [range, body] of [["0-2", "012"], ["7-", "789"], ["-2", "89"]]) {
    const part = await serve(path, { headers: { Range: "bytes=" + range } });
    assert.equal(part.status, 206);
    assert.equal(await part.text(), body);
    assert.equal(part.headers.get("Content-Length"), String(body.length));
  }
  assert.equal((await serve(path, { headers: { Range: "bytes=11-" } })).status, 416);
  const full = await serve(path, { headers: { Range: "bytes=7-", "If-Range": '"old"' } });
  assert.equal(await full.text(), "0123456789");
});
