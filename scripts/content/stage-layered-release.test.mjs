import { createHash } from "node:crypto";
import { chmod, mkdir, mkdtemp, rename, rm, stat, symlink, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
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

async function localLayer(t) {
  const directory = await mkdtemp(join(tmpdir(), "r2-layer-local-"));
  t.after(() => rm(directory, { recursive: true }));
  const storage = join(directory, "private");
  const objects = join(directory, "objects");
  await mkdir(objects);
  async function seal(payload) {
    const bytes = Buffer.from(payload);
    const receipt = { sha256: sha256(bytes), byteSize: bytes.length };
    await writeFile(join(objects, receipt.sha256 + ".json"), bytes);
    return receipt;
  }
  const pack = await seal("test pack");
  const index = await seal("test index");
  const reviewReceipt = await seal("private test review");
  const manifest = JSON.stringify({
    format: "hadithly-offline-manifest", schemaVersion: 3, kind: "pack",
    shards: [{ pack, index }], translatedOutline: [{ object: index }], reviewReceipt,
  });
  const manifestSHA256 = sha256(manifest);
  const path = join(directory, manifestSHA256 + ".json");
  await writeFile(path, manifest);
  const run = (target, ...args) => spawnSync(process.execPath,
    [stage, "--local-r2", target, "--manifest", path, "--object-dir", objects, ...args], {
      encoding: "utf8", env: { NODE_PATH: process.env.NODE_PATH }, timeout: 15_000,
    });
  return { storage, objects, pack, index, manifestSHA256, run };
}

test("local R2 requires a private absolute path, rejects deployment flags and verifies every input before writing", async t => {
  const { run, storage, objects, index } = await localLayer(t);
  assert.match(run("relative").stderr, /absolute path/);
  for (const args of [["--plan"], ["--deployment", "example"], ["--cloud-url", "https://example.convex.cloud"],
    ["--existing-r2"], ["--backend", "."], ["--grant", "example"], ["--review", "."], ["--search-index", "."]]) {
    const result = run(storage, ...args);
    assert.equal(result.status, 1, result.stdout);
    assert.match(result.stderr, /Use --local-r2 with only/);
  }
  await chmod(objects, 0o755);
  assert.match(run(objects).stderr, /private directory/);
  await writeFile(join(objects, index.sha256 + ".json"), "test wrong");
  assert.match(run(storage).stderr, /Object receipt mismatch/);
  await assert.rejects(stat(storage), { code: "ENOENT" });
});

test("local R2 refuses Git worktree storage before creating private files", async t => {
  const { run, storage } = await localLayer(t);
  const root = dirname(storage);
  const worktree = join(root, "worktree");
  const alias = join(root, "alias");
  await mkdir(worktree);
  await writeFile(join(worktree, ".git"), "gitdir: elsewhere\n");
  await symlink(worktree, alias);
  for (const parent of [worktree, alias]) {
    const path = join(parent, "private");
    const result = run(path);
    assert.equal(result.status, 1, result.stdout);
    assert.match(result.stderr, /outside all Git worktrees/);
    await assert.rejects(stat(path), { code: "ENOENT" });
  }
});

const require = createRequire(import.meta.url);
let miniflare;
try {
  miniflare = require.resolve("miniflare");
} catch (error) {
  if (error.code !== "MODULE_NOT_FOUND") throw error;
}

test("local R2 stores only distinct sealed payloads and reuses verified bytes on retry", {
  skip: !miniflare && "Set NODE_PATH to the optional local Miniflare installation",
}, async t => {
  const { run, storage, pack, index, manifestSHA256 } = await localLayer(t);
  for (const created of [2, 0]) {
    const result = run(storage);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(JSON.parse(result.stdout), {
      mode: "local-r2", kind: "pack", manifestSHA256, objects: 2, bytes: pack.byteSize + index.byteSize,
      created, reused: 2 - created, includesPrivateReviewReceipt: false, includesSearchIndex: false,
      hostedInventoryVerified: false, distributionPermissionVerified: false,
    });
  }
  assert.equal((await stat(storage)).mode & 0o777, 0o700);
  const { Miniflare } = require(miniflare);
  const local = new Miniflare({
    cf: false, host: "127.0.0.1", r2Persist: storage, r2Buckets: ["CONTENT"],
    modules: true, script: "export default { fetch() { return new Response(null, { status: 404 }); } }",
  });
  try {
    const bucket = await local.getR2Bucket("CONTENT");
    const stored = await bucket.list();
    const key = receipt => "corpus/v3/by-hash/" + receipt.sha256 + ".json";
    assert.deepEqual(stored.objects.map(object => object.key).sort(), [pack, index].map(key).sort());
    await bucket.put(key(pack), Buffer.alloc(pack.byteSize));
  } finally {
    await local.dispose();
  }
  const corrupt = run(storage);
  assert.equal(corrupt.status, 1, corrupt.stdout);
  assert.match(corrupt.stderr, /Local R2 migration failed/);
});
