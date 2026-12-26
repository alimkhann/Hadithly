import type { ReviewedAliasResolver } from "./layeredContentReferences";
import { canonicalJson } from "./offlineDumps";
import { canonicalizeLocaleTag } from "./preferences";
import {
  arabicRows,
  assertWireShape,
  indexRows,
  layerManifestValidator,
  LAYERED_LIMITS,
  outlineRows,
  translatedOutlineRows,
  translationRows,
  type ArabicManifest,
  type ArabicRow,
  type ArtifactReceipt,
  type LayerManifest,
  type TranslationManifest,
  type TranslationRow,
  type PassageValidator,
} from "./layeredContentContract";

const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true });
const SHA256 = /^[0-9a-f]{64}$/;
const STABLE_ID = /^[a-z0-9][a-z0-9-]{0,79}$/;
const rowsPerLayer = LAYERED_LIMITS.rowsPerShard * LAYERED_LIMITS.shardsPerLayer;

export const encodeLayeredJSON = (value: unknown) => encoder.encode(canonicalJson(value));

export async function describeArtifact(bytes: Uint8Array): Promise<ArtifactReceipt> {
  const hash = await crypto.subtle.digest("SHA-256", Uint8Array.from(bytes));
  return {
    sha256: Array.from(new Uint8Array(hash), (byte) => byte.toString(16).padStart(2, "0")).join(""),
    byteSize: bytes.length,
  };
}

function requireValid(condition: unknown, detail: string): asserts condition {
  if (!condition) throw new Error(`Invalid layered corpus ${detail}`);
}

const integer = (value: number, max: number) => Number.isSafeInteger(value) && value > 0 && value <= max;
const nonblank = (value: string, max: number) =>
  value.length <= max && value.trim().length > 0 && !value.includes("\0");
const https = (value: string) => {
  try {
    const url = new URL(value);
    return value.length <= 2048 && url.protocol === "https:" && !url.username && !url.password;
  } catch {
    return false;
  }
};

function validReceipt(receipt: ArtifactReceipt, limit: number): boolean {
  return SHA256.test(receipt.sha256) && integer(receipt.byteSize, limit);
}

const sunnahBukhariSnapshot = "https://github.com/sunnah-now/database/releases/download/v0.1.1/bukhari.zip";

function isSunnahBukhariEdition(manifest: LayerManifest, locale: "ar" | "en"): boolean {
  const { edition } = manifest;
  return manifest.collectionId === "bukhari" && manifest.locale === locale &&
    edition.editionId === `sunnah-now-bukhari-${locale}` && edition.publisher === "Sunnah.now" &&
    edition.revision === "v0.1.1" && edition.sourceUrl === sunnahBukhariSnapshot;
}

function outlineShardKey(volumeId: string, sha256: string) {
  return `${volumeId}:${sha256}`;
}

export function validateLayerManifest(value: unknown): LayerManifest {
  // A wire decoder must also cap raw response bytes before parsing.
  assertWireShape(value, layerManifestValidator, "layer manifest");
  const { edition, kind, license, locale, shards } = value;
  requireValid(encodeLayeredJSON(value).length <= LAYERED_LIMITS.manifestBytes, "manifest size");
  requireValid(
    STABLE_ID.test(value.collectionId) &&
      nonblank(value.collectionName, 512) &&
      STABLE_ID.test(edition.editionId) &&
      nonblank(edition.publisher, 512) &&
      https(edition.sourceUrl) &&
      nonblank(edition.revision, 160) &&
      SHA256.test(edition.snapshotSHA256) &&
      /^\d{1,4}\.\d{1,4}\.\d{1,4}$/.test(value.minAppVersion),
    "edition or collection",
  );
  requireValid(
    canonicalizeLocaleTag(locale) === locale &&
      (kind === "base" ? locale === "ar" : locale.split("-")[0] !== "ar"),
    "locale",
  );
  requireValid(
    nonblank(license.sourceKey, 160) && nonblank(license.sourceName, 512) && https(license.sourceUrl),
    "license attribution",
  );
  if (license.terms.kind === "verified") {
    requireValid(
      nonblank(license.terms.licenseName, 512) &&
        https(license.terms.licenseUrl) &&
        integer(license.terms.verifiedAt, Number.MAX_SAFE_INTEGER),
      "verified license",
    );
  }
  requireValid(
    integer(shards.length, LAYERED_LIMITS.shardsPerLayer) && integer(value.passageCount, rowsPerLayer),
    "shard or passage count",
  );
  const indexes = new Set<string>();
  let count = 0;
  for (const shard of shards) {
    requireValid(
      STABLE_ID.test(shard.volumeId) &&
        integer(shard.count, LAYERED_LIMITS.rowsPerShard) &&
        validReceipt(shard.index, LAYERED_LIMITS.indexBytes) &&
        validReceipt(shard.pack, LAYERED_LIMITS.packBytes),
      "passage shard bounds",
    );
    requireValid(!indexes.has(shard.index.sha256), "duplicate passage index");
    indexes.add(shard.index.sha256);
    if ("firstPosition" in shard) requireValid(shard.firstPosition === count + 1, "Arabic shard order");
    count += shard.count;
  }
  requireValid(count === value.passageCount, "passage count");
  if (value.kind === "base") {
    requireValid(integer(value.outline.length, LAYERED_LIMITS.shardsPerLayer), "outline shard count");
    for (const shard of value.outline) {
      requireValid(
        STABLE_ID.test(shard.volumeId) &&
          integer(shard.count, LAYERED_LIMITS.rowsPerShard) &&
          validReceipt(shard.object, LAYERED_LIMITS.outlineBytes),
        "outline shard bounds",
      );
    }
  } else {
    requireValid(
      SHA256.test(value.arabicContentSHA256) &&
        value.shards.every((shard) => SHA256.test(shard.arabicIndexSHA256)),
      "Arabic dependency",
    );
    if (value.translatedOutline !== undefined) {
      requireValid(
        isSunnahBukhariEdition(value, "en") &&
          integer(value.translatedOutline.length, LAYERED_LIMITS.shardsPerLayer),
        "translated outline edition or shard count",
      );
      const dependencies = new Set<string>();
      const objects = new Set(value.shards.flatMap(shard => [shard.pack.sha256, shard.index.sha256]));
      for (const shard of value.translatedOutline) {
        const dependency = outlineShardKey(shard.volumeId, shard.arabicOutlineSHA256);
        requireValid(
          STABLE_ID.test(shard.volumeId) && SHA256.test(shard.arabicOutlineSHA256) &&
            integer(shard.count, LAYERED_LIMITS.rowsPerShard) &&
            validReceipt(shard.object, LAYERED_LIMITS.outlineBytes) &&
            !dependencies.has(dependency) && !objects.has(shard.object.sha256),
          "translated outline shard bounds or duplicate",
        );
        dependencies.add(dependency);
        objects.add(shard.object.sha256);
      }
    }
  }
  return value;
}

export function layerManifestReceipt(manifest: LayerManifest): Promise<ArtifactReceipt> {
  return describeArtifact(encodeLayeredJSON(manifest));
}

export async function arabicContentSHA256(manifest: ArabicManifest): Promise<string> {
  const { collectionId, edition, outline, passageOrder, shards } = manifest;
  return (
    await describeArtifact(
      encodeLayeredJSON({
        schemaVersion: manifest.schemaVersion,
        collectionId,
        edition,
        outline,
        ...(passageOrder === undefined ? {} : { passageOrder }),
        shards,
      }),
    )
  ).sha256;
}

type ReadArtifact = (receipt: ArtifactReceipt) => Promise<Uint8Array>;

export async function readVerifiedJSON(receipt: ArtifactReceipt, read: ReadArtifact): Promise<unknown> {
  const bytes = await read(receipt);
  requireValid(bytes.length === receipt.byteSize, "artifact size");
  requireValid((await describeArtifact(bytes)).sha256 === receipt.sha256, "artifact digest");
  const text = decoder.decode(bytes);
  const value: unknown = JSON.parse(text);
  requireValid(text === canonicalJson(value), "canonical artifact encoding");
  return value;
}

type Passage = ArabicRow | TranslationRow;

async function readPassages<V extends PassageValidator>(
  validator: V,
  shard: LayerManifest["shards"][number],
  read: ReadArtifact,
) {
  const index = await readVerifiedJSON(shard.index, read);
  assertWireShape(index, indexRows, "passage index");
  const pack = await readVerifiedJSON(shard.pack, read);
  assertWireShape(pack, validator, "passage pack");
  requireValid(index.length === shard.count && pack.length === shard.count, "shard count");
  const receipts = await Promise.all(pack.map((row) => describeArtifact(encodeLayeredJSON(row))));
  let offset = 1;
  for (const [i, row] of pack.entries()) {
    const entry = index[i];
    const receipt = receipts[i];
    requireValid(
      entry.canonicalId === row.canonicalId &&
        entry.offset === offset &&
        entry.byteSize === receipt.byteSize &&
        receipt.byteSize <= LAYERED_LIMITS.recordBytes &&
        entry.sha256 === receipt.sha256,
      "byte range",
    );
    offset += receipt.byteSize + 1;
    requireValid(
      STABLE_ID.test(row.canonicalId) &&
        nonblank(row.sourceRecordId, 256) &&
        row.text.trim().length > 0 &&
        !/[\u0000\ufffd]/.test(row.text),
      "passage",
    );
    if (row.publisherDetails) {
      const details = row.publisherDetails;
      const numericFields = [
        details.sourceOrder, details.arabicRevision, details.sourceCurrentFlag,
        ...details.categories.flatMap(category => [category.id, category.parentId, category.order]),
      ];
      requireValid(numericFields.every(value =>
        value === undefined || Number.isInteger(value) && value >= -2_147_483_648 && value <= 2_147_483_647
      ), "publisher details integers");
      requireValid(details.sourceUrl === undefined || https(details.sourceUrl), "publisher details source URL");
    }
    requireValid(
      row.printedNumbers.length <= 16 &&
        row.printedNumbers.every(
          (number) => nonblank(number.scheme, 80) && nonblank(number.label, 128),
        ) &&
        new Set(row.printedNumbers.map((number) => canonicalJson(number))).size ===
          row.printedNumbers.length,
      "printed numbering",
    );
  }
  requireValid(offset === shard.pack.byteSize, "pack framing");
  return pack;
}

type IndexedOutline = { order: number; chapterPositions: Map<string, number> };

async function readOutline(manifest: ArabicManifest, read: ReadArtifact) {
  const volumes = new Map<
    string,
    {
      order: number;
      books: Map<string, number>;
      chapters: Map<string, Map<string, number>>;
      summaries: Map<string, HeadingSummary>;
    }
  >();
  const identities = new Map<string, string>();
  let ids = new Set<string>();
  let volumeId: string | undefined;
  let bookId: string | undefined;
  const outlineShards: HeadingSummary[][] = [];
  const indexedOutlines = new Map<string, IndexedOutline>();
  for (const [order, shard] of manifest.outline.entries()) {
    const headings = await readVerifiedJSON(shard.object, read);
    assertWireShape(headings, outlineRows, "outline");
    requireValid(headings.length === shard.count, "outline count");
    const summaries: HeadingSummary[] = [];
    outlineShards.push(summaries);
    const chapterPositions = new Map<string, number>();
    indexedOutlines.set(outlineShardKey(shard.volumeId, shard.object.sha256), { order, chapterPositions });
    for (const [index, heading] of headings.entries()) {
      requireValid(STABLE_ID.test(heading.id) && nonblank(heading.title, 512), "heading");
      if (heading.kind === "volume") {
        requireValid(heading.id === shard.volumeId && !volumes.has(heading.id), "volume boundary");
        volumeId = heading.id;
        bookId = undefined;
        ids = new Set();
        volumes.set(heading.id, {
          order: volumes.size,
          books: new Map(),
          chapters: new Map(),
          summaries: new Map(),
        });
      }
      const previous = identities.get(heading.id);
      const definition = canonicalJson(heading);
      requireValid(
        !ids.has(heading.id) && (previous === undefined || previous === definition),
        "heading identity",
      );
      ids.add(heading.id);
      identities.set(heading.id, definition);
      const volume = volumes.get(shard.volumeId);
      requireValid(volume && volumeId === shard.volumeId, "outline volume membership");
      if (heading.kind !== "volume") {
        const summary = { headingId: heading.id, count: 0 };
        summaries.push(summary);
        volume.summaries.set(heading.id, summary);
      }
      if (heading.kind === "book") {
        bookId = heading.id;
        volume.books.set(heading.id, volume.books.size);
        volume.chapters.set(heading.id, new Map());
      } else if (heading.kind === "chapter") {
        requireValid(manifest.passageOrder !== "source", "source order chapter");
        requireValid(bookId === heading.bookId, "chapter book membership");
        const chapters = volume.chapters.get(heading.bookId)!;
        chapters.set(heading.id, chapters.size + 1);
        chapterPositions.set(heading.id, index);
      }
    }
  }
  return { volumes, outlineShards, indexedOutlines };
}

function registerPassage(row: Passage, canonical: Set<string>, source: Set<string>) {
  requireValid(
    !canonical.has(row.canonicalId) && !source.has(row.sourceRecordId),
    "duplicate passage identity",
  );
  canonical.add(row.canonicalId);
  source.add(row.sourceRecordId);
}

type HeadingSummary = {
  headingId: string;
  count: number;
  first?: { canonicalId: string; shard: number; row: number };
};

type VerifiedArabic = {
  collectionId: string;
  edition: ArabicManifest["edition"];
  contentSHA256: string;
  indexedOutlines: ReadonlyMap<string, IndexedOutline>;
  indexes: ReadonlyMap<string, { order: number; volumeId: string; ids: ReadonlyMap<string, number> }>;
  outlineSummaries: Required<HeadingSummary>[][];
};

export async function verifyArabicLayer(value: unknown, read: ReadArtifact): Promise<VerifiedArabic> {
  const manifest = validateLayerManifest(value);
  requireValid(manifest.kind === "base", "Arabic manifest kind");
  const { volumes, outlineShards, indexedOutlines } = await readOutline(manifest, read);
  const canonical = new Set<string>();
  const source = new Set<string>();
  const followsSourceOrder = manifest.passageOrder === "source";
  const indexes = new Map<string, { order: number; volumeId: string; ids: Map<string, number> }>();
  let previousVolume = -1;
  let previousBook = -1;
  let previousChapter = -1;
  for (const [shardNumber, shard] of manifest.shards.entries()) {
    const volume = volumes.get(shard.volumeId);
    requireValid(volume, "passage volume membership");
    const passages = await readPassages(arabicRows, shard, read);
    const ids = new Map<string, number>();
    for (const [index, row] of passages.entries()) {
      const book = volume.books.get(row.bookId);
      const chapter =
        row.chapterId === undefined ? null : volume.chapters.get(row.bookId)?.get(row.chapterId);
      requireValid(book !== undefined && chapter !== undefined, "passage book or chapter membership");
      const sameBook = volume.order === previousVolume && book === previousBook;
      requireValid(
        volume.order > previousVolume ||
          (volume.order === previousVolume && (followsSourceOrder || book >= previousBook)),
        "passage book order",
      );
      if (!sameBook) previousChapter = -1;
      if (chapter !== null) {
        requireValid(chapter >= previousChapter, "passage chapter order");
        previousChapter = chapter;
      }
      previousVolume = volume.order;
      previousBook = book;
      requireValid(
        row.grades.length <= 16 &&
          row.grades.every(
            (grade) =>
              nonblank(grade.label, 128) && nonblank(grade.authority, 256) && https(grade.sourceUrl),
          ),
        "grade attribution",
      );
      registerPassage(row, canonical, source);
      ids.set(row.canonicalId, index);
      for (const id of [row.bookId, row.chapterId]) {
        const summary = id === undefined ? undefined : volume.summaries.get(id);
        if (summary) {
          summary.count++;
          summary.first ??= { canonicalId: row.canonicalId, shard: shardNumber, row: index };
        }
      }
    }
    indexes.set(shard.index.sha256, {
      ids,
      order: indexes.size,
      volumeId: shard.volumeId,
    });
  }
  return {
    collectionId: manifest.collectionId,
    edition: manifest.edition,
    contentSHA256: await arabicContentSHA256(manifest),
    indexedOutlines,
    indexes,
    outlineSummaries: outlineShards.map(summaries => summaries.flatMap(({ headingId, count, first }) =>
      first ? [{ headingId, count, first }] : [])),
  };
}

async function verifyTranslatedOutline(manifest: TranslationManifest, arabic: VerifiedArabic, read: ReadArtifact) {
  if (!manifest.translatedOutline) return;
  requireValid(
    arabic.edition.editionId === "sunnah-now-bukhari-ar" &&
      arabic.edition.publisher === manifest.edition.publisher &&
      arabic.edition.revision === manifest.edition.revision &&
      arabic.edition.sourceUrl === manifest.edition.sourceUrl &&
      arabic.edition.snapshotSHA256 === manifest.edition.snapshotSHA256,
    "translated outline Arabic edition",
  );
  let previousOutline = -1;
  for (const shard of manifest.translatedOutline) {
    const anchor = arabic.indexedOutlines.get(outlineShardKey(shard.volumeId, shard.arabicOutlineSHA256));
    requireValid(
      anchor && anchor.order > previousOutline && shard.count <= anchor.chapterPositions.size,
      "translated outline Arabic shard membership",
    );
    const rows = await readVerifiedJSON(shard.object, read);
    assertWireShape(rows, translatedOutlineRows, "translated outline rows");
    requireValid(rows.length === shard.count, "translated outline row count");
    let previousHeading = -1;
    for (const row of rows) {
      const position = anchor.chapterPositions.get(row.headingId);
      requireValid(
        position !== undefined && position > previousHeading && nonblank(row.title, 512),
        "translated outline chapter membership",
      );
      previousHeading = position;
    }
    previousOutline = anchor.order;
  }
}

export async function verifyTranslationLayer(
  value: unknown,
  read: ReadArtifact,
  arabic: VerifiedArabic,
  resolveReviewed: ReviewedAliasResolver,
): Promise<{ basePassageCount: number; bits: ArrayBuffer }> {
  const manifest = validateLayerManifest(value);
  requireValid(
    manifest.kind === "pack" &&
      manifest.collectionId === arabic.collectionId &&
      manifest.arabicContentSHA256 === arabic.contentSHA256,
    "translation Arabic revision",
  );
  await verifyTranslatedOutline(manifest, arabic, read);
  // The verified Arabic indexes are already ordered, with unique canonical
  // passages and contiguous rows. Retain membership without another file read.
  const offsets: number[] = [];
  let basePassageCount = 0;
  for (const index of arabic.indexes.values()) {
    offsets[index.order] = basePassageCount;
    basePassageCount += index.ids.size;
  }
  const bits = new Uint8Array(Math.ceil(basePassageCount / 8));
  const canonical = new Set<string>();
  const source = new Set<string>();
  let previousShard = -1;
  let previous = -1;
  for (const shard of manifest.shards) {
    const base = arabic.indexes.get(shard.arabicIndexSHA256);
    requireValid(
      base && base.volumeId === shard.volumeId && base.order >= previousShard,
      "translation shard membership",
    );
    if (base.order !== previousShard) previous = -1;
    previousShard = base.order;
    for (const row of await readPassages(translationRows, shard, read)) {
      const index = base.ids.get(row.canonicalId);
      requireValid(index !== undefined && index > previous, "translation passage membership");
      const reviewed = resolveReviewed({
        kind: "edition",
        collectionId: manifest.collectionId,
        editionId: manifest.edition.editionId,
        snapshotSHA256: manifest.edition.snapshotSHA256,
        sourceRecordId: row.sourceRecordId,
      });
      requireValid(
        reviewed?.collectionId === arabic.collectionId &&
          reviewed.canonicalId === row.canonicalId &&
          reviewed.arabicContentSHA256 === arabic.contentSHA256,
        "reviewed translation membership",
      );
      previous = index;
      registerPassage(row, canonical, source);
      const position = offsets[base.order] + index;
      bits[position >>> 3] |= 1 << (position & 7);
    }
  }
  return { basePassageCount, bits: bits.buffer };
}
