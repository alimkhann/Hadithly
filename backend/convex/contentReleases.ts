import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import type { QueryCtx } from "./_generated/server";
import { internalMutation, internalQuery, query } from "./_generated/server";
import {
  assertContentRelease,
  authorizedReleaseManifest,
  contentDeliveryOrigin,
  contentReleaseInput,
  contentReleaseManifest,
  contentReleaseOrigin,
  isContentReleaseSlug,
  isContentReleaseVersion,
  releaseHasGrant,
} from "./lib/contentRelease";
import { canonicalJson } from "./lib/offlineDumps";

function findRelease(ctx: QueryCtx, collectionSlug: string, contentVersion: string) {
  return ctx.db.query("contentReleases").withIndex("by_collection_version", q =>
    q.eq("collectionSlug", collectionSlug).eq("contentVersion", contentVersion),
  ).unique();
}

export function findPointer(ctx: QueryCtx, collectionSlug: string) {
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

export const prepareSavedReferenceUpload = internalMutation({
  args: {},
  returns: v.string(),
  handler: ctx => ctx.storage.generateUploadUrl(),
});

export const stage = internalMutation({
  args: { release: contentReleaseInput },
  returns: v.id("contentReleases"),
  handler: async (ctx, { release }) => {
    assertContentRelease(release);
    const existing = await findRelease(ctx, release.collectionSlug, release.contentVersion);
    if (existing) {
      const { _id, _creationTime: _created, publishedAt: _published, withdrawnAt: _withdrawn,
        expiredAt: _expired, ...receipt } = existing;
      if (canonicalJson(receipt) !== canonicalJson(release)) throw new Error("IMMUTABLE_CONTENT_RELEASE");
      return _id;
    }
    if (!await releaseLicense(ctx, release)) throw new Error("CONTENT_RELEASE_GRANT_MISMATCH");
    if (release.savedReferences) {
      const { storageId, byteSize, sha256 } = release.savedReferences;
      const file = await ctx.db.system.get("_storage", storageId);
      const base64 = btoa(sha256.replace(/[0-9a-f]{2}/g, byte => String.fromCharCode(Number.parseInt(byte, 16))));
      if (!file || file.sha256 !== base64 || file.size !== byteSize ||
        file.contentType !== undefined && file.contentType !== "application/json") {
        throw new Error("CONTENT_SAVED_REFERENCE_MISMATCH");
      }
    }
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
    if (!license || !authorizedReleaseManifest(release, license, origin) ||
      release.savedReferences && !await ctx.storage.getUrl(release.savedReferences.storageId)) {
      throw new Error("CONTENT_RELEASE_UNAVAILABLE");
    }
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
    if (!release || release.expiredAt !== undefined || release.offlineAccessUntil > Date.now()) return null;
    await ctx.db.patch("contentReleases", releaseId, { expiredAt: Date.now() });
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

export async function activeAuthorizedRelease(ctx: QueryCtx, collectionSlug: string, contentVersion: string) {
  if (!isContentReleaseSlug(collectionSlug) || !isContentReleaseVersion(contentVersion)) return null;
  const pointer = await findPointer(ctx, collectionSlug);
  if (!pointer?.active || !pointer.releaseId) return null;
  const release = await ctx.db.get("contentReleases", pointer.releaseId);
  if (!release || release.contentVersion !== contentVersion || release.collectionSlug !== collectionSlug ||
    release.publishedAt === undefined || release.withdrawnAt !== undefined ||
    release.expiredAt !== undefined || release.offlineAccessUntil <= Date.now() || !await releaseLicense(ctx, release)) {
    return null;
  }
  return release;
}

async function verifyPointer(ctx: QueryCtx, origin: string, releaseId: Id<"contentReleases">) {
  const release = await ctx.db.get("contentReleases", releaseId);
  if (!release) return null;
  const license = await releaseLicense(ctx, release);
  return license ? authorizedReleaseManifest(release, license, origin) : null;
}

async function readManifest(ctx: QueryCtx, collectionSlug: string, origin: string | null) {
  if (!origin || !isContentReleaseSlug(collectionSlug)) return null;
  const pointer = await findPointer(ctx, collectionSlug);
  if (!pointer?.releaseId) return null;
  const release = await ctx.db.get("contentReleases", pointer.releaseId);
  if (!release) return null;
  const license = await releaseLicense(ctx, release);
  const manifest = license ? authorizedReleaseManifest(release, license, origin) : null;
  if (!manifest || !release.savedReferences) return manifest;
  const { storageId, sha256, byteSize } = release.savedReferences;
  const downloadUrl = await ctx.storage.getUrl(storageId);
  return downloadUrl ? { ...manifest, savedReferences: { sha256, byteSize, downloadUrl } } : null;
}

const manifestArgs = { collectionSlug: v.string() };
const manifestResult = v.union(v.null(), contentReleaseManifest);

export const getManifest = internalQuery({
  args: manifestArgs,
  returns: manifestResult,
  handler: (ctx, { collectionSlug }) => readManifest(ctx, collectionSlug, contentReleaseOrigin()),
});

export const getPublishedManifest = query({
  args: manifestArgs,
  returns: manifestResult,
  handler: (ctx, { collectionSlug }) => readManifest(ctx, collectionSlug, contentDeliveryOrigin()),
});

const catalogItem = v.object({
  collectionSlug: v.string(), collectionName: v.string(), contentVersion: v.string(),
  passageCount: v.number(), byteSize: v.number(), offlineAccessUntil: v.number(),
  locales: v.array(v.object({ locale: v.string(), version: v.string(), count: v.number() })),
});
const catalogArgs = { after: v.optional(v.string()) };
const catalogResult = v.object({ items: v.array(catalogItem), next: v.union(v.string(), v.null()) });

async function readCatalog(ctx: QueryCtx, after: string | undefined, origin: string | null) {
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
}

export const listCatalog = internalQuery({
  args: catalogArgs,
  returns: catalogResult,
  handler: (ctx, { after }) => readCatalog(ctx, after, contentReleaseOrigin()),
});

export const listPublishedCatalog = query({
  args: catalogArgs,
  returns: catalogResult,
  handler: (ctx, { after }) => readCatalog(ctx, after, contentDeliveryOrigin()),
});

export const getInstalledAccess = query({
  args: { collectionSlug: v.string(), contentVersion: v.string() },
  returns: v.union(v.null(), v.object({
    indexSHA256: v.string(),
    packSHA256: v.string(),
    offlineAccessUntil: v.number(),
  })),
  handler: async (ctx, { collectionSlug, contentVersion }) => {
    if (!contentDeliveryOrigin() || !isContentReleaseSlug(collectionSlug) ||
      !isContentReleaseVersion(contentVersion)) return null;
    const release = await findRelease(ctx, collectionSlug, contentVersion);
    if (!release || release.publishedAt === undefined || release.withdrawnAt !== undefined ||
      release.expiredAt !== undefined || !await releaseLicense(ctx, release)) return null;
    return {
      indexSHA256: release.index.sha256,
      packSHA256: release.pack.sha256,
      offlineAccessUntil: release.offlineAccessUntil,
    };
  },
});
