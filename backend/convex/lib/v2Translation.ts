import { v, type Infer } from "convex/values";
import { isContentReleaseVersion, contentReleaseManifest } from "./contentRelease";
import { canonicalizeLocaleTag } from "./preferences";

export const translationSource = v.object({
  canonicalId: v.string(),
  passageNumber: v.string(),
  originalKey: v.string(),
  originalRevision: v.string(),
  publishedLocales: v.array(v.string()),
});

export const derivedTranslationKind = v.union(v.literal("community"), v.literal("gemini_ai"));

export const approvedTranslationScope = v.object({
  originalKey: v.string(),
  locale: v.string(),
  kind: derivedTranslationKind,
  contentSHA256: v.string(),
});

export const exactTranslationLocale = (value: string) =>
  value.length <= 35 && canonicalizeLocaleTag(value) === value;

export const isTranslationCanonicalId = (value: string) =>
  /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(value);

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isSHA256(value: unknown): value is string {
  return typeof value === "string" && /^[0-9a-f]{64}$/.test(value);
}

type Manifest = Infer<typeof contentReleaseManifest>;
type Source = Infer<typeof translationSource>;

export async function translationDigest(bytes: Uint8Array<ArrayBuffer>): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("");
}

export function translationTextDigest(value: string): Promise<string> {
  return translationDigest(new TextEncoder().encode(value));
}

async function readVerifiedJson(url: string, byteSize: number, sha256: string, signal: AbortSignal): Promise<unknown> {
  const response = await fetch(url, { redirect: "error", signal });
  const reader = response.body?.getReader();
  if (!reader) throw new Error("V2_TRANSLATION_SOURCE_UNAVAILABLE");
  const bytes = new Uint8Array(byteSize);
  let offset = 0;
  try {
    if (!response.ok || response.status !== 200) throw new Error("V2_TRANSLATION_SOURCE_UNAVAILABLE");
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      if (offset + value.length > byteSize) throw new Error("V2_TRANSLATION_SOURCE_MISMATCH");
      bytes.set(value, offset);
      offset += value.length;
    }
  } catch (error) {
    await reader.cancel().catch(() => undefined);
    throw error;
  } finally {
    reader.releaseLock();
  }
  if (offset !== byteSize || await translationDigest(bytes) !== sha256) {
    throw new Error("V2_TRANSLATION_SOURCE_MISMATCH");
  }
  return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes)) as unknown;
}

function editionMatches(
  value: unknown, edition: Manifest["editions"][number], number: string, licenseKey: string,
) {
  if (!isRecord(value) || !isRecord(value.source) || !isRecord(value.rights)) return false;
  const { source, rights } = value;
  return source.edition === edition.edition && source.version === edition.version &&
    source.snapshotSHA256 === edition.snapshotSHA256 && source.number === number &&
    rights.id === licenseKey && rights.display === true && rights.offline === true && rights.freeAccess === true;
}

/** The index binds each per-passage chunk to the active delivery grant. */
export async function readTranslationSource(
  manifest: Manifest, canonicalId: string,
): Promise<{ source: Source; arabicText: string }> {
  const signal = AbortSignal.timeout(8_000);
  const index = await readVerifiedJson(manifest.index.downloadUrl, manifest.index.byteSize, manifest.index.sha256, signal);
  if (!Array.isArray(index) || index.length !== manifest.index.count) throw new Error("V2_TRANSLATION_INDEX_MISMATCH");
  const matches = index.filter((row: unknown) => isRecord(row) && row.canonicalId === canonicalId);
  const item: unknown = matches[0];
  if (matches.length !== 1 || !isRecord(item) || !isSHA256(item.sha256) ||
    typeof item.number !== "string" || !/^[1-9][0-9]{0,11}$/.test(item.number) ||
    typeof item.byteSize !== "number" || !Number.isSafeInteger(item.byteSize) || item.byteSize < 1 || item.byteSize > 256_000) {
    throw new Error("V2_TRANSLATION_PASSAGE_UNAVAILABLE");
  }

  const chunkUrl = new URL("/chunk-" + item.sha256 + ".json", manifest.index.downloadUrl);
  const chunk = await readVerifiedJson(chunkUrl.href, item.byteSize, item.sha256, signal);
  if (!isRecord(chunk) || chunk.format !== "hadithly-content" || chunk.schemaVersion !== 2 ||
    chunk.collectionSlug !== manifest.collectionSlug || !isRecord(chunk.license) ||
    chunk.license.sourceKey !== manifest.license.sourceKey ||
    typeof chunk.contentVersion !== "string" || !isContentReleaseVersion(chunk.contentVersion) ||
    !Array.isArray(chunk.hadiths) || chunk.hadiths.length !== 1) {
    throw new Error("V2_TRANSLATION_PASSAGE_MISMATCH");
  }
  const passage: unknown = chunk.hadiths[0];
  if (!isRecord(passage) || passage.canonicalId !== canonicalId || passage.providerHadithId !== item.number ||
    passage.collectionSlug !== manifest.collectionSlug || typeof passage.arabicText !== "string" ||
    !passage.arabicText.trim() || !isRecord(passage.sourceEditions)) {
    throw new Error("V2_TRANSLATION_PASSAGE_MISMATCH");
  }

  const editions = passage.sourceEditions;
  const number = item.number;
  const arabic = manifest.editions.find(edition => edition.locale === "ar");
  const originals: unknown = editions.ar;
  const original: unknown = Array.isArray(originals) && originals.length === 1 ? originals[0] : null;
  if (!arabic || !editionMatches(original, arabic, item.number, manifest.license.sourceKey) ||
    !isRecord(original) || !isRecord(original.source) ||
    typeof original.source.publisher !== "string" || !original.source.publisher.trim() ||
    typeof original.source.collection !== "string" || !original.source.collection.trim()) {
    throw new Error("V2_TRANSLATION_ORIGINAL_MISMATCH");
  }

  const originalRevision = await translationTextDigest(passage.arabicText);
  const originalKey = await translationTextDigest(JSON.stringify([
    "hadithly-translation-v2", "hadith-translation", manifest.collectionSlug, canonicalId,
    original.source.publisher, original.source.collection, arabic.edition, item.number, originalRevision,
  ]));
  const publishedLocales = manifest.editions.flatMap(edition => {
    const variants: unknown = editions[edition.locale];
    if (edition.locale === "ar") return ["ar"];
    const available = Array.isArray(variants) && variants.some((variant: unknown) =>
      isRecord(variant) && typeof variant.text === "string" && variant.text.trim() &&
      editionMatches(variant, edition, number, manifest.license.sourceKey),
    );
    return available ? [edition.locale] : [];
  }).sort();
  return {
    source: { canonicalId, passageNumber: item.number, originalKey, originalRevision, publishedLocales },
    arabicText: passage.arabicText,
  };
}
