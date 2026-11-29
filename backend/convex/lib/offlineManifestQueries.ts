import type { Doc } from "../_generated/dataModel";
import type { QueryCtx } from "../_generated/server";
import {
  OFFLINE_DUMP_SCHEMA_VERSION,
  OFFLINE_MANIFEST_FORMAT,
  type OfflineManifestView,
} from "./offlineManifestContract";
import { READER_COLLECTIONS } from "./readerCollections";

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

export async function findBaseManifest(ctx: QueryCtx, collectionSlug: string): Promise<OfflineManifestView | null> {
  const latest = await ctx.db
    .query("offlineArtifacts")
    .withIndex("by_kind_collection_schema_generated_at", q =>
      q.eq("kind", "base").eq("collectionSlug", collectionSlug).eq("schemaVersion", OFFLINE_DUMP_SCHEMA_VERSION),
    )
    .order("desc")
    .first();
  return latest ? await manifestView(ctx, latest) : null;
}

export async function listBaseManifests(ctx: QueryCtx): Promise<OfflineManifestView[]> {
  const manifests = await Promise.all(READER_COLLECTIONS.map(slug => findBaseManifest(ctx, slug)));
  return manifests
    .filter(manifest => manifest !== null)
    .sort((left, right) => left.collectionSlug.localeCompare(right.collectionSlug));
}
