import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import test from "node:test";
import { createLayeredReleaseOrigin } from "./layered-r2-edge.mjs";
const bytes = new TextEncoder().encode("private exact artifact");
const sha = createHash("sha256").update(bytes).digest("hex");
const checksum = Uint8Array.from(Buffer.from(sha, "hex")).buffer;
const base = "a".repeat(64), layer = "b".repeat(64);
const origin = "https://content-dev.hadithly.app";
const callPath = `/content/layered/${base}/${layer}/${sha}`;
const key = `corpus/v3/by-hash/${sha}.json`;
const config = { enabled: true, edgeOrigin: origin, controlPlane: "https://festive-cobra-664.eu-west-1.convex.site" };
const production = { enabled: true, edgeOrigin: "https://content.hadithly.app",
  controlPlane: "https://giddy-ox-648.eu-west-1.convex.site", productionEnabled: true };

for (const [name, profile] of [["Dev", config], ["Prod", production]]) {
  test(`${name} streams exact private bytes, ranges and conditional only after current grant`, async context => {
    const config = profile;
    const origin = config.edgeOrigin;
    let revoked = false, mismatched = false, wrongSize = false, expired = false, redirected = false, binary = false;
    let reads = 0, heads = 0, badChecksum = false, badRange = false;
    const receipt = context.mock.method(globalThis, "fetch", async (url, options) => {
      assert.equal(url.href, `${config.controlPlane}/content/layered-access/${base}/${layer}/${sha}`);
      assert.equal(options.redirect, "error");
      const auth = options.headers.Authorization;
      if (redirected) return new Response(null, { status: 307, headers: { Location: "https://attacker.invalid/" } });
      if (revoked || auth !== "Bearer valid.token.a") return new Response(null, { status: 404 });
      return new Response(null, { status: 204, headers: {
        "X-Hadithly-Artifact-SHA256": mismatched ? "e".repeat(64) : sha,
        "X-Hadithly-Artifact-Bytes": String(bytes.length + (wrongSize ? 1 : 0)),
        "X-Hadithly-Artifact-Until": String(Date.now() + (expired ? -1 : 20_000)),
        "X-Hadithly-Artifact-Type": binary ? "application/octet-stream" : "application/json",
      } });
    });
    const bucket = {
      async head(path) {
        assert.equal(path, key); heads++;
        return { key, size: bytes.length, checksums: { sha256: badChecksum ? new ArrayBuffer(32) : checksum } };
      },
      async get(path, options) {
        assert.equal(path, key); reads++;
        const range = options?.range;
        const content = range ? bytes.slice(range.offset, range.offset + range.length) : bytes;
        return { key, size: bytes.length, checksums: { sha256: badChecksum ? new ArrayBuffer(32) : checksum },
          range: badRange ? { offset: 0, length: 1 } : range,
          body: new ReadableStream({ start(controller) { controller.enqueue(content); controller.close(); } }) };
      },
    };
    const worker = createLayeredReleaseOrigin(config);
    const invoke = (headers = {}, method = "GET", token = "Bearer valid.token.a") => worker.fetch(
      new Request(origin + callPath, { method, headers: { Authorization: token, ...headers } }), { CONTENT: bucket });
    const full = await invoke();
    assert.equal(full.status, 200);
    assert.equal(full.headers.get("Cache-Control"), "private, no-store, no-transform");
    assert.deepEqual(new Uint8Array(await full.arrayBuffer()), bytes);
    const partial = await invoke({ Range: "bytes=2-7" });
    assert.equal(partial.status, 206);
    assert.equal(partial.headers.get("Content-Range"), `bytes 2-7/${bytes.length}`);
    assert.deepEqual(new Uint8Array(await partial.arrayBuffer()), bytes.slice(2, 8));
    assert.equal((await invoke({}, "HEAD")).status, 200);
    assert.equal((await invoke({ "If-None-Match": `W/"${sha}"` })).status, 304);
    assert.equal((await invoke({ Range: "bytes=999-" })).status, 416);
    assert.equal((await invoke({ Range: "bytes=0-2", "If-Range": '"old"' })).status, 200);
    assert.equal(receipt.mock.callCount(), 6);
    assert.equal(reads, 3); assert.equal(heads, 3);
    for (const headers of [{}, { Range: "bytes=0-1" }, { "If-None-Match": `"${sha}"` }]) {
      assert.equal((await invoke(headers, "GET", "Bearer valid.token.b")).status, 404);
    }
    revoked = true;
    assert.equal((await invoke({ "If-None-Match": `"${sha}"` })).status, 404);
    assert.equal((await invoke({}, "HEAD")).status, 404);
    revoked = false;
    mismatched = true; assert.equal((await invoke()).status, 404); mismatched = false;
    expired = true; assert.equal((await invoke()).status, 404); expired = false;
    redirected = true; assert.equal((await invoke()).status, 404); redirected = false;
    assert.equal(reads, 3); assert.equal(heads, 3);
    wrongSize = true; assert.equal((await invoke()).status, 404); wrongSize = false;
    badChecksum = true; assert.equal((await invoke()).status, 404);
    assert.equal((await invoke({ "If-None-Match": `"${sha}"` })).status, 404); badChecksum = false;
    badRange = true; assert.equal((await invoke({ Range: "bytes=2-7" })).status, 404);
    badRange = false; binary = true;
    const searchChunk = await invoke();
    assert.equal(searchChunk.headers.get("Content-Type"), "application/octet-stream");
    assert.deepEqual(new Uint8Array(await searchChunk.arrayBuffer()), bytes);
  });
}

test("disabled or untrusted origins, paths, tokens and local QA never contact control plane or R2", async context => {
  const fetch = context.mock.method(globalThis, "fetch", () => assert.fail("Unauthorized control call"));
  const env = { get CONTENT() { assert.fail("Unauthorized R2 call"); } };
  const auth = { Authorization: "Bearer a.b.c" };
  for (const configOverride of [{ enabled: false }, { controlPlane: "https://festive-cobra-664.eu-west-1.convex.site.evil.invalid" }, { controlPlane: "https://giddy-ox-648.eu-west-1.convex.site" }, { edgeOrigin: "https://other.invalid" }]) {
    assert.equal((await createLayeredReleaseOrigin({ ...config, ...configOverride }).fetch(new Request(origin + callPath, { headers: auth }), env)).status, 404);
  }
  for (const candidate of [
    { ...production, productionEnabled: false },
    { ...production, productionEnabled: undefined },
    { ...production, productionEnabled: "true" },
    { ...production, enabled: false },
    { ...production, edgeOrigin: config.edgeOrigin },
    { ...production, controlPlane: config.controlPlane },
    { ...production, controlPlane: production.controlPlane + ".attacker.invalid" },
    { ...production, edgeOrigin: production.edgeOrigin + ":443" },
    { ...production, edgeOrigin: production.edgeOrigin + "/" },
    { ...production, controlPlane: production.controlPlane + "/" },
  ]) {
    assert.equal((await createLayeredReleaseOrigin(candidate).fetch(
      new Request(production.edgeOrigin + callPath, { headers: auth }), env)).status, 404);
  }
  const worker = createLayeredReleaseOrigin(config);
  assert.equal((await createLayeredReleaseOrigin(production).fetch(
    new Request(origin + callPath, { headers: auth }), env)).status, 404);
  assert.equal((await worker.fetch(
    new Request(production.edgeOrigin + callPath, { headers: auth }), env)).status, 404);
  for (const [url, headers] of [[origin + callPath + "?x=1", auth], [origin + callPath, {}], [origin + callPath, { ...auth, "X-Hadithly-Local-QA": "xxx" }], ["https://other.invalid" + callPath, auth], [origin + callPath.replace(sha, "../secret"), auth]]) {
    assert.equal((await worker.fetch(new Request(url, { headers }), env)).status, 404);
  }
  assert.equal(fetch.mock.callCount(), 0);
});
