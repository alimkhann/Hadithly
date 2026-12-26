import type { Doc, Id } from "../_generated/dataModel";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import { findPointer } from "../contentReleases";
import { describeArtifact, encodeLayeredJSON, layerManifestReceipt } from "./layeredContent";
import { type ArtifactReceipt } from "./layeredContentContract";
import { layerObjects, layeredHostedAccountOnly, SHA256, type LayerGrantAuthority } from "./layeredRelease";

type Projection = Doc<"layeredArtifactAuthorities">;
const maximumBucketMembers = 128;

function artifactAuthorityEpoch() {
  const epoch = process.env.HADITHLY_LAYERED_ARTIFACT_AUTHORITY_EPOCH;
  return layeredHostedAccountOnly() && process.env.HADITHLY_LAYERED_ARTIFACT_AUTHORITY_ENABLED === "true" &&
    epoch && SHA256.test(epoch) ? epoch : undefined;
}

export function compactArtifactAuthorityEnabled() {
  return artifactAuthorityEpoch() !== undefined;
}

async function currentPrimaryAuthority(ctx: QueryCtx, row: Projection | null) {
  if (!row || row.epoch !== artifactAuthorityEpoch() || row.anchorExpiresAt === undefined ||
      row.anchorExpiresAt <= Date.now()) return null;
  // The pre-projection lifecycle writers also clear the active slot on withdrawal, expiry and renewal.
  // Historical releases and alternatives use the authoritative full row, rather than trusting an old projection.
  const { collectionId, locale, kind, translatedOutline } = row.manifest;
  if (kind === "base") {
    const pointer = await findPointer(ctx, collectionId);
    return pointer?.layeredActive && pointer.layeredArabicReleaseId === row.releaseId ? row : null;
  }
  const pointer = await ctx.db.query("layeredContentLocales").withIndex("by_collection_arabic_locale", q =>
    q.eq("collectionId", collectionId).eq("arabicContentSHA256", row.arabicContentSHA256).eq("locale", locale)).unique();
  return pointer?.[translatedOutline ? "translatedOutlineReleaseId" : "releaseId"] === row.releaseId ? row : null;
}

export async function artifactAuthorityByManifest(ctx: QueryCtx, manifestSHA256: string) {
  const row = await ctx.db.query("layeredArtifactAuthorities").withIndex("by_manifest", q =>
    q.eq("manifestSHA256", manifestSHA256)).unique();
  return currentPrimaryAuthority(ctx, row);
}

function artifactAuthorityByRelease(ctx: QueryCtx, releaseId: Id<"layeredContentReleases">) {
  return ctx.db.query("layeredArtifactAuthorities").withIndex("by_release", q =>
    q.eq("releaseId", releaseId)).unique();
}

function bucketRow(ctx: QueryCtx, releaseId: Id<"layeredContentReleases">, bucket: string) {
  return ctx.db.query("layeredArtifactBuckets").withIndex("by_release_bucket", q =>
    q.eq("releaseId", releaseId).eq("bucket", bucket)).unique();
}

export function fromArtifactAuthority(row: Projection): LayerGrantAuthority {
  return { _id: row.releaseId, manifestSHA256: row.manifestSHA256,
    arabicContentSHA256: row.arabicContentSHA256, grantId: row.grantId,
    manifest: row.manifest, publishedAt: row.publishedAt };
}

export async function loadArtifactAuthority(ctx: QueryCtx, releaseId: Id<"layeredContentReleases">) {
  const compact = await currentPrimaryAuthority(ctx, await artifactAuthorityByRelease(ctx, releaseId));
  return compact ? fromArtifactAuthority(compact) : ctx.db.get("layeredContentReleases", releaseId);
}

export async function invalidateArtifactAuthority(ctx: MutationCtx, releaseId: Id<"layeredContentReleases">) {
  const prior = await artifactAuthorityByRelease(ctx, releaseId);
  if (prior) await ctx.db.delete("layeredArtifactAuthorities", prior._id);
}

export async function materializeArtifactAuthority(ctx: MutationCtx, release: Doc<"layeredContentReleases">, anchorExpiresAt: number) {
  const epoch = artifactAuthorityEpoch();
  if (!epoch || release.publishedAt === undefined ||
      release.withdrawnAt !== undefined || release.expiredAt !== undefined) return;
  const manifestReceipt = await layerManifestReceipt(release.manifest);
  const unique = new Map<string, ArtifactReceipt>();
  for (const receipt of layerObjects(release.manifest)) {
    if (!SHA256.test(receipt.sha256) || !Number.isSafeInteger(receipt.byteSize) || receipt.byteSize <= 0 ||
        (unique.has(receipt.sha256) && unique.get(receipt.sha256)?.byteSize !== receipt.byteSize)) {
      await invalidateArtifactAuthority(ctx, release._id);
      return;
    }
    unique.set(receipt.sha256, receipt);
  }
  const groups = new Map<string, ArtifactReceipt[]>();
  for (const receipt of unique.values()) {
    const bucket = receipt.sha256[0];
    const members = groups.get(bucket) ?? [];
    members.push(receipt);
    groups.set(bucket, members);
  }
  if (manifestReceipt.sha256 !== release.manifestSHA256 ||
      !groups.size || [...groups.values()].some(members => members.length > maximumBucketMembers)) {
    await invalidateArtifactAuthority(ctx, release._id);
    return;
  }
  const buckets = await Promise.all([...groups.entries()].map(async ([bucket, members]) => {
    const receipts = members.sort((a, b) => a.sha256.localeCompare(b.sha256));
    const proof = await describeArtifact(encodeLayeredJSON(receipts));
    return { bucket, receipts, sha256: proof.sha256 };
  }));
  const { kind, collectionId, locale, license } = release.manifest;
  const authority = {
    releaseId: release._id, epoch, manifestSHA256: release.manifestSHA256,
    arabicContentSHA256: release.arabicContentSHA256, grantId: release.grantId,
    publishedAt: release.publishedAt, anchorExpiresAt,
    manifest: { kind, collectionId, locale, license,
      ...(kind === "pack" && release.manifest.translatedOutline !== undefined ? { translatedOutline: true as const } : {}) },
    buckets: buckets.map(({ bucket, sha256 }) => ({ bucket, sha256 })),
  };
  const largest = Math.max(...buckets.map(({ bucket, receipts }) =>
    encodeLayeredJSON({ releaseId: release._id, bucket, receipts }).byteLength));
  if (encodeLayeredJSON(authority).byteLength + largest >= manifestReceipt.byteSize * 0.75) {
    await invalidateArtifactAuthority(ctx, release._id);
    return;
  }
  for (const { bucket, receipts } of buckets) {
    const prior = await bucketRow(ctx, release._id, bucket);
    const document = { releaseId: release._id, bucket, receipts };
    if (!prior) await ctx.db.insert("layeredArtifactBuckets", document);
    else if ((await describeArtifact(encodeLayeredJSON(prior.receipts))).sha256 !==
      (await describeArtifact(encodeLayeredJSON(receipts))).sha256) {
      await ctx.db.replace("layeredArtifactBuckets", prior._id, document);
    }
  }
  const prior = await artifactAuthorityByRelease(ctx, release._id);
  if (prior) await ctx.db.replace("layeredArtifactAuthorities", prior._id, authority);
  else await ctx.db.insert("layeredArtifactAuthorities", authority);
}

export async function artifactMembership(ctx: QueryCtx, authority: Projection, sha256: string) {
  const bucket = sha256[0];
  const proof = authority.buckets.find(item => item.bucket === bucket);
  if (!proof) return { state: "absent" as const };
  const row = await bucketRow(ctx, authority.releaseId, bucket);
  if (!row || row.receipts.length > maximumBucketMembers ||
      (await describeArtifact(encodeLayeredJSON(row.receipts))).sha256 !== proof.sha256) {
    return { state: "invalid" as const };
  }
  const receipt = row.receipts.find(item => item.sha256 === sha256);
  return receipt ? { state: "found" as const, receipt } : { state: "absent" as const };
}
