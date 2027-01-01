import assert from "node:assert/strict";
import { readFileSync, statSync } from "node:fs";
import test from "node:test";
import worker from "./worker.js";

const read = path => readFileSync(new URL(path, import.meta.url), "utf8");
function checkAsset(file) {
  const asset = statSync(new URL("./public" + file, import.meta.url));
  assert.ok(asset.isFile() && asset.size > 0, file);
}
const config = JSON.parse(read("./wrangler.json"));
const home = read("./public/index.html");
const links = [...home.matchAll(/href="(\/download[^"]*)"/g)].map(match => match[1]);

test("only the public directory is deployed and update routes take priority", () => {
  assert.equal(config.assets.directory, "./public");
  assert.equal(config.assets.binding, "ASSETS");
  assert.equal(config.assets.not_found_handling, "404-page");
  for (const route of ["/appcast.xml", "/updates/*", "/download", "/download/*"]) {
    assert.ok(config.assets.run_worker_first.includes(route), route);
  }
  assert.equal(config.preview_urls, false);
});

test("the website has local assets, valid anchors and a complete app tour", () => {
  const stylesheet = read("./public/style.css");
  for (const page of [home, read("./public/404.html")]) {
    for (const [, file] of page.matchAll(/(?:href|src)="(\/[^"]+)"/g)) {
      if (!file.startsWith("/download")) checkAsset(file);
    }
    for (const [, id] of page.matchAll(/href="#([^"]+)"/g)) assert.ok(page.includes('id="' + id + '"'), id);
  }
  for (const [, file] of stylesheet.matchAll(/url\("(\/[^"]+)"\)/g)) {
    checkAsset(file);
  }
  const slides = [...home.matchAll(/aria-controls="([^"]+)"/g)].map(match => match[1]);
  assert.deepEqual(slides, ["library", "create", "configure", "connect"]);
  for (const id of slides) {
    assert.ok(home.includes('<img id="' + id + '"'));
    assert.ok(home.includes('data-for="' + id + '"'));
  }
  assert.ok(home.includes('id="start"'));
  assert.ok(read("../App/Interface/LibraryCommands.swift").includes(config.vars.ORIGIN + "/#start"));
});

test("the main navigation links to the public TartyTime repository", () => {
  const nav = home.match(/<nav\b[^>]*>([\s\S]*?)<\/nav>/)?.[1];
  assert.ok(nav?.includes('href="https://github.com/gabriel/tarty-time"'));
});

test("beta links resolve to a TartyTime disk image, including metadata requests", async () => {
  assert.ok(links.length > 0);
  for (const link of links) assert.equal(link, "/download/beta");
  const { ORIGIN, APP_NAME } = config.vars;
  const path = "/updates/" + APP_NAME + "-1.2.3-beta.2.dmg";
  const bucket = {
    async get(key) {
      assert.equal(key, "appcast.xml");
      return { text: async () => '<item><sparkle:version>5</sparkle:version><enclosure url="' + ORIGIN + path + '"/></item>' };
    },
    async head(key) {
      assert.equal(key, path.slice(1));
      return { size: 4_012_345, httpEtag: '"example"' };
    },
  };
  const fetch = (url, method) => worker.fetch(new Request(ORIGIN + url, { method }), { ...config.vars, UPDATES: bucket });
  for (const method of ["GET", "HEAD"]) {
    const redirect = await fetch(links[0], method);
    assert.equal(redirect.status, 302);
    assert.equal(redirect.headers.get("Location"), path);
    assert.match(redirect.headers.get("Cache-Control"), /no-store/);
  }
  const metadata = await fetch(path, "HEAD");
  assert.equal(metadata.body, null);
  assert.equal(metadata.headers.get("Content-Type"), "application/x-apple-diskimage");
  assert.equal(metadata.headers.get("Content-Length"), "4012345");
});
