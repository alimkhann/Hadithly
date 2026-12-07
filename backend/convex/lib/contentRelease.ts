import { v, type Infer } from "convex/values";
import type { Doc } from "../_generated/dataModel";
import { licenseRecordDescriptorValidator } from "./contentLicense";
import { canonicalJson } from "./offlineDumps";

const objectReceipt = v.object({ sha256: v.string(), byteSize: v.number() });
export const savedReferenceReceipt = v.object({
  storageId: v.id("_storage"),
  sha256: v.string(),
  byteSize: v.number(),
});
const membershipReceipt = v.object({ sha256: v.string(), byteSize: v.number(), count: v.number() });
const editionScope = v.object({
  locale: v.string(),
  edition: v.string(),
  version: v.string(),
  snapshotSHA256: v.string(),
  count: v.number(),
});

const offlineReleaseAudience = v.union(
  v.object({ kind: v.literal("account"), tokenIdentifier: v.string() }),
  v.object({ kind: v.literal("accounts"), tokenIdentifiers: v.array(v.string()) }),
);

export const maximumProtectedReleaseAccounts = 16;
export type OfflineReleaseAudience = Infer<typeof offlineReleaseAudience>;

export function protectedAudienceIncludes(audience: OfflineReleaseAudience | undefined, tokenIdentifier: string): boolean {
  if (audience?.kind === "account") return audience.tokenIdentifier === tokenIdentifier;
  return audience?.tokenIdentifiers.includes(tokenIdentifier) === true;
}

export const offlineReleaseGrantScope = v.object({
  collectionSlug: v.string(),
  contentVersion: v.string(),
  indexSHA256: v.string(),
  packSHA256: v.string(),
  offlineAccessUntil: v.number(),
  editions: v.array(editionScope),
  audience: v.optional(offlineReleaseAudience),
});

export const protectedSavedPath = "/content/v2/saved";

export function protectedSavedURL(collectionSlug: string, contentVersion: string): string | null {
  const site = process.env.CONVEX_SITE_URL;
  if (!site || !/^https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)?\.convex\.site$/.test(site)) return null;
  const url = new URL(protectedSavedPath, site);
  url.searchParams.set("collectionSlug", collectionSlug);
  url.searchParams.set("contentVersion", contentVersion);
  return url.href;
}

export const contentReleaseFields = {
  collectionSlug: v.string(),
  collectionName: v.string(),
  contentVersion: v.string(),
  generatedAt: v.number(),
  offlineAccessUntil: v.number(),
  minAppVersion: v.string(),
  pack: objectReceipt,
  index: membershipReceipt,
  savedReferences: v.optional(savedReferenceReceipt),
  editions: v.array(editionScope),
  licenseSourceKey: v.string(),
  grantId: v.id("contentReleaseGrants"),
};

export const contentReleaseInput = v.object(contentReleaseFields);
type ContentReleaseInput = Infer<typeof contentReleaseInput>;

export const contentReleaseManifest = v.object({
  format: v.literal("hadithly-offline-manifest"),
  schemaVersion: v.literal(2),
  kind: v.literal("base"),
  collectionSlug: v.string(),
  collectionName: v.string(),
  contentVersion: v.string(),
  generatedAt: v.number(),
  offlineAccessUntil: v.number(),
  minAppVersion: v.string(),
  byteSize: v.number(),
  sha256: v.string(),
  downloadUrl: v.string(),
  index: v.object({
    sha256: v.string(), byteSize: v.number(), count: v.number(), downloadUrl: v.string(),
  }),
  savedReferences: v.optional(v.object({ sha256: v.string(), byteSize: v.number(), downloadUrl: v.string() })),
  editions: v.array(editionScope),
  locales: v.array(v.object({ locale: v.string(), version: v.string(), count: v.number() })),
  compatiblePacks: v.array(v.string()),
  restrictedToAccount: v.optional(v.literal(true)),
  protectedAccountSubject: v.optional(v.string()),
  license: licenseRecordDescriptorValidator,
});
type ContentReleaseManifest = Infer<typeof contentReleaseManifest>;

const sha256 = /^[0-9a-f]{64}$/;
const collectionSlugPattern = /^[a-z][a-z0-9-]{1,31}$/;
const version = /^[0-9A-Za-z][0-9A-Za-z._-]{0,63}$/;
const locale = /^[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$/;
const positiveInteger = (value: number, max = Number.MAX_SAFE_INTEGER) =>
  Number.isSafeInteger(value) && value > 0 && value <= max;

export const isContentReleaseSlug = (value: string) => collectionSlugPattern.test(value);
export const isContentReleaseVersion = (value: string) => /^od2:[0-9a-f]{64}$/.test(value);

export function assertContentRelease(input: ContentReleaseInput) {
  const count = input.index.count;
  if (!isContentReleaseSlug(input.collectionSlug) || !input.collectionName.trim() || input.collectionName.length > 120 ||
    !isContentReleaseVersion(input.contentVersion) || !version.test(input.minAppVersion) ||
    !input.licenseSourceKey.trim() || input.licenseSourceKey.length > 160 ||
    !positiveInteger(input.generatedAt) || !positiveInteger(input.offlineAccessUntil) ||
    input.offlineAccessUntil <= input.generatedAt ||
    !sha256.test(input.pack.sha256) || !positiveInteger(input.pack.byteSize, 96_000_000) ||
    !sha256.test(input.index.sha256) || !positiveInteger(input.index.byteSize, 2_097_152) ||
    input.savedReferences !== undefined && (!sha256.test(input.savedReferences.sha256) ||
      !positiveInteger(input.savedReferences.byteSize, 300_000)) ||
    !positiveInteger(count, 4096) || input.editions.length > 80 ||
    !input.editions.every(edition => locale.test(edition.locale) && version.test(edition.edition) &&
      version.test(edition.version) && sha256.test(edition.snapshotSHA256) && positiveInteger(edition.count, count)) ||
    new Set(input.editions.map(edition => edition.locale)).size !== input.editions.length ||
    input.editions.find(edition => edition.locale === "ar")?.count !== count) {
    throw new Error("INVALID_CONTENT_RELEASE");
  }
}

export function contentReleaseOrigin(): string | null {
  const configured = process.env.HADITHLY_PUBLISHED_CONTENT_ORIGIN;
  if (!configured) return null;
  try {
    const url = new URL(configured);
    return url.origin === configured && (url.protocol === "https:" ||
      configured === "http://127.0.0.1:8745" &&
      /^http:\/\/(?:localhost|127\.0\.0\.1):\d+$/.test(process.env.CONVEX_CLOUD_URL ?? ""))
      ? configured : null;
  } catch {
    return null;
  }
}

export function contentDeliveryOrigin(): string | null {
  return process.env.HADITHLY_CONTENT_DELIVERY_ENABLED === "true" ? contentReleaseOrigin() : null;
}

export function protectedContentOrigin(): string | null {
  if (process.env.HADITHLY_PROTECTED_CONTENT_ENABLED !== "true") return null;
  const configured = process.env.HADITHLY_PROTECTED_CONTENT_ORIGIN;
  try {
    const url = new URL(configured ?? "");
    return url.protocol === "https:" && url.origin === configured ? url.origin : null;
  } catch {
    return null;
  }
}

function editionScopes(editions: ContentReleaseInput["editions"]) {
  return [...editions].sort((a, b) => a.locale.localeCompare(b.locale, "en"));
}

export function releaseHasGrant(
  input: ContentReleaseInput,
  grant: Doc<"contentReleaseGrants">,
  license: Doc<"licenseRecords"> | null,
): boolean {
  const { scope } = grant;
  return !("kind" in scope) && grant.revokedAt === undefined && license?.sourceKey === input.licenseSourceKey &&
    license.terms.kind === "verified" && license.terms.permitsDisplay && license.terms.permitsOfflineDistribution &&
    license.terms.permitsRedistribution && scope.collectionSlug === input.collectionSlug &&
    scope.contentVersion === input.contentVersion && scope.offlineAccessUntil === input.offlineAccessUntil &&
    scope.indexSHA256 === input.index.sha256 && scope.packSHA256 === input.pack.sha256 &&
    canonicalJson(editionScopes(scope.editions)) === canonicalJson(editionScopes(input.editions));
}

export function authorizedReleaseManifest(
  release: Doc<"contentReleases">,
  license: Doc<"licenseRecords">,
  origin: string,
  protectedAccountSubject?: string,
): ContentReleaseManifest | null {
  if (release.withdrawnAt !== undefined || release.expiredAt !== undefined) return null;
  return {
    format: "hadithly-offline-manifest",
    schemaVersion: 2,
    kind: "base",
    collectionSlug: release.collectionSlug,
    collectionName: release.collectionName,
    contentVersion: release.contentVersion,
    generatedAt: release.generatedAt,
    offlineAccessUntil: release.offlineAccessUntil,
    minAppVersion: release.minAppVersion,
    byteSize: release.pack.byteSize,
    sha256: release.pack.sha256,
    downloadUrl: `${origin}/pack-${release.pack.sha256}.json`,
    index: { ...release.index, downloadUrl: `${origin}/index-${release.index.sha256}.json` },
    editions: release.editions,
    locales: release.editions.map(({ locale, version, count }) => ({ locale, version, count })),
    compatiblePacks: [],
    ...(protectedAccountSubject ? { restrictedToAccount: true as const, protectedAccountSubject } : {}),
    license: { sourceKey: license.sourceKey, sourceName: license.sourceName, sourceUrl: license.sourceUrl, terms: license.terms },
  };
}
