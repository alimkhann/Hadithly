import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import test from "node:test";
import { createProtectedReleaseOrigin, createReleaseOrigin } from "./r2-release-origin.mjs";

const digest = "a".repeat(64);
const pack = `pack-${digest}.json`;
const index = `index-${digest}.json`;
const url = key => `https://fixture.invalid/${key}`;
const object = (key, wireBytes, gzip = false) => ({ r2Key: `fixture/${key}`, wireBytes, decodedSHA256: digest, gzip });

test("streams a publisher-size pack and honors conditional ranges", async () => {
  const packBytes = 44_221_112;
  const origin = createReleaseOrigin({ objects: { [pack]: object(pack, packBytes) }, expiresAt: Date.now() + 60_000 });
  const bucket = {
    head: async () => ({ size: packBytes }),
    async get(key, options) {
      assert.equal(key, `fixture/${pack}`);
      let remaining = options?.range.length ?? packBytes;
      return {
        size: packBytes,
        body: new ReadableStream({
          pull(controller) {
            const length = Math.min(remaining, 64 * 1024);
            controller.enqueue(new Uint8Array(length));
            remaining -= length;
            if (remaining === 0) controller.close();
          },
        }),
      };
    },
  };
  const call = headers => origin.fetch(new Request(url(pack), { headers }), { CONTENT: bucket });
  const full = await call();
  assert.equal(full.status, 200);
  assert.equal(full.headers.get("Content-Length"), String(packBytes));
  assert.equal(full.headers.get("Content-Encoding"), null);
  const hash = createHash("sha256");
  let total = 0;
  for await (const bytes of full.body) {
    hash.update(bytes);
    total += bytes.byteLength;
  }
  assert.equal(total, packBytes);
  assert.equal(hash.digest("hex"), createHash("sha256").update(Buffer.alloc(packBytes)).digest("hex"));
  const resume = await call({ Range: "bytes=1024-2047", "If-Range": `"${digest}"` });
  assert.equal(resume.status, 206);
  assert.equal(resume.headers.get("Content-Range"), `bytes 1024-2047/${packBytes}`);
  assert.equal((await resume.arrayBuffer()).byteLength, 1024);
  assert.equal((await call({ Range: `bytes=${packBytes}-` })).status, 416);
  assert.equal((await call({ "If-None-Match": `"${digest}"` })).status, 304);
});

test("an expired or absent allowlist denies requests before cache or R2", async () => {
  const origin = createReleaseOrigin({
    objects: { [index]: object(index, 9, true) }, expiresAt: Date.now() - 1,
  }, { match() { assert.fail("Expired object reached shared cache"); } });
  const env = { get CONTENT() { assert.fail("Expired object reached origin"); } };
  for (const options of [{}, { method: "HEAD" }, { headers: { "If-None-Match": "*" } }, { headers: { Range: "bytes=0-3" } }]) {
    assert.equal((await origin.fetch(new Request(url(index), options), env)).status, 404);
  }
  const health = await origin.fetch(new Request(url("health")), env);
  assert.deepEqual(await health.json(), { status: "ok", servingContent: false });
});

test("checks the live Convex grant before each protected GET, HEAD, conditional response, or range", async context => {
  const collectionSlug = "example-collection";
  const contentVersion = `od2:${digest}`;
  let revoked = false;
  let redirected = false;
  const authorizer = context.mock.method(globalThis, "fetch", async (endpoint, request) => {
    assert.equal(endpoint.href, "https://test-123.eu-west-1.convex.site/content/v2/access");
    assert.equal(request.redirect, "manual");
    assert.deepEqual(JSON.parse(request.body), { collectionSlug, contentVersion });
    if (redirected) return new Response(null, { status: 307, headers: { Location: "https://other.invalid/" } });
    const allowed = request.headers.Authorization === "Bearer yes.token.here" && !revoked;
    return new Response(null, { status: allowed ? 204 : 404 });
  });
  const origin = createProtectedReleaseOrigin({
    objects: { [pack]: object(pack, 16) },
    expiresAt: Date.now() + 30_000,
    controlPlane: "https://test-123.eu-west-1.convex.site",
    collectionSlug, contentVersion,
  });
  let reads = 0;
  const env = { CONTENT: {
    async head() { reads++; return { size: 16 }; },
    async get(_key, options) {
      reads++;
      return { size: 16, body: new Response(new Uint8Array(options?.range.length ?? 16)).body };
    },
  } };
  const call = (key, method, headers) => origin.fetch(new Request(url(key), { method, headers }), env);
  assert.equal((await call(pack, "GET", {})).status, 404);
  assert.equal((await call(pack, "HEAD", { Authorization: "Bearer bad.token.here" })).status, 404);
  assert.equal(reads, 0);
  const auth = { Authorization: "Bearer yes.token.here" };
  assert.equal((await call(index, "GET", auth)).status, 404);
  assert.equal(authorizer.mock.callCount(), 1);
  assert.equal((await call(pack, "GET", auth)).status, 200);
  assert.equal((await call(pack, "HEAD", auth)).status, 200);
  assert.equal((await call(pack, "GET", { ...auth, "If-None-Match": "*" })).status, 304);
  assert.equal((await call(pack, "GET", { ...auth, Range: "bytes=0-3" })).status, 206);
  assert.equal(reads, 4);
  revoked = true;
  assert.equal((await call(pack, "GET", { ...auth, "If-None-Match": "*" })).status, 404);
  assert.equal((await call(pack, "GET", { ...auth, Range: "bytes=0-3" })).status, 404);
  assert.equal(reads, 4);
  revoked = false;
  redirected = true;
  assert.equal((await call(pack, "GET", auth)).status, 404);
  assert.equal(reads, 4);
  assert.equal(authorizer.mock.callCount(), 8);
});

test("a single Worker follows the selected protected edition through update and rollback", async context => {
  const old = `od2:${digest}`;
  const next = `od2:${"b".repeat(64)}`;
  const newPack = `pack-${"b".repeat(64)}.json`;
  const controlPlane = "https://test-123.eu-west-1.convex.site";
  const expiresAt = Date.now() + 60_000;
  const bytes = 16;
  let active = old;
  context.mock.method(globalThis, "fetch", async (_endpoint, request) => {
    const { contentVersions } = JSON.parse(request.body);
    const headers = contentVersions.includes(active) ? { "X-Hadithly-Content-Version": active } : {};
    return new Response(null, { status: contentVersions.includes(active) ? 204 : 404, headers });
  });
  const worker = createProtectedReleaseOrigin({
    controlPlane, collectionSlug: "example-collection", releases: [
      { contentVersion: old, expiresAt, objects: { [pack]: object(pack, bytes), [index]: object(index, bytes, true) } },
      { contentVersion: next, expiresAt, objects: {
        [newPack]: { ...object(newPack, bytes), decodedSHA256: "b".repeat(64) },
        [index]: { ...object(index, bytes, true), r2Key: `next/${index}` },
      } },
    ],
  });
  let read = "";
  const env = { CONTENT: { async head(key) { read = key; return { size: bytes }; } } };
  const head = key => worker.fetch(new Request(url(key), {
    method: "HEAD", headers: { Authorization: "Bearer yes.token.here" },
  }), env);
  assert.equal((await head(newPack)).status, 404);
  assert.equal((await head(pack)).status, 200);
  assert.equal((await head(index)).status, 200);
  assert.equal(read, `fixture/${index}`);
  active = next;
  assert.equal((await head(pack)).status, 404);
  assert.equal((await head(newPack)).status, 200);
  assert.equal((await head(index)).status, 200);
  assert.equal(read, `next/${index}`);
  active = old;
  assert.equal((await head(newPack)).status, 404);
  assert.equal((await head(pack)).status, 200);
});
