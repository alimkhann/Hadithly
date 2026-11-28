import { internal } from "./_generated/api";
import { internalMutation, query } from "./_generated/server";
import { v } from "convex/values";
import { DEFAULT_COLLECTION_ORDER } from "./lib/sunnahNow";

const OUTLINE_REFRESH_COOLDOWN_MS = 60 * 60 * 1000;

export const upsertCollection = internalMutation({
  args: {
    slug: v.string(),
    collection: v.string(),
    name: v.string(),
  },
  handler: async (ctx, args) => {
    const existing = await ctx.db
      .query("collections")
      .withIndex("by_slug", (q) => q.eq("slug", args.slug))
      .unique();
    const sortOrder = DEFAULT_COLLECTION_ORDER.indexOf(
      args.slug as (typeof DEFAULT_COLLECTION_ORDER)[number],
    );
    if (existing) {
      await ctx.db.patch(existing._id, {
        collection: args.collection,
        name: args.name,
        sortOrder: sortOrder >= 0 ? sortOrder : existing.sortOrder,
      });
      return existing._id;
    }
    return await ctx.db.insert("collections", {
      ...args,
      sortOrder: sortOrder >= 0 ? sortOrder : undefined,
    });
  },
});

/** Public: cached collections in canonical reading order. */
export const list = query({
  args: {},
  handler: async (ctx) => {
    const rows = await ctx.db.query("collections").collect();
    return rows.sort((a, b) => (a.sortOrder ?? 999) - (b.sortOrder ?? 999));
  },
});

export const upsertOutline = internalMutation({
  args: {
    collectionSlug: v.string(),
    volumes: v.array(
      v.object({
        volumeId: v.string(),
        title: v.string(),
        firstChapterTitle: v.optional(v.string()),
        firstChapterArabicTitle: v.optional(v.string()),
        hadithCount: v.number(),
      }),
    ),
    previousIndexedAt: v.optional(v.number()),
    seedIndexedAt: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const now = Date.now();
    const existing = await ctx.db
      .query("collectionOutlines")
      .withIndex("by_collection_slug", (q) =>
        q.eq("collectionSlug", args.collectionSlug),
      )
      .unique();
    if (args.seedIndexedAt !== undefined) {
      if (existing) return existing._id;
      const volumesValid = args.volumes.length > 0 &&
        new Set(args.volumes.map(volume => volume.volumeId)).size === args.volumes.length &&
        args.volumes.every(volume =>
          volume.volumeId.length > 0 && Number.isSafeInteger(volume.hadithCount) && volume.hadithCount > 0
        );
      if (
        args.previousIndexedAt !== undefined ||
        !DEFAULT_COLLECTION_ORDER.some(slug => slug === args.collectionSlug) ||
        !Number.isSafeInteger(args.seedIndexedAt) ||
        args.seedIndexedAt <= 0 || args.seedIndexedAt > now ||
        !volumesValid
      ) {
        throw new Error("Invalid cached outline seed");
      }
    }
    if (args.previousIndexedAt !== undefined && existing?.indexedAt !== args.previousIndexedAt) {
      return existing?._id ?? null;
    }
    if (existing) {
      await ctx.db.patch(existing._id, {
        volumes: args.volumes,
        indexedAt: now,
      });
      return existing._id;
    }
    return await ctx.db.insert("collectionOutlines", {
      collectionSlug: args.collectionSlug,
      volumes: args.volumes,
      indexedAt: args.seedIndexedAt ?? now,
    });
  },
});

export const scheduleOutlineRefresh = internalMutation({
  args: { collectionSlug: v.string(), previousIndexedAt: v.number() },
  handler: async (ctx, args): Promise<void> => {
    const { collectionSlug } = args;
    if (!DEFAULT_COLLECTION_ORDER.some((slug) => slug === collectionSlug)) return;

    const previous = await ctx.db
      .query("collectionOutlineRefreshes")
      .withIndex("by_collection", (q) => q.eq("collectionSlug", collectionSlug))
      .unique();
    const now = Date.now();
    if (previous) {
      if (now < previous.retryAfter) return;
      const job = await ctx.db.system.get(previous.jobId);
      if (job?.state.kind === "pending" || job?.state.kind === "inProgress") return;
    }

    const jobId = await ctx.scheduler.runAfter(
      0, internal.actions.hadithData.refreshCachedOutline, args,
    );
    const fields = { collectionSlug, jobId, retryAfter: now + OUTLINE_REFRESH_COOLDOWN_MS };
    if (previous) await ctx.db.replace(previous._id, fields);
    else await ctx.db.insert("collectionOutlineRefreshes", fields);
  },
});

/** Public: cached volume outline for a collection. */
export const getOutline = query({
  args: { collectionSlug: v.string() },
  handler: async (ctx, args) =>
    await ctx.db
      .query("collectionOutlines")
      .withIndex("by_collection_slug", (q) =>
        q.eq("collectionSlug", args.collectionSlug),
      )
      .unique(),
});
