import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import test from "node:test";
import { migrateLayeredObjects } from "./migrate-layered-r2.mjs";

function fixture() {
  const source = new Map();
  const objects = ["one", "two"].map(text => {
    const bytes = Buffer.from(text);
    const sha256 = createHash("sha256").update(bytes).digest("hex");
    source.set(sha256, bytes);
    return { sha256, byteSize: bytes.length };
  });
  const stored = new Map();
  const bucket = {
    async get(key) {
      const bytes = stored.get(key);
      return bytes && { size: bytes.length, arrayBuffer: async () => Uint8Array.from(bytes).buffer };
    },
    async put(key, bytes, options) {
      const sha256 = createHash("sha256").update(bytes).digest("hex");
      assert.equal(key, "corpus/v3/by-hash/" + sha256 + ".json");
      assert.deepEqual(options, { onlyIf: { etagDoesNotMatch: "*" }, sha256 });
      assert(!stored.has(key));
      stored.set(key, bytes);
      return {};
    },
  };
  return { objects, stored, bucket, read: async receipt => source.get(receipt.sha256) };
}

test("validates receipts before accessing storage", async () => {
  const { objects } = fixture();
  for (const inventory of [[], ...[
    { sha256: "invalid" }, { byteSize: 0 }, { byteSize: 2_097_153 }, { byteSize: 1.5 }, { byteSize: 4 },
  ].map(change => [...objects, { ...objects[0], ...change }])]) {
    await assert.rejects(migrateLayeredObjects({ objects: inventory }), /Invalid|No layered/);
  }
});

test("resumes an interrupted copy, deduplicates receipts and verifies existing bytes on replay", async () => {
  const source = fixture();
  source.objects.push(source.objects[0]);
  const read = receipt => receipt.sha256 === source.objects[1].sha256
    ? Promise.reject(new Error("disconnected")) : source.read(receipt);
  await assert.rejects(migrateLayeredObjects({ ...source, read }), /disconnected/);
  assert.equal(source.stored.size, 1);
  assert.deepEqual(await migrateLayeredObjects(source), { objects: 2, bytes: 6, created: 1, reused: 1 });
  assert.deepEqual(await migrateLayeredObjects({ ...source, read: assert.fail }),
    { objects: 2, bytes: 6, created: 0, reused: 2 });
  const key = source.stored.keys().next().value;
  source.stored.set(key, Buffer.from("bad"));
  await assert.rejects(migrateLayeredObjects(source), /does not match/);
  assert.equal(source.stored.get(key).toString(), "bad");
});

test("rejects corrupt source bytes and verifies the winning conditional write", async () => {
  const source = fixture();
  await assert.rejects(migrateLayeredObjects({ ...source, read: () => Buffer.from("bad") }), /does not match/);
  assert.equal(source.stored.size, 0);
  source.bucket.put = async (key, bytes) => {
    source.stored.set(key, bytes);
    return null;
  };
  assert.deepEqual(await migrateLayeredObjects(source), { objects: 2, bytes: 6, created: 0, reused: 2 });
  const lost = fixture();
  lost.bucket.put = async () => null;
  await assert.rejects(migrateLayeredObjects(lost), /Missing/);
});
