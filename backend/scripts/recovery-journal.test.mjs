import assert from "node:assert/strict";
import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "vitest";
import { createRecoveryJournal, readRecoveryJournal, reconcileQuarantinedRestore } from "./fixtures/recovery-journal.mjs";
import { bytesReceipt } from "./fixtures/fixture-zip.mjs";

const snapshot = "1".repeat(64);
const revoke = { kind: "revoke", userId: "abc".repeat(8), subjectDigest: "2".repeat(64) };
const erase = { ...revoke, kind: "erase" };
async function fixture(t) {
  const dir = await mkdtemp(join(tmpdir(), "had39-journal-"));
  t.onTestFinished(() => rm(dir, { force: true, recursive: true }));
  const path = join(dir, "journal");
  const journal = await createRecoveryJournal(path, snapshot);
  return { path, journal };
}

test("durable intent exists before effects, seal only follows committed records", async t => {
  const { path, journal } = await fixture(t);
  await journal.record(revoke, async () => {
    assert.match(await readFile(path, "utf8"), /"intent"/);
    assert.doesNotMatch(await readFile(path, "utf8"), /"committed"/);
    await assert.rejects(journal.seal(), /unresolved/);
    await assert.rejects(journal.record(erase, async () => assert.fail("Concurrent effect")), /not writable/);
  });
  await journal.record(erase, async () => {});
  const seal = await journal.seal();
  assert.deepEqual(await readRecoveryJournal(path, seal, snapshot), [revoke, erase]);
  await assert.rejects(journal.record(erase, async () => assert.fail("Sealed effect")), /not writable/);
});

test("ambiguous interruption leaves no clean seal and never opens access", async t => {
  const { path, journal } = await fixture(t);
  await assert.rejects(journal.record(revoke, async () => { throw new Error("Lost acknowledgement"); }));
  await assert.rejects(journal.seal(), /unresolved/);
  const forgedComplete = { ...bytesReceipt(await readFile(path)), snapshotSha256: snapshot, count: 1 };
  await assert.rejects(reconcileQuarantinedRestore({
    path, trustedSeal: forgedComplete, snapshotSha256: snapshot,
    apply: async () => assert.fail(), verify: async () => assert.fail(), reopen: async () => assert.fail(),
  }), /incomplete/);
});

test("bad or missing evidence, reordered and duplicate records are rejected before replay", async t => {
  const { path, journal } = await fixture(t);
  for (const op of [revoke, erase]) await journal.record(op, async () => {});
  const seal = await journal.seal();
  await assert.rejects(readRecoveryJournal(path, null, snapshot), /seal/);
  await assert.rejects(readRecoveryJournal(path, seal, "9".repeat(64)), /seal/);
  await assert.rejects(readRecoveryJournal(path + "-missing", seal, snapshot), { code: "ENOENT" });
  const [header, first, firstAck, second, secondAck] = (await readFile(path, "utf8")).split("\n");
  for (const [entries, count] of [
    [[header, first, firstAck], 2],
    [[header, second, secondAck, first, firstAck], 2],
    [[header, first, firstAck, first.replace('"index":1', '"index":2'), secondAck], 2],
    [[header, second.replace('"index":2', '"index":1'), firstAck, first.replace('"index":1', '"index":2'), secondAck], 2],
  ]) {
    const bytes = Buffer.from(entries.join("\n") + "\n");
    await writeFile(path, bytes);
    await assert.rejects(readRecoveryJournal(path, seal, snapshot), /checksum/);
    await assert.rejects(readRecoveryJournal(path, { ...bytesReceipt(bytes), snapshotSha256: snapshot, count }, snapshot));
  }
});

test("replay failure stays quarantined; retry verifies before reopening", async t => {
  const { path, journal } = await fixture(t);
  for (const op of [revoke, erase]) await journal.record(op, async () => {});
  const trustedSeal = await journal.seal();
  const seen = [];
  const options = { path, trustedSeal, snapshotSha256: snapshot,
    apply: async op => { seen.push(op.kind); if (op.kind === "erase" && seen.length === 2) throw new Error("Lost replay"); },
    verify: async () => false,
    reopen: async () => { seen.push("open"); },
  };
  await assert.rejects(reconcileQuarantinedRestore(options), /Lost replay/);
  await assert.rejects(reconcileQuarantinedRestore(options), /not reconciled/);
  assert(!seen.includes("open"));
  await reconcileQuarantinedRestore({ ...options, verify: async () => true });
  assert.deepEqual(seen, ["revoke", "erase", "revoke", "erase", "revoke", "erase", "open"]);
});
