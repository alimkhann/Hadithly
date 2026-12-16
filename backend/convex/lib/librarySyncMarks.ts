import { textDigest } from "./evidenceReviewPolicy";
import { advanceLibraryVersion } from "./librarySyncVersions";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import type { Doc, Id } from "../_generated/dataModel";
import type { SyncOperation } from "./librarySyncPolicy";

export async function librarySyncMark(ctx: MutationCtx | QueryCtx, userId: Id<"users">, key: string) {
  return ctx.db.query("librarySyncMarks").withIndex("by_user_key", q => q.eq("userId", userId).eq("key", key)).unique();
}
export async function stampLibrarySyncMark(ctx: MutationCtx, userId: Id<"users">, key: string, operation: Pick<SyncOperation, "id" | "at"> & { command: { kind: string } }, at = operation.at, detail: Doc<"librarySyncMarks">["detail"] = { kind: "write" }) {
  const previous = await librarySyncMark(ctx, userId, key);
  if (previous && previous.at > at) return;
  const value = { userId, key, operationId: operation.id, commandKind: operation.command.kind, at, detail };
  if (previous) await ctx.db.replace(previous._id, value);
  else await ctx.db.insert("librarySyncMarks", value);
}
export async function recordLegacyLibraryWrite(ctx: MutationCtx, userId: Id<"users">, key: string, at = Date.now()) {
  await advanceLibraryVersion(ctx, userId, "saved");
  await stampLibrarySyncMark(ctx, userId, key, { id: `legacy:${crypto.randomUUID()}`, at, command: { kind: "legacy" } });
}

export async function recordLegacyLibraryRemoval(ctx: MutationCtx, userId: Id<"users">, key: string, serverAt: number, storedFacetAt: number, preserveUndoFor?: "note_remove") {
  const previous = await librarySyncMark(ctx, userId, key);
  const at = Math.max(serverAt, storedFacetAt, previous?.at ?? serverAt);
  await advanceLibraryVersion(ctx, userId, "saved");
  if (previous && preserveUndoFor === previous.commandKind) {
    if (at > previous.at) await ctx.db.patch(previous._id, { at });
  } else {
    await stampLibrarySyncMark(ctx, userId, key, { id: `legacy:${crypto.randomUUID()}`, at, command: { kind: "absent" } });
  }
  return at;
}

async function folderNameKey(userId: Id<"users">, normalizedName: string) {
  return `folder-name:${await textDigest(JSON.stringify([userId, normalizedName]))}`;
}

export async function directFolderDeletionTime(ctx: MutationCtx, folder: Doc<"savedFolders">) {
  const previous = await librarySyncMark(ctx, folder.userId, await folderNameKey(folder.userId, folder.normalizedName));
  return Math.max(Date.now(), folder.createdAt, (previous?.at ?? 0) + 1);
}

export async function isDeletedFolderName(ctx: MutationCtx, userId: Id<"users">, normalizedName: string, createdAt: number) {
  const removal = await librarySyncMark(ctx, userId, await folderNameKey(userId, normalizedName));
  return removal !== null && removal.at >= createdAt;
}

export async function hasLaterFolderDeletion(ctx: MutationCtx, userId: Id<"users">, normalizedName: string, deletedAt: number) {
  const removal = await librarySyncMark(ctx, userId, await folderNameKey(userId, normalizedName));
  return removal !== null && removal.at > deletedAt;
}

export async function deleteFolderWithFence(ctx: MutationCtx, folder: Doc<"savedFolders">, deletedAt: number) {
  const key = await folderNameKey(folder.userId, folder.normalizedName);
  await stampLibrarySyncMark(ctx, folder.userId, key, {
    id: `absence:${crypto.randomUUID()}`, at: deletedAt, command: { kind: "absent" },
  });
  await ctx.db.delete(folder._id);
}
