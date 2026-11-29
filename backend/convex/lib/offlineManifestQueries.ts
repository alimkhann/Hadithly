import type { Doc } from "../_generated/dataModel";
import type { QueryCtx } from "../_generated/server";
import {
  OFFLINE_DUMP_SCHEMA_VERSION,
  OFFLINE_MANIFEST_FORMAT,
  type OfflineManifestView,
} from "./offlineManifestContract";

const developmentUrls = new Set([
  "https://festive-cobra-664.eu-west-1.convex.cloud",
  "https://festive-cobra-664.convex.cloud",
]);

async function manifestView(
  ctx: QueryCtx,
  artifact: Doc<"offlineArtifacts">,
): Promise<OfflineManifestView | null> {
  const license = await ctx.db.get("licenseRecords", artifact.licenseRecordId);
  if (
    !license ||
    !license.sourceName.trim() ||
    !license.sourceUrl.trim() ||
    license.terms.kind !== "verified" ||
    !license.terms.permitsDisplay ||
    !license.terms.permitsOfflineDistribution ||
    (!license.terms.permitsRedistribution && !developmentUrls.has(process.env.CONVEX_CLOUD_URL ?? ""))
  ) return null;

  const downloadUrl = await ctx.storage.getUrl(artifact.storageId);
  if (!downloadUrl) return null;
  return {
    format: OFFLINE_MANIFEST_FORMAT,
    schemaVersion: OFFLINE_DUMP_SCHEMA_VERSION,
    kind: "base",
    collectionSlug: artifact.collectionSlug,
    contentVersion: artifact.contentVersion,
    byteSize: artifact.byteSize,
    sha256: artifact.sha256,
    minAppVersion: artifact.minAppVersion,
    generatedAt: artifact.generatedAt,
    license: {
      sourceKey: license.sourceKey,
      sourceName: license.sourceName,
      sourceUrl: license.sourceUrl,
      terms: license.terms,
    },
    compatiblePacks: [],
    downloadUrl,
  };
}

function latestBaseVersions(rows: Doc<"offlineArtifacts">[]): Map<string, Doc<"offlineArtifacts">> {
  const latest = new Map<string, Doc<"offlineArtifacts">>();
  for (const row of rows) {
    if (row.schemaVersion !== OFFLINE_DUMP_SCHEMA_VERSION) continue;
    const current = latest.get(row.collectionSlug);
    if (!current || row.generatedAt > current.generatedAt) {
      latest.set(row.collectionSlug, row);
    }
  }
  return latest;
}

export async function findBaseManifest(ctx: QueryCtx, collectionSlug: string): Promise<OfflineManifestView | null> {
  const rows = await ctx.db
    .query("offlineArtifacts")
    .withIndex("by_kind_collection", q => q.eq("kind", "base").eq("collectionSlug", collectionSlug))
    .collect();
  const latest = latestBaseVersions(rows).get(collectionSlug);
  return latest ? await manifestView(ctx, latest) : null;
}

export async function listBaseManifests(ctx: QueryCtx): Promise<OfflineManifestView[]> {
  const rows = await ctx.db
    .query("offlineArtifacts")
    .withIndex("by_kind_collection", q => q.eq("kind", "base"))
    .collect();
  const bases: OfflineManifestView[] = [];
  for (const artifact of latestBaseVersions(rows).values()) {
    const view = await manifestView(ctx, artifact);
    if (view) bases.push(view);
  }
  return bases.sort((left, right) => left.collectionSlug.localeCompare(right.collectionSlug));
}
