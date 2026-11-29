import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import type { QueryCtx } from "./_generated/server";
import { internalMutation, internalQuery } from "./_generated/server";
import {
  assertContentRelease,
  authorizedReleaseManifest,
  contentReleaseInput,
  contentReleaseManifest,
  contentReleaseOrigin,
  isContentReleaseSlug,
  releaseHasGrant,
} from "./lib/contentRelease";
import { canonicalJson } from "./lib/offlineDumps";

function findRelease(ctx: QueryCtx, collectionSlug: string, contentVersion: string) {
  return ctx.db.query("contentReleases").withIndex("by_collection_version", q =>
    q.eq("collectionSlug", collectionSlug).eq("contentVersion", contentVersion),
  ).unique();
}

function findPointer(ctx: QueryCtx, collectionSlug: string) {
  return ctx.db.query("contentReleasePointers").withIndex("by_collection", q =>
    q.eq("collectionSlug", collectionSlug),
  ).unique();
}

type Release = Infer<typeof contentReleaseInput>;

async function releaseLicense(ctx: QueryCtx, release: Release) {
  const grant = await ctx.db.get("contentReleaseGrants", release.grantId);
  if (!grant) return null;
  const license = await ctx.db.get("licenseRecords", grant.licenseId);
  return releaseHasGrant(release, grant, license) ? license : null;
}

export const stage = internalMutation({
  args: { release: contentReleaseInput },
  returns: v.id("contentReleases"),
  handler: async (ctx, { release }) => {
    assertContentRelease(release);
    const existing = await findRelease(ctx, release.collectionSlug, release.contentVersion);
    if (existing) {
      const { _id, _creationTime: _created, publishedAt: _published, withdrawnAt: _withdrawn, ...receipt } = existing;
      if (canonicalJson(receipt) !== canonicalJson(release)) throw new Error("IMMUTABLE_CONTENT_RELEASE");
      return _id;
    }
    if (!await releaseLicense(ctx, release)) throw new Error("CONTENT_RELEASE_GRANT_MISMATCH");
    return await ctx.db.insert("contentReleases", release);
  },
});

export const activate = internalMutation({
  args: { releaseId: v.id("contentReleases"), expectedActiveVersion: v.union(v.string(), v.null()) },
  returns: v.null(),
  handler: async (ctx, { releaseId, expectedActiveVersion }) => {
    const origin = contentReleaseOrigin();
    const release = await ctx.db.get("contentReleases", releaseId);
    if (!origin || !release || release.offlineAccessUntil <= Date.now()) {
      throw new Error("CONTENT_RELEASE_UNAVAILABLE");
    }
    const license = await releaseLicense(ctx, release);
    if (!license || !authorizedReleaseManifest(release, license, origin)) throw new Error("CONTENT_RELEASE_UNAVAILABLE");
    const pointer = await findPointer(ctx, release.collectionSlug);
    if (pointer?.releaseId === releaseId) return null;
    const current = pointer?.releaseId ? await ctx.db.get("contentReleases", pointer.releaseId) : null;
    if ((current?.contentVersion ?? null) !== expectedActiveVersion) throw new Error("CONTENT_POINTER_CHANGED");
    if (pointer) {
      await ctx.db.patch("contentReleasePointers", pointer._id, { releaseId, active: true });
    } else {
      await ctx.db.insert("contentReleasePointers", { collectionSlug: release.collectionSlug, releaseId, active: true });
    }
    if (release.publishedAt === undefined) {
      await ctx.db.patch("contentReleases", releaseId, { publishedAt: Date.now() });
      await ctx.scheduler.runAt(release.offlineAccessUntil, internal.contentReleases.expireActive, { releaseId });
    }
    return null;
  },
});

export const expireActive = internalMutation({
  args: { releaseId: v.id("contentReleases") },
  returns: v.null(),
  handler: async (ctx, { releaseId }) => {
    const release = await ctx.db.get("contentReleases", releaseId);
    if (!release || release.offlineAccessUntil > Date.now()) return null;
    const pointer = await findPointer(ctx, release.collectionSlug);
    if (pointer?.releaseId === releaseId) {
      await ctx.db.patch("contentReleasePointers", pointer._id, { releaseId: undefined, active: false });
    }
    return null;
  },
});

export const withdraw = internalMutation({
  args: { releaseId: v.id("contentReleases") },
  returns: v.null(),
  handler: async (ctx, { releaseId }) => {
    const release = await ctx.db.get("contentReleases", releaseId);
    if (!release || release.withdrawnAt !== undefined) return null;
    const pointer = await findPointer(ctx, release.collectionSlug);
    if (pointer?.releaseId === releaseId) {
      await ctx.db.patch("contentReleasePointers", pointer._id, { releaseId: undefined, active: false });
    }
    await ctx.db.patch("contentReleases", releaseId, { withdrawnAt: Date.now() });
    return null;
  },
});

async function verifyPointer(ctx: QueryCtx, origin: string, releaseId: Id<"contentReleases">) {
  const release = await ctx.db.get("contentReleases", releaseId);
  if (!release) return null;
  const license = await releaseLicense(ctx, release);
  return license ? authorizedReleaseManifest(release, license, origin) : null;
}

export const getManifest = internalQuery({
  args: { collectionSlug: v.string() },
  returns: v.union(v.null(), contentReleaseManifest),
  handler: async (ctx, { collectionSlug }) => {
    const origin = contentReleaseOrigin();
    if (!origin || !isContentReleaseSlug(collectionSlug)) return null;
    const pointer = await findPointer(ctx, collectionSlug);
    return pointer?.releaseId ? await verifyPointer(ctx, origin, pointer.releaseId) : null;
  },
});

const catalogItem = v.object({
  collectionSlug: v.string(), collectionName: v.string(), contentVersion: v.string(),
  passageCount: v.number(), byteSize: v.number(), offlineAccessUntil: v.number(),
  locales: v.array(v.object({ locale: v.string(), version: v.string(), count: v.number() })),
});

export const listCatalog = internalQuery({
  args: { after: v.optional(v.string()) },
  returns: v.object({ items: v.array(catalogItem), next: v.union(v.string(), v.null()) }),
  handler: async (ctx, { after }) => {
    const origin = contentReleaseOrigin();
    if (!origin || after !== undefined && !isContentReleaseSlug(after)) return { items: [], next: null };
    const rows = await ctx.db.query("contentReleasePointers")
      .withIndex("by_active_collection", q => q.eq("active", true).gt("collectionSlug", after ?? "")).take(17);
    const candidates = await Promise.all(rows.slice(0, 16).map(row =>
      row.releaseId ? verifyPointer(ctx, origin, row.releaseId) : null,
    ));
    const items = candidates.flatMap(release => release ? [{
      collectionSlug: release.collectionSlug, collectionName: release.collectionName,
      contentVersion: release.contentVersion, passageCount: release.index.count,
      byteSize: release.byteSize, offlineAccessUntil: release.offlineAccessUntil,
      locales: release.locales,
    }] : []);
    return { items, next: rows.length === 17 ? rows[15].collectionSlug : null };
  },
});
