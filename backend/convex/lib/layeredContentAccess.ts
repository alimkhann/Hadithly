import { canonicalJson } from "./offlineDumps";
import type { LicenseRecordDescriptor } from "./contentLicense";
import { layerManifestReceipt, arabicContentSHA256, validateLayerManifest } from "./layeredContent";
import type {
  ArabicManifest,
  ArtifactReceipt,
  LayerManifest,
  TranslationManifest,
} from "./layeredContentContract";

export type LayerGrant = {
  manifestSHA256: string;
  expiresAt: number;
  revokedAt?: number;
};

export type LayerRelease = {
  manifest: LayerManifest;
  grant: LayerGrant;
  currentLicense: LicenseRecordDescriptor;
  withdrawnAt?: number;
};

export type DownloadPlan = {
  arabic: ArabicManifest;
  translation: TranslationManifest | null;
  arabicAccess: Pick<LayerGrant, "manifestSHA256" | "expiresAt">;
  translationAccess: Pick<LayerGrant, "manifestSHA256" | "expiresAt"> | null;
  offlineAccessUntil: number;
  missing: ArtifactReceipt[];
};

async function checkGrant(release: LayerRelease, now: number): Promise<LayerManifest | null> {
  const { grant, currentLicense, withdrawnAt } = release;
  if (
    withdrawnAt !== undefined ||
    grant.revokedAt !== undefined ||
    !Number.isSafeInteger(grant.expiresAt) ||
    grant.expiresAt <= now
  )
    return null;
  const manifest = validateLayerManifest(release.manifest);
  const terms = currentLicense.terms;
  if (
    terms.kind !== "verified" ||
    !terms.permitsDisplay ||
    !terms.permitsOfflineDistribution ||
    !terms.permitsRedistribution ||
    terms.verifiedAt > now ||
    canonicalJson(currentLicense) !== canonicalJson(manifest.license)
  )
    return null;
  return (await layerManifestReceipt(manifest)).sha256 === grant.manifestSHA256 ? manifest : null;
}

export async function planLayerDownload(
  base: LayerRelease,
  selected: { locale: string; release: LayerRelease } | null,
  verifiedLocalDigests: ReadonlySet<string>,
  now: number,
): Promise<DownloadPlan | null> {
  if (!Number.isSafeInteger(now) || now < 0) return null;
  const arabic = await checkGrant(base, now);
  if (!arabic || arabic.kind !== "base") return null;
  let translation: TranslationManifest | null = null;
  let offlineAccessUntil = base.grant.expiresAt;
  if (selected) {
    const layer = await checkGrant(selected.release, now);
    if (
      !layer ||
      layer.kind !== "pack" ||
      layer.locale !== selected.locale ||
      layer.collectionId !== arabic.collectionId ||
      layer.arabicContentSHA256 !== (await arabicContentSHA256(arabic))
    )
      return null;
    const arabicIndexes = new Map(
      arabic.shards.map((shard, order) => [shard.index.sha256, { shard, order }]),
    );
    const covered = new Map<string, number>();
    let last = -1;
    for (const shard of layer.shards) {
      const match = arabicIndexes.get(shard.arabicIndexSHA256);
      if (!match || match.order < last || match.shard.volumeId !== shard.volumeId) return null;
      const count = (covered.get(shard.arabicIndexSHA256) ?? 0) + shard.count;
      if (count > match.shard.count) return null;
      covered.set(shard.arabicIndexSHA256, count);
      last = match.order;
    }
    translation = layer;
    offlineAccessUntil = Math.min(offlineAccessUntil, selected.release.grant.expiresAt);
  }
  const receipts = [
    ...arabic.outline.map((shard) => shard.object),
    ...[...arabic.shards, ...(translation?.shards ?? [])].flatMap((shard) => [shard.index, shard.pack]),
  ];
  const seen = new Map<string, number>();
  const missing = [];
  for (const receipt of receipts) {
    const previousSize = seen.get(receipt.sha256);
    if (previousSize !== undefined && previousSize !== receipt.byteSize) return null;
    if (previousSize === undefined && !verifiedLocalDigests.has(receipt.sha256)) missing.push(receipt);
    seen.set(receipt.sha256, receipt.byteSize);
  }
  const access = ({ manifestSHA256, expiresAt }: LayerGrant) => ({
    manifestSHA256,
    expiresAt,
  });
  return {
    arabic,
    translation,
    offlineAccessUntil,
    missing,
    arabicAccess: access(base.grant),
    translationAccess: selected ? access(selected.release.grant) : null,
  };
}
