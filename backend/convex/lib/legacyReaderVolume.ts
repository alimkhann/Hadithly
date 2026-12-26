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
export const LEGACY_READER_LAYOUT_SEMANTICS_VERSION = 1;
export const readerVolumeLayoutFields = {
  ...readerVolumeAddress,
  paginationVersion: v.number(),
  semanticsVersion: v.optional(v.number()),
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

type DigestRecord = Pick<Doc<"hadiths">,
  "canonicalId" | "volumeId" | "chapterId" | "arabicText" | "englishText" |
  "narrator" | "narratorAr" | "referenceDisplay" | "collectionName" |
  "bookName" | "chapterName" | "authenticity">;

function readerVolumeDigestFields(item: DigestRecord) {
  return [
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
  ];
}

export function readerVolumeDigestLine(item: DigestRecord): string {
  return canonicalJson(readerVolumeDigestFields(item)) + "\n";
}

export function sameReaderVolumeProjection(previous: DigestRecord, next: DigestRecord): boolean {
  const before = readerVolumeDigestFields(previous);
  const after = readerVolumeDigestFields(next);
  return before.every((value, index) => value === after[index] ||
    value !== null && typeof value === "object" &&
    after[index] !== null && typeof after[index] === "object" &&
    canonicalJson(value) === canonicalJson(after[index]));
}
