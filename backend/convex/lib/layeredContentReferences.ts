import { v, type Infer } from "convex/values";
import { parseCanonicalHadithPath } from "./canonicalLinks";
import { canonicalHadithIdentity, providerValidator } from "./contentPolicy";
import { encodeLayeredJSON } from "./layeredContent";
import { assertWireShape, LAYERED_LIMITS, type ArabicManifest } from "./layeredContentContract";
import { canonicalJson } from "./offlineDumps";

const legacyAddress = v.object({
  kind: v.literal("legacy"),
  provider: providerValidator,
  collectionSlug: v.string(),
  providerHadithId: v.string(),
});
const editionAddress = v.object({
  kind: v.literal("edition"),
  collectionId: v.string(),
  editionId: v.string(),
  sourceRecordId: v.string(),
  snapshotSHA256: v.string(),
});
export const corpusAddress = v.union(legacyAddress, editionAddress);
const reviewedAlias = v.object({
  address: corpusAddress,
  collectionId: v.string(),
  canonicalId: v.string(),
  arabicContentSHA256: v.optional(v.string()),
  reviewRef: v.string(),
});
export const reviewedCrosswalk = v.object({
  from: v.array(corpusAddress),
  to: v.array(corpusAddress),
  relation: v.union(
    v.literal("exact"),
    v.literal("split"),
    v.literal("combined"),
    v.literal("variant"),
    v.literal("unresolved"),
  ),
  reviewRef: v.string(),
});
export const reviewedAliases = v.array(reviewedAlias);

export type CorpusAddress = Infer<typeof corpusAddress>;
export type ReviewedAliasResolver = (address: CorpusAddress) => {
  readonly collectionId: string;
  readonly canonicalId: string;
  readonly arabicContentSHA256?: string;
} | null;

const sha256 = /^[0-9a-f]{64}$/;
const stableId = /^[a-z0-9][a-z0-9-]{0,79}$/;
const boundedLabel = (value: string, max: number) =>
  value.trim().length > 0 && value.length <= max && !value.includes("\0");

export function addressKey(address: CorpusAddress) {
  if (address.kind === "legacy") {
    const { collectionSlug, providerHadithId } = address;
    const parsed = parseCanonicalHadithPath(`/hadith/${collectionSlug}/${providerHadithId}`);
    if (
      providerHadithId.length > 80 ||
      parsed?.collectionSlug !== collectionSlug ||
      parsed.providerHadithId !== providerHadithId
    ) {
      throw new Error("Invalid legacy corpus address");
    }
    return canonicalHadithIdentity(address).canonicalId;
  }
  if (
    !stableId.test(address.collectionId) ||
    !stableId.test(address.editionId) ||
    !boundedLabel(address.sourceRecordId, 256) ||
    !sha256.test(address.snapshotSHA256)
  ) {
    throw new Error("Invalid edition corpus address");
  }
  return canonicalJson(address);
}

export function reviewedAliasLookup(
  value: unknown,
  hasPassage: (collectionId: string, canonicalId: string) => boolean,
): ReviewedAliasResolver {
  assertWireShape(value, reviewedAliases, "reviewed aliases");
  const lookup = new Map<string, NonNullable<ReturnType<ReviewedAliasResolver>>>();
  for (const alias of value) {
    const { address, collectionId, canonicalId, arabicContentSHA256, reviewRef } = alias;
    const key = addressKey(address);
    if (
      !stableId.test(collectionId) ||
      !stableId.test(canonicalId) ||
      !boundedLabel(reviewRef, 256) ||
      (arabicContentSHA256 !== undefined && !sha256.test(arabicContentSHA256)) ||
      lookup.has(key) ||
      !hasPassage(collectionId, canonicalId)
    ) {
      throw new Error("Invalid or ambiguous reviewed alias");
    }
    lookup.set(
      key,
      Object.freeze(
        arabicContentSHA256 === undefined
          ? { collectionId, canonicalId }
          : { collectionId, canonicalId, arabicContentSHA256 },
      ),
    );
  }
  // A missing alias leaves the original Reader identity available to callers.
  return (address: CorpusAddress) => lookup.get(addressKey(address)) ?? null;
}

export function validateReviewedCrosswalk(value: unknown): Infer<typeof reviewedCrosswalk> {
  assertWireShape(value, reviewedCrosswalk, "crosswalk");
  const { from, to, relation, reviewRef } = value;
  const counts = {
    exact: [1, 1],
    split: [1, 2],
    combined: [2, 1],
    variant: [1, 1],
    unresolved: [1, 0],
  };
  const [left, right] = counts[relation];
  const flexibleLeft = relation === "combined" || relation === "unresolved";
  const flexibleRight = relation === "split" || relation === "unresolved";
  if (
    !boundedLabel(reviewRef, 256) ||
    from.length > 16 ||
    to.length > 16 ||
    (flexibleLeft ? from.length < left : from.length !== left) ||
    (flexibleRight ? to.length < right : to.length !== right)
  ) {
    throw new Error("Invalid reviewed crosswalk cardinality");
  }
  const keys = [...from, ...to].map(addressKey);
  if (new Set(keys).size !== keys.length) throw new Error("Duplicate crosswalk reference");
  return value;
}

const savedReferenceShard = v.object({
  indexSHA256: v.string(),
  ids: v.array(v.string()),
});

export function validateSavedReferenceShard(value: unknown, shard: ArabicManifest["shards"][number]) {
  assertWireShape(value, savedReferenceShard, "Saved reference shard");
  if (
    value.indexSHA256 !== shard.index.sha256 ||
    value.ids.length !== shard.count ||
    value.ids.length > LAYERED_LIMITS.rowsPerShard ||
    new Set(value.ids).size !== value.ids.length ||
    value.ids.some((id) => !/^[a-z0-9]{20,64}$/.test(id)) ||
    encodeLayeredJSON(value).length > 36_000
  ) {
    throw new Error("Invalid Saved reference shard binding");
  }
  return value;
}
