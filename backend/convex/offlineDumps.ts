import { query } from "./_generated/server";
import { v } from "convex/values";
import { findBaseManifest, listBaseManifests } from "./lib/offlineManifestQueries";
import type { OfflineManifestView } from "./lib/offlineManifestContract";

export const getBaseManifest = query({
  args: { collectionSlug: v.string() },
  handler: (ctx, { collectionSlug }) => findBaseManifest(ctx, collectionSlug),
});

// Version 1 cannot bind translations to their individual grants and attribution.
export const getPackManifest = query({
  args: { collectionSlug: v.string(), locale: v.string() },
  handler: (): null => null,
});

export const getOfflineManifests = query({
  args: { translationLocale: v.optional(v.string()) },
  handler: async (ctx): Promise<{ bases: OfflineManifestView[]; packs: OfflineManifestView[] }> => ({
    bases: await listBaseManifests(ctx),
    packs: [],
  }),
});
