import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import test from "node:test";
import { createReleaseOrigin } from "./r2-release-origin.mjs";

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
