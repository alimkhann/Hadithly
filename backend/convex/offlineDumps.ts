import { internalMutation, internalQuery, query } from "./_generated/server";
import { v } from "convex/values";
import type { Doc } from "./_generated/dataModel";
import { findBaseManifest, listBaseManifests } from "./lib/offlineManifestQueries";
import type { OfflineManifestView } from "./lib/offlineManifestContract";
import {
  developmentContentManifest, developmentContentManifestValidator, findDevelopmentReference, isDevelopmentReference, isLocalContentBackend,
} from "./lib/developmentContent";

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

export const getDevelopmentContentManifest = query({
  args: {},
  returns: v.union(v.null(), developmentContentManifestValidator),
  handler: async (ctx) => {
    const backend = process.env.CONVEX_CLOUD_URL;
    const input = process.env.HADITHLY_DEVELOPMENT_CONTENT;
    if (!isLocalContentBackend(backend) || input === "withdrawn") return null;
    const manifest = developmentContentManifest(backend, input, process.env.HADITHLY_CONTENT_ARTIFACT_ORIGIN);
    if (!manifest) throw new Error("Local content manifest unavailable");
    if (manifest.index) return manifest;
    const chunks = await Promise.all(manifest.chunks.map(async chunk => {
      const ref = await findDevelopmentReference(ctx, manifest.collectionSlug, chunk.number);
      if (!ref || ref.canonicalId !== chunk.canonicalId) throw new Error("Local content reference unavailable");
      return { ...chunk, savedHadithId: ref._id };
    }));
    return { ...manifest, chunks };
  },
});

export const prepareDevelopmentContentReferences = internalMutation({
  args: { entries: v.optional(v.array(v.object({ number: v.string(), canonicalId: v.string() }))) },
  returns: v.array(v.id("hadiths")),
  handler: async (ctx, { entries }) => {
    const backend = process.env.CONVEX_CLOUD_URL;
    if (!isLocalContentBackend(backend)) throw new Error("Local content references unavailable");
    const manifest = developmentContentManifest(backend, process.env.HADITHLY_DEVELOPMENT_CONTENT,
      process.env.HADITHLY_CONTENT_ARTIFACT_ORIGIN);
    const requested = entries ?? manifest?.chunks;
    if (!requested || requested.length === 0 || requested.length > 128 ||
      new Set(requested.map(entry => entry.number)).size !== requested.length ||
      !requested.every(entry => isDevelopmentReference(entry.number, entry.canonicalId))) {
      throw new Error("Invalid local content references");
    }
    return await Promise.all(requested.map(async entry => {
      const current = await findDevelopmentReference(ctx, "hadeethenc-pilot", entry.number);
      if (current) {
        if (current.canonicalId !== entry.canonicalId) throw new Error("Local content identity has changed");
        return current._id;
      }
      return await ctx.db.insert("hadiths", {
        provider: "local_dump", canonicalId: entry.canonicalId, providerHadithId: entry.number,
        collectionSlug: "hadeethenc-pilot", collectionName: manifest?.collectionName ?? "HadeethEnc · Curated encyclopedia",
        volumeId: "1", referenceDisplay: `HadeethEnc.com #${entry.number}`,
        arabicText: "", createdAt: Date.now(),
      });
    }));
  },
});

/**
 * O1 offline manifests. All reads are public and identity-free (cached
 * collection content works signed out, matching the reader contract).
 * Generation lives in `actions/offlineDumps.ts` and writes the v1 rows here.
 */

export const getLicenseBySourceKey = internalQuery({
  args: { sourceKey: v.string() },
  handler: async (ctx, args) =>
    await ctx.db
      .query("licenseRecords")
      .withIndex("by_source_key", (q) => q.eq("sourceKey", args.sourceKey))
      .unique(),
});

/**
 * Records the verified Sunnah.now offline assessment. Evidence (checked
 * 2026-09-18): the provider's invite email and https://docs.sunnah.now
 * license section state the project is MIT-licensed and "free to use
 * locally"; the database README
 * (https://github.com/sunnah-now/database) states its files "can also be
 * used for offline use cases" and ships versioned release dumps.
 * Caveat: the data repo carries no SPDX LICENSE file
 * (GitHub `license: null`), so general redistribution is NOT granted —
 * permitsRedistribution stays false. E3 owns the production-grade license
 * confirmation; a later verified record is never overwritten here.
 */
export const recordSunnahNowLicense = internalMutation({
  args: {},
  handler: async (ctx) => {
    const now = Date.now();
    const existing = await ctx.db
      .query("licenseRecords")
      .withIndex("by_source_key", (q) => q.eq("sourceKey", "sunnah_now"))
      .unique();
    if (existing) {
      if (existing.terms.kind === "verified") return existing._id;
      await ctx.db.patch(existing._id, {
        terms: {
          kind: "verified",
          licenseName: "Sunnah.now early-access data grant",
          licenseUrl: "https://github.com/sunnah-now/database",
          permitsDisplay: true,
          permitsRedistribution: false,
          permitsOfflineDistribution: true,
          verifiedAt: now,
        },
        updatedAt: now,
      });
      return existing._id;
    }
    return await ctx.db.insert("licenseRecords", {
      sourceKey: "sunnah_now",
      sourceName: "Sunnah.now",
      sourceUrl: "https://sunnah.now",
      terms: {
        kind: "verified",
        licenseName: "Sunnah.now early-access data grant",
        licenseUrl: "https://github.com/sunnah-now/database",
        permitsDisplay: true,
        permitsRedistribution: false,
        permitsOfflineDistribution: true,
        verifiedAt: now,
      },
      createdAt: now,
      updatedAt: now,
    });
  },
});

/** Version 1 packs cannot retain translation-specific attribution and rights. */
export const listLiveDefaultsForLanguage = internalQuery({
  args: { language: v.string() },
  handler: async (): Promise<Array<{ translation: Doc<"translations">; hadith: Doc<"hadiths"> }>> => [],
});

/**
 * Internal: idempotent artifact upsert. The generation action computes the
 * content version BEFORE storing bytes and calls this first; a matching
 * row means the bytes already exist and no new blob is stored.
 */
export const upsertArtifact = internalMutation({
  args: {
    kind: v.union(v.literal("base"), v.literal("pack")),
    collectionSlug: v.string(),
    locale: v.optional(v.string()),
    schemaVersion: v.number(),
    contentVersion: v.string(),
    baseContentVersion: v.optional(v.string()),
    storageId: v.id("_storage"),
    sha256: v.string(),
    byteSize: v.number(),
    minAppVersion: v.string(),
    generatedAt: v.number(),
    licenseRecordId: v.id("licenseRecords"),
    compatiblePacks: v.array(v.string()),
  },
  handler: async (ctx, args) => {
    const now = Date.now();
    const candidates = await ctx.db
      .query("offlineArtifacts")
      .withIndex("by_kind_collection", (q) =>
        q.eq("kind", args.kind).eq("collectionSlug", args.collectionSlug),
      )
      .collect();
    const existing = candidates.find(
      (row) =>
        (row.locale ?? undefined) === (args.locale ?? undefined) &&
        row.contentVersion === args.contentVersion,
    );
    if (existing) return existing._id;
    return await ctx.db.insert("offlineArtifacts", {
      ...args,
      createdAt: now,
      updatedAt: now,
    });
  },
});

export const latestArtifact = internalQuery({
  args: {
    kind: v.union(v.literal("base"), v.literal("pack")),
    collectionSlug: v.string(),
    locale: v.optional(v.string()),
  },
  handler: async (ctx, args) => {
    const rows = await ctx.db
      .query("offlineArtifacts")
      .withIndex("by_kind_collection", (q) =>
        q.eq("kind", args.kind).eq("collectionSlug", args.collectionSlug),
      )
      .collect();
    const scoped = rows.filter(
      (row) => (row.locale ?? undefined) === (args.locale ?? undefined),
    );
    scoped.sort((left, right) => right.generatedAt - left.generatedAt);
    return scoped[0] ?? null;
  },
});
