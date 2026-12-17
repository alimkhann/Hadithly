import assert from "node:assert/strict";
import { dirname } from "node:path";
import { open, readFile } from "node:fs/promises";
import { bytesReceipt } from "./fixture-zip.mjs";

const sha = /^[0-9a-f]{64}$/;
const id = /^[a-z0-9]{20,64}$/;
const limit = 1024 * 1024;

function operation(value) {
  const { kind, userId, subjectDigest } = value;
  assert((kind === "revoke" || kind === "erase") && id.test(userId) && sha.test(subjectDigest),
    "Invalid recovery operation");
  return { kind, userId, subjectDigest };
}

async function writeDurably(path, flags, entry) {
  const file = await open(path, flags, 0o600);
  try {
    await file.writeFile(JSON.stringify(entry) + "\n");
    await file.sync();
  } finally {
    await file.close();
  }
  if (flags === "wx") {
    const folder = await open(dirname(path), "r");
    try { await folder.sync(); } finally { await folder.close(); }
  }
}

export async function createRecoveryJournal(path, snapshotSha256) {
  assert(sha.test(snapshotSha256));
  await writeDurably(path, "wx", { version: 1, snapshotSha256 });
  let count = 0;
  let state = "open";
  return {
    async record(value, perform) {
      assert(state === "open", "Recovery journal is not writable");
      assert(count < 1000, "Recovery journal limit reached");
      const op = operation(value);
      const index = count + 1;
      state = "pending";
      await writeDurably(path, "a", { index, intent: op });
      const result = await perform();
      await writeDurably(path, "a", { index, committed: true });
      count = index;
      state = "open";
      return result;
    },
    async seal() {
      assert(state === "open", "Recovery journal has an unresolved operation");
      state = "closed";
      const bytes = await readFile(path);
      const seal = { ...bytesReceipt(bytes), snapshotSha256, count };
      await readRecoveryJournal(path, seal, snapshotSha256);
      return seal;
    },
  };
}

export async function readRecoveryJournal(path, trustedSeal, snapshotSha256) {
  assert(trustedSeal && sha.test(snapshotSha256) && trustedSeal.snapshotSha256 === snapshotSha256 &&
    Number.isSafeInteger(trustedSeal.count) && trustedSeal.count >= 0 && trustedSeal.count <= 1000,
  "Missing or mismatched recovery seal");
  const bytes = await readFile(path);
  assert(bytes.length <= limit, "Recovery journal is oversized");
  const actual = bytesReceipt(bytes);
  assert.equal(actual.sha256, trustedSeal.sha256, "Recovery journal checksum mismatch");
  assert.equal(actual.byteSize, trustedSeal.byteSize, "Recovery journal size mismatch");
  const entries = bytes.toString("utf8").split("\n");
  assert.equal(entries.pop(), "");
  assert.equal(entries.length, 1 + 2 * trustedSeal.count, "Recovery journal is incomplete");
  assert.deepEqual(JSON.parse(entries[0]), { version: 1, snapshotSha256 });
  const ops = [];
  const seen = new Set();
  const erased = new Set();
  const owners = new Map();
  for (let index = 1; index <= trustedSeal.count; index++) {
    const intent = JSON.parse(entries[index * 2 - 1]);
    const op = operation(intent.intent);
    assert.deepEqual(intent, { index, intent: op });
    assert.deepEqual(JSON.parse(entries[index * 2]), { index, committed: true });
    const key = op.kind + ":" + op.userId;
    assert(!seen.has(key) && !erased.has(op.userId), "Duplicate or out-of-order recovery operation");
    assert(!owners.has(op.userId) || owners.get(op.userId) === op.subjectDigest, "Inconsistent recovery owner");
    seen.add(key);
    owners.set(op.userId, op.subjectDigest);
    if (op.kind === "erase") erased.add(op.userId);
    ops.push(op);
  }
  return ops;
}

export async function reconcileQuarantinedRestore({ path, trustedSeal, snapshotSha256, apply, verify, reopen }) {
  const operations = await readRecoveryJournal(path, trustedSeal, snapshotSha256);
  for (const op of operations) await apply(op);
  assert.equal(await verify(), true, "Restored state is not reconciled");
  await reopen();
}
