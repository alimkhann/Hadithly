import type { UserIdentity } from "convex/server";
import { v, type Infer } from "convex/values";
import type { Doc } from "../_generated/dataModel";
import type { QueryCtx } from "../_generated/server";
import { describeArtifact } from "./layeredContent";
import { isLocalContentBackend } from "./developmentContent";
import { artifactReceipt, layerManifestValidator, type LayerManifest } from "./layeredContentContract";
import { canonicalJson } from "./offlineDumps";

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
export const SHA256 = /^[a-f0-9]{64}$/;
export const CORPUS_ID = /^[a-z0-9][a-z0-9-]{0,79}$/;
export const LAYERED_ARTIFACT_PATH = "/content/layered/";

export function layeredHostedAccountOnly() {
  return process.env.HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY === "true" &&
    /^https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)?\.convex\.cloud$/.test(process.env.CONVEX_CLOUD_URL ?? "");
}

export function layeredContentEnabled() {
  return process.env.HADITHLY_LAYERED_CONTENT_ENABLED === "true" &&
    (isLocalContentBackend(process.env.CONVEX_CLOUD_URL) || layeredHostedAccountOnly());
}

export type LayerReader = {
  identity: UserIdentity | null;
  localGrants?: ReadonlyMap<string, string>;
};

export async function layerReader(ctx: QueryCtx, localQaKey?: string): Promise<LayerReader> {
  const identity = await ctx.auth.getUserIdentity();
  const grants = process.env.HADITHLY_LOCAL_QA_GRANTS;
  if (!localQaKey || !SHA256.test(localQaKey) || !grants ||
    !isLocalContentBackend(process.env.CONVEX_CLOUD_URL) ||
    process.env.HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY === "true") return { identity };
  const digest = await describeArtifact(new TextEncoder().encode(localQaKey));
  if (digest.sha256 !== process.env.HADITHLY_LOCAL_QA_KEY_SHA256) return { identity };
  const localGrants = new Map<string, string>();
  for (const item of grants.split(",")) {
    const [collectionId, grantId, extra] = item.split(":");
    if (!CORPUS_ID.test(collectionId) || !grantId || extra !== undefined) return { identity };
    localGrants.set(grantId, collectionId);
  }
  return { identity, localGrants };
}

export async function layeredGrant(
  ctx: QueryCtx, release: Pick<Doc<"layeredContentReleases">, "manifest" | "manifestSHA256" | "grantId" | "withdrawnAt" | "expiredAt">,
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
  ctx: QueryCtx, release: Doc<"layeredContentReleases">, now: number, reader?: LayerReader,
) {
  return release.publishedAt === undefined ? null : layeredGrant(ctx, release, now, reader);
}

export async function readableLayer(ctx: QueryCtx, release: Doc<"layeredContentReleases"> | null,
  reader: LayerReader, now: number) {
  if (!release) return null;
  const scope = await publishedLayerGrant(ctx, release, now, reader);
  const { identity } = reader;
  if (!scope) return null;
  return { release, access: {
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
