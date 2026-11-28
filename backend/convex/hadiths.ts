import { internalMutation, internalQuery, query } from "./_generated/server";
import { v } from "convex/values";
import { legacyReaderAuthenticity } from "./lib/legacyReaderAuthenticity";
import { createInternalHadithId } from "./lib/sunnahNow";

const provider = v.union(
  v.literal("sunnah_now"),
  v.literal("sunnah_com"),
  v.literal("local_dump"),
);
const authenticityGrade = v.union(
  v.literal("sahih"),
  v.literal("hasan"),
  v.literal("daif"),
  v.literal("mawdu"),
  v.literal("mixed"),
  v.literal("unknown"),
);

export const hadithInput = v.object({
  provider,
  providerHadithId: v.string(),
  collectionSlug: v.string(),
  bookId: v.optional(v.string()),
  chapterId: v.optional(v.string()),
  volumeId: v.optional(v.string()),
  arabicText: v.string(),
  englishText: v.optional(v.string()),
  narrator: v.optional(v.string()),
  referenceDisplay: v.string(),
  collectionName: v.string(),
  bookName: v.optional(v.string()),
  chapterName: v.optional(v.string()),
  authenticityGrade: v.optional(authenticityGrade),
  authenticityAppliesTo: v.union(
    v.literal("hadith"),
    v.literal("collection"),
    v.literal("none"),
  ),
  authenticitySource: v.optional(v.string()),
  authenticityConfidence: v.union(
    v.literal("source_provided"),
    v.literal("manual_mapping"),
    v.literal("unavailable"),
  ),
  sourceUpdatedAt: v.optional(v.number()),
});

export type HadithDocument = {
  _id: string;
  provider: string;
  providerHadithId: string;
  collectionSlug: string;
  volumeId?: string;
  chapterId?: string;
  arabicText: string;
  englishText?: string;
  narrator?: string;
  referenceDisplay: string;
  collectionName: string;
  bookName?: string;
  chapterName?: string;
};

/**
 * Internal: upsert a page of provider hadiths into the cache.
 * Called by the sunnah_now data actions after a provider fetch.
 */
export const upsertPage = internalMutation({
  args: { items: v.array(hadithInput) },
  handler: async (ctx, args) => {
    const now = Date.now();
    const ids = [];
    for (const item of args.items) {
      const existing = await ctx.db
        .query("hadiths")
        .withIndex("by_provider_ref", (q) =>
          q
            .eq("provider", item.provider)
            .eq("collectionSlug", item.collectionSlug)
            .eq("providerHadithId", item.providerHadithId),
        )
        .unique();

      if (existing) {
        await ctx.db.patch(existing._id, {
          ...item,
          sourceUpdatedAt: item.sourceUpdatedAt ?? now,
        });
        ids.push(existing._id);
      } else {
        ids.push(
          await ctx.db.insert("hadiths", {
            ...item,
            createdAt: now,
            sourceUpdatedAt: item.sourceUpdatedAt ?? now,
          }),
        );
      }
    }
    return ids;
  },
});

/** Internal: resolve a cached hadith by its stable internal id
 * (`provider:collectionSlug:providerHadithId`). */
export const getByProviderRef = internalQuery({
  args: {
    provider,
    collectionSlug: v.string(),
    providerHadithId: v.string(),
  },
  handler: async (ctx, args) =>
    await ctx.db
      .query("hadiths")
      .withIndex("by_provider_ref", (q) =>
        q
          .eq("provider", args.provider)
          .eq("collectionSlug", args.collectionSlug)
          .eq("providerHadithId", args.providerHadithId),
      )
      .unique(),
});

/**
 * Internal: every cached hadith of one volume, in canonical hadith-number
 * order. The reader action uses the count to decide whether the volume is
 * fully cached before serving pages without a provider call.
 */
export const listByVolume = internalQuery({
  args: {
    provider,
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
    return items.sort(
      (left, right) =>
        Number(left.providerHadithId) - Number(right.providerHadithId),
    );
  },
});

/**
 * Internal: every cached hadith of one collection, ordered by hadith number.
 * Powers the deterministic daily hadith pick.
 */
export const listByCollection = internalQuery({
  args: { provider, collectionSlug: v.string() },
  handler: async (ctx, args) => {
    const items = await ctx.db
      .query("hadiths")
      .withIndex("by_collection", (q) =>
        q
          .eq("provider", args.provider)
          .eq("collectionSlug", args.collectionSlug),
      )
      .collect();
    return items.sort(
      (left, right) =>
        Number(left.providerHadithId) - Number(right.providerHadithId),
    );
  },
});

/** Public: full-text search over cached English text + live translations. */
export const search = query({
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

    if (sourceResults.length >= limit || !args.language) return sourceResults;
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

    const translatedHadiths = [];
    for (const translation of translationResults) {
      const hadith = await ctx.db.get(translation.hadithId);
      if (
        hadith &&
        (!args.collectionSlug || hadith.collectionSlug === args.collectionSlug)
      ) {
        translatedHadiths.push(hadith);
      }
    }
    return [...sourceResults, ...translatedHadiths].slice(0, limit);
  },
});

const CANONICAL_PROVIDERS = ["sunnah_now", "sunnah_com", "local_dump"] as const;
const COLLECTION_SLUG = /^[a-z][a-z0-9-]{1,31}$/;
const PROVIDER_HADITH_ID = /^[1-9][0-9]{0,11}(\.[0-9]{1,12})*$/;
const POSITION_VERSION = /^v[0-9]{1,12}$/;
const LANGUAGE_TAG = /^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$/;

export const resolveCanonicalLink = query({
  args: {
    collectionSlug: v.string(),
    providerHadithId: v.string(),
    locale: v.optional(v.string()),
    pos: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const { collectionSlug, providerHadithId } = args;
    if (!COLLECTION_SLUG.test(collectionSlug) || !PROVIDER_HADITH_ID.test(providerHadithId)) {
      return { status: "not_found", route: null } as const;
    }

    for (const provider of CANONICAL_PROVIDERS) {
      const hadith = await ctx.db
        .query("hadiths")
        .withIndex("by_provider_ref", q => q
          .eq("provider", provider)
          .eq("collectionSlug", collectionSlug)
          .eq("providerHadithId", providerHadithId))
        .unique();
      if (!hadith) continue;

      const authenticity = legacyReaderAuthenticity(hadith);
      const locale = args.locale?.trim().replaceAll("_", "-") ?? "";
      const position = args.pos ?? "";
      return {
        status: "resolved",
        canonicalId: createInternalHadithId(provider, collectionSlug, providerHadithId),
        collectionSlug,
        collectionName: hadith.collectionName,
        providerHadithId,
        referenceDisplay: hadith.referenceDisplay,
        volumeId: hadith.volumeId,
        chapterId: hadith.chapterId,
        sourceName: authenticity.sourceName,
        sourceUrl: authenticity.sourceUrl,
        authenticity,
        license: { kind: "unverified" },
        contentVersion: hadith.sourceUpdatedAt ?? hadith.createdAt,
        positionVersion: POSITION_VERSION.test(position) ? Number(position.slice(1)) : undefined,
        text: {
          visible: false,
          translationRequested: locale.length <= 35 &&
            locale.split("-").length <= 8 && LANGUAGE_TAG.test(locale),
        },
      } as const;
    }

    return { status: "not_found", route: { collectionSlug, providerHadithId } } as const;
  },
});
