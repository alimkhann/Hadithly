import { createHash } from "node:crypto";
import { mkdir, mkdtemp, rename, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { spawnSync } from "node:child_process";
import assert from "node:assert/strict";
import { test } from "node:test";

const stage = fileURLToPath(new URL("./stage-layered-release.mjs", import.meta.url));
const sha256 = bytes => createHash("sha256").update(bytes).digest("hex");

test("R2 plan verifies and counts sealed payloads without deployment access", async t => {
  const directory = await mkdtemp(join(tmpdir(), "r2-layer-plan-"));
  t.after(() => rm(directory, { recursive: true }));
  const payload = Buffer.from("synthetic test");
  const object = { sha256: sha256(payload), byteSize: payload.length };
  const file = join(directory, object.sha256 + ".json");
  const manifest = JSON.stringify({
    format: "hadithly-offline-manifest", kind: "base", schemaVersion: 3,
    shards: [{ pack: object, index: object }], outline: [{ object }],
  });
  const manifestSHA256 = sha256(manifest);
  const path = join(directory, manifestSHA256 + ".json");
  await writeFile(path, manifest);
  await writeFile(file, payload);

  const run = (...args) => spawnSync(process.execPath, [stage, "--plan", "--manifest", path, ...args], {
    encoding: "utf8", env: {}, timeout: 5_000,
  });
  const plan = run();
  assert.equal(plan.status, 0, plan.stderr);
  assert.deepEqual(JSON.parse(plan.stdout), {
    mode: "local-read-only", manifestSHA256, kind: "base", objectCount: 1, bytes: payload.length,
    upperBoundNewR2Objects: 1, upperBoundNewR2ObjectBytes: payload.length,
    includesSearchIndex: false, includesPrivateReviewReceipt: false,
    hostedInventoryVerified: false, distributionPermissionVerified: false,
  });
  const forbidden = run("--deployment", "not-a-local-plan");
  assert.equal(forbidden.status, 1);
  assert.match(forbidden.stderr, /planning never selects a deployment/);
  const rival = Buffer.from("synthetic xest");
  assert.equal(rival.length, payload.length);
  await writeFile(file, rival);
  assert.match(run().stderr, /Object receipt mismatch/);
  const objects = join(directory, "sealed");
  await mkdir(objects);
  await writeFile(file, payload);
  await rename(file, join(objects, object.sha256 + ".json"));
  assert.equal(run().status, 1);
  assert.equal(run("--object-dir", objects).status, 0);
});

test("R2 plan rejects malformed inventory or a coerced digest", async t => {
  const directory = await mkdtemp(join(tmpdir(), "r2-layer-invalid-"));
  t.after(() => rm(directory, { recursive: true }));
  const payload = Buffer.from("synthetic test");
  const object = { sha256: sha256(payload), byteSize: payload.length };
  await writeFile(join(directory, object.sha256 + ".json"), payload);
  const base = {
    format: "hadithly-offline-manifest", schemaVersion: 3, kind: "base",
    shards: [{ pack: object, index: object }], outline: [{ object }],
  };
  for (const [manifest, expected] of [
    [{ ...base, shards: [] }, /Invalid layer shard inventory/],
    [{ ...base, outline: [] }, /Invalid layer shard inventory/],
    [{ ...base, kind: "pack", translatedOutline: Array(257).fill({ object }) }, /Invalid layer shard inventory/],
    [{ ...base, kind: "pack", translatedOutline: null }, /Invalid layer shard inventory/],
    [{ ...base, shards: [{ pack: { ...object, sha256: [object.sha256] }, index: object }] },
      /Invalid artifact receipt/],
  ]) {
    const bytes = JSON.stringify(manifest);
    const path = join(directory, sha256(bytes) + ".json");
    await writeFile(path, bytes);
    const result = spawnSync(process.execPath, [stage, "--plan", "--manifest", path], {
      encoding: "utf8", env: {}, timeout: 5_000,
    });
    assert.equal(result.status, 1, result.stdout);
    assert.match(result.stderr, expected);
  }
});
