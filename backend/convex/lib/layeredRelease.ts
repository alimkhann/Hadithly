import type { UserIdentity } from "convex/server";
import { v, type Infer } from "convex/values";
import type { Doc, Id } from "../_generated/dataModel";
import type { QueryCtx } from "../_generated/server";
import { describeArtifact } from "./layeredContent";
import { isLocalContentBackend } from "./developmentContent";
import { artifactReceipt, layerManifestValidator, type LayerManifest } from "./layeredContentContract";
import { licenseRecordDescriptorValidator, type LicenseRecordDescriptor } from "./contentLicense";
import { findPointer } from "../contentReleases";
import { translationTextDigest } from "./v2Translation";
import { canonicalJson } from "./offlineDumps";
import { parseLocalQaGrants } from "./localCorpusScopes";

export const layeredAudience = v.union(
  v.object({ kind: v.literal("public") }),
  v.object({ kind: v.literal("account"), tokenIdentifier: v.string() }),
);
export const layeredGrantScope = v.object({
  kind: v.literal("layer"),
  manifestSHA256: v.string(),
  expiresAt: v.number(),
  audience: layeredAudience,
});
export const storedLayerObject = v.object({ ...artifactReceipt.fields, storageId: v.id("_storage") });
export const r2LayerObject = v.object({ ...artifactReceipt.fields, storage: v.literal("r2") });
export const registeredLayerObject = v.union(storedLayerObject, r2LayerObject);
export const passageLocation = v.object({ canonicalId: v.string(), shard: v.number(), row: v.number() });
export const layeredHeadingSummary = v.object({ headingId: v.string(), count: v.number(), first: passageLocation });
export const layerAccess = v.object({
  manifestSHA256: v.string(), expiresAt: v.number(), protectedAccountSubject: v.optional(v.string()),
});
export const layeredReleaseFields = {
  manifest: layerManifestValidator,
  manifestSHA256: v.string(),
  arabicContentSHA256: v.string(),
  grantId: v.id("contentReleaseGrants"),
  locator: v.optional(v.object({ sha256: v.string(), bits: v.number() })),
  reviewReceipt: v.optional(storedLayerObject),
};
export const layeredArtifactAuthorityFields = {
  releaseId: v.id("layeredContentReleases"),
  epoch: v.string(),
  manifestSHA256: v.string(),
  arabicContentSHA256: v.string(),
  grantId: v.id("contentReleaseGrants"),
  publishedAt: v.number(),
  anchorExpiresAt: v.optional(v.number()),
  manifest: v.object({
    kind: v.union(v.literal("base"), v.literal("pack")),
    collectionId: v.string(), locale: v.string(), license: licenseRecordDescriptorValidator,
    translatedOutline: v.optional(v.literal(true)),
  }),
  buckets: v.array(v.object({ bucket: v.string(), sha256: v.string() })),
};
export const layeredArtifactBucketFields = {
  releaseId: v.id("layeredContentReleases"),
  bucket: v.string(),
  receipts: v.array(artifactReceipt),
};

type GrantManifest = {
  kind: "base" | "pack";
  collectionId: string;
  locale: string;
  license: LicenseRecordDescriptor;
  translatedOutline?: unknown;
};
export type LayerGrantAuthority = Pick<Doc<"layeredContentReleases">,
  "_id" | "manifestSHA256" | "arabicContentSHA256" | "grantId" | "publishedAt" | "withdrawnAt" | "expiredAt"> &
  { manifest: GrantManifest };
type LoadGrantAuthority = (ctx: QueryCtx, id: Id<"layeredContentReleases">) => Promise<LayerGrantAuthority | null>;
const loadFullAuthority = (ctx: QueryCtx, id: Id<"layeredContentReleases">) => ctx.db.get("layeredContentReleases", id);

export const SHA256 = /^[a-f0-9]{64}$/;
export const CORPUS_ID = /^[a-z0-9][a-z0-9-]{0,79}$/;
export const LAYERED_ARTIFACT_PATH = "/content/layered/";
export const LAYERED_EDGE_ACCESS_PATH = "/content/layered-access/";

export function layeredHostedAccountOnly() {
  return process.env.HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY === "true" &&
    /^https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)?\.convex\.cloud$/.test(process.env.CONVEX_CLOUD_URL ?? "");
}

export function layeredContentEnabled() {
  return process.env.HADITHLY_LAYERED_CONTENT_ENABLED === "true" &&
    (isLocalContentBackend(process.env.CONVEX_CLOUD_URL) || layeredHostedAccountOnly());
}

export type LayerReader = {
  identity: Pick<UserIdentity, "subject" | "tokenIdentifier"> | null;
  localGrants?: ReadonlyMap<string, string>;
};

function localLayerGrantScope() {
  if (!isLocalContentBackend(process.env.CONVEX_CLOUD_URL) ||
    process.env.HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY === "true" ||
    !SHA256.test(process.env.HADITHLY_LOCAL_QA_KEY_SHA256 ?? "")) return null;
  return parseLocalQaGrants(process.env.HADITHLY_LOCAL_QA_GRANTS, process.env.HADITHLY_LOCAL_QA_GRANTS_2);
}

export async function layerReaderForVerifiedLocalQa(ctx: QueryCtx): Promise<LayerReader> {
  const identity = await ctx.auth.getUserIdentity();
  const localGrants = localLayerGrantScope();
  return localGrants ? { identity, localGrants } : { identity };
}

export async function layerReader(ctx: QueryCtx, localQaKey?: string): Promise<LayerReader> {
  const identity = await ctx.auth.getUserIdentity();
  if (!localQaKey || !SHA256.test(localQaKey) ||
    !isLocalContentBackend(process.env.CONVEX_CLOUD_URL) ||
    process.env.HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY === "true") return { identity };
  const digest = await describeArtifact(new TextEncoder().encode(localQaKey));
  if (digest.sha256 !== process.env.HADITHLY_LOCAL_QA_KEY_SHA256) return { identity };
  const localGrants = localLayerGrantScope();
  return localGrants ? { identity, localGrants } : { identity };
}

export async function layeredGrant(
  ctx: QueryCtx, release: Pick<LayerGrantAuthority, "manifest" | "manifestSHA256" | "grantId" | "withdrawnAt" | "expiredAt">,
  now: number, reader?: LayerReader,
): Promise<Infer<typeof layeredGrantScope> | null> {
  if (release.withdrawnAt !== undefined || release.expiredAt !== undefined) return null;
  const grant = await ctx.db.get("contentReleaseGrants", release.grantId);
  if (!grant || grant.revokedAt !== undefined || !("kind" in grant.scope) ||
    grant.scope.manifestSHA256 !== release.manifestSHA256 || grant.scope.expiresAt <= now ||
    layeredHostedAccountOnly() && grant.scope.audience.kind !== "account") return null;
  const sharedLocal = reader?.localGrants?.get(release.grantId) === release.manifest.collectionId &&
    !(release.manifest.kind === "pack" && release.manifest.translatedOutline !== undefined);
  if (reader && grant.scope.audience.kind === "account" && !sharedLocal &&
    (!reader.identity?.subject || reader.identity.tokenIdentifier !== grant.scope.audience.tokenIdentifier)) return null;
  if (release.manifest.kind === "pack" && release.manifest.translatedOutline !== undefined &&
    (grant.scope.audience.kind !== "account" || !isLocalContentBackend(process.env.CONVEX_CLOUD_URL))) return null;
  const license = await ctx.db.get("licenseRecords", grant.licenseId);
  if (!license || license.terms.kind !== "verified" || !license.terms.permitsDisplay ||
    !license.terms.permitsOfflineDistribution || !license.terms.permitsRedistribution ||
    license.terms.verifiedAt > now) return null;
  const { sourceKey, sourceName, sourceUrl, terms } = license;
  return canonicalJson({ sourceKey, sourceName, sourceUrl, terms }) === canonicalJson(release.manifest.license)
    ? grant.scope : null;
}

export function publishedLayerGrant(
  ctx: QueryCtx, release: LayerGrantAuthority, now: number, reader?: LayerReader,
) {
  return release.publishedAt === undefined ? null : layeredGrant(ctx, release, now, reader);
}

export function findLayeredInvitationApproval(ctx: QueryCtx, manifestSHA256: string) {
  return ctx.db.query("layeredInvitationApprovals").withIndex("by_manifest", q =>
    q.eq("manifestSHA256", manifestSHA256)).unique();
}

export async function currentInvitationApproval(ctx: QueryCtx, release: Pick<LayerGrantAuthority, "manifestSHA256" | "grantId">, now: number) {
  const approval = await findLayeredInvitationApproval(ctx, release.manifestSHA256);
  return approval?.anchorGrantId === release.grantId && approval.revokedAt === undefined &&
    approval.expiresAt > now ? approval : null;
}

export function findLayeredReaderAccess(ctx: QueryCtx, manifestSHA256: string, tokenIdentifier: string) {
  return ctx.db.query("layeredReaderAccess").withIndex("by_manifest_reader", q =>
    q.eq("manifestSHA256", manifestSHA256).eq("tokenIdentifier", tokenIdentifier)).unique();
}

export function findLayeredReaderCatalog(ctx: QueryCtx, tokenIdentifier: string, collectionId: string) {
  return ctx.db.query("layeredReaderCatalog").withIndex("by_reader_collection", q =>
    q.eq("tokenIdentifier", tokenIdentifier).eq("collectionId", collectionId)).unique();
}

export async function activeInvitationBase(ctx: QueryCtx, release: LayerGrantAuthority, now: number,
  loadBase: LoadGrantAuthority = loadFullAuthority) {
  if (!layeredContentEnabled() || !layeredHostedAccountOnly() || release.publishedAt === undefined || !await layeredGrant(ctx, release, now)) return null;
  const pointer = await findPointer(ctx, release.manifest.collectionId);
  if (!pointer?.layeredActive || !pointer.layeredArabicReleaseId) return null;
  const base = pointer.layeredArabicReleaseId === release._id ? release : await loadBase(ctx, pointer.layeredArabicReleaseId);
  if (!base || base.manifest.kind !== "base" || base.manifest.collectionId !== release.manifest.collectionId ||
    base.publishedAt === undefined ||
    !await layeredGrant(ctx, base, now) || base.arabicContentSHA256 !== release.arabicContentSHA256) return null;
  if (release.manifest.kind === "base") return base._id === release._id ? base : null;
  if (release.manifest.translatedOutline !== undefined) return null;
  const locale = await ctx.db.query("layeredContentLocales").withIndex("by_collection_arabic_locale", q =>
    q.eq("collectionId", release.manifest.collectionId).eq("arabicContentSHA256", release.arabicContentSHA256)
      .eq("locale", release.manifest.locale)).unique();
  return locale?.releaseId === release._id || locale?.readingAlternativeIds?.includes(release._id) ? base : null;
}

type ReaderGrant = { scope: Infer<typeof layeredGrantScope>; grantId: Id<"contentReleaseGrants"> };

async function readerGrant(ctx: QueryCtx, release: LayerGrantAuthority,
  now: number, reader: LayerReader, loadBase: LoadGrantAuthority = loadFullAuthority): Promise<ReaderGrant | null> {
  const direct = await publishedLayerGrant(ctx, release, now, reader);
  if (direct) return { scope: direct, grantId: release.grantId };
  const identity = reader.identity;
  if (!layeredHostedAccountOnly() || !identity?.subject) return null;
  const base = await activeInvitationBase(ctx, release, now, loadBase);
  if (!base) return null;
  const [invitation, approval] = await Promise.all([
    findLayeredReaderAccess(ctx, release.manifestSHA256, identity.tokenIdentifier),
    currentInvitationApproval(ctx, release, now),
  ]);
  if (!invitation || !approval || invitation.anchorGrantId !== release.grantId ||
    invitation.approvalGeneration !== approval.generation) return null;
  const [anchor, grant] = await Promise.all([
    ctx.db.get("contentReleaseGrants", release.grantId),
    ctx.db.get("contentReleaseGrants", invitation.grantId),
  ]);
  if (!anchor || !("kind" in anchor.scope) || !grant || grant.revokedAt !== undefined ||
    grant.licenseId !== anchor.licenseId || !("kind" in grant.scope) ||
    grant.scope.manifestSHA256 !== release.manifestSHA256 || grant.scope.audience.kind !== "account" ||
    grant.scope.audience.tokenIdentifier !== identity.tokenIdentifier ||
    grant.scope.expiresAt <= now || grant.scope.expiresAt > anchor.scope.expiresAt ||
    grant.scope.expiresAt > approval.expiresAt) return null;
  const baseGrant = base._id === release._id ? null : await readerGrant(ctx, base, now, reader, loadBase);
  if (base._id !== release._id && !baseGrant) return null;
  const scope = { ...grant.scope, expiresAt: Math.min(grant.scope.expiresAt, baseGrant?.scope.expiresAt ?? grant.scope.expiresAt) };
  return { scope, grantId: invitation.grantId };
}

/** Digest-only worker lookup. New invitations carry the digest; legacy rows may
 * be idempotently re-invited by the operator to backfill it. Never scan users. */
export async function readerGrantForAccountDigest(ctx: QueryCtx, release: Doc<"layeredContentReleases">,
  now: number, accountDigest: string): Promise<ReaderGrant | null> {
  const anchor = await publishedLayerGrant(ctx, release, now);
  if (anchor && (anchor.audience.kind === "public" ||
    await translationTextDigest(anchor.audience.tokenIdentifier) === accountDigest)) {
    return { scope: anchor, grantId: release.grantId };
  }
  if (!layeredHostedAccountOnly() || !SHA256.test(accountDigest)) return null;
  const invitation = await ctx.db.query("layeredReaderAccess").withIndex("by_manifest_account_digest", q =>
    q.eq("manifestSHA256", release.manifestSHA256).eq("accountDigest", accountDigest)).unique();
  if (!invitation || await translationTextDigest(invitation.tokenIdentifier) !== accountDigest) return null;
  const separator = invitation.tokenIdentifier.lastIndexOf("|");
  if (separator <= 0 || separator === invitation.tokenIdentifier.length - 1) return null;
  return readerGrant(ctx, release, now, { identity: {
    subject: invitation.tokenIdentifier.slice(separator + 1), tokenIdentifier: invitation.tokenIdentifier,
  } });
}

export async function readableLayer<Release extends LayerGrantAuthority>(ctx: QueryCtx, release: Release | null,
  reader: LayerReader, now: number, loadBase: LoadGrantAuthority = loadFullAuthority) {
  if (!release) return null;
  const grant = await readerGrant(ctx, release, now, reader, loadBase);
  const { identity } = reader;
  if (!grant) return null;
  const { scope, grantId } = grant;
  return { release, grantId, access: {
    manifestSHA256: scope.manifestSHA256, expiresAt: scope.expiresAt,
    ...(scope.audience.kind === "account" && identity ? { protectedAccountSubject: identity.subject } : {}),
  } };
}

export function layerObjects(manifest: LayerManifest) {
  const outline = manifest.kind === "base" ? manifest.outline : (manifest.translatedOutline ?? []);
  return [
    ...outline.map(shard => shard.object),
    ...manifest.shards.flatMap(shard => [shard.index, shard.pack]),
  ];
}

export function storageDigest(hex: string): string {
  if (!SHA256.test(hex)) throw new Error("INVALID_ARTIFACT_DIGEST");
  const bytes = hex.match(/.{2}/g)!;
  return btoa(bytes.map(byte => String.fromCharCode(Number.parseInt(byte, 16))).join(""));
}

export function locatorBucket(canonicalId: string, bits: number): number {
  let hash = 0x811c9dc5;
  for (let index = 0; index < canonicalId.length; index++) {
    hash = Math.imul(hash ^ canonicalId.charCodeAt(index), 0x01000193);
  }
  return hash & ((1 << bits) - 1);
}
