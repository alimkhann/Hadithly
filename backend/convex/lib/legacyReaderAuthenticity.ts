import type { HadithRecord } from "./sunnahNow";

const sources = {
  sunnah_now: { sourceName: "Sunnah.now", sourceUrl: "https://sunnah.now" },
  sunnah_com: { sourceName: "Sunnah.com", sourceUrl: "https://sunnah.com" },
  local_dump: { sourceName: "Local archive", sourceUrl: "" },
};

export function legacyReaderAuthenticity(hadith: HadithRecord) {
  const source = sources[hadith.provider];
  const isKnownCollectionClaim =
    hadith.provider === "sunnah_now" &&
    hadith.authenticityGrade === "sahih" &&
    hadith.authenticityAppliesTo === "collection" &&
    hadith.authenticitySource === "Collection-level mapping" &&
    hadith.authenticityConfidence === "manual_mapping" &&
    (hadith.collectionSlug === "bukhari" || hadith.collectionSlug === "muslim");

  if (isKnownCollectionClaim) {
    return {
      ...source,
      kind: "collection_scope",
      claimScope: "collection",
      normalizedGrade: "sahih",
      sourceLabel: "Documented Sahih collection",
      verificationMethod: "manual_collection_mapping",
    } as const;
  }
  return {
    ...source,
    kind: "unverified",
    claimScope: "none",
    sourceLabel: "Authenticity not verified",
    verificationMethod: "unavailable",
  } as const;
}
