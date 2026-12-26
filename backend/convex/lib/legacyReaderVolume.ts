import { v } from "convex/values";
import type { QueryCtx, MutationCtx } from "../_generated/server";
import type { Doc } from "../_generated/dataModel";
import { canonicalJson } from "./offlineDumps";

export const readerVolumePassage = v.object({
  id: v.id("hadiths"),
  providerHadithId: v.string(),
  characters: v.number(),
});

export type ReaderVolumeAddress = { collectionSlug: string; volumeId: string };
export const readerVolumeAddress = { collectionSlug: v.string(), volumeId: v.string() };
export const readerVolumeLayoutFields = {
  ...readerVolumeAddress,
  paginationVersion: v.number(),
  contentVersion: v.string(),
  passages: v.array(readerVolumePassage),
};

export function getLegacyReaderLayout(ctx: Pick<QueryCtx, "db">, address: ReaderVolumeAddress) {
  return ctx.db.query("legacyReaderVolumeLayouts").withIndex("by_collection_and_volume", q =>
    q.eq("collectionSlug", address.collectionSlug).eq("volumeId", address.volumeId),
  ).unique();
}

export function collectLegacyReaderVolume(
  changed: Map<string, ReaderVolumeAddress>,
  row: Pick<Doc<"hadiths">, "provider" | "collectionSlug" | "volumeId">,
) {
  if (row.provider !== "sunnah_now" || row.volumeId === undefined) return;
  const address = { collectionSlug: row.collectionSlug, volumeId: row.volumeId };
  changed.set(JSON.stringify(address), address);
}

export async function invalidateLegacyReaderLayouts(
  ctx: MutationCtx,
  changed: ReadonlyMap<string, ReaderVolumeAddress>,
) {
  for (const address of changed.values()) {
    const layout = await getLegacyReaderLayout(ctx, address);
    if (layout) await ctx.db.delete(layout._id);
  }
}

export function readerVolumeDigestLine(item: Pick<Doc<"hadiths">,
  "canonicalId" | "volumeId" | "chapterId" | "arabicText" | "englishText" |
  "narrator" | "narratorAr" | "referenceDisplay" | "collectionName" |
  "bookName" | "chapterName" | "authenticity">): string {
  return canonicalJson([
    item.canonicalId,
    item.volumeId ?? null,
    item.chapterId ?? null,
    item.arabicText,
    item.englishText ?? null,
    item.narrator ?? null,
    item.narratorAr ?? null,
    item.referenceDisplay,
    item.collectionName,
    item.bookName ?? null,
    item.chapterName ?? null,
    item.authenticity,
  ]) + "\n";
}
