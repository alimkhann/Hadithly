import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import type { MutationCtx, QueryCtx } from "./_generated/server";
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
  maximumProtectedReleaseAccounts,
  type OfflineReleaseAudience,
  offlineReleaseGrantScope,
  protectedAudienceIncludes,
  protectedContentOrigin,
  protectedSavedURL,
  releaseHasGrant,
  savedReferenceReceipt,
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

async function releasePolicy(ctx: QueryCtx, release: Release) {
  const grant = await ctx.db.get("contentReleaseGrants", release.grantId);
  if (!grant || "kind" in grant.scope) return null;
  const { audience } = grant.scope;
  if (audience && !isValidAudience(audience)) return null;
  const license = await ctx.db.get("licenseRecords", grant.licenseId);
  if (!license || !releaseHasGrant(release, grant, license)) return null;
  return { license, audience };
}

// An empty audience index key excludes a cohort from the public and single-account catalog pages.
const cohortVisibility = "";

function isValidAudience(audience: OfflineReleaseAudience): boolean {
  const accounts = audience.kind === "accounts" ? audience.tokenIdentifiers : [audience.tokenIdentifier];
  return accounts.length >= (audience.kind === "accounts" ? 2 : 1) &&
    accounts.length <= maximumProtectedReleaseAccounts && new Set(accounts).size === accounts.length &&
    accounts.every(account => account.trim().length > 0 && account.length <= 512);
}

async function replaceAccountPointers(
  ctx: MutationCtx, collectionSlug: string, selection?: { releaseId: Id<"contentReleases">; tokenIdentifiers: string[] },
) {
  const previous = await ctx.db.query("contentReleaseAccountPointers").withIndex("by_collection", q =>
    q.eq("collectionSlug", collectionSlug),
  ).take(maximumProtectedReleaseAccounts + 1);
  if (previous.length > maximumProtectedReleaseAccounts) throw new Error("INVALID_CONTENT_RELEASE_ACCOUNT_POINTERS");
  await Promise.all(previous.map(row => ctx.db.delete(row._id)));
  if (selection) {
    const { releaseId, tokenIdentifiers } = selection;
    await Promise.all(tokenIdentifiers.map(tokenIdentifier =>
      ctx.db.insert("contentReleaseAccountPointers", { collectionSlug, releaseId, tokenIdentifier }),
    ));
  }
}

async function clearPointerToRelease(ctx: MutationCtx, release: Doc<"contentReleases">) {
  const pointer = await findPointer(ctx, release.collectionSlug);
  if (pointer?.releaseId !== release._id) return;
  if (pointer.visibleTo === cohortVisibility) await replaceAccountPointers(ctx, release.collectionSlug);
  await ctx.db.patch("contentReleasePointers", pointer._id, { releaseId: undefined, active: false, visibleTo: undefined });
}

export const issueProtectedGrant = internalMutation({
  args: { licenseId: v.id("licenseRecords"), scope: offlineReleaseGrantScope },
  returns: v.id("contentReleaseGrants"),
  handler: async (ctx, { licenseId, scope }) => {
    const license = await ctx.db.get("licenseRecords", licenseId);
    const terms = license?.terms;
    const { audience } = scope;
    if (!isContentReleaseSlug(scope.collectionSlug) || !isContentReleaseVersion(scope.contentVersion) ||
      !Number.isSafeInteger(scope.offlineAccessUntil) || scope.offlineAccessUntil <= Date.now() ||
      !audience || !isValidAudience(audience) ||
      terms?.kind !== "verified" || terms.verifiedAt > Date.now() || !terms.permitsDisplay ||
      !terms.permitsOfflineDistribution || !terms.permitsRedistribution) {
      throw new Error("INVALID_PROTECTED_CONTENT_GRANT");
    }
    return ctx.db.insert("contentReleaseGrants", { licenseId, scope });
  },
});

export const renewExpiredProtectedGrant = internalMutation({
  args: {
    releaseId: v.id("contentReleases"),
    expectedGrantId: v.id("contentReleaseGrants"),
    offlineAccessUntil: v.number(),
  },
  returns: v.id("contentReleaseGrants"),
  handler: async (ctx, { releaseId, expectedGrantId, offlineAccessUntil }) => {
    const now = Date.now();
    if (!Number.isSafeInteger(offlineAccessUntil) || offlineAccessUntil <= now ||
      offlineAccessUntil - now > 24 * 60 * 60 * 1000) throw new Error("INVALID_PROTECTED_CONTENT_RENEWAL");
    const release = await ctx.db.get("contentReleases", releaseId);
    const previous = await ctx.db.get("contentReleaseGrants", expectedGrantId);
    if (!release || release.withdrawnAt !== undefined || !previous || "kind" in previous.scope ||
      !previous.scope.audience || !isValidAudience(previous.scope.audience) ||
      previous.scope.offlineAccessUntil > now) throw new Error("PROTECTED_CONTENT_GRANT_NOT_RENEWABLE");

    const license = await ctx.db.get("licenseRecords", previous.licenseId);
    const previousRelease = { ...release, offlineAccessUntil: previous.scope.offlineAccessUntil };
    if (license?.terms.kind !== "verified" || license.terms.verifiedAt > now ||
      !releaseHasGrant(previousRelease, previous, license)) throw new Error("PROTECTED_CONTENT_GRANT_NOT_RENEWABLE");

    if (release.grantId !== expectedGrantId) {
      const current = await releasePolicy(ctx, release);
      if (release.renewedFromGrantId === expectedGrantId && release.offlineAccessUntil === offlineAccessUntil &&
        current?.license._id === previous.licenseId &&
        current.audience && canonicalJson(current.audience) === canonicalJson(previous.scope.audience)) {
        return release.grantId;
      }
      throw new Error("PROTECTED_CONTENT_GRANT_CHANGED");
    }
    if (release.offlineAccessUntil !== previous.scope.offlineAccessUntil) {
      throw new Error("PROTECTED_CONTENT_GRANT_NOT_RENEWABLE");
    }
    await clearPointerToRelease(ctx, release);
    const grantId = await ctx.db.insert("contentReleaseGrants", {
      licenseId: previous.licenseId, scope: { ...previous.scope, offlineAccessUntil },
    });
    await ctx.db.patch("contentReleases", releaseId, {
      grantId, offlineAccessUntil, renewedFromGrantId: expectedGrantId, expiredAt: undefined, publishedAt: undefined,
    });
    return grantId;
  },
});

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
      const { _id, _creationTime: _created, renewedFromGrantId: _renewedFrom, publishedAt: _published, withdrawnAt: _withdrawn,
        expiredAt: _expired, ...receipt } = existing;
      if (canonicalJson(receipt) !== canonicalJson(release)) throw new Error("IMMUTABLE_CONTENT_RELEASE");
      return _id;
    }
    if (!await releasePolicy(ctx, release)) throw new Error("CONTENT_RELEASE_GRANT_MISMATCH");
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
  args: {
    releaseId: v.id("contentReleases"),
    expectedActiveVersion: v.union(v.string(), v.null()),
    expectedGrantId: v.optional(v.id("contentReleaseGrants")),
  },
  returns: v.null(),
  handler: async (ctx, { releaseId, expectedActiveVersion, expectedGrantId }) => {
    const release = await ctx.db.get("contentReleases", releaseId);
    if (!release || release.offlineAccessUntil <= Date.now()) {
      throw new Error("CONTENT_RELEASE_UNAVAILABLE");
    }
    if ((release.renewedFromGrantId !== undefined || expectedGrantId !== undefined) &&
      release.grantId !== expectedGrantId) throw new Error("PROTECTED_CONTENT_GRANT_CHANGED");
    const policy = await releasePolicy(ctx, release);
    const origin = policy?.audience ? protectedContentOrigin() : contentReleaseOrigin();
    if (!policy || !origin || !authorizedReleaseManifest(release, policy.license, origin) ||
      release.savedReferences && !await ctx.storage.getUrl(release.savedReferences.storageId)) {
      throw new Error("CONTENT_RELEASE_UNAVAILABLE");
    }
    const pointer = await findPointer(ctx, release.collectionSlug);
    if (pointer?.releaseId === releaseId) return null;
    const current = pointer?.releaseId ? await ctx.db.get("contentReleases", pointer.releaseId) : null;
    if ((current?.contentVersion ?? null) !== expectedActiveVersion) throw new Error("CONTENT_POINTER_CHANGED");
    const audience = policy.audience;
    const cohort = audience?.kind === "accounts";
    const visibleTo = cohort ? cohortVisibility : audience?.tokenIdentifier;
    if (cohort || pointer?.visibleTo === cohortVisibility) {
      await replaceAccountPointers(ctx, release.collectionSlug,
        cohort ? { releaseId, tokenIdentifiers: audience.tokenIdentifiers } : undefined);
    }
    const selection = { releaseId, active: true, visibleTo };
    if (pointer) {
      await ctx.db.patch("contentReleasePointers", pointer._id, selection);
    } else {
      await ctx.db.insert("contentReleasePointers", { collectionSlug: release.collectionSlug, ...selection });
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
    await clearPointerToRelease(ctx, release);
    return null;
  },
});

export const withdraw = internalMutation({
  args: { releaseId: v.id("contentReleases") },
  returns: v.null(),
  handler: async (ctx, { releaseId }) => {
    const release = await ctx.db.get("contentReleases", releaseId);
    if (!release || release.withdrawnAt !== undefined) return null;
    await clearPointerToRelease(ctx, release);
    await ctx.db.patch("contentReleases", releaseId, { withdrawnAt: Date.now() });
    return null;
  },
});

async function liveRelease(ctx: QueryCtx, collectionSlug: string) {
  if (!isContentReleaseSlug(collectionSlug)) return null;
  const pointer = await findPointer(ctx, collectionSlug);
  if (!pointer?.active || !pointer.releaseId) return null;
  const release = await ctx.db.get("contentReleases", pointer.releaseId);
  if (!release || release.collectionSlug !== collectionSlug ||
    release.publishedAt === undefined || release.withdrawnAt !== undefined ||
    release.expiredAt !== undefined || release.offlineAccessUntil <= Date.now()) {
    return null;
  }
  return release;
}

async function activeRelease(ctx: QueryCtx, collectionSlug: string, contentVersion: string) {
  if (!isContentReleaseVersion(contentVersion)) return null;
  const release = await liveRelease(ctx, collectionSlug);
  return release?.contentVersion === contentVersion ? release : null;
}

export async function activeAuthorizedRelease(ctx: QueryCtx, collectionSlug: string, contentVersion: string) {
  const release = await activeRelease(ctx, collectionSlug, contentVersion);
  const policy = release && await releasePolicy(ctx, release);
  return policy && !policy.audience ? release : null;
}

const protectedAccessArgs = { collectionSlug: v.string(), contentVersion: v.string(), tokenIdentifier: v.string() };
type ProtectedAccess = { collectionSlug: string; contentVersion: string; tokenIdentifier: string };

async function protectedRelease(ctx: QueryCtx, { collectionSlug, contentVersion, tokenIdentifier }: ProtectedAccess) {
  if (!protectedContentOrigin() || !tokenIdentifier) return null;
  const release = await activeRelease(ctx, collectionSlug, contentVersion);
  const policy = release && await releasePolicy(ctx, release);
  return protectedAudienceIncludes(policy?.audience, tokenIdentifier) ? release : null;
}

export const authorizeProtectedArtifact = internalQuery({
  args: protectedAccessArgs,
  returns: v.boolean(),
  handler: async (ctx, args) => Boolean(await protectedRelease(ctx, args)),
});

export const authorizeProtectedArtifactVersion = internalQuery({
  args: { collectionSlug: v.string(), contentVersions: v.array(v.string()), tokenIdentifier: v.string() },
  returns: v.union(v.string(), v.null()),
  handler: async (ctx, { collectionSlug, contentVersions, tokenIdentifier }) => {
    if (!protectedContentOrigin() || !tokenIdentifier || contentVersions.length < 1 || contentVersions.length > 3 ||
      !contentVersions.every(isContentReleaseVersion)) return null;
    const release = await liveRelease(ctx, collectionSlug);
    if (!release || !contentVersions.includes(release.contentVersion)) return null;
    const policy = await releasePolicy(ctx, release);
    return protectedAudienceIncludes(policy?.audience, tokenIdentifier) ? release.contentVersion : null;
  },
});

export const authorizeProtectedSaved = internalQuery({
  args: protectedAccessArgs,
  returns: v.union(v.null(), savedReferenceReceipt),
  handler: async (ctx, args) => (await protectedRelease(ctx, args))?.savedReferences ?? null,
});

type Delivery = {
  publicOrigin: string | null;
  protectedOrigin: string | null;
  identity?: { tokenIdentifier: string; subject: string };
};

async function delivery(ctx: QueryCtx, accountRestricted?: boolean): Promise<Delivery> {
  const protectedOrigin = accountRestricted ? protectedContentOrigin() : null;
  return {
    publicOrigin: contentDeliveryOrigin(),
    protectedOrigin,
    identity: protectedOrigin ? await ctx.auth.getUserIdentity() ?? undefined : undefined,
  };
}

async function readableManifest(ctx: QueryCtx, release: Doc<"contentReleases"> | null, access: Delivery) {
  if (!release || release.publishedAt === undefined || release.offlineAccessUntil <= Date.now()) return null;
  const policy = await releasePolicy(ctx, release);
  if (!policy) return null;
  if (policy.audience && (!access.identity?.subject || !protectedAudienceIncludes(policy.audience, access.identity.tokenIdentifier))) {
    return null;
  }
  const origin = policy.audience ? access.protectedOrigin : access.publicOrigin;
  return origin ? authorizedReleaseManifest(release, policy.license, origin,
    policy.audience ? access.identity?.subject : undefined) : null;
}

async function readManifest(ctx: QueryCtx, collectionSlug: string, access: Delivery) {
  if ((!access.publicOrigin && !access.protectedOrigin) || !isContentReleaseSlug(collectionSlug)) return null;
  const pointer = await findPointer(ctx, collectionSlug);
  if (!pointer?.active || !pointer.releaseId) return null;
  const release = await ctx.db.get("contentReleases", pointer.releaseId);
  const manifest = await readableManifest(ctx, release, access);
  if (!manifest || !release?.savedReferences) return manifest;
  const { storageId, sha256, byteSize } = release.savedReferences;
  const downloadUrl = manifest.restrictedToAccount
    ? protectedSavedURL(release.collectionSlug, release.contentVersion)
    : await ctx.storage.getUrl(storageId);
  return downloadUrl ? { ...manifest, savedReferences: { sha256, byteSize, downloadUrl } } : null;
}

const manifestArgs = { collectionSlug: v.string() };
const manifestResult = v.union(v.null(), contentReleaseManifest);

export const getManifest = internalQuery({
  args: manifestArgs,
  returns: manifestResult,
  handler: (ctx, { collectionSlug }) => readManifest(ctx, collectionSlug, {
    publicOrigin: contentReleaseOrigin(), protectedOrigin: null,
  }),
});

export const getPublishedManifest = query({
  args: { ...manifestArgs, accountRestricted: v.optional(v.boolean()) },
  returns: manifestResult,
  handler: async (ctx, { collectionSlug, accountRestricted }) =>
    readManifest(ctx, collectionSlug, await delivery(ctx, accountRestricted)),
});

const catalogItem = v.object({
  collectionSlug: v.string(), collectionName: v.string(), contentVersion: v.string(),
  passageCount: v.number(), byteSize: v.number(), offlineAccessUntil: v.number(),
  locales: v.array(v.object({ locale: v.string(), version: v.string(), count: v.number() })),
  protectedAccountSubject: v.optional(v.string()),
});
const catalogArgs = { after: v.optional(v.string()) };
const catalogResult = v.object({ items: v.array(catalogItem), next: v.union(v.string(), v.null()) });

async function readCatalog(ctx: QueryCtx, after: string | undefined, access: Delivery) {
  if ((!access.publicOrigin && !access.protectedOrigin) || after !== undefined && !isContentReleaseSlug(after)) {
    return { items: [], next: null };
  }
  const pageForAudience = (visibleTo?: string) => ctx.db.query("contentReleasePointers")
    .withIndex("by_audience_collection", q =>
      q.eq("active", true).eq("visibleTo", visibleTo).gt("collectionSlug", after ?? ""),
    ).take(17);
  const account = access.protectedOrigin ? access.identity?.tokenIdentifier : undefined;
  const [publicRows, accountRows, cohortRows] = await Promise.all([
    access.publicOrigin ? pageForAudience() : [],
    account ? pageForAudience(account) : [],
    account ? ctx.db.query("contentReleaseAccountPointers").withIndex("by_account_collection", q =>
      q.eq("tokenIdentifier", account).gt("collectionSlug", after ?? ""),
    ).take(17) : [],
  ]);
  const rows = [...publicRows, ...accountRows, ...cohortRows].sort((first, second) =>
    first.collectionSlug < second.collectionSlug ? -1 : 1,
  ).slice(0, 17);
  const candidates = await Promise.all(rows.slice(0, 16).map(async row =>
    row.releaseId ? readableManifest(ctx, await ctx.db.get("contentReleases", row.releaseId), access) : null,
  ));
  const items = candidates.flatMap(release => release ? [{
    collectionSlug: release.collectionSlug, collectionName: release.collectionName,
    contentVersion: release.contentVersion, passageCount: release.index.count,
    byteSize: release.byteSize, offlineAccessUntil: release.offlineAccessUntil,
    locales: release.locales,
    ...(release.protectedAccountSubject ? { protectedAccountSubject: release.protectedAccountSubject } : {}),
  }] : []);
  return { items, next: rows.length === 17 ? rows[15].collectionSlug : null };
}

export const listCatalog = internalQuery({
  args: catalogArgs,
  returns: catalogResult,
  handler: (ctx, { after }) => readCatalog(ctx, after, { publicOrigin: contentReleaseOrigin(), protectedOrigin: null }),
});

export const listPublishedCatalog = query({
  args: { ...catalogArgs, accountRestricted: v.optional(v.boolean()) },
  returns: catalogResult,
  handler: async (ctx, { after, accountRestricted }) => readCatalog(ctx, after, await delivery(ctx, accountRestricted)),
});

export const getInstalledAccess = query({
  args: { collectionSlug: v.string(), contentVersion: v.string(), accountRestricted: v.optional(v.boolean()) },
  returns: v.union(v.null(), v.object({
    indexSHA256: v.string(),
    packSHA256: v.string(),
    offlineAccessUntil: v.number(),
  })),
  handler: async (ctx, { collectionSlug, contentVersion, accountRestricted }) => {
    const access = await delivery(ctx, accountRestricted);
    if ((!access.publicOrigin && !access.protectedOrigin) || !isContentReleaseSlug(collectionSlug) ||
      !isContentReleaseVersion(contentVersion)) return null;
    const release = await findRelease(ctx, collectionSlug, contentVersion);
    if (!release || !await readableManifest(ctx, release, access)) return null;
    return {
      indexSHA256: release.index.sha256,
      packSHA256: release.pack.sha256,
      offlineAccessUntil: release.offlineAccessUntil,
    };
  },
});
