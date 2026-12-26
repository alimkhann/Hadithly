"use node";

import { v } from "convex/values";
import { createHash } from "node:crypto";
import { action, internalAction, type ActionCtx } from "../_generated/server";
import { api, internal } from "../_generated/api";
import {
  buildCollectionOutline,
  chunkReaderHadiths,
  fetchBooks,
  fetchReaderPage,
  fetchVolumeHadiths,
} from "../lib/sunnahNow";
import type { HadithRecord } from "../lib/sunnahNow";
import { readerVolumeDigestLine } from "../lib/legacyReaderVolume";
import { parseCanonicalHadithPath } from "../lib/canonicalLinks";
import { READER_PAGINATION_VERSION } from "../lib/readingPositions";

const OUTLINE_TTL_MS = 7 * 24 * 60 * 60 * 1000;
const VOLUME_UPSERT_BATCH_SIZE = 100;

type CollectionDoc = {
  _id: string;
  slug: string;
  collection: string;
  name: string;
  sortOrder?: number;
};

type OutlineChapter = {
  chapterId?: string;
  title: string;
  arabicTitle?: string;
  hadithCount: number;
  firstProviderHadithId: string;
};

type OutlineDoc = {
  _id: string;
  collectionSlug: string;
  volumes: Array<{
    volumeId: string;
    title: string;
    firstChapterTitle?: string;
    firstChapterArabicTitle?: string;
    minProviderHadithId?: string;
    maxProviderHadithId?: string;
    hadithCount: number;
    chapters?: OutlineChapter[];
  }>;
  indexedAt: number;
  canonicalVolumeId?: string;
} | null;

type ReaderHadithRecord = Omit<HadithRecord, "licenseRecord">;

type ReaderPageResult = {
  items: Array<ReaderHadithRecord & { _id: string }>;
  page: number;
  pageSize: number;
  totalPages: number;
  hasMore: boolean;
  contentVersion: string;
  paginationVersion: number;
  pageKey: string;
};

/** Public: list the collections (cached from the provider). */
export const listBooks = action({
  args: {},
  handler: async (ctx): Promise<CollectionDoc[]> => {
    const books = await fetchBooks();
    for (const book of books) {
      await ctx.runMutation(internal.collections.upsertCollection, {
        slug: book.slug,
        collection: book.collection,
        name: book.slug,
      });
    }
    return await ctx.runQuery(api.collections.list, {});
  },
});

async function loadCollectionOutline(ctx: ActionCtx, args: {
  collectionSlug: string;
  refresh?: boolean;
  canonicalHadithNumber?: string;
}): Promise<OutlineDoc> {
  const cached = await ctx.runQuery(api.collections.getOutline, {
    collectionSlug: args.collectionSlug,
  });
  if (!args.refresh && cached?.volumes.length) {
    const missingLabelBounds = cached.volumes.some((volume) =>
      volume.minProviderHadithId === undefined || volume.maxProviderHadithId === undefined
    );
    if (Date.now() - cached.indexedAt >= OUTLINE_TTL_MS || missingLabelBounds ||
        cached.volumes.some((volume) => volume.chapters === undefined)) {
      await ctx.runMutation(internal.collections.scheduleOutlineRefresh, {
        collectionSlug: args.collectionSlug,
        previousIndexedAt: cached.indexedAt,
      });
    }
    if (missingLabelBounds && args.canonicalHadithNumber !== undefined) {
      const link = parseCanonicalHadithPath(
        `/hadith/${args.collectionSlug}/${args.canonicalHadithNumber}`,
      );
      if (link) {
        const exact = await ctx.runQuery(internal.hadiths.getByProviderRef, {
          provider: "sunnah_now",
          ...link,
        });
        if (exact?.volumeId && cached.volumes.some((volume) => volume.volumeId === exact.volumeId)) {
          return { ...cached, canonicalVolumeId: exact.volumeId };
        }
      }
    }
    return cached;
  }

  const volumes = await buildCollectionOutline(args.collectionSlug);
  await ctx.runMutation(internal.collections.upsertOutline, {
    collectionSlug: args.collectionSlug,
    volumes,
  });
  return await ctx.runQuery(api.collections.getOutline, {
    collectionSlug: args.collectionSlug,
  });
}

export const getCollectionOutline = action({
  args: {
    collectionSlug: v.string(),
    refresh: v.optional(v.boolean()),
    canonicalHadithNumber: v.optional(v.string()),
  },
  handler: loadCollectionOutline,
});

export const warmCollectionOutline = action({
  args: { collectionSlug: v.string() },
  returns: v.null(),
  handler: async (ctx, args) => {
    await loadCollectionOutline(ctx, args);
    return null;
  },
});

export const refreshCachedOutline = internalAction({
  args: { collectionSlug: v.string(), previousIndexedAt: v.number() },
  handler: async (ctx, args): Promise<void> => {
    const cached = await ctx.runQuery(api.collections.getOutline, {
      collectionSlug: args.collectionSlug,
    });
    if (cached?.indexedAt !== args.previousIndexedAt) return;

    const volumes = await buildCollectionOutline(args.collectionSlug);
    if (volumes.length > 0) {
      await ctx.runMutation(internal.collections.upsertOutline, { ...args, volumes });
    }
  },
});

export const getReaderPage = action({
  args: {
    collectionSlug: v.string(),
    volumeId: v.optional(v.string()),
    page: v.optional(v.number()),
    pageSize: v.optional(v.number()),
    // A matching hadith's volume page takes precedence over `page`.
    targetHadithNumber: v.optional(v.string()),
  },
  handler: async (ctx, args): Promise<ReaderPageResult> => {
    const page = args.page ?? 1;
    const pageSize = args.pageSize ?? 10;

    if (args.volumeId) {
      const outline = await ctx.runQuery(api.collections.getOutline, {
        collectionSlug: args.collectionSlug,
      });
      const volume = outline?.volumes.find(
        (entry) => entry.volumeId === args.volumeId,
      );

      const expected = volume?.hadithCount ?? 0;
      if (expected > 0 && process.env.HADITHLY_LEGACY_READER_PAGE_LAYOUT === "true") {
        const cachedPage = await ctx.runQuery(internal.hadiths.getLegacyReaderVolumePage, {
          collectionSlug: args.collectionSlug,
          volumeId: args.volumeId,
          expectedCount: expected,
          requestedPage: page,
          pageSize,
          targetHadithNumber: args.targetHadithNumber,
        });
        if (cachedPage) {
          const { contentVersion, ...result } = cachedPage;
          return { ...result, pageSize, ...pageIdentityForVersion(contentVersion, result.items, args.volumeId) };
        }
      }
      const cached = expected > 0
        ? await ctx.runQuery(internal.hadiths.listByVolume, {
            provider: "sunnah_now",
            collectionSlug: args.collectionSlug,
            volumeId: args.volumeId,
          })
        : [];
      const complete = expected > 0 && cached.length >= expected;
      const target = args.targetHadithNumber;
      const inVolume = target !== undefined && cached.some((row) => row.providerHadithId === target);
      const missingTarget = target && !inVolume
        ? await ctx.runQuery(internal.hadiths.getByProviderRef, {
            provider: "sunnah_now", collectionSlug: args.collectionSlug, providerHadithId: target,
          })
        : null;
      if (missingTarget && (complete || missingTarget.volumeId !== args.volumeId)) {
        throw new Error("Requested hadith unavailable in this volume");
      }
      if (complete) {
        return serveVolumeChunk(cached, page, pageSize, args.volumeId, target);
      }

      const volumeItems = await fetchVolumeHadiths({
        collectionSlug: args.collectionSlug,
        volumeId: args.volumeId,
        expectedHadithCount: volume?.hadithCount,
      });
      if ((inVolume || missingTarget) && !volumeItems.some((row) => row.providerHadithId === target)) {
        throw new Error("Requested hadith unavailable in this volume");
      }
      const withIds: Array<ReaderHadithRecord & { _id: string }> = [];
      for (let offset = 0; offset < volumeItems.length; offset += VOLUME_UPSERT_BATCH_SIZE) {
        const items = volumeItems.slice(offset, offset + VOLUME_UPSERT_BATCH_SIZE);
        const ids = await ctx.runMutation(internal.hadiths.upsertPage, { items });
        withIds.push(...items.map((item, index) => ({
          _id: ids[index],
          ...readerHadith(item),
        })));
      }
      return serveVolumeChunk(
        withIds,
        page,
        pageSize,
        args.volumeId,
        args.targetHadithNumber,
      );
    }

    const providerPage = await fetchReaderPage({
      collectionSlug: args.collectionSlug,
      page,
      pageSize,
    });

    const upsertIds = await ctx.runMutation(internal.hadiths.upsertPage, {
      items: providerPage.items,
    });

    const items = providerPage.items.map((item, index) => ({
      _id: upsertIds[index],
      ...readerHadith(item),
    }));

    return {
      items,
      page: providerPage.page,
      pageSize: providerPage.pageSize,
      totalPages: providerPage.totalPages,
      hasMore: providerPage.hasMore,
      ...pageIdentity(items, items, args.volumeId ?? "collection"),
    };
  },
});

function serveVolumeChunk(
  volumeHadiths: Array<ReaderHadithRecord & { _id: string }>,
  requestedPage: number,
  pageSize: number,
  volumeId: string,
  targetHadithNumber?: string,
): ReaderPageResult {
  const pages = chunkReaderHadiths(volumeHadiths, pageSize);
  const targetIndex = targetHadithNumber
    ? pages.findIndex((items) => items.some((item) => item.providerHadithId === targetHadithNumber))
    : -1;
  const page = targetIndex < 0 ? requestedPage : targetIndex + 1;
  const pageIndex = Math.max(0, page - 1);
  const items = (pages[pageIndex] ?? []).map((item) => {
    const { _id: cachedId, ...record } = item;
    return { _id: cachedId, ...record };
  });
  return {
    items,
    page,
    pageSize,
    totalPages: pages.length,
    hasMore: pageIndex < pages.length - 1,
    ...pageIdentity(volumeHadiths, items, volumeId),
  };
}

function pageIdentity(
  contentItems: ReaderHadithRecord[],
  pageItems: ReaderHadithRecord[],
  volumeId: string,
): { contentVersion: string; paginationVersion: number; pageKey: string } {
  const contentHash = createHash("sha256");
  for (const item of contentItems) contentHash.update(readerVolumeDigestLine(item));
  return pageIdentityForVersion(`cv1:${contentHash.digest("hex")}`, pageItems, volumeId);
}

function pageIdentityForVersion(contentVersion: string, pageItems: ReaderHadithRecord[], volumeId: string) {
  const pageHash = createHash("sha256");
  pageHash.update(JSON.stringify([
    contentVersion,
    READER_PAGINATION_VERSION,
    volumeId,
    pageItems.map((item) => item.canonicalId),
  ]));
  return {
    contentVersion,
    paginationVersion: READER_PAGINATION_VERSION,
    pageKey: `pg1:${pageHash.digest("hex")}`,
  };
}

function readerHadith(hadith: HadithRecord): ReaderHadithRecord {
  return {
    provider: hadith.provider,
    canonicalId: hadith.canonicalId,
    providerHadithId: hadith.providerHadithId,
    collectionSlug: hadith.collectionSlug,
    volumeId: hadith.volumeId,
    chapterId: hadith.chapterId,
    arabicText: hadith.arabicText,
    englishText: hadith.englishText,
    narrator: hadith.narrator,
    narratorAr: hadith.narratorAr,
    referenceDisplay: hadith.referenceDisplay,
    collectionName: hadith.collectionName,
    bookName: hadith.bookName,
    chapterName: hadith.chapterName,
    authenticity: hadith.authenticity,
  };
}
