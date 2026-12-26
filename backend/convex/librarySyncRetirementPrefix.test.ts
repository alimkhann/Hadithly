/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { makeFunctionReference } from "convex/server";
import { expect, test } from "vitest";
import { api } from "./_generated/api";
import schema from "./schema";
import type { SyncAckReply, SyncAcknowledgement, SyncBinding, SyncExchange, SyncFrame } from "./lib/librarySyncPolicy";

const modules = import.meta.glob("./**/*.ts");
const open = makeFunctionReference<"mutation", Record<string, never>, SyncBinding>("librarySync:openBinding");
const openManifest = makeFunctionReference<"mutation", Record<string, never>, SyncBinding>("librarySync:openManifestBinding");
const apply = makeFunctionReference<"mutation", { capability: string; frame: SyncFrame }, SyncExchange>("librarySync:applyBatch");
const acknowledge = makeFunctionReference<"mutation", { capability: string; acknowledgement: SyncAcknowledgement }, SyncAckReply>("librarySync:acknowledge");
const retire = makeFunctionReference<"mutation", { capability: string; clientKey: string; sequence: number }, SyncAckReply>("librarySync:retireInvalidFrame");
const clientKey = "retirement-primary";

async function fixture(manifest = true) {
  const t = convexTest(schema, modules);
  const a = t.withIdentity({ subject: "retirement_a", tokenIdentifier: "fixture:retirement_a" });
  const b = t.withIdentity({ subject: "retirement_b", tokenIdentifier: "fixture:retirement_b" });
  const user = await a.mutation(api.users.ensureCurrentUser, {});
  const peer = await b.mutation(api.users.ensureCurrentUser, {});
  const binding = await a.mutation(manifest ? openManifest : open, {});
  const hadithId = await t.run(ctx => ctx.db.insert("hadiths", {
    provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "1",
    arabicText: "Synthetic fixture", collectionName: "Bukhari", referenceDisplay: "Fixture 1", createdAt: 1,
  }));
  const frame: SyncFrame = { clientKey, sequence: 1, batch: { id: "retirement-batch", operations: [
    { id: "retirement-first", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId, createdAt: 1_000 } },
  ] } };
  const committed = await a.mutation(apply, { capability: binding.capability, frame });
  if (committed.kind !== "accepted") throw new Error("Missing committed fixture");
  const args = { capability: binding.capability, acknowledgement: {
    clientKey, sequence: 1, batchId: frame.batch.id, digest: committed.committed.digest,
  } };
  async function seed(sequences: number[]) {
    await t.run(async ctx => {
      for (const sequence of sequences) await ctx.db.insert("librarySyncRetirements", { userId: user, clientKey, sequence });
      await ctx.db.insert("librarySyncRetirements", { userId: peer, clientKey, sequence: 2 });
      await ctx.db.insert("librarySyncRetirements", { userId: user, clientKey: "other-device", sequence: 2 });
    });
  }
  async function remaining() {
    return t.run(async ctx => {
      const rows = await ctx.db.query("librarySyncRetirements").withIndex("by_user_client", q => q.eq("userId", user).eq("clientKey", clientKey)).take(110);
      expect(rows.length).toBeLessThan(110);
      return rows.map(row => row.sequence).sort((a, b) => a - b);
    });
  }
  async function otherSequences() {
    return t.run(async ctx => {
      const rows = await ctx.db.query("librarySyncRetirements").take(110);
      expect(rows.length).toBeLessThan(110);
      return rows.filter(row => row.userId !== user || row.clientKey !== clientKey).map(row => row.sequence);
    });
  }
  const acknowledgeFrame = () => a.mutation(acknowledge, args);
  const retireSequence = (sequence: number) => a.mutation(retire, { capability: binding.capability, clientKey, sequence });
  return { t, a, b, user, peer, frame, binding, committed, args, hadithId, seed, remaining, otherSequences, acknowledgeFrame, retireSequence };
}

test("ack and next invalid frame consume only the contiguous owner and client prefix", async () => {
  for (const manifest of [true, false]) {
    const f = await fixture(manifest);
    await f.seed([2, 3, 5, 6]);
    await expect(f.b.mutation(acknowledge, f.args)).rejects.toThrow("SYNC_OWNER_MISMATCH");
    expect(await f.a.mutation(apply, { capability: f.binding.capability, frame: f.frame })).toEqual(f.committed);
    const first = await f.acknowledgeFrame();
    expect(first.cursor).toEqual({ closedThrough: 3 });
    expect(await f.acknowledgeFrame()).toEqual(first);
    expect(await f.remaining()).toEqual([5, 6]);
    expect(await f.otherSequences()).toEqual([2, 2]);
    expect((await f.retireSequence(4)).cursor).toEqual({ closedThrough: 6 });
    expect(await f.remaining()).toEqual([]);
    expect(await f.otherSequences()).toEqual([2, 2]);
    const late: SyncFrame = { clientKey, sequence: 5, batch: { id: "retirement-late", operations: [
      { id: "retirement-late-remove", revision: "r1", at: 2_000, command: { kind: "bookmark_remove", hadithId: f.hadithId } },
    ] } };
    expect(await f.a.mutation(apply, { capability: f.binding.capability, frame: late }))
      .toMatchObject({ kind: "reconcile", cursor: { closedThrough: 6 } });
    expect((await f.a.query(api.library.listSavedSnapshot, {})).items).toHaveLength(1);
  }
});

test("the acknowledgement retains uninspected retirement rows beyond the 100-sequence cap", async () => {
  const f = await fixture();
  await f.seed([...Array.from({ length: 100 }, (_, index) => index + 2), 102, 102]);
  expect((await f.acknowledgeFrame()).cursor).toEqual({ closedThrough: 101 });
  expect(await f.remaining()).toEqual([102, 102]);
  expect(await f.otherSequences()).toEqual([2, 2]);
});

test("a duplicate in the reachable prefix including its last slot rolls back the acknowledgement", async () => {
  for (const sequences of [[2, 3, 3], [...Array.from({ length: 100 }, (_, index) => index + 2), 101]]) {
    const f = await fixture();
    await f.seed(sequences);
    await expect(f.acknowledgeFrame()).rejects.toThrow();
    expect(await f.remaining()).toEqual(sequences);
    expect(await f.otherSequences()).toEqual([2, 2]);
    expect(await f.a.mutation(apply, { capability: f.binding.capability, frame: f.frame })).toEqual(f.committed);
  }
});

test("a duplicate beyond a gap is left alone until that gap closes", async () => {
  const f = await fixture();
  await f.seed([2, 4, 4]);
  expect((await f.acknowledgeFrame()).cursor).toEqual({ closedThrough: 2 });
  expect(await f.remaining()).toEqual([4, 4]);
  await expect(f.retireSequence(3)).rejects.toThrow();
  expect(await f.remaining()).toEqual([4, 4]);
  expect((await f.acknowledgeFrame()).cursor).toEqual({ closedThrough: 2 });
});

test("malformed stored numeric entries do not mask valid contiguous retirements", async () => {
  const f = await fixture();
  await f.seed([1.5, 2, 2.5, 3, 5, 5.5]);
  expect((await f.acknowledgeFrame()).cursor).toEqual({ closedThrough: 3 });
  expect(await f.remaining()).toEqual([1.5, 2.5, 5, 5.5]);
  expect((await f.retireSequence(4)).cursor).toEqual({ closedThrough: 5 });
  expect(await f.remaining()).toEqual([1.5, 2.5, 5.5]);
  expect(await f.otherSequences()).toEqual([2, 2]);
});

test("the retirement prefix remains exact near the validated safe integer ceiling", async () => {
  const f = await fixture();
  expect((await f.acknowledgeFrame()).cursor).toEqual({ closedThrough: 1 });
  const limit = Number.MAX_SAFE_INTEGER;
  await f.t.run(async ctx => {
    const stream = await ctx.db.query("librarySyncStreams").withIndex("by_user_client", q => q.eq("userId", f.user).eq("clientKey", clientKey)).unique();
    if (!stream) throw new Error("Missing stream fixture");
    await ctx.db.patch(stream._id, { closedThrough: limit - 3 });
  });
  await f.seed([limit - 1]);
  expect((await f.retireSequence(limit - 2)).cursor).toEqual({ closedThrough: limit - 1 });
  expect(await f.remaining()).toEqual([]);
  expect(await f.otherSequences()).toEqual([2, 2]);
  await expect(f.retireSequence(limit)).rejects.toThrow("SYNC_INVALID_STREAM");
});

test("an invalid persisted retirement beyond the safe integer ceiling retains the old bounded cursor semantics", async () => {
  const f = await fixture();
  expect((await f.acknowledgeFrame()).cursor).toEqual({ closedThrough: 1 });
  const limit = Number.MAX_SAFE_INTEGER;
  await f.t.run(async ctx => {
    const stream = await ctx.db.query("librarySyncStreams").withIndex("by_user_client", q => q.eq("userId", f.user).eq("clientKey", clientKey)).unique();
    if (!stream) throw new Error("Missing stream fixture");
    await ctx.db.patch(stream._id, { closedThrough: limit - 3 });
  });
  await f.seed([limit - 1, limit, limit + 1, limit + 3]);
  expect((await f.retireSequence(limit - 2)).cursor).toEqual({ closedThrough: limit + 1 });
  expect(await f.remaining()).toEqual([limit + 3]);
  expect(await f.otherSequences()).toEqual([2, 2]);
});
