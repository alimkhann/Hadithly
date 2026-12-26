import { providerReaderTarget, providerReaderTargetValidator } from "./lib/readerRoute";
import { internalMutation, internalQuery, query } from "./_generated/server";
import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import {
  authenticityClaimValidator,
  canonicalHadithIdentity,
  licenseRecordDescriptorValidator,
  licenseTermsValidator,
  cachedPassageAuthenticity,
  providerValidator,
  READER_COLLECTIONS,
} from "./lib/contentPolicy";
import type { AuthenticityClaim } from "./lib/contentPolicy";
import {
  canonicalLocaleParam,
  canonicalPositionParam,
  parseCanonicalHadithPath,
} from "./lib/canonicalLinks";
import { chunkReaderItems, orderSunnahNowVolume, readerHadithCharacters } from "./lib/sunnahNow";
import {
  collectLegacyReaderVolume,
  getLegacyReaderLayout,
  invalidateLegacyReaderLayouts,
  LEGACY_READER_LAYOUT_SEMANTICS_VERSION,
  readerVolumeAddress,
  readerVolumeDigestLine,
  sameReaderVolumeProjection,
} from "./lib/legacyReaderVolume";
import type { ReaderVolumeAddress } from "./lib/legacyReaderVolume";
import { READER_PAGINATION_VERSION } from "./lib/readingPositions";
import { isRTLLocale } from "./lib/preferences";
import { publicTranslationAvailable } from "./lib/evidencePublication";
import { isLocalContentBackend } from "./lib/developmentContent";
import { DAILY_CANDIDATE_PAGE_SIZE, isDailyEligible } from "./lib/dailyEligibility";

export const hadithInput = v.object({
  provider: providerValidator,
  canonicalId: v.string(),
  providerHadithId: v.string(),
  collectionSlug: v.string(),
  bookId: v.optional(v.string()),
  chapterId: v.optional(v.string()),
  volumeId: v.optional(v.string()),
  arabicText: v.string(),
  englishText: v.optional(v.string()),
  narrator: v.optional(v.string()),
  narratorAr: v.optional(v.string()),
  referenceDisplay: v.string(),
  collectionName: v.string(),
  bookName: v.optional(v.string()),
  chapterName: v.optional(v.string()),
  authenticity: authenticityClaimValidator,
  licenseRecord: licenseRecordDescriptorValidator,
  sourceUpdatedAt: v.optional(v.number()),
});

export type HadithDocument = {
  _id: Id<"hadiths">;
  provider: Doc<"hadiths">["provider"];
  canonicalId: string;
  providerHadithId: string;
  collectionSlug: string;
  volumeId?: string;
  chapterId?: string;
  arabicText: string;
  englishText?: string;
  narrator?: string;
  narratorAr?: string;
  referenceDisplay: string;
  collectionName: string;
  bookName?: string;
  chapterName?: string;
  authenticity: AuthenticityClaim;
};

/**
 * Internal: upsert a page of provider hadiths into the cache.
 * Called by the sunnah_now data actions after a provider fetch.
 */
export const upsertPage = internalMutation({
  args: { items: v.array(hadithInput) },
  returns: v.array(v.id("hadiths")),
  handler: async (ctx, args) => {
    const now = Date.now();
    const ids = [];
    const changedVolumes = new Map<string, ReaderVolumeAddress>();
    const licenseIds = new Map<string, Id<"licenseRecords">>();
    for (const item of args.items) {
      const { licenseRecord, ...currentItem } = item;
      let licenseRecordId = licenseIds.get(licenseRecord.sourceKey);
      if (!licenseRecordId) {
        const existingLicense = await ctx.db
          .query("licenseRecords")
          .withIndex("by_source_key", (q) =>
            q.eq("sourceKey", licenseRecord.sourceKey),
          )
          .unique();
        licenseRecordId = existingLicense?._id ??
          await ctx.db.insert("licenseRecords", {
            ...licenseRecord,
            createdAt: now,
            updatedAt: now,
          });
        licenseIds.set(licenseRecord.sourceKey, licenseRecordId);
      }
      const existing = await ctx.db
        .query("hadiths")
        .withIndex("by_provider_ref", (q) =>
          q
            .eq("provider", currentItem.provider)
            .eq("collectionSlug", currentItem.collectionSlug)
            .eq("providerHadithId", currentItem.providerHadithId),
        )
        .unique();

      const snapshot = {
        ...currentItem,
        bookId: currentItem.bookId ?? existing?.bookId,
        licenseRecordId,
        createdAt: existing?.createdAt ?? now,
        sourceUpdatedAt: currentItem.sourceUpdatedAt ?? now,
      };
      if (existing) {
        if (existing.provider === "sunnah_now" && (existing.volumeId !== undefined || snapshot.volumeId !== undefined)) {
          const current = currentHadith(existing);
          const next = currentHadith({ ...snapshot, _id: existing._id, _creationTime: existing._creationTime });
          if (!sameReaderVolumeProjection(current, next)) {
            collectLegacyReaderVolume(changedVolumes, existing);
            collectLegacyReaderVolume(changedVolumes, next);
          }
        }
        await ctx.db.replace(existing._id, snapshot);
        ids.push(existing._id);
      } else {
        collectLegacyReaderVolume(changedVolumes, snapshot);
        ids.push(await ctx.db.insert("hadiths", snapshot));
      }
    }
    await invalidateLegacyReaderLayouts(ctx, changedVolumes);
    return ids;
  },
});

/** Internal: resolve a cached hadith by its stable internal id
 * (`provider:collectionSlug:providerHadithId`). */
export const getByProviderRef = internalQuery({
  args: {
    provider: providerValidator,
    collectionSlug: v.string(),
    providerHadithId: v.string(),
  },
  handler: async (ctx, args) => {
    const hadith = await ctx.db
      .query("hadiths")
      .withIndex("by_provider_ref", (q) =>
        q
          .eq("provider", args.provider)
          .eq("collectionSlug", args.collectionSlug)
          .eq("providerHadithId", args.providerHadithId),
      )
      .unique();
    return hadith ? currentHadith(hadith) : null;
  },
});

export const getById = internalQuery({
  args: { hadithId: v.id("hadiths") },
  handler: async (ctx, args) => {
    const hadith = await ctx.db.get(args.hadithId);
    return hadith ? currentHadith(hadith) : null;
  },
});

/**
 * Internal: every cached hadith of one volume in Reader order.
 * The reader action uses the count to decide whether the volume is
 * fully cached before serving pages without a provider call.
 */
export const listByVolume = internalQuery({
  args: {
    provider: providerValidator,
    collectionSlug: v.string(),
    volumeId: v.string(),
  },
  handler: async (ctx, args) => {
    const items = await ctx.db
      .query("hadiths")
      .withIndex("by_collection_volume", (q) =>
        q
          .eq("provider", args.provider)
          .eq("collectionSlug", args.collectionSlug)
          .eq("volumeId", args.volumeId),
      )
      .collect();
    const rows = items.map(currentHadith);
    return args.provider === "sunnah_now" ? orderSunnahNowVolume(rows) : rows.sort(
      (left, right) => Number(left.providerHadithId) - Number(right.providerHadithId),
    );
  },
});

const readerVolumeItem = v.object({
  _id: v.id("hadiths"),
  provider: providerValidator,
  canonicalId: v.string(),
  providerHadithId: v.string(),
  collectionSlug: v.string(),
  volumeId: v.optional(v.string()),
  chapterId: v.optional(v.string()),
  arabicText: v.string(),
  englishText: v.optional(v.string()),
  narrator: v.optional(v.string()),
  narratorAr: v.optional(v.string()),
  referenceDisplay: v.string(),
  collectionName: v.string(),
  bookName: v.optional(v.string()),
  chapterName: v.optional(v.string()),
  authenticity: authenticityClaimValidator,
});

export const getLegacyReaderVolumePage = internalQuery({
  args: {
    ...readerVolumeAddress,
    expectedCount: v.number(),
    requestedPage: v.number(),
    pageSize: v.number(),
    targetHadithNumber: v.optional(v.string()),
  },
  returns: v.union(v.null(), v.object({
    items: v.array(readerVolumeItem),
    page: v.number(),
    totalPages: v.number(),
    hasMore: v.boolean(),
    contentVersion: v.string(),
  })),
  handler: async (ctx, args) => {
    if (!Number.isFinite(args.pageSize)) return null;
    const layout = await getLegacyReaderLayout(ctx, args);
    if (layout?.paginationVersion !== READER_PAGINATION_VERSION ||
        layout.semanticsVersion !== LEGACY_READER_LAYOUT_SEMANTICS_VERSION ||
        layout.passages.length !== args.expectedCount) return null;
    const pages = chunkReaderItems(layout.passages, args.pageSize, passage => passage.characters);
    const targetHadithNumber = args.targetHadithNumber;
    const targetIndex = targetHadithNumber
      ? pages.findIndex(page => page.some(passage => passage.providerHadithId === targetHadithNumber))
      : -1;
    if (targetHadithNumber && targetIndex < 0) {
      const target = await ctx.db.query("hadiths").withIndex("by_provider_ref", q =>
        q.eq("provider", "sunnah_now").eq("collectionSlug", args.collectionSlug)
          .eq("providerHadithId", targetHadithNumber),
      ).unique();
      if (target?.volumeId === args.volumeId) return null;
      if (target) throw new Error("Requested hadith unavailable in this volume");
    }

    const page = targetIndex < 0 ? args.requestedPage : targetIndex + 1;
    const pageIndex = Math.max(0, page - 1);
    const entries = pages[pageIndex] ?? [];
    const rows = await Promise.all(entries.map(entry => ctx.db.get("hadiths", entry.id)));
    const items: HadithDocument[] = [];
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      if (row?.provider !== "sunnah_now" || row.collectionSlug !== args.collectionSlug ||
          row.volumeId !== args.volumeId || row.providerHadithId !== entries[i].providerHadithId ||
          readerHadithCharacters(row) !== entries[i].characters) return null;
      items.push(currentHadith(row));
    }
    return { items, page, totalPages: pages.length, hasMore: pageIndex < pages.length - 1, contentVersion: layout.contentVersion };
  },
});

export const materializeLegacyReaderVolume = internalMutation({
  args: readerVolumeAddress,
  returns: v.boolean(),
  handler: async (ctx, args) => {
    if (!READER_COLLECTIONS.some(slug => slug === args.collectionSlug)) return false;
    const outline = await ctx.db.query("collectionOutlines").withIndex("by_collection_slug", q =>
      q.eq("collectionSlug", args.collectionSlug),
    ).unique();
    const expected = outline?.volumes.find(volume => volume.volumeId === args.volumeId)?.hadithCount ?? 0;
    if (!Number.isSafeInteger(expected) || expected < 1 || expected > 2048) return false;
    const result = await ctx.db.query("hadiths").withIndex("by_collection_volume", q =>
      q.eq("provider", "sunnah_now").eq("collectionSlug", args.collectionSlug).eq("volumeId", args.volumeId),
    ).paginate({ cursor: null, numItems: expected + 1, maximumRowsRead: expected + 1, maximumBytesRead: 4 * 1024 * 1024 });
    if (!result.isDone || result.pageStatus === "SplitRequired" || result.page.length !== expected ||
        new Set(result.page.map(row => row.providerHadithId)).size !== expected ||
        !result.page.every(row => /^\d+(?:\.\d+)*$/.test(row.providerHadithId))) return false;
    const items = orderSunnahNowVolume(result.page.map(currentHadith));
    const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(items.map(readerVolumeDigestLine).join("")));
    const contentVersion = "cv1:" + Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("");
    const fields = {
      ...args,
      paginationVersion: READER_PAGINATION_VERSION,
      semanticsVersion: LEGACY_READER_LAYOUT_SEMANTICS_VERSION,
      contentVersion,
      passages: items.map(row => ({
        id: row._id, providerHadithId: row.providerHadithId, characters: readerHadithCharacters(row),
      })),
    };
    const existing = await getLegacyReaderLayout(ctx, args);
    if (existing) await ctx.db.replace(existing._id, fields);
    else await ctx.db.insert("legacyReaderVolumeLayouts", fields);
    return true;
  },
});

export const listByCollection = internalQuery({
  args: { provider: providerValidator, collectionSlug: v.string() },
  handler: async (ctx, args) => {
    const items = await ctx.db
      .query("hadiths")
      .withIndex("by_collection", (q) =>
        q
          .eq("provider", args.provider)
          .eq("collectionSlug", args.collectionSlug),
      )
      .collect();
    return items.map(currentHadith).sort(
      (left, right) =>
        Number(left.providerHadithId) - Number(right.providerHadithId),
    );
  },
});

export const listDailyCandidates = internalQuery({
  args: {
    collectionSlug: v.string(),
    cursor: v.union(v.string(), v.null()),
    pageSize: v.number(),
  },
  returns: v.union(
    v.object({ kind: v.literal("retrySmaller"), pageSize: v.number() }),
    v.object({
      kind: v.literal("page"),
      cursor: v.union(v.string(), v.null()),
      candidates: v.array(v.object({
        _id: v.id("hadiths"),
        canonicalId: v.string(),
        providerHadithId: v.string(),
      })),
    }),
  ),
  handler: async (ctx, args) => {
    if (!Number.isInteger(args.pageSize) || args.pageSize < 1 || args.pageSize > DAILY_CANDIDATE_PAGE_SIZE) {
      throw new Error("Invalid Daily candidate page size");
    }
    const result = await ctx.db
      .query("hadiths")
      .withIndex("by_collection", (q) =>
        q.eq("provider", "sunnah_now").eq("collectionSlug", args.collectionSlug),
      )
      .paginate({
        cursor: args.cursor,
        numItems: args.pageSize,
        maximumRowsRead: args.pageSize,
        maximumBytesRead: 4 * 1024 * 1024,
      });
    if (result.pageStatus === "SplitRequired") {
      const rowsBeforeSplit = result.page.length - 1;
      const pageSize = Math.max(1, Math.min(args.pageSize - 1, rowsBeforeSplit));
      return { kind: "retrySmaller", pageSize } as const;
    }
    const candidates = result.page
      .filter((row) => isDailyEligible(cachedPassageAuthenticity(row)))
      .map((row) => ({
        _id: row._id,
        providerHadithId: row.providerHadithId,
        canonicalId: cachedHadithIdentity(row).canonicalId,
      }));
    return { kind: "page", cursor: result.isDone ? null : result.continueCursor, candidates } as const;
  },
});

function cachedHadithIdentity(hadith: Doc<"hadiths">) {
  return canonicalHadithIdentity({
    provider: hadith.provider,
    collectionSlug: hadith.collectionSlug,
    providerHadithId: hadith.providerHadithId,
  });
}

function currentHadith(hadith: Doc<"hadiths">): HadithDocument {
  const identity = cachedHadithIdentity(hadith);
  const authenticity = cachedPassageAuthenticity(hadith);
  return {
    _id: hadith._id,
    ...identity,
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
    authenticity,
  };
}

/** Public: full-text search over cached English text + live translations. */export const search = query({
  args: {
    query: v.string(),
    collectionSlug: v.optional(v.string()),
    language: v.optional(v.string()),
    limit: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const limit = Math.min(args.limit ?? 20, 50);
    const sourceResults = await ctx.db
      .query("hadiths")
      .withSearchIndex("search_english", (q) => {
        const search = q.search("englishText", args.query);
        return args.collectionSlug
          ? search.eq("collectionSlug", args.collectionSlug)
          : search;
      })
      .take(limit);

    if (sourceResults.length >= limit || !args.language) {
      return sourceResults.map(currentHadith);
    }
    const language = args.language;

    const translationResults = await ctx.db
      .query("translations")
      .withSearchIndex("search_content", (q) =>
        q
          .search("content", args.query)
          .eq("language", language)
          .eq("status", "live"),
      )
      .take(limit - sourceResults.length);

    const translatedHadiths: Array<Doc<"hadiths">> = [];
    for (const translation of translationResults) {
      if (!await publicTranslationAvailable(ctx, translation)) continue;
      const hadith = await ctx.db.get(translation.hadithId);
      if (
        hadith &&
        (!args.collectionSlug || hadith.collectionSlug === args.collectionSlug)
      ) {
        translatedHadiths.push(hadith);
      }
    }
    return [...sourceResults, ...translatedHadiths]
      .slice(0, limit)
      .map(currentHadith);
  },
});

/** One English-text search hit for the R6 reader menu search sheet. */
export type EnglishSearchResult = {
  hadithId: Id<"hadiths">;
  canonicalId: string;
  collectionSlug: string;
  providerHadithId: string;
  referenceDisplay: string;
  snippet: string;
};

const ENGLISH_SNIPPET_LENGTH = 160;

/**
 * Returns ~160 characters of English text centered on the first
 * case-insensitive match, with "..." marking either trimmed end. Falls back
 * to the leading text when the match is not a literal substring (e.g. the
 * search index matched a stemmed form).
 */
export function buildEnglishSnippet(
  englishText: string,
  queryText: string,
): string {
  if (englishText.length <= ENGLISH_SNIPPET_LENGTH) return englishText;
  const needle = queryText.trim().toLowerCase();
  const matchIndex = needle.length > 0
    ? englishText.toLowerCase().indexOf(needle)
    : -1;
  const anchor = matchIndex >= 0
    ? matchIndex + Math.floor(needle.length / 2)
    : 0;
  let start = Math.max(0, anchor - Math.floor(ENGLISH_SNIPPET_LENGTH / 2));
  let end = Math.min(englishText.length, start + ENGLISH_SNIPPET_LENGTH);
  start = Math.max(0, end - ENGLISH_SNIPPET_LENGTH);
  let snippet = englishText.slice(start, end);
  if (start > 0) snippet = `...${snippet}`;
  if (end < englishText.length) snippet = `${snippet}...`;
  return snippet;
}

/**
 * Public: search cached provider English text only (no AI, no generation).
 * Read-only and rate-safe: the limit is bounded 1..25 and blank text
 * returns no rows without touching the index. No authentication: reading
 * cached public content works signed out, matching the reader contract.
 */
export const searchEnglish = query({
  args: {
    text: v.string(),
    collectionSlug: v.optional(v.string()),
    limit: v.optional(v.number()),
  },
  handler: async (ctx, args): Promise<EnglishSearchResult[]> => {
    const queryText = args.text.trim();
    if (queryText.length === 0) return [];
    const requested = args.limit ?? 10;
    const limit = Number.isFinite(requested)
      ? Math.max(1, Math.min(25, Math.floor(requested)))
      : 10;
    const rows = await ctx.db
      .query("hadiths")
      .withSearchIndex("search_english", (q) => {
        const search = q.search("englishText", queryText);
        return args.collectionSlug
          ? search.eq("collectionSlug", args.collectionSlug)
          : search;
      })
      .take(limit);
    return rows.map((row) => ({
      hadithId: row._id,
      // canonicalId is optional only while the F1 backfill crosses existing
      // deployments; derive it so pre-backfill rows stay searchable.
      canonicalId: row.canonicalId ??
        canonicalHadithIdentity({
          provider: row.provider,
          collectionSlug: row.collectionSlug,
          providerHadithId: row.providerHadithId,
        }).canonicalId,
      collectionSlug: row.collectionSlug,
      providerHadithId: row.providerHadithId,
      referenceDisplay: row.referenceDisplay,
      snippet: buildEnglishSnippet(row.englishText ?? "", queryText),
    }));
  },
});

/**
 * Public: resolve a canonical hadith link
 * (`/hadith/{collectionSlug}/{providerHadithId}`) to the current cached
 * content revision for the web fallback and native link routing.
 *
 * No user identity is involved and no private reading position is exposed:
 * this mirrors the F1 public daily-selection precedent. Text is returned
 * only when the source's license record is verified for display; otherwise
 * the page shows identity, source, authenticity scope, and app actions only.
 * AI is never generated here — only already-cached live translations are
 * read. A malformed, stale, or unsupported-locale link degrades to a safe
 * fallback; it never errors the page.
 */
export const canonicalLinkTranslationValidator = v.object({
  language: v.string(),
  content: v.string(),
  sourceKind: v.union(
    v.literal("official"),
    v.literal("community"),
    v.literal("gemini_ai"),
  ),
  sourceLabel: v.string(),
  isRTL: v.boolean(),
});

export type CanonicalLinkTranslation = {
  language: string;
  content: string;
  sourceKind: "official" | "community" | "gemini_ai";
  sourceLabel: string;
  isRTL: boolean;
};

export const canonicalLinkResultValidator = v.union(
  v.object({
    status: v.literal("not_found"),
    route: v.union(
      v.object({
        collectionSlug: v.string(),
        providerHadithId: v.string(),
      }),
      v.null(),
    ),
  }),
  v.object({
    status: v.literal("resolved"),
    canonicalId: v.string(),
    readerTarget: providerReaderTargetValidator,
    collectionSlug: v.string(),
    collectionName: v.string(),
    providerHadithId: v.string(),
    referenceDisplay: v.string(),
    narrator: v.optional(v.string()),
    // R5 canonical targets: lets contents navigation land in the right
    // volume and chapter without re-resolving the hadith.
    volumeId: v.optional(v.string()),
    chapterId: v.optional(v.string()),
    chapterName: v.optional(v.string()),
    sourceName: v.string(),
    sourceUrl: v.string(),
    authenticity: authenticityClaimValidator,
    license: licenseTermsValidator,
    contentVersion: v.number(),
    // The requested position parameter validated at the boundary. F3 always
    // lands at the hadith start; R2 consumes this for exact restoration.
    positionVersion: v.optional(v.number()),
    text: v.union(
      v.object({
        visible: v.literal(false),
        translationRequested: v.boolean(),
      }),
      v.object({
        visible: v.literal(true),
        arabicText: v.string(),
        providerEnglish: v.optional(v.string()),
        translation: v.optional(canonicalLinkTranslationValidator),
        // True when the requested locale had no exact match and a base
        // language or provider English text is shown instead. The page
        // labels this fallback explicitly; it is never silent.
        translationFallback: v.boolean(),
        translationRequested: v.boolean(),
      }),
    ),
  }),
);

export type CanonicalLinkResult = {
  status: "resolved";
  canonicalId: string;
  readerTarget: ReturnType<typeof providerReaderTarget>;
  collectionSlug: string;
  collectionName: string;
  providerHadithId: string;
  referenceDisplay: string;
  narrator?: string;
  volumeId?: string;
  chapterId?: string;
  chapterName?: string;
  sourceName: string;
  sourceUrl: string;
  authenticity: AuthenticityClaim;
  license: {
    kind: "unverified";
  } | {
    kind: "verified";
    licenseName: string;
    licenseUrl: string;
    permitsDisplay: boolean;
    permitsRedistribution: boolean;
    permitsOfflineDistribution: boolean;
    verifiedAt: number;
  };
  contentVersion: number;
  positionVersion?: number;
  text:
    | { visible: false; translationRequested: boolean }
    | {
        visible: true;
        arabicText: string;
        providerEnglish?: string;
        translation?: CanonicalLinkTranslation;
        translationFallback: boolean;
        translationRequested: boolean;
      };
} | {
  status: "not_found";
  route: { collectionSlug: string; providerHadithId: string } | null;
};

const PROVIDER_FALLBACK_ORDER: Array<
  "sunnah_now" | "sunnah_com" | "local_dump"
> = ["sunnah_now", "sunnah_com", "local_dump"];

export const resolveCanonicalLink = query({
  args: {
    collectionSlug: v.string(),
    providerHadithId: v.string(),
    provider: v.optional(providerValidator),
    locale: v.optional(v.string()),
    pos: v.optional(v.string()),
  },
  handler: async (ctx, args): Promise<CanonicalLinkResult> => {
    const route = parseCanonicalHadithPath(
      `/hadith/${args.collectionSlug}/${args.providerHadithId}`,
    );
    if (!route) {
      return { status: "not_found", route: null };
    }

    const locale = canonicalLocaleParam(args.locale);
    const positionVersion = canonicalPositionParam(args.pos) ?? undefined;

    let hadith: Doc<"hadiths"> | null = null;
    for (const provider of args.provider ? [args.provider] : PROVIDER_FALLBACK_ORDER) {
      const candidate = await ctx.db
        .query("hadiths")
        .withIndex("by_provider_ref", (q) =>
          q
            .eq("provider", provider)
            .eq("collectionSlug", route.collectionSlug)
            .eq("providerHadithId", route.providerHadithId),
        )
        .unique();
      // Publisher Saved anchors are reached through the authorized content manifest.
      if (candidate?.provider === "local_dump" && candidate.collectionSlug === "hadeethenc-pilot" &&
        candidate.arabicText === "" && !isLocalContentBackend(process.env.CONVEX_CLOUD_URL)) continue;
      if (candidate) {
        hadith = candidate;
        break;
      }
    }
    if (!hadith) {
      return { status: "not_found", route };
    }

    const license = hadith.licenseRecordId
      ? await ctx.db.get(hadith.licenseRecordId)
      : undefined;
    const terms = license?.terms ?? { kind: "unverified" as const };
    const displayPermitted =
      terms.kind === "verified" && terms.permitsDisplay === true;

    const identity = canonicalHadithIdentity({
      provider: hadith.provider,
      collectionSlug: hadith.collectionSlug,
      providerHadithId: hadith.providerHadithId,
    });

    if (!displayPermitted) {
      return {
        status: "resolved",
        canonicalId: identity.canonicalId,
        readerTarget: providerReaderTarget(hadith),
        collectionSlug: hadith.collectionSlug,
        collectionName: hadith.collectionName,
        providerHadithId: hadith.providerHadithId,
        referenceDisplay: hadith.referenceDisplay,
        narrator: hadith.narrator,
        volumeId: hadith.volumeId,
        chapterId: hadith.chapterId,
        chapterName: hadith.chapterName,
        sourceName: license?.sourceName ?? hadith.authenticity?.sourceName ?? "",
        sourceUrl: license?.sourceUrl ?? hadith.authenticity?.sourceUrl ?? "",
        authenticity: cachedPassageAuthenticity(hadith),
        license: terms,
        contentVersion: hadith.sourceUpdatedAt ?? hadith.createdAt,
        positionVersion,
        text: {
          visible: false,
          translationRequested: locale.requested && locale.locale !== null,
        },
      };
    }

    const translation = locale.requested && locale.locale !== null
      ? await resolveLiveTranslation(ctx, hadith._id, locale.locale)
      : null;

    return {
      status: "resolved",
      canonicalId: identity.canonicalId,
      readerTarget: providerReaderTarget(hadith),
      collectionSlug: hadith.collectionSlug,
      collectionName: hadith.collectionName,
      providerHadithId: hadith.providerHadithId,
      referenceDisplay: hadith.referenceDisplay,
      narrator: hadith.narrator,
      volumeId: hadith.volumeId,
      chapterId: hadith.chapterId,
      chapterName: hadith.chapterName,
      sourceName: license?.sourceName ?? hadith.authenticity?.sourceName ?? "",
      sourceUrl: license?.sourceUrl ?? hadith.authenticity?.sourceUrl ?? "",
      authenticity: cachedPassageAuthenticity(hadith),
      license: terms,
      contentVersion: hadith.sourceUpdatedAt ?? hadith.createdAt,
      positionVersion,
      text: {
        visible: true,
        arabicText: hadith.arabicText,
        providerEnglish: hadith.englishText,
        translation: translation?.translation,
        translationFallback: translation?.fallback ?? false,
        translationRequested: locale.requested && locale.locale !== null,
      },
    };
  },
});

/**
 * Reads only already-live cached translations for the requested language,
 * falling back to the base language first, then provider English. Never
 * generates anything: a web page load must not spend a user's quota or
 * provider spend. The `fallback` flag labels a non-exact language match.
 */
async function resolveLiveTranslation(
  ctx: QueryCtx,
  hadithId: Id<"hadiths">,
  requestedLocale: string,
): Promise<{
  translation?: CanonicalLinkTranslation;
  fallback: boolean;
}> {
  for (const language of translationFallbackChain(requestedLocale)) {
    const row = await ctx.db
      .query("translations")
      .withIndex("by_hadith_language_default", (q) =>
        q
          .eq("hadithId", hadithId)
          .eq("language", language)
          .eq("isDefault", true),
      )
      .first();
    if (row && await publicTranslationAvailable(ctx, row)) {
      return {
        translation: {
          language: row.language,
          content: row.content,
          sourceKind: row.source,
          sourceLabel: row.sourceLabel,
          isRTL: isRTLLocale(row.language),
        },
        fallback: row.language !== requestedLocale,
      };
    }
  }
  return { fallback: true };
}

/**
 * Exact locale, base language, then nothing — provider English is the
 * renderer's own labeled fallback, not a translation row.
 */
function translationFallbackChain(requestedLocale: string): string[] {
  const chain = [requestedLocale];
  const base = requestedLocale.split("-")[0];
  if (base !== requestedLocale) chain.push(base);
  return chain;
}

type QueryCtx = import("./_generated/server").QueryCtx;
