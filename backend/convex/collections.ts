import { convexToJson } from "convex/values";
import { internal } from "./_generated/api";
import { outlineVolume, prepareOutline, unpackVolumes, volumeMetadata } from "./lib/outlineStorage";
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
    volumes: v.array(outlineVolume),
    previousIndexedAt: v.optional(v.number()),
  },
  handler: async (ctx, args) => {
    const { collectionSlug, volumes, previousIndexedAt } = args;
    const existing = await ctx.db
      .query("collectionOutlines")
      .withIndex("by_collection_slug", (q) => q.eq("collectionSlug", collectionSlug))
      .unique();
    if (previousIndexedAt !== undefined && existing?.indexedAt !== previousIndexedAt) {
      return existing?._id ?? null;
    }

    const now = Date.now();
    const count = await ctx.db.query("collectionCounts").withIndex("by_collection", q => q.eq("collectionSlug", collectionSlug)).unique();
    const summary = { collectionSlug, totalHadiths: volumes.reduce((sum, volume) => sum + volume.hadithCount, 0), indexedAt: now };
    if (count) await ctx.db.patch(count._id, summary);
    else await ctx.db.insert("collectionCounts", summary);
    const fields = await prepareOutline({ collectionSlug, volumes, indexedAt: now });
    if (existing) {
      await ctx.db.replace(existing._id, fields);
      return existing._id;
    }
    return await ctx.db.insert("collectionOutlines", fields);
  },
});

export const scheduleOutlineRefresh = internalMutation({
  args: { collectionSlug: v.string(), previousIndexedAt: v.number() },
  handler: async (ctx, args): Promise<void> => {
    const { collectionSlug } = args;
    if (!DEFAULT_COLLECTION_ORDER.some((slug) => slug === collectionSlug)) return;

    const previous = await ctx.db.query("collectionOutlineRefreshes")
      .withIndex("by_collection", (q) => q.eq("collectionSlug", collectionSlug))
      .unique();
    const now = Date.now();
    if (previous) {
      if (now < previous.retryAfter) return;
      const job = await ctx.db.system.get(previous.jobId);
      if (job?.state.kind === "pending" || job?.state.kind === "inProgress") return;
    }

    const jobId = await ctx.scheduler.runAfter(0, internal.actions.hadithData.refreshCachedOutline, args);
    const fields = { collectionSlug, jobId, retryAfter: now + OUTLINE_REFRESH_COOLDOWN_MS };
    if (previous) await ctx.db.replace(previous._id, fields);
    else await ctx.db.insert("collectionOutlineRefreshes", fields);
  },
});

/** Public: cached volume outline for a collection. */
export const getOutline = query({
  args: { collectionSlug: v.string() },
  handler: async (ctx, args) => {
    const row = await ctx.db.query("collectionOutlines")
      .withIndex("by_collection_slug", q => q.eq("collectionSlug", args.collectionSlug)).unique();
    if (!row) return null;
    const volumes = "packedVolumes" in row ? await unpackVolumes(row.packedVolumes) : row.volumes;
    if ("packedVolumes" in row && JSON.stringify(convexToJson(volumeMetadata(volumes))) !== JSON.stringify(convexToJson(row.volumes))) {
      throw new Error("Invalid packed collection outline metadata");
    }
    return { _id: row._id, _creationTime: row._creationTime, collectionSlug: row.collectionSlug,
      indexedAt: row.indexedAt, volumes };
  },
});
