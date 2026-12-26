/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { makeFunctionReference } from "convex/server";
import { expect, test, vi, afterEach } from "vitest";
import schema from "./schema";
import { api } from "./_generated/api";
import type { SyncBatch, SyncBinding, SyncReply, SyncExchange, SyncFrame, SyncAckReply, SyncAcknowledgement, SyncSavedSnapshot, SyncPositionsSnapshot } from "./lib/librarySyncPolicy";
const modules = import.meta.glob("./**/*.ts");
const open = makeFunctionReference<"mutation", Record<string, never>, SyncBinding>("librarySync:openBinding");
const apply = makeFunctionReference<"mutation", { capability: string; frame: SyncFrame }, SyncExchange>("librarySync:applyBatch");
const ack = makeFunctionReference<"mutation", { capability: string; acknowledgement: SyncAcknowledgement }, SyncAckReply>("librarySync:acknowledge");
const ownedSaved = makeFunctionReference<"query", Record<string, never>, SyncSavedSnapshot>("librarySync:savedSnapshot");
const ownedPositions = makeFunctionReference<"query", Record<string, never>, SyncPositionsSnapshot>("librarySync:positionsSnapshot");
afterEach(() => vi.useRealTimers());
async function fixture() {
  const t = convexTest(schema, modules);
  const a = t.withIdentity({ subject: "sync_fixture_a", tokenIdentifier: "https://clerk.example|sync_fixture_a" });
  const b = t.withIdentity({ subject: "sync_fixture_b", tokenIdentifier: "https://clerk.example|sync_fixture_b" });
  await a.mutation(api.users.ensureCurrentUser, { preferredLanguage: "en" });
  await b.mutation(api.users.ensureCurrentUser, { preferredLanguage: "en" });
  const hadithId = await t.run(ctx => ctx.db.insert("hadiths", { provider: "sunnah_now", canonicalId: "sunnah_now:bukhari:1", collectionSlug: "bukhari", providerHadithId: "1", arabicText: "نص", collectionName: "Bukhari", referenceDisplay: "Bukhari 1", volumeId: "1", createdAt: 1 }));
  let sequence = 1;
  async function send(capability: string, batch: SyncBatch): Promise<SyncReply> {
    const exchange = await a.mutation(apply, { capability, frame: { clientKey: "fixture-device", sequence, batch } });
    if (exchange.kind !== "accepted") throw new Error("Unexpected fixture cursor");
    const committed = exchange.committed;
    await a.mutation(ack, { capability, acknowledgement: { clientKey: committed.clientKey, sequence: committed.sequence, batchId: committed.reply.batchId, digest: committed.digest } });
    sequence++;
    return committed.reply;
  }
  return { t, a, b, hadithId, send };
}

test("onboarding initializes once and preserves a later explicit notification choice", async () => {
  const f = await fixture();
  const binding = await f.a.mutation(open, {});
  const init = makeFunctionReference<"mutation", { capability: string }, { enabled: boolean; dailyTime: string; initialized: boolean }>("library:initializeDailyNotification");
  const tokenId = await f.a.mutation(api.library.savePushToken, { token: "auto-registered", platform: "android" });
  expect(await f.t.run(ctx => ctx.db.get(tokenId))).toMatchObject({ enabled: false, preferenceOrigin: "default" });
  await expect(f.b.mutation(init, { capability: binding.capability })).rejects.toThrow("SYNC_OWNER_MISMATCH");
  expect((await f.b.query(api.users.getCurrentUser, {}))?.dailyNotificationEnabled).toBeUndefined();
  expect(await f.a.mutation(init, { capability: binding.capability })).toEqual({ enabled: true, dailyTime: "08:00", initialized: true });
  expect(await f.t.run(ctx => ctx.db.get(tokenId))).toMatchObject({ enabled: true, dailyTime: "08:00", preferenceOrigin: "chosen" });
  await f.a.mutation(api.library.setDailyNotification, { enabled: false, dailyTime: "18:37" });
  expect(await f.a.mutation(init, { capability: binding.capability })).toEqual({ enabled: false, dailyTime: "18:37", initialized: false });
  expect(await f.t.run(ctx => ctx.db.get(tokenId))).toMatchObject({ enabled: false, dailyTime: "18:37", preferenceOrigin: "chosen" });
});

test("onboarding preserves the latest legacy token choice", async () => {
  const f = await fixture();
  const binding = await f.a.mutation(open, {});
  const init = makeFunctionReference<"mutation", { capability: string }, { enabled: boolean; dailyTime: string; initialized: boolean }>("library:initializeDailyNotification");
  await f.t.run(async ctx => {
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", "sync_fixture_a")).unique();
    if (!user) throw new Error("missing fixture");
    await ctx.db.insert("pushTokens", { userId: user._id, token: "legacy", platform: "ios", enabled: false, dailyTime: "19:30", updatedAt: 1 });
  });
  expect(await f.a.mutation(init, { capability: binding.capability })).toEqual({ enabled: false, dailyTime: "19:30", initialized: false });
});

test("notification preference capability fences stale and wrong owners before any writes", async () => {
  vi.useFakeTimers();
  const f = await fixture();
  const binding = await f.a.mutation(open, {});
  const notify = makeFunctionReference<"mutation", { enabled: boolean; dailyTime: string; capability?: string }, number>("library:setDailyNotification");
  const tokenId = await f.b.mutation(api.library.savePushToken, { token: "binding-test", platform: "ios" });
  const before = await f.t.run(ctx => ctx.db.get(tokenId));
  await expect(f.b.mutation(notify, { enabled: true, dailyTime: "07:00", capability: binding.capability })).rejects.toThrow("SYNC_OWNER_MISMATCH");
  expect(await f.t.run(ctx => ctx.db.get(tokenId))).toEqual(before);
  expect((await f.b.query(api.users.getCurrentUser, {}))?.dailyNotificationEnabled).toBeUndefined();
  await expect(f.t.mutation(notify, { enabled: true, dailyTime: "07:00", capability: binding.capability })).rejects.toThrow("Unauthenticated");
  await expect(f.t.withIdentity({ subject: "no_account", tokenIdentifier: "https://clerk.example|no_account" }).mutation(notify,
    { enabled: true, dailyTime: "07:00", capability: binding.capability })).rejects.toThrow("SYNC_ACCOUNT_MISSING");
  expect(await f.a.mutation(notify, { enabled: true, dailyTime: "07:00", capability: binding.capability })).toBe(0);
  vi.setSystemTime(binding.validUntil + 1);
  await expect(f.a.mutation(notify, { enabled: false, dailyTime: "08:00", capability: binding.capability })).rejects.toThrow("SYNC_BINDING_EXPIRED");
  expect((await f.a.query(api.users.getCurrentUser, {}))?.dailyNotificationEnabled).toBe(true);
  await f.a.mutation(notify, { enabled: false, dailyTime: "09:00" });
  expect((await f.a.query(api.users.getCurrentUser, {}))?.dailyNotificationEnabled).toBe(false);
});

test("a binding is server-owned and a queued frame under another JWT writes nothing", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const batch: SyncBatch = { id: "owner-batch", operations: [{ id: "owner-add", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } }] };
  const frame = { clientKey: "device-a", sequence: 1, batch };
  await expect(f.b.mutation(apply, { capability: binding.capability, frame })).rejects.toThrow("SYNC_OWNER_MISMATCH");
  expect((await f.a.query(api.library.listSavedSnapshot, {})).items).toEqual([]);
  expect((await f.b.query(api.library.listSavedSnapshot, {})).items).toEqual([]);
  expect(await f.a.mutation(apply, { capability: binding.capability, frame })).toMatchObject({ kind: "accepted", committed: { reply: { receipts: [{ outcome: { kind: "preserved" } }] } } });
});

test("an erased account cannot replay a queued private write after a lost deletion reply", async () => {
  vi.useFakeTimers();
  const f = await fixture();
  const binding = await f.a.mutation(open, {});
  await f.a.mutation(api.library.upsertSavedNote, { hadithId: f.hadithId, content: "private-A" });
  await f.b.mutation(api.library.upsertSavedNote, { hadithId: f.hadithId, content: "private-B" });
  const bBefore = await f.b.query(ownedSaved, {});
  const referenceBefore = await f.t.run(ctx => ctx.db.get(f.hadithId));
  const frame: SyncFrame = { clientKey: "delayed-phone", sequence: 1, batch: {
    id: "delayed-batch", operations: [{ id: "late-note", revision: "r1", at: 1_000,
      command: { kind: "note_put", hadithId: f.hadithId, content: "private-late-A", createdAt: 1_000, updatedAt: 1_000 } }],
  } };
  const auth = await f.a.mutation(api.users.prepareAccountDeletion, {});
  await f.a.mutation(api.users.deleteCurrentUser, { authorization: auth.authorization });
  await f.t.finishAllScheduledFunctions(vi.runAllTimers);
  const reconnected = f.t.withIdentity({ subject: "sync_fixture_a", tokenIdentifier: "fixture:reconnected-second-client" });
  const retry = await reconnected.mutation(api.users.prepareAccountDeletion, {});
  expect(await reconnected.mutation(api.users.deleteCurrentUser, { authorization: retry.authorization })).toMatchObject({ deleted: false });
  await expect(reconnected.mutation(api.users.ensureCurrentUser, {})).rejects.toThrow("ACCOUNT_DELETION_PENDING");
  await expect(reconnected.mutation(apply, { capability: binding.capability, frame })).rejects.toThrow("SYNC_ACCOUNT_MISSING");
  await expect(f.b.mutation(apply, { capability: binding.capability, frame })).rejects.toThrow("SYNC_OWNER_MISMATCH");
  expect(await reconnected.query(api.library.listNotes, {})).toEqual([]);
  expect(await f.b.query(ownedSaved, {})).toEqual(bBefore);
  expect(await f.t.run(ctx => ctx.db.get(f.hadithId))).toEqual(referenceBefore);
});

test("lost-response retry stays exact before ack and cannot replay after compaction and a later remove", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const batch: SyncBatch = { id: "add-batch", operations: [{ id: "add-once", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } }] };
  const frame = { clientKey: "device-a", sequence: 1, batch };
  const first = await f.a.mutation(apply, { capability: binding.capability, frame });
  expect(await f.a.mutation(apply, { capability: binding.capability, frame })).toEqual(first);
  if (first.kind !== "accepted") throw new Error("Missing committed fixture");
  const acknowledgement = { clientKey: "device-a", sequence: 1, batchId: batch.id, digest: first.committed.digest };
  const closed = await f.a.mutation(ack, { capability: binding.capability, acknowledgement });
  expect(await f.a.mutation(ack, { capability: binding.capability, acknowledgement })).toEqual(closed);
  await f.send(binding.capability, { id: "remove-batch", operations: [{ id: "remove-after", revision: "r2", at: 2_000, command: { kind: "bookmark_remove", hadithId: f.hadithId } }] });
  expect(await f.a.mutation(apply, { capability: binding.capability, frame })).toMatchObject({ kind: "reconcile", cursor: { closedThrough: 1 } });
  expect((await f.a.query(api.library.listSavedSnapshot, {})).items).toEqual([]);
});

test("a mixed batch acknowledges a bookmark independently of a losing note and a missing target", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.a.mutation(api.library.upsertSavedNote, { hadithId: f.hadithId, content: "Newer cloud fixture" });
  const reply = await f.send(binding.capability, { id: "batch-mixed", operations: [
    { id: "bookmark", revision: "revision-1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "note", revision: "revision-2", at: 1_000, command: { kind: "note_put", hadithId: f.hadithId, content: "Older local fixture", createdAt: 1_000, updatedAt: 1_000 } },
    { id: "missing", revision: "revision-3", at: 1_000, command: { kind: "favorite_add", hadithId: "missing-target", createdAt: 1_000 } },
  ] } );
  expect(reply.receipts).toEqual([
    { id: "bookmark", revision: "revision-1", outcome: { kind: "preserved" } },
    { id: "note", revision: "revision-2", outcome: { kind: "superseded", reason: "newer_cloud" } },
    { id: "missing", revision: "revision-3", outcome: { kind: "unresolved", reason: "missing_target" } },
  ]);
  const snapshot = await f.a.query(api.library.listSavedSnapshot, {});
  expect(snapshot.items).toHaveLength(1);
  expect(snapshot.items[0]).toMatchObject({ noteContent: "Newer cloud fixture", bookmarkCreatedAt: 1_000 });
});

test("expiry and account erasure revoke batch admission without recreating private data", async () => {
  vi.useFakeTimers();
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const batch: SyncBatch = { id: "batch-erasure", operations: [{ id: "note-erasure", revision: "revision-1", at: 1_000, command: { kind: "note_put", hadithId: f.hadithId, content: "Private fixture", createdAt: 1_000, updatedAt: 1_000 } }] };
  vi.setSystemTime(binding.validUntil + 1);
  await expect(f.send(binding.capability, batch)).rejects.toThrow("SYNC_BINDING_EXPIRED");
  const current = await f.a.mutation(open, {});
  await f.send(current.capability, batch);
  await f.a.mutation(api.users.deleteCurrentUser, { authorization: (await f.a.mutation(api.users.prepareAccountDeletion, {})).authorization });
  await expect(f.send(current.capability, batch)).rejects.toThrow("SYNC_ACCOUNT_MISSING");
  await f.t.run(async ctx => {
    for (const table of ["librarySyncBindings", "librarySyncStreams", "librarySyncRetirements", "librarySyncMarks", "librarySyncFolderKeys", "librarySyncVersions"] as const) {
      expect(await ctx.db.query(table).collect()).toHaveLength(0);
    }
  });
});

test("a stale placement cannot overwrite a newer cloud folder move", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const batch: SyncBatch = { id: "batch-folder", operations: [
    { id: "create-folder", revision: "revision-1", at: 1_000, command: { kind: "folder_create", key: "guest-folder", name: "First folder", purpose: "guest_claim" } },
    { id: "bookmark-folder", revision: "revision-2", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "place-folder", revision: "revision-3", at: 1_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "local", key: "guest-folder" } } },
  ] };
  await f.send(binding.capability, batch);
  const destination = await f.a.mutation(api.library.createSavedFolder, { name: "New cloud folder" });
  await f.a.mutation(api.library.assignSavedFolder, { hadithId: f.hadithId, folderId: destination });
  const stale = await f.send(binding.capability, { id: "batch-stale-placement", operations: [
    { id: "stale-placement", revision: "revision-4", at: 1_500, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "local", key: "guest-folder" } } },
  ] } );
  expect(stale.receipts[0].outcome).toEqual({ kind: "superseded", reason: "newer_cloud" });
  expect((await f.a.query(api.library.listSavedSnapshot, {})).items[0].folderId).toBe(destination);
});

test("legacy positions resolve through their actual public target and report the transformation", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const result = await f.send(binding.capability, { id: "batch-legacy-position", operations: [
    { id: "legacy-position", revision: "revision-1", at: 1_000, command: { kind: "legacy_position_put", hadithId: f.hadithId, updatedAt: 1_000 } },
  ] } );
  expect(result.receipts[0].outcome).toMatchObject({ kind: "resolved_position", position: { anchor: { provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "1" } } });
  expect(await f.a.query(api.library.listReadingProgressDetailed, {})).toMatchObject([{ position: { anchor: { providerHadithId: "1" } } }]);
});

test("undo does not overwrite a note recreated by another device through an existing mutation", async () => {
  vi.useFakeTimers(); vi.setSystemTime(1_000);
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.send(binding.capability, { id: "batch-note-original", operations: [
    { id: "put-original", revision: "revision-1", at: 1_000, command: { kind: "note_put", hadithId: f.hadithId, content: "Original fixture", createdAt: 1_000, updatedAt: 1_000 } },
    { id: "remove-original", revision: "revision-2", at: 2_000, command: { kind: "note_remove", hadithId: f.hadithId } },
  ] } );
  vi.setSystemTime(2_500);
  await f.a.mutation(api.library.upsertSavedNote, { hadithId: f.hadithId, content: "New device fixture" });
  const undone = await f.send(binding.capability, { id: "batch-note-undo", operations: [
    { id: "undo-original", revision: "revision-3", at: 3_000, command: { kind: "facet_restore", hadithId: f.hadithId, deletionId: "remove-original", value: { kind: "note", content: "Original fixture", createdAt: 1_000, updatedAt: 1_000 } } },
  ] } );
  expect(undone.receipts[0].outcome).toEqual({ kind: "superseded", reason: "changed_since_delete" });
  expect((await f.a.query(api.library.listSavedSnapshot, {})).items[0].noteContent).toBe("New device fixture");
});

test("an older folder deletion cannot remove a newer cloud placement", async () => {
  vi.useFakeTimers(); vi.setSystemTime(1_000);
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const created = await f.send(binding.capability, { id: "delete-order-create", operations: [
    { id: "delete-order-folder", revision: "r1", at: 1_000, command: { kind: "folder_create", key: "folder-key", name: "Folder fixture", purpose: "guest_claim" } },
    { id: "delete-order-add", revision: "r2", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "delete-order-place", revision: "r3", at: 1_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "local", key: "folder-key" } } },
  ] } );
  const first = created.receipts[0].outcome;
  if (first.kind !== "folder") throw new Error("Missing fixture folder");
  vi.setSystemTime(2_500);
  await f.a.mutation(api.library.assignSavedFolder, { hadithId: f.hadithId, folderId: first.folderId });
  const result = await f.send(binding.capability, { id: "delete-order-old", operations: [
    { id: "delete-order-delete", revision: "r4", at: 2_000, command: { kind: "folder_delete", folder: { kind: "server", id: first.folderId } } },
  ] } );
  expect(result.receipts[0].outcome).toEqual({ kind: "superseded", reason: "newer_cloud" });
  const snapshot = await f.a.query(api.library.listSavedSnapshot, {});
  expect(snapshot.folders).toHaveLength(1);
  expect(snapshot.items[0].folderId).toBe(first.folderId);
});

test("folder restore reports unchanged and changed memberships separately", async () => {
  vi.useFakeTimers(); vi.setSystemTime(1_000);
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const secondId = await f.t.run(ctx => ctx.db.insert("hadiths", { provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "2", arabicText: "نص", collectionName: "Bukhari", referenceDisplay: "Bukhari 2", createdAt: 1 }));
  const commands: SyncBatch["operations"] = [{ id: "restore-folder-create", revision: "r1", at: 1_000, command: { kind: "folder_create", key: "folder-key", name: "Folder fixture", purpose: "guest_claim" } }];
  for (const [index, id] of [f.hadithId, secondId].entries()) commands.push(
    { id: `restore-add-${index}`, revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: id, createdAt: 1_000 } },
    { id: `restore-place-${index}`, revision: "r1", at: 1_000, command: { kind: "membership_put", hadithId: id, folder: { kind: "local", key: "folder-key" } } },
  );
  await f.send(binding.capability, { id: "restore-folder-initial", operations: commands } );
  await f.send(binding.capability, { id: "restore-folder-delete", operations: [
    { id: "restore-folder-deletion", revision: "r2", at: 2_000, command: { kind: "folder_delete", folder: { kind: "local", key: "folder-key" } } },
  ] } );
  const staleUndo = await f.send(binding.capability, { id: "restore-before-deletion", operations: [
    { id: "restore-too-old", revision: "r1", at: 1_500, command: { kind: "folder_restore", deletionId: "restore-folder-deletion", name: "Folder fixture", hadithIds: [f.hadithId] } },
  ] });
  expect(staleUndo.receipts[0].outcome).toEqual({ kind: "superseded", reason: "newer_cloud" });
  expect((await f.a.query(api.library.listSavedSnapshot, {})).folders).toEqual([]);
  vi.setSystemTime(2_500);
  const destination = await f.a.mutation(api.library.createSavedFolder, { name: "New device folder" });
  await f.a.mutation(api.library.assignSavedFolder, { hadithId: secondId, folderId: destination });
  const result = await f.send(binding.capability, { id: "restore-folder-undo", operations: [
    { id: "restore-folder-action", revision: "r3", at: 3_000, command: { kind: "folder_restore", deletionId: "restore-folder-deletion", name: "Folder fixture", hadithIds: [f.hadithId] } },
  ] } );
  expect(result.receipts[0].outcome).toMatchObject({ kind: "folder_restored", restored: [f.hadithId], superseded: [secondId], missing: [] });
  const snapshot = await f.a.query(api.library.listSavedSnapshot, {});
  expect(snapshot.items.find(item => item.hadithId === secondId)?.folderId).toBe(destination);
});


test("routine position sync continues beyond old lifetime limits with one compact stream row", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.t.run(async ctx => {
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", "sync_fixture_a")).unique();
    if (!user) throw new Error("Missing fixture owner");
    await ctx.db.insert("librarySyncStreams", { userId: user._id, clientKey: "many-readings", closedThrough: 10_000 });
  });
  for (let index = 1; index <= 100; index++) {
    const frame: SyncFrame = { clientKey: "many-readings", sequence: 10_000 + index, batch: { id: `reading-${index}`, operations: [
      { id: `position-${index}`, revision: "r1", at: 1_000 + index, command: { kind: "legacy_position_put", hadithId: f.hadithId, updatedAt: 1_000 + index } },
    ] } };
    const result = await f.a.mutation(apply, { capability: binding.capability, frame });
    if (result.kind !== "accepted") throw new Error("Routine sync stalled");
    await f.a.mutation(ack, { capability: binding.capability, acknowledgement: { clientKey: frame.clientKey, sequence: frame.sequence, batchId: frame.batch.id, digest: result.committed.digest } });
  }
  await f.t.run(async ctx => {
    const streams = await ctx.db.query("librarySyncStreams").collect();
    expect(streams).toHaveLength(1);
    expect(streams[0]).toMatchObject({ closedThrough: 10_100 });
    expect(streams[0].slot).toBeUndefined();
    expect(await ctx.db.query("readingProgress").collect()).toHaveLength(1);
    expect(await ctx.db.query("librarySyncMarks").collect()).toHaveLength(1);
  });
});

test("a different backup batch at an occupied sequence returns receipt proof without applying its intent", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const frame: SyncFrame = { clientKey: "forked-device", sequence: 1, batch: { id: "first-fork", operations: [
    { id: "first-note", revision: "r1", at: 1_000, command: { kind: "note_put", hadithId: f.hadithId, content: "Committed fixture", createdAt: 1_000, updatedAt: 1_000 } },
  ] } };
  const first = await f.a.mutation(apply, { capability: binding.capability, frame });
  if (first.kind !== "accepted") throw new Error("Missing fixture receipt");
  const other = { ...frame, batch: { id: "other-fork", operations: [{ ...frame.batch.operations[0], id: "different-intent", command: { kind: "note_remove", hadithId: f.hadithId } }] } } satisfies SyncFrame;
  expect(await f.a.mutation(apply, { capability: binding.capability, frame: other })).toMatchObject({ kind: "reconcile", cursor: { closedThrough: 0, outstanding: { kind: "committed", committed: first.committed } } });
  const acknowledgement = { clientKey: frame.clientKey, sequence: 1, batchId: frame.batch.id, digest: "wrong-digest" };
  expect(await f.a.mutation(ack, { capability: binding.capability, acknowledgement })).toMatchObject({ cursor: { closedThrough: 0, outstanding: { kind: "committed", committed: first.committed } } });
  await expect(f.b.mutation(ack, { capability: binding.capability, acknowledgement })).rejects.toThrow("SYNC_OWNER_MISMATCH");
  await f.a.mutation(ack, { capability: binding.capability, acknowledgement: { ...acknowledgement, digest: first.committed.digest } });
  expect(await f.a.mutation(apply, { capability: binding.capability, frame: other })).toMatchObject({ kind: "reconcile", cursor: { closedThrough: 1 } });
  expect((await f.a.query(api.library.listSavedSnapshot, {})).items[0].noteContent).toBe("Committed fixture");
});

test("a sequence gap has no effects and reports the actual cursor", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const result = await f.a.mutation(apply, { capability: binding.capability, frame: { clientKey: "old-backup", sequence: 7, batch: { id: "unsent-backup", operations: [
    { id: "must-not-apply", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
  ] } } });
  expect(result).toMatchObject({ kind: "reconcile", requestedSequence: 7, cursor: { closedThrough: 0 } });
  expect((await f.a.query(api.library.listSavedSnapshot, {})).items).toEqual([]);
});

test("compacted remove receipts still allow only a matching current facet undo", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.send(binding.capability, { id: "before-undo", operations: [
    { id: "note-before", revision: "r1", at: 1_000, command: { kind: "note_put", hadithId: f.hadithId, content: "Restored fixture", createdAt: 1_000, updatedAt: 1_000 } },
    { id: "note-deletion", revision: "r1", at: 2_000, command: { kind: "note_remove", hadithId: f.hadithId } },
  ] });
  const restored = await f.send(binding.capability, { id: "after-compaction-undo", operations: [
    { id: "note-undo", revision: "r1", at: 3_000, command: { kind: "facet_restore", hadithId: f.hadithId, deletionId: "note-deletion", value: { kind: "note", content: "Restored fixture", createdAt: 1_000, updatedAt: 1_000 } } },
  ] });
  expect(restored.receipts[0].outcome).toEqual({ kind: "preserved" });
  expect((await f.a.query(api.library.listSavedSnapshot, {})).items[0].noteContent).toBe("Restored fixture");
});

test("folder undo restores actual deleted members even when the native snapshot omitted one", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const secondId = await f.t.run(ctx => ctx.db.insert("hadiths", { provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "2", arabicText: "نص", collectionName: "Bukhari", referenceDisplay: "Bukhari 2", createdAt: 1 }));
  const operations: SyncBatch["operations"] = [{ id: "actual-folder", revision: "r1", at: 1_000, command: { kind: "folder_create", key: "actual-key", name: "Actual members", purpose: "create" } }];
  for (const [index, hadithId] of [f.hadithId, secondId].entries()) operations.push(
    { id: `actual-add-${index}`, revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId, createdAt: 1_000 } },
    { id: `actual-place-${index}`, revision: "r1", at: 1_000, command: { kind: "membership_put", hadithId, folder: { kind: "local", key: "actual-key" } } },
  );
  await f.send(binding.capability, { id: "actual-seed", operations });
  const deleted = await f.send(binding.capability, { id: "actual-delete", operations: [{ id: "actual-deletion", revision: "r1", at: 2_000, command: { kind: "folder_delete", folder: { kind: "local", key: "actual-key" } } }] });
  expect(deleted.receipts[0].outcome).toMatchObject({ kind: "folder_deleted", hadithIds: expect.arrayContaining([f.hadithId, secondId]) });
  const restored = await f.send(binding.capability, { id: "actual-undo", operations: [{ id: "actual-restoration", revision: "r1", at: 3_000,
    command: { kind: "folder_restore", deletionId: "actual-deletion", name: "Actual members", hadithIds: [f.hadithId] } }] });
  const outcome = restored.receipts[0].outcome;
  expect(outcome).toMatchObject({ kind: "folder_restored", restored: expect.arrayContaining([f.hadithId, secondId]), superseded: [], missing: [] });
  if (outcome.kind !== "folder_restored") throw new Error("Missing restored fixture");
  const saved = await f.a.query(api.library.listSavedSnapshot, {});
  expect(saved.items.map(item => item.folderId)).toEqual([outcome.folderId, outcome.folderId]);
});

test("owned library snapshots keep exact targets and independent domain revisions", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const empty = await f.a.query(ownedSaved, {});
  const other = await f.b.query(ownedSaved, {});
  expect(empty.ownerKey).not.toBe(other.ownerKey);
  expect(empty).toMatchObject({ version: 0, folders: [], items: [] });
  await f.send(binding.capability, { id: "owned-note", operations: [{ id: "owned-note-intent", revision: "r1", at: 1_000,
    command: { kind: "note_put", hadithId: f.hadithId, content: "Owned private fixture", createdAt: 1_000, updatedAt: 1_000 } }] });
  const saved = await f.a.query(ownedSaved, {});
  expect(saved).toMatchObject({ ownerKey: empty.ownerKey, version: 1, items: [{ hadithId: f.hadithId, noteContent: "Owned private fixture", hadith: { _id: f.hadithId, providerHadithId: "1" } }] });
  expect((await f.b.query(ownedSaved, {})).items).toEqual([]);
  expect(await f.a.query(ownedPositions, {})).toMatchObject({ ownerKey: empty.ownerKey, version: 0, rows: [] });
  await f.send(binding.capability, { id: "owned-position", operations: [{ id: "owned-position-intent", revision: "r1", at: 2_000,
    command: { kind: "legacy_position_put", hadithId: f.hadithId, updatedAt: 2_000 } }] });
  expect(await f.a.query(ownedSaved, {})).toEqual(saved);
  expect(await f.a.query(ownedPositions, {})).toMatchObject({ ownerKey: empty.ownerKey, version: 1, rows: [{ hadithId: f.hadithId, position: { anchor: { providerHadithId: "1" } } }] });
  await f.a.mutation(api.library.upsertSavedNote, { hadithId: f.hadithId, content: "Later legacy fixture" });
  expect(await f.a.query(ownedSaved, {})).toMatchObject({ version: 2, items: [{ noteContent: "Later legacy fixture" }] });
});

test("bound existing account operations reject another JWT before private effects", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await expect(f.b.mutation(api.users.ensureCurrentUser, { capability: binding.capability, preferredLanguage: "ru" })).rejects.toThrow("SYNC_OWNER_MISMATCH");
  await expect(f.b.query(api.users.getCurrentUserPreferences, { capability: binding.capability })).rejects.toThrow("SYNC_OWNER_MISMATCH");
  await expect(f.b.query(api.users.exportCurrentUserData, { capability: binding.capability })).rejects.toThrow("SYNC_OWNER_MISMATCH");
  const deletion = await f.a.mutation(api.users.prepareAccountDeletion, {});
  await expect(f.b.mutation(api.users.deleteCurrentUser, { authorization: deletion.authorization })).rejects.toThrow("ACCOUNT_DELETION_OWNER_MISMATCH");
  expect((await f.b.query(api.users.getCurrentUserPreferences, {}))?.readerPreferences?.translationLocale).toBe("en");
  expect(await f.b.query(api.users.getCurrentUser, {})).not.toBeNull();
});

test("owned Saved adds only bounded metadata while keeping the separate progress payload", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.send(binding.capability, { id: "payload-fixture", operations: [{ id: "payload-note", revision: "r1", at: 1_000,
    command: { kind: "note_put", hadithId: f.hadithId, content: "Payload fixture", createdAt: 1_000, updatedAt: 1_000 } }] });
  const legacy = await f.a.query(api.library.listSavedSnapshot, {});
  const owned = await f.a.query(ownedSaved, {});
  expect(owned.items.map(item => item.hadithId)).toEqual(legacy.items.map(item => item.hadithId));
  const bytes = (value: unknown) => new TextEncoder().encode(JSON.stringify(value)).byteLength;
  expect(bytes(owned)).toBeLessThanOrEqual(bytes(legacy) + 200);
  expect(Object.hasOwn(owned, "rows")).toBe(false);
  expect((await f.a.query(ownedPositions, {})).rows).toEqual([]);
});


test("removing an already absent facet cannot acquire another deletion's undo authority", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.send(binding.capability, { id: "original-removal", operations: [
    { id: "original-bookmark", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "actual-deletion", revision: "r1", at: 2_000, command: { kind: "bookmark_remove", hadithId: f.hadithId } },
  ] });
  await f.send(binding.capability, { id: "stale-removal", operations: [
    { id: "absent-deletion", revision: "r1", at: 3_000, command: { kind: "bookmark_remove", hadithId: f.hadithId } },
  ] });
  const delayed = await f.send(binding.capability, { id: "delayed-bookmark", operations: [
    { id: "offline-add", revision: "r1", at: 2_500, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 2_500 } },
  ] });
  expect(delayed.receipts[0].outcome).toEqual({ kind: "superseded", reason: "newer_cloud" });
  const denied = await f.send(binding.capability, { id: "stale-undo", operations: [
    { id: "absent-undo", revision: "r1", at: 4_000, command: { kind: "facet_restore", hadithId: f.hadithId, deletionId: "absent-deletion", value: { kind: "bookmark", createdAt: 1_000 } } },
  ] });
  expect(denied.receipts[0].outcome).toEqual({ kind: "superseded", reason: "changed_since_delete" });
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
  const allowed = await f.send(binding.capability, { id: "actual-undo", operations: [
    { id: "real-undo", revision: "r1", at: 5_000, command: { kind: "facet_restore", hadithId: f.hadithId, deletionId: "actual-deletion", value: { kind: "bookmark", createdAt: 1_000 } } },
  ] });
  expect(allowed.receipts[0].outcome).toEqual({ kind: "preserved" });
});

test("retiring an unsendable frozen sequence fences late application without receiving private content", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const retire = makeFunctionReference<"mutation", { capability: string; clientKey: string; sequence: number }, SyncAckReply>("librarySync:retireInvalidFrame");
  const request = { capability: binding.capability, clientKey: "retired-device", sequence: 1 };
  await expect(f.b.mutation(retire, request)).rejects.toThrow("SYNC_OWNER_MISMATCH");
  const closed = await f.a.mutation(retire, request);
  expect(closed).toMatchObject({ ownerKey: binding.ownerKey, cursor: { closedThrough: 1 } });
  expect(await f.a.mutation(retire, request)).toEqual(closed);
  const late: SyncFrame = { clientKey: request.clientKey, sequence: 1, batch: { id: "late-retired", operations: [
    { id: "late-private-note", revision: "r1", at: 1_000, command: { kind: "note_put", hadithId: f.hadithId, content: "Must not resurrect", createdAt: 1_000, updatedAt: 1_000 } },
  ] } };
  expect(await f.a.mutation(apply, { capability: binding.capability, frame: late })).toMatchObject({ kind: "reconcile", cursor: { closedThrough: 1 } });
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
  const next = { ...late, sequence: 2, batch: { ...late.batch, id: "new-valid-intent" } };
  expect(await f.a.mutation(apply, { capability: binding.capability, frame: next })).toMatchObject({ kind: "accepted" });
});

test("retirement keeps an already committed receipt exact until ACK then fences a future invalid sequence", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const retire = makeFunctionReference<"mutation", { capability: string; clientKey: string; sequence: number }, SyncAckReply>("librarySync:retireInvalidFrame");
  const frame: SyncFrame = { clientKey: "occupied-retirement", sequence: 1, batch: { id: "accepted-before-retire", operations: [
    { id: "committed-note", revision: "r1", at: 1_000, command: { kind: "note_put", hadithId: f.hadithId, content: "Committed original", createdAt: 1_000, updatedAt: 1_000 } },
  ] } };
  const first = await f.a.mutation(apply, { capability: binding.capability, frame });
  if (first.kind !== "accepted") throw new Error("Missing accepted fixture");
  const request = { capability: binding.capability, clientKey: frame.clientKey, sequence: 7 };
  const retired = await f.a.mutation(retire, request);
  expect(retired.cursor).toEqual({ closedThrough: 0, outstanding: { kind: "committed", committed: first.committed } });
  expect(await f.a.mutation(retire, request)).toEqual(retired);
  expect(await f.a.mutation(apply, { capability: binding.capability, frame })).toEqual(first);
  const proof = { clientKey: frame.clientKey, sequence: 1, batchId: frame.batch.id, digest: first.committed.digest };
  expect(await f.a.mutation(ack, { capability: binding.capability, acknowledgement: { ...proof, digest: "wrong-proof" } })).toMatchObject({ cursor: { closedThrough: 0, outstanding: { kind: "committed", committed: first.committed } } });
  expect(await f.a.mutation(ack, { capability: binding.capability, acknowledgement: proof })).toMatchObject({ cursor: { closedThrough: 1 } });
  for (let sequence = 2; sequence <= 6; sequence++) {
    const healthy = await f.a.mutation(apply, { capability: binding.capability, frame: { ...frame, sequence, batch: { id: `healthy-${sequence}`, operations: [{ id: `healthy-note-${sequence}`, revision: "r1", at: 1_000 + sequence, command: { kind: "note_put", hadithId: f.hadithId, content: "Committed original", createdAt: 1_000, updatedAt: 1_000 + sequence } }] } } });
    expect(healthy.kind).toBe("accepted");
    if (healthy.kind !== "accepted") throw new Error("Healthy restored fork was blocked");
    const closed = await f.a.mutation(ack, { capability: binding.capability, acknowledgement: { clientKey: frame.clientKey, sequence, batchId: healthy.committed.reply.batchId, digest: healthy.committed.digest } });
    expect(closed.cursor.closedThrough).toBe(sequence === 6 ? 7 : sequence);
  }
  expect(await f.t.run(ctx => ctx.db.query("librarySyncRetirements").collect())).toHaveLength(0);
  expect(await f.a.mutation(apply, { capability: binding.capability, frame: { ...frame, sequence: 7, batch: { id: "late-invalid-now-valid", operations: [
    { id: "late-remove", revision: "r2", at: 2_000, command: { kind: "note_remove", hadithId: f.hadithId } },
  ] } } })).toMatchObject({ kind: "reconcile", cursor: { closedThrough: 7 } });
  expect((await f.a.query(ownedSaved, {})).items[0].noteContent).toBe("Committed original");
  const streams = await f.t.run(ctx => ctx.db.query("librarySyncStreams").collect());
  expect(streams).toHaveLength(1);
  expect(streams[0].closedThrough).toBe(7);
  expect(streams[0].slot).toBeUndefined();
  expect(await f.t.run(ctx => ctx.db.query("librarySyncRetirements").collect())).toHaveLength(0);
});

test("retirement fences only the requested future sequence and rejects invalid stream bounds without effects", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const retire = makeFunctionReference<"mutation", { capability: string; clientKey: string; sequence: number }, SyncAckReply>("librarySync:retireInvalidFrame");
  for (const sequence of [0, 1.5, Number.MAX_SAFE_INTEGER]) await expect(f.a.mutation(retire, { capability: binding.capability, clientKey: "bounded-retirement", sequence })).rejects.toThrow("SYNC_INVALID_STREAM");
  expect(await f.t.run(ctx => ctx.db.query("librarySyncStreams").collect())).toHaveLength(0);
  expect(await f.a.mutation(retire, { capability: binding.capability, clientKey: "bounded-retirement", sequence: 7 })).toMatchObject({ cursor: { closedThrough: 0 } });
  expect(await f.t.run(ctx => ctx.db.query("librarySyncRetirements").collect())).toMatchObject([{ clientKey: "bounded-retirement", sequence: 7 }]);
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
});

test("future retirement capacity is bounded, ordinary next retirement still works, and erasure removes fences", async () => {
  vi.useFakeTimers();
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const retire = makeFunctionReference<"mutation", { capability: string; clientKey: string; sequence: number }, SyncAckReply>("librarySync:retireInvalidFrame");
  for (let sequence = 1_000; sequence < 1_100; sequence++) await f.a.mutation(retire, { capability: binding.capability, clientKey: "capacity-device", sequence });
  await expect(f.a.mutation(retire, { capability: binding.capability, clientKey: "capacity-device", sequence: 1_100 })).rejects.toThrow("SYNC_RETIREMENT_CAPACITY");
  expect(await f.a.mutation(retire, { capability: binding.capability, clientKey: "capacity-device", sequence: 1_000 })).toMatchObject({ cursor: { closedThrough: 0 } });
  expect(await f.a.mutation(retire, { capability: binding.capability, clientKey: "capacity-device", sequence: 1 })).toMatchObject({ cursor: { closedThrough: 1 } });
  expect(await f.t.run(ctx => ctx.db.query("librarySyncRetirements").collect())).toHaveLength(100);
  const exported = await f.a.query(api.users.exportCurrentUserData, { capability: binding.capability });
  expect(exported.sync.retirements).toHaveLength(100);
  const authorization = await f.a.mutation(api.users.prepareAccountDeletion, {});
  await f.a.mutation(api.users.deleteCurrentUser, { authorization: authorization.authorization });
  await f.t.finishAllScheduledFunctions(vi.runAllTimers);
  expect(await f.t.run(ctx => ctx.db.query("librarySyncRetirements").collect())).toHaveLength(0);
});

test.each([{ at: 1_500, restorable: true }, { at: 2_000, restorable: true }, { at: 2_500, restorable: false }])("no-folder observation at $at preserves the correct Undo authority", async ({ at, restorable }) => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.send(binding.capability, { id: "membership-tie-seed", operations: [
    { id: "membership-tie-create", revision: "r1", at: 1_000, command: { kind: "folder_create", key: "tie-folder", name: "Tie fixture", purpose: "create" } },
    { id: "membership-tie-bookmark", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "membership-tie-place", revision: "r1", at: 1_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "local", key: "tie-folder" } } },
    { id: "membership-tie-delete", revision: "r1", at: 2_000, command: { kind: "folder_delete", folder: { kind: "local", key: "tie-folder" } } },
  ] });
  const observation = await f.send(binding.capability, { id: "membership-tie-observation", operations: [
    { id: "membership-tie-none", revision: "r1", at, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "none" } } },
  ] });
  expect(observation.receipts[0].outcome).toEqual({ kind: "preserved" });
  const restored = await f.send(binding.capability, { id: "membership-tie-undo", operations: [
    { id: "membership-tie-restore", revision: "r1", at: 3_000, command: { kind: "folder_restore", deletionId: "membership-tie-delete", name: "Tie fixture", hadithIds: [f.hadithId] } },
  ] });
  expect(restored.receipts[0].outcome).toMatchObject({ kind: "folder_restored", restored: restorable ? [f.hadithId] : [], superseded: restorable ? [] : [f.hadithId], missing: [] });
});

test.each([false, true])("an older guest merge preserves a newer cloud membership and its clock, same-folder=%s", async sameFolder => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const initial = await f.send(binding.capability, { id: "guest-clock-seed", operations: [
    { id: "guest-clock-create", revision: "r1", at: 1_000, command: { kind: "folder_create", key: "cloud-folder", name: "Cloud folder", purpose: "create" } },
    { id: "guest-clock-bookmark", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "guest-clock-place", revision: "r1", at: 3_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "local", key: "cloud-folder" } } },
  ] });
  const folder = initial.receipts[0].outcome;
  if (folder.kind !== "folder") throw new Error("Missing cloud folder fixture");
  await f.a.mutation(api.guestMerge.mergeGuestData, { bookmarks: [], notes: [],
    savedFolders: [{ localId: "guest-local-folder", name: sameFolder ? "Cloud folder" : "Older guest folder", createdAt: 1_000 }],
    savedItems: [{ hadithId: f.hadithId, bookmarkCreatedAt: 500, folderLocalId: "guest-local-folder", createdAt: 500, updatedAt: 1_500 }],
  });
  const saved = await f.a.query(ownedSaved, {});
  expect(saved.items[0].folderId).toBe(folder.folderId);
  expect(saved.items[0].bookmarkCreatedAt).toBe(500);
  const olderDeletion = await f.send(binding.capability, { id: "guest-clock-old-delete", operations: [
    { id: "guest-clock-delete", revision: "r1", at: 2_000, command: { kind: "folder_delete", folder: { kind: "server", id: folder.folderId } } },
  ] });
  expect(olderDeletion.receipts[0].outcome).toEqual({ kind: "superseded", reason: "newer_cloud" });
  expect((await f.a.query(ownedSaved, {})).items[0].folderId).toBe(folder.folderId);
});


test("a newer guest placement still applies through the shared membership boundary", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.send(binding.capability, { id: "newer-guest-seed", operations: [
    { id: "newer-guest-add", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
  ] });
  await f.a.mutation(api.guestMerge.mergeGuestData, { bookmarks: [], notes: [],
    savedFolders: [{ localId: "guest-folder", name: "New guest folder", createdAt: 1_000 }],
    savedItems: [{ hadithId: f.hadithId, bookmarkCreatedAt: 1_000, folderLocalId: "guest-folder", folderUpdatedAt: 3_000, createdAt: 1_000, updatedAt: 3_000 }],
  });
  const saved = await f.a.query(ownedSaved, {});
  expect(saved.folders).toHaveLength(1);
  expect(saved.items[0].folderId).toBe(saved.folders[0]._id);
  const old = await f.send(binding.capability, { id: "newer-guest-old", operations: [
    { id: "newer-guest-none", revision: "r1", at: 2_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "none" } } },
  ] });
  expect(old.receipts[0].outcome).toEqual({ kind: "superseded", reason: "newer_cloud" });
});

test("legacy same-clock no-folder selection preserves Undo but a newer explicit selection supersedes it", async () => {
  vi.useFakeTimers(); vi.setSystemTime(1_000);
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.send(binding.capability, { id: "legacy-tie-seed", operations: [
    { id: "legacy-tie-create", revision: "r1", at: 1_000, command: { kind: "folder_create", key: "legacy-tie-folder", name: "Legacy tie", purpose: "create" } },
    { id: "legacy-tie-add", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "legacy-tie-place", revision: "r1", at: 1_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "local", key: "legacy-tie-folder" } } },
    { id: "legacy-tie-delete", revision: "r1", at: 2_000, command: { kind: "folder_delete", folder: { kind: "local", key: "legacy-tie-folder" } } },
  ] });
  vi.setSystemTime(2_000);
  await f.a.mutation(api.library.assignSavedFolder, { hadithId: f.hadithId });
  const restored = await f.send(binding.capability, { id: "legacy-tie-undo", operations: [
    { id: "legacy-tie-restore", revision: "r1", at: 3_000, command: { kind: "folder_restore", deletionId: "legacy-tie-delete", name: "Legacy tie", hadithIds: [f.hadithId] } },
  ] });
  expect(restored.receipts[0].outcome).toMatchObject({ kind: "folder_restored", restored: [f.hadithId] });
  vi.setSystemTime(4_000);
  await f.a.mutation(api.library.assignSavedFolder, { hadithId: f.hadithId });
  expect((await f.a.query(ownedSaved, {})).items[0].folderId).toBeUndefined();
  const staleUndo = await f.send(binding.capability, { id: "legacy-tie-stale-undo", operations: [
    { id: "legacy-tie-repeat-restore", revision: "r1", at: 5_000, command: { kind: "folder_restore", deletionId: "legacy-tie-delete", name: "Legacy tie", hadithIds: [f.hadithId] } },
  ] });
  expect(staleUndo.receipts[0].outcome).toMatchObject({ kind: "folder_restored", restored: [], superseded: [f.hadithId] });
  expect((await f.a.query(ownedSaved, {})).items[0].folderId).toBeUndefined();

});


test.each([Number.NaN, Number.POSITIVE_INFINITY, -1])("an invalid guest membership clock rolls back the entire merge: %s", async updatedAt => {
  const f = await fixture();
  await expect(f.a.mutation(api.guestMerge.mergeGuestData, { bookmarks: [], notes: [],
    savedFolders: [{ localId: "invalid-clock-folder", name: "Invalid clock fixture", createdAt: 1_000 }],
    savedItems: [{ hadithId: f.hadithId, bookmarkCreatedAt: 1_000, folderLocalId: "invalid-clock-folder", folderUpdatedAt: updatedAt, createdAt: 1_000, updatedAt: 1_000 }],
  })).rejects.toThrow("INVALID_GUEST_MERGE_CLOCK");
  expect(await f.a.query(ownedSaved, {})).toMatchObject({ version: 0, folders: [], items: [] });
});

test.each(["detailed", "legacy"] as const)("guest %s reading progress rejects clocks beyond the Saved limit", async format => {
  vi.useFakeTimers();
  vi.setSystemTime(10_000);
  const f = await fixture();
  const position = {
    schemaVersion: 1 as const, anchor: { provider: "sunnah_now" as const, collectionSlug: "bukhari", providerHadithId: "1" },
    contentVersion: "cv1:content-a", volumeId: "1", pageKey: "pg1:page-a", displayPageIndex: 1,
    rawPageOffset: 144.5, normalizedOffset: 0.375, layoutSignature: "ls1:layout-a", updatedAt: 9_000,
  };
  await f.a.mutation(api.guestMerge.mergeGuestData, {
    bookmarks: [], notes: [], readingProgress: [{ position }],
  });
  const before = await f.a.query(ownedPositions, {});
  expect(before.rows).toMatchObject([{ position }]);

  const importGuest = (updatedAt: number) => f.a.mutation(api.guestMerge.mergeGuestData, {
    bookmarks: [{ hadithId: f.hadithId, createdAt: 9_500 }], notes: [],
    readingProgress: format === "detailed" ? [{ position: { ...position, updatedAt } }]
      : [{ collectionSlug: "bukhari", hadithId: f.hadithId, updatedAt }],
  });
  await expect(importGuest(310_001)).rejects.toThrow("INVALID_GUEST_MERGE_CLOCK");
  expect(await f.a.query(ownedPositions, {})).toEqual(before);
  expect(await f.a.query(ownedSaved, {})).toMatchObject({ version: 1, folders: [], items: [] });
  expect((await f.b.query(ownedPositions, {})).rows).toEqual([]);
  expect((await f.b.query(ownedSaved, {})).items).toEqual([]);

  await expect(importGuest(310_000)).resolves.toMatchObject({ progressMerged: 1 });
  const accepted = await f.a.query(ownedPositions, {});
  expect(accepted.rows).toMatchObject([{ position: { anchor: position.anchor, updatedAt: 310_000 } }]);
  await expect(importGuest(310_000)).resolves.toMatchObject({ progressMerged: 0, progressSkipped: 1 });
  expect(await f.a.query(ownedPositions, {})).toEqual(accepted);
});

test.each([true, false])("note edit time never masquerades as a folder move, explicit-clock=%s", async explicitClock => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const initial = await f.send(binding.capability, { id: "independent-clock-seed", operations: [
    { id: "independent-clock-folder", revision: "r1", at: 1_000, command: { kind: "folder_create", key: "independent-cloud", name: "Independent cloud", purpose: "create" } },
    { id: "independent-clock-add", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "independent-clock-place", revision: "r1", at: 3_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "local", key: "independent-cloud" } } },
  ] });
  const original = initial.receipts[0].outcome;
  if (original.kind !== "folder") throw new Error("Missing independent cloud folder");
  await f.a.mutation(api.guestMerge.mergeGuestData, { bookmarks: [], notes: [],
    savedFolders: [{ localId: "old-guest-folder", name: "Old guest placement", createdAt: 1_000 }],
    savedItems: [{ hadithId: f.hadithId, bookmarkCreatedAt: 1_000, noteContent: "A newer independent note", noteCreatedAt: 1_000, noteUpdatedAt: 5_000,
      folderLocalId: "old-guest-folder", ...(explicitClock ? { folderUpdatedAt: 1_500 } : {}), createdAt: 1_000, updatedAt: 5_000 }],
  });
  expect((await f.a.query(ownedSaved, {})).items[0]).toMatchObject({ folderId: original.folderId, noteContent: "A newer independent note", noteUpdatedAt: 5_000 });
});

test("an unversioned guest claim seeds only unset membership without inventing ordering authority", async () => {
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const seeded = await f.send(binding.capability, { id: "unversioned-seed", operations: [
    { id: "unversioned-create", revision: "r1", at: 1_000, command: { kind: "folder_create", key: "unversioned-folder", name: "Unversioned fixture", purpose: "guest_claim" } },
    { id: "unversioned-bookmark", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "unversioned-placement", revision: "r1", at: 9_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "local", key: "unversioned-folder" }, mode: "claim_if_unset" } },
  ] });
  expect(seeded.receipts[2].outcome).toEqual({ kind: "preserved" });
  expect((await f.a.query(ownedSaved, {})).items[0].folderId).toBeDefined();
  const explicit = await f.send(binding.capability, { id: "unversioned-explicit", operations: [
    { id: "explicit-placement-none", revision: "r1", at: 2_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "none" } } },
  ] });
  expect(explicit.receipts[0].outcome).toEqual({ kind: "preserved" });
  const staleClaim = await f.send(binding.capability, { id: "unversioned-repeat", operations: [
    { id: "unversioned-old-placement", revision: "r1", at: 10_000, command: { kind: "membership_put", hadithId: f.hadithId, folder: { kind: "local", key: "unversioned-folder" }, mode: "claim_if_unset" } },
  ] });
  expect(staleClaim.receipts[0].outcome).toEqual({ kind: "superseded", reason: "unversioned_cloud" });
  expect((await f.a.query(ownedSaved, {})).items[0].folderId).toBeUndefined();
});


test("unversioned guest metadata still validates its own clocks before any merge effects", async () => {
  const f = await fixture();
  await expect(f.a.mutation(api.guestMerge.mergeGuestData, { bookmarks: [], notes: [],
    savedFolders: [{ localId: "bad-metadata-folder", name: "Bad metadata fixture", createdAt: 1_000 }],
    savedItems: [{ hadithId: f.hadithId, bookmarkCreatedAt: 1_000, folderLocalId: "bad-metadata-folder", createdAt: 1_000, updatedAt: Number.NaN }],
  })).rejects.toThrow("INVALID_GUEST_MERGE_CLOCK");
  expect(await f.a.query(ownedSaved, {})).toMatchObject({ version: 0, folders: [], items: [] });
});

test("an independent membership time keeps the Saved item update time monotonic", async () => {
  vi.useFakeTimers(); vi.setSystemTime(1_000);
  const f = await fixture(), binding = await f.a.mutation(open, {});
  await f.send(binding.capability, { id: "aggregate-monotonic-seed", operations: [
    { id: "aggregate-monotonic-bookmark", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
  ] });
  await f.a.mutation(api.guestMerge.mergeGuestData, { bookmarks: [], notes: [],
    savedFolders: [{ localId: "aggregate-monotonic-folder", name: "Monotonic fixture", createdAt: 1_000 }],
    savedItems: [{ hadithId: f.hadithId, bookmarkCreatedAt: 1_000, folderLocalId: "aggregate-monotonic-folder", folderUpdatedAt: 3_000, createdAt: 1_000, updatedAt: 1_000 }],
  });
  const saved = await f.a.query(ownedSaved, {});
  expect(saved.items[0].folderId).toBe(saved.folders[0]._id);
  expect(saved.items[0].updatedAt).toBe(3_000);
});

test("invalid membership clocks reject even when the referenced folder is absent", async () => {
  const f = await fixture();
  await expect(f.a.mutation(api.guestMerge.mergeGuestData, { bookmarks: [], notes: [],
    savedItems: [{ hadithId: f.hadithId, bookmarkCreatedAt: 1_000, folderLocalId: "absent-folder", folderUpdatedAt: Number.NaN, createdAt: 1_000, updatedAt: 1_000 }],
  })).rejects.toThrow("INVALID_GUEST_MERGE_CLOCK");
  expect(await f.a.query(ownedSaved, {})).toMatchObject({ version: 0, folders: [], items: [] });
});

test("an absent removal fences delayed Saved writes without granting undo or affecting another account", async () => {
  const { a, b, hadithId } = await fixture();
  const binding = await a.mutation(api.librarySync.openManifestBinding, {});
  const offline = await a.mutation(open, {});
  const removal: SyncFrame = {
    clientKey: "online",
    sequence: 1,
    batch: {
      id: "remove-before-delivery",
      operations: [
        { id: "remove-bookmark", revision: "r1", at: 2_000, command: { kind: "bookmark_remove", hadithId } },
        { id: "remove-favorite", revision: "r1", at: 2_000, command: { kind: "favorite_remove", hadithId } },
        { id: "remove-note", revision: "r1", at: 2_000, command: { kind: "note_remove", hadithId } },
      ],
    },
  };
  const request = { capability: binding.capability, frame: removal };
  const committed = await a.mutation(apply, request);
  expect(committed.kind).toBe("accepted");
  expect(await a.mutation(apply, request)).toEqual(committed);
  await expect(b.mutation(apply, request)).rejects.toThrow("SYNC_OWNER_MISMATCH");
  const reconnect: SyncFrame = {
    clientKey: "reconnecting",
    sequence: 1,
    batch: {
      id: "late-edits",
      operations: [
        { id: "bookmark", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId, createdAt: 1_000 } },
        { id: "favorite", revision: "r1", at: 2_000, command: { kind: "favorite_add", hadithId, createdAt: 2_000 } },
        { id: "note", revision: "r1", at: 1_000, command: { kind: "note_put", hadithId, content: "Offline", createdAt: 1_000, updatedAt: 1_000 } },
        { id: "undo", revision: "r1", at: 3_000, command: { kind: "facet_restore", hadithId, deletionId: "remove-bookmark", value: { kind: "bookmark", createdAt: 1_000 } } },
        { id: "position", revision: "r1", at: 1_500, command: { kind: "legacy_position_put", hadithId, updatedAt: 1_500 } },
      ],
    },
  };
  const replay = { capability: offline.capability, frame: reconnect };
  const result = await a.mutation(apply, replay);
  expect((await a.query(ownedSaved, {})).items).toEqual([]);
  expect(result).toMatchObject({
    kind: "accepted",
    committed: { reply: { receipts: [
      { outcome: { kind: "superseded", reason: "newer_cloud" } },
      { outcome: { kind: "superseded", reason: "tie_cloud" } },
      { outcome: { kind: "superseded", reason: "newer_cloud" } },
      { outcome: { kind: "superseded", reason: "changed_since_delete" } },
      { outcome: { kind: "resolved_position", position: { anchor: { providerHadithId: "1" } } } },
    ] } },
  });
  expect(await a.mutation(apply, replay)).toEqual(result);
  expect((await a.query(ownedSaved, {})).items).toEqual([]);
  expect((await a.query(ownedPositions, {})).rows).toMatchObject([{ hadithId, updatedAt: 1_500 }]);
  const other = await b.mutation(open, {});
  await b.mutation(apply, { capability: other.capability, frame: reconnect });
  expect((await b.query(ownedSaved, {})).items).toMatchObject([{ hadithId, noteContent: "Offline", bookmarkCreatedAt: 1_000, favoriteCreatedAt: 2_000 }]);
  const fresh: SyncFrame = {
    clientKey: "third-device",
    sequence: 1,
    batch: {
      id: "resave",
      operations: [{ id: "resave-bookmark", revision: "r1", at: 4_000, command: { kind: "bookmark_add", hadithId, createdAt: 4_000 } }],
    },
  };
  await a.mutation(apply, { capability: binding.capability, frame: fresh });
  expect((await a.query(ownedSaved, {})).items).toMatchObject([{ hadithId, bookmarkCreatedAt: 4_000 }]);
  expect(await a.mutation(apply, request)).toEqual(committed);
  expect((await a.query(ownedSaved, {})).items).toMatchObject([{ hadithId, bookmarkCreatedAt: 4_000 }]);
});

test.each(["legacy arrays", "Saved items"] as const)("guest import (%s) does not resurrect a newer removal", async (format) => {
  const f = await fixture();
  const binding = await f.a.mutation(open, {});
  await f.send(binding.capability, { id: "guest-import-cloud-bookmark", operations: [
    { id: "add-bookmark", revision: "r1", at: 1_000, command: { kind: "bookmark_add", hadithId: f.hadithId, createdAt: 1_000 } },
  ] });
  await f.send(binding.capability, { id: "guest-import-fence", operations: [
    { id: "remove-bookmark", revision: "r1", at: 2_000, command: { kind: "bookmark_remove", hadithId: f.hadithId } },
    { id: "remove-favorite", revision: "r1", at: 2_000, command: { kind: "favorite_remove", hadithId: f.hadithId } },
    { id: "remove-note", revision: "r1", at: 2_000, command: { kind: "note_remove", hadithId: f.hadithId } },
  ] });
  const payload = (at: number, noteAt = at) => format === "legacy arrays"
    ? { bookmarks: [{ hadithId: f.hadithId, createdAt: at }],
        favorites: [{ hadithId: f.hadithId, createdAt: at }],
        notes: [{ hadithId: f.hadithId, content: "Guest note", createdAt: 1_000, updatedAt: noteAt }] }
    : { bookmarks: [], notes: [], savedItems: [{
        hadithId: f.hadithId, createdAt: 1_000, updatedAt: 4_000,
        bookmarkCreatedAt: at, favoriteCreatedAt: at,
        noteContent: "Guest note", noteCreatedAt: 1_000, noteUpdatedAt: noteAt,
      }] };
  const importGuest = api.guestMerge.mergeGuestData;
  const expectSaved = async (account: typeof f.a, at: number) => {
    expect((await account.query(ownedSaved, {})).items).toMatchObject([{
      hadithId: f.hadithId, bookmarkCreatedAt: at, favoriteCreatedAt: at, noteContent: "Guest note", noteUpdatedAt: at,
    }]);
  };
  for (const at of [1_500, 2_000, 1_500]) {
    await f.a.mutation(importGuest, payload(at));
    expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
    expect(await f.a.query(api.library.listBookmarks, {})).toEqual([]);
    expect(await f.a.query(api.library.listFavorites, {})).toEqual([]);
    expect(await f.a.query(api.library.listNotes, {})).toEqual([]);
  }
  await f.b.mutation(importGuest, payload(1_500));
  await expectSaved(f.b, 1_500);
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
  await f.a.mutation(importGuest, payload(1_500, 2_500));
  const [mixed] = (await f.a.query(ownedSaved, {})).items;
  expect(mixed).toMatchObject({ hadithId: f.hadithId, noteContent: "Guest note", noteUpdatedAt: 2_500 });
  expect(mixed).not.toHaveProperty("bookmarkCreatedAt");
  expect(mixed).not.toHaveProperty("favoriteCreatedAt");
  expect(await f.a.query(api.library.listBookmarks, {})).toEqual([]);
  expect(await f.a.query(api.library.listFavorites, {})).toEqual([]);
  await f.a.mutation(importGuest, payload(3_000));
  await f.a.mutation(importGuest, payload(3_000));
  await f.a.mutation(importGuest, payload(1_500));
  await expectSaved(f.a, 3_000);
  await expectSaved(f.b, 1_500);
});

test.each(["legacy arrays", "Saved items"] as const)("direct legacy deletes fence stale guest facets (%s)", async (format) => {
  vi.useFakeTimers();
  vi.setSystemTime(1_000);
  const f = await fixture();
  const { hadithId } = f;
  await f.a.mutation(api.library.toggleBookmark, { hadithId });
  await f.a.mutation(api.library.toggleFavorite, { hadithId });
  await f.a.mutation(api.library.upsertNote, { hadithId, content: "Original note" });
  vi.setSystemTime(2_000);
  await f.a.mutation(api.library.toggleBookmark, { hadithId });
  await f.a.mutation(api.library.toggleFavorite, { hadithId });
  await f.a.mutation(api.library.deleteNote, { hadithId });
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);

  const upload = (at: number) => f.a.mutation(api.guestMerge.mergeGuestData, format === "legacy arrays"
    ? { bookmarks: [{ hadithId, createdAt: at }], favorites: [{ hadithId, createdAt: at }],
        notes: [{ hadithId, content: "Guest note", createdAt: 1_000, updatedAt: at }] }
    : { bookmarks: [], notes: [], savedItems: [{ hadithId, createdAt: 1_000, updatedAt: at,
        bookmarkCreatedAt: at, favoriteCreatedAt: at, noteContent: "Guest note", noteCreatedAt: 1_000, noteUpdatedAt: at }] });
  for (const at of [1_500, 2_000]) {
    await upload(at);
    expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
    expect(await f.a.query(api.library.listNotes, {})).toEqual([]);
  }
  await upload(2_500);
  expect((await f.a.query(ownedSaved, {})).items).toMatchObject([{
    hadithId, bookmarkCreatedAt: 2_500, favoriteCreatedAt: 2_500, noteContent: "Guest note", noteUpdatedAt: 2_500,
  }]);
  expect((await f.b.query(ownedSaved, {})).items).toEqual([]);
});

test("a direct note deletion fences both an accepted future mark and the stored note clock", async () => {
  vi.useFakeTimers();
  vi.setSystemTime(2_000);
  const f = await fixture();
  const { hadithId } = f;
  const binding = await f.a.mutation(open, {});
  const put = (at: number, content: string) => ({
    id: `future-note-${at}`, revision: "r1" as const, at,
    command: { kind: "note_put" as const, hadithId, content, createdAt: 1_000, updatedAt: at },
  });
  const upload = (at: number, content: string) => f.a.mutation(api.guestMerge.mergeGuestData, {
    bookmarks: [], notes: [{ hadithId, content, createdAt: 1_000, updatedAt: at }],
  });
  const accepted = await f.send(binding.capability, { id: "future-note", operations: [put(2_500, "First note")] });
  expect(accepted.receipts[0].outcome).toEqual({ kind: "preserved" });
  await f.a.mutation(api.library.deleteSavedNote, { hadithId });
  await upload(2_500, "Deleted future note");
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
  const [firstFence] = await f.t.run(ctx => ctx.db.query("librarySyncMarks").take(1));
  expect(firstFence).toMatchObject({ commandKind: "absent", at: 2_500 });

  await upload(2_750, "Newer guest note");
  expect((await f.a.query(ownedSaved, {})).items).toMatchObject([{ noteContent: "Newer guest note", noteUpdatedAt: 2_750 }]);
  await f.a.mutation(api.library.deleteNote, { hadithId });
  await upload(2_750, "Deleted newer guest note");
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
  const [finalFence] = await f.t.run(ctx => ctx.db.query("librarySyncMarks").take(1));
  expect(finalFence).toMatchObject({ commandKind: "absent", at: 2_750 });
  const undo = await f.send(binding.capability, { id: "legacy-fence-undo", operations: [{
    id: "undo-legacy-fence", revision: "r1", at: 3_000, command: {
      kind: "facet_restore", hadithId, deletionId: finalFence.operationId,
      value: { kind: "note", content: "Deleted newer guest note", createdAt: 1_000, updatedAt: 2_750 },
    },
  }] });
  expect(undo.receipts[0].outcome).toEqual({ kind: "superseded", reason: "changed_since_delete" });
  await upload(3_001, "Genuine newer edit");
  expect((await f.a.query(ownedSaved, {})).items).toMatchObject([{ noteContent: "Genuine newer edit", noteUpdatedAt: 3_001 }]);
});

test("a repeated direct note delete keeps the actual modern Undo receipt", async () => {
  vi.useFakeTimers();
  vi.setSystemTime(1_000);
  const f = await fixture(), binding = await f.a.mutation(open, {});
  const { hadithId } = f;
  await f.send(binding.capability, { id: "modern-note-remove", operations: [
    { id: "original-note", revision: "r1", at: 1_000, command: {
      kind: "note_put", hadithId, content: "Original note", createdAt: 1_000, updatedAt: 1_000,
    } },
    { id: "real-note-remove", revision: "r1", at: 2_000, command: { kind: "note_remove", hadithId } },
  ] });
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
  vi.setSystemTime(3_000);
  await f.a.mutation(api.library.deleteNote, { hadithId });
  const [fence] = await f.t.run(ctx => ctx.db.query("librarySyncMarks").take(1));
  expect(fence).toMatchObject({ operationId: "real-note-remove", commandKind: "note_remove", at: 3_000 });
  await f.a.mutation(api.guestMerge.mergeGuestData, { bookmarks: [], notes: [
    { hadithId, content: "Stale guest note", createdAt: 1_000, updatedAt: 2_500 },
  ] });
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
  const undo = await f.send(binding.capability, { id: "modern-note-undo", operations: [
    { id: "undo-real-note", revision: "r1", at: 4_000, command: {
      kind: "facet_restore", hadithId, deletionId: "real-note-remove",
      value: { kind: "note", content: "Original note", createdAt: 1_000, updatedAt: 1_000 },
    } },
  ] });
  expect(undo.receipts[0].outcome).toEqual({ kind: "preserved" });
  expect((await f.a.query(ownedSaved, {})).items).toMatchObject([{ noteContent: "Original note" }]);
});

test("a new absent removal advances an ambiguous historical marker without granting Undo", async () => {
  vi.useFakeTimers();
  vi.setSystemTime(2_000);
  const f = await fixture();
  const { hadithId } = f;
  const user = await f.t.run(ctx => ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", "sync_fixture_a")).unique());
  if (!user) throw new Error("Expected fixture account");
  const key = `note:${hadithId}`;
  const mark = () => f.t.run(ctx => ctx.db.query("librarySyncMarks")
    .withIndex("by_user_key", q => q.eq("userId", user._id).eq("key", key)).unique());
  await f.t.run(ctx => ctx.db.insert("librarySyncMarks", {
    userId: user._id, key, operationId: "legacy:opaque", commandKind: "legacy", at: 2_000, detail: { kind: "write" },
  }));
  const binding = await f.a.mutation(open, {});
  const remove = (at: number) => f.send(binding.capability, { id: `remove-batch-${at}`, operations: [
    { id: `remove-${at}`, revision: "r1", at, command: { kind: "note_remove", hadithId } },
  ] });
  await remove(1_500);
  await remove(2_000);
  expect(await mark()).toMatchObject({ operationId: "legacy:opaque", commandKind: "legacy", at: 2_000 });
  await remove(3_000);
  const undo = await f.send(binding.capability, { id: "undo-absent-batch", operations: [
    { id: "undo-absent", revision: "r1", at: 4_000, command: { kind: "facet_restore", hadithId,
      deletionId: "remove-3000", value: { kind: "note", content: "Old note", createdAt: 1_000, updatedAt: 1_000 } } },
  ] });
  expect(undo.receipts[0].outcome).toEqual({ kind: "superseded", reason: "changed_since_delete" });
  const upload = (at: number) => f.a.mutation(api.guestMerge.mergeGuestData, {
    bookmarks: [], notes: [{ hadithId, content: "Guest note", createdAt: 1_000, updatedAt: at }],
  });
  await upload(2_500);
  expect((await f.a.query(ownedSaved, {})).items).toEqual([]);
  expect(await mark()).toMatchObject({ commandKind: "absent", at: 3_000 });
  await upload(3_500);
  expect((await f.a.query(ownedSaved, {})).items).toMatchObject([{ noteContent: "Guest note", noteUpdatedAt: 3_500 }]);
});

test("dated guest placement survives fenced facets only for an existing Saved item", async () => {
  const f = await fixture();
  const binding = await f.a.mutation(open, {});
  const otherHadithId = await f.t.run(ctx => ctx.db.insert("hadiths", {
    provider: "sunnah_now", canonicalId: "sunnah_now:bukhari:2", collectionSlug: "bukhari",
    providerHadithId: "2", arabicText: "نص", collectionName: "Bukhari", referenceDisplay: "Bukhari 2", volumeId: "1", createdAt: 1,
  }));
  await f.send(binding.capability, { id: "guest-placement-fence", operations: [
    { id: "keep-favorite", revision: "r1", at: 1_000, command: { kind: "favorite_add", hadithId: f.hadithId, createdAt: 1_000 } },
    { id: "remove-bookmark-one", revision: "r1", at: 2_000, command: { kind: "bookmark_remove", hadithId: f.hadithId } },
    { id: "remove-bookmark-two", revision: "r1", at: 2_000, command: { kind: "bookmark_remove", hadithId: otherHadithId } },
  ] });
  const upload = async (folderLocalId: string, folderUpdatedAt?: number) => {
    await f.a.mutation(api.guestMerge.mergeGuestData, {
      bookmarks: [], notes: [], savedFolders: [{ localId: folderLocalId, name: folderLocalId, createdAt: 1_000 }],
      savedItems: [f.hadithId, otherHadithId].map(hadithId => ({
        hadithId, bookmarkCreatedAt: 1_000, createdAt: 1_000, updatedAt: 4_000, folderLocalId,
        ...(folderUpdatedAt === undefined ? {} : { folderUpdatedAt }),
      })),
    });
    const snapshot = await f.a.query(ownedSaved, {});
    expect(snapshot.items).toHaveLength(1);
    expect(snapshot.items[0]).toMatchObject({ hadithId: f.hadithId, favoriteCreatedAt: 1_000 });
    expect(snapshot.items[0]).not.toHaveProperty("bookmarkCreatedAt");
    expect(await f.a.query(api.library.listBookmarks, {})).toEqual([]);
    expect(await f.t.run(ctx => ctx.db.query("savedItems").take(2))).toHaveLength(1);
    return { item: snapshot.items[0], folders: snapshot.folders };
  };
  expect((await upload("Undated folder")).item).not.toHaveProperty("folderId");
  const dated = await upload("Dated folder", 3_000);
  const destination = dated.folders.find(folder => folder.name === "Dated folder");
  expect(destination).toBeDefined();
  expect(dated.item.folderId).toBe(destination!._id);
  expect((await upload("Older folder", 2_500)).item.folderId).toBe(destination!._id);
  expect((await upload("Equal clock folder", 3_000)).item.folderId).toBe(destination!._id);
});

test.each(["direct", "sync"])("a %s folder deletion fences stale guest imports and queued creates by owner and normalized name", async mode => {
  vi.useFakeTimers();
  vi.setSystemTime(2_000);
  const f = await fixture();
  const { capability } = await f.a.mutation(open, {});
  const upload = (createdAt: number) => ({ bookmarks: [], notes: [], savedFolders: [{ localId: "offline", name: "Reading", createdAt }] });
  await f.a.mutation(api.guestMerge.mergeGuestData, upload(1_000));
  const [folder] = (await f.a.query(api.library.listSavedSnapshot, {})).folders;
  if (mode === "direct") await f.a.mutation(api.library.deleteSavedFolder, { folderId: folder._id });
  else await f.send(capability, { id: "delete-reading", operations: [
    { id: "delete-reading-folder", revision: "r1", at: 2_000, command: { kind: "folder_delete", folder: { kind: "server", id: folder._id } } },
  ] });
  expect((await f.a.query(ownedSaved, {})).folders).toEqual([]);
  await f.a.mutation(api.guestMerge.mergeGuestData, upload(2_000));
  expect((await f.a.query(ownedSaved, {})).folders).toEqual([]);
  const reply = await f.send(capability, { id: "queued-create", operations: [
    { id: "delayed-create", revision: "r1", at: 1_500, command: { kind: "folder_create", key: "new-key", name: "reading", purpose: "guest_claim" } },
  ] });
  expect(reply.receipts[0].outcome.kind).toBe("superseded");
  await f.b.mutation(api.guestMerge.mergeGuestData, upload(1_000));
  expect((await f.b.query(ownedSaved, {})).folders).toHaveLength(1);
  await f.a.mutation(api.guestMerge.mergeGuestData, upload(2_001));
  expect((await f.a.query(ownedSaved, {})).folders).toMatchObject([{ name: "Reading", createdAt: 2_001 }]);
});

test("an exact position on a second stream survives a lost reply, a stale legacy write and duplicate acknowledgement", async () => {
  const f = await fixture();
  const second = f.t.withIdentity({ subject: "sync_fixture_a", tokenIdentifier: "https://clerk.example|sync_fixture_a" });
  const { capability } = await f.a.mutation(open, {});
  const position = {
    schemaVersion: 1 as const, anchor: { provider: "sunnah_now" as const, collectionSlug: "bukhari", providerHadithId: "1" },
    volumeId: "1", contentVersion: "cv1:content-a", pageKey: "pg1:page-a", displayPageIndex: 2,
    rawPageOffset: 144.5, normalizedOffset: 0.375, layoutSignature: "ls1:layout-a", updatedAt: 2_000,
  };
  const frame: SyncFrame = { clientKey: "offline-client", sequence: 1, batch: { id: "exact-position", operations: [
    { id: "read-page", revision: "r1", at: 2_000, command: { kind: "position_put", position } },
  ] } };
  const first = await f.a.mutation(apply, { capability, frame });
  if (first.kind !== "accepted") throw new Error("Expected committed position");
  expect(await second.query(ownedPositions, {})).toMatchObject({ rows: [{ position }] });
  const newer = { ...position, rawPageOffset: 48, normalizedOffset: 0.125, updatedAt: 3_000 };
  const other = await second.mutation(open, {});
  await second.mutation(apply, { capability: other.capability, frame: { clientKey: "second-client", sequence: 1,
    batch: { id: "read-back", operations: [{ id: "back", revision: "r1", at: 3_000, command: { kind: "position_put", position: newer } }] } } });
  const reopened = await f.a.mutation(open, {});
  expect(await f.a.mutation(apply, { capability: reopened.capability, frame })).toEqual(first);
  const acknowledgement = { clientKey: frame.clientKey, sequence: 1, batchId: frame.batch.id, digest: first.committed.digest };
  const close = () => f.a.mutation(ack, { capability: reopened.capability, acknowledgement });
  const closed = await close();
  expect(closed).toEqual({
    ownerKey: reopened.ownerKey, clientKey: frame.clientKey, cursor: { closedThrough: 1 },
  });
  expect(await close()).toEqual(closed);
  expect(await f.a.mutation(apply, { capability: reopened.capability, frame })).toMatchObject({
    kind: "reconcile", cursor: { closedThrough: 1 },
  });
  await f.send(reopened.capability, { id: "older", operations: [{ id: "legacy", revision: "r1", at: 2_500,
    command: { kind: "legacy_position_put", hadithId: f.hadithId, updatedAt: 2_500 } }] });
  expect(await f.a.query(ownedPositions, {})).toMatchObject({ rows: [{ position: newer }] });
  expect((await f.b.query(ownedPositions, {})).rows).toEqual([]);
});

test("an old folder Undo cannot recreate a name deleted again by another client", async () => {
  vi.useFakeTimers();
  vi.setSystemTime(4_000);
  const f = await fixture();
  const { capability } = await f.a.mutation(open, {});
  const name = "Reading";
  await f.send(capability, { id: "first-folder", operations: [
    { id: "first-create", revision: "r1", at: 1_000, command: { kind: "folder_create", key: "first", name, purpose: "create" } },
    { id: "first-delete", revision: "r1", at: 2_000, command: { kind: "folder_delete", folder: { kind: "local", key: "first" } } },
  ] });
  const folderId = await f.a.mutation(api.library.createSavedFolder, { name });
  const deletion = await f.a.mutation(api.library.deleteSavedFolder, { folderId });
  if (!deletion) throw new Error("Expected latest folder deletion");
  const result = await f.send(capability, { id: "late-undo", operations: [
    { id: "restore-first", revision: "r1", at: 2_500, command: { kind: "folder_restore", deletionId: "first-delete", name, hadithIds: [] } },
  ] });
  expect(result.receipts[0].outcome.kind).toBe("superseded");
  await expect(f.a.mutation(api.library.restoreSavedFolder, { ...deletion, deletedAt: 2_000 })).rejects.toThrow("SAVED_FOLDER_CHANGED");
  expect((await f.a.query(ownedSaved, {})).folders).toEqual([]);
  await f.a.mutation(api.library.restoreSavedFolder, deletion);
  expect((await f.a.query(ownedSaved, {})).folders).toMatchObject([{ name }]);
});

test("successive direct folder deletions advance past an imported clock and only the latest Undo wins", async () => {
  vi.useFakeTimers();
  vi.setSystemTime(2_000);
  const f = await fixture();
  await f.a.mutation(api.guestMerge.mergeGuestData, {
    bookmarks: [], notes: [], savedFolders: [{ localId: "offline", name: "Reading", createdAt: 2_500 }],
  });
  const [folder] = (await f.a.query(api.library.listSavedSnapshot, {})).folders;
  const first = await f.a.mutation(api.library.deleteSavedFolder, { folderId: folder._id });
  if (!first) throw new Error("Expected first deletion");
  vi.setSystemTime(2_100);
  const restored = await f.a.mutation(api.library.restoreSavedFolder, first);
  vi.setSystemTime(2_200);
  const second = await f.a.mutation(api.library.deleteSavedFolder, { folderId: restored.folderId });
  if (!second) throw new Error("Expected second deletion");
  expect(second.deletedAt).toBeGreaterThan(first.deletedAt);
  await expect(f.a.mutation(api.library.restoreSavedFolder, first)).rejects.toThrow("SAVED_FOLDER_CHANGED");
  await f.a.mutation(api.library.restoreSavedFolder, second);
  expect((await f.a.query(ownedSaved, {})).folders).toHaveLength(1);
});
