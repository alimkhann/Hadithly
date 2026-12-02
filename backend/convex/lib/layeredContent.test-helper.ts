import { reviewedAliasLookup } from "./layeredContentReferences";
import {
  describeArtifact,
  encodeLayeredJSON,
  arabicContentSHA256,
  layerManifestReceipt,
} from "./layeredContent";
import type { LayerRelease } from "./layeredContentAccess";
import {
  LAYERED_CONTENT_VERSION,
  LAYERED_LIMITS,
  type ArabicManifest,
  type ArabicRow,
  type OutlineRow,
  type ArtifactReceipt,
  type LayerManifest,
  type TranslationManifest,
  type TranslationRow,
} from "./layeredContentContract";
import { OFFLINE_MANIFEST_FORMAT } from "./offlineManifestContract";
import type { LicenseRecordDescriptor } from "./contentLicense";

export const fixtureTime = 1_800_000_000_000;
const example = "https://publisher.example.test";
export const verifiedLicense = {
  sourceKey: "example-arabic",
  sourceName: "Synthetic publisher",
  sourceUrl: example,
  terms: {
    kind: "verified",
    licenseName: "Synthetic fixture",
    licenseUrl: `${example}/terms`,
    permitsDisplay: true,
    permitsRedistribution: true,
    permitsOfflineDistribution: true,
    verifiedAt: fixtureTime - 10_000,
  },
} satisfies LicenseRecordDescriptor;

export type VolumeInput = {
  id: string;
  outline: OutlineRow[];
  passages: ArabicRow[];
};

export class FixtureArtifacts {
  readonly #objects = new Map<string, Uint8Array>();

  async store(value: unknown): Promise<ArtifactReceipt> {
    const bytes = encodeLayeredJSON(value);
    const receipt = await describeArtifact(bytes);
    this.#objects.set(receipt.sha256, bytes);
    return receipt;
  }

  read = async (receipt: ArtifactReceipt): Promise<Uint8Array> => {
    const bytes = this.#objects.get(receipt.sha256);
    if (!bytes) throw new Error("Fixture artifact missing");
    return bytes;
  };

  async pack(volumeId: string, rows: (ArabicRow | TranslationRow)[]) {
    let offset = 1;
    const receipts = await Promise.all(rows.map((row) => describeArtifact(encodeLayeredJSON(row))));
    const entries = rows.map((row, i) => {
      const entry = { ...receipts[i], canonicalId: row.canonicalId, offset };
      offset += entry.byteSize + 1;
      return entry;
    });
    return {
      volumeId,
      count: rows.length,
      pack: await this.store(rows),
      index: await this.store(entries),
    };
  }
}

function manifestFields(collectionId: string, license: LicenseRecordDescriptor) {
  return {
    format: OFFLINE_MANIFEST_FORMAT,
    schemaVersion: LAYERED_CONTENT_VERSION,
    collectionId,
    collectionName: "Corpus fixture",
    minAppVersion: "1.2.0",
    license,
  } as const;
}

export async function buildArabic(
  artifacts: FixtureArtifacts,
  volumes: VolumeInput[],
  license: LicenseRecordDescriptor = verifiedLicense,
  collectionId = "synthetic-corpus",
): Promise<ArabicManifest> {
  const outline: ArabicManifest["outline"] = [];
  const shards: ArabicManifest["shards"] = [];
  let passageCount = 0;
  for (const volume of volumes) {
    const limit = LAYERED_LIMITS.rowsPerShard;
    for (let start = 0; start < volume.outline.length; start += limit) {
      const headings = volume.outline.slice(start, start + limit);
      outline.push({
        volumeId: volume.id,
        count: headings.length,
        object: await artifacts.store(headings),
      });
    }
    for (let start = 0; start < volume.passages.length; start += limit) {
      const rows = volume.passages.slice(start, start + limit);
      const shard = await artifacts.pack(volume.id, rows);
      shards.push({ ...shard, firstPosition: passageCount + 1 });
      passageCount += rows.length;
    }
  }
  return {
    ...manifestFields(collectionId, license),
    kind: "base",
    locale: "ar",
    passageCount,
    outline,
    shards,
    edition: {
      editionId: "example-arabic-print",
      publisher: "Synthetic publisher",
      sourceUrl: example,
      revision: "2026-01",
      snapshotSHA256: "a".repeat(64),
    },
  };
}

export function syntheticVolumes(count: number): VolumeInput[] {
  const sizes = [Math.ceil(count / 2), Math.floor(count / 2)];
  let sequence = 0;
  return sizes.flatMap((size, i) => {
    if (size === 0) return [];
    const id = `volume-${i + 1}`;
    const bookId = `${id}-book`;
    const chapterId = `${bookId}-contents`;
    const outline: OutlineRow[] = [
      { kind: "volume", id, title: `Volume ${i + 1}` },
      { kind: "book", id: bookId, title: "Source book" },
      {
        kind: "chapter",
        id: `${bookId}-empty`,
        bookId,
        title: "Empty chapter",
      },
      { kind: "chapter", id: chapterId, bookId, title: "Chapter with records" },
    ];
    const passages = Array.from({ length: size }, (_, row): ArabicRow => {
      const number = ++sequence;
      const uid = Math.imul(number, 0x9e3779b1) >>> 0;
      return {
        canonicalId: `passage-${uid.toString(36)}`,
        sourceRecordId: `example:${number * 3}`,
        bookId,
        chapterId,
        printedNumbers: row === 2 ? [] : [{ scheme: "fixture-print", label: String(Math.max(1, row)) }],
        text: `نص اصطناعي لا يمثل حديثا ${uid} `.repeat(12).trim(),
        grades:
          row === 0
            ? [
                {
                  grade: "hasan",
                  label: "Synthetic grade",
                  authority: "Synthetic authority",
                  sourceUrl: example,
                },
              ]
            : [],
      };
    });
    return [{ id, outline, passages }];
  });
}

export async function buildTranslation(
  artifacts: FixtureArtifacts,
  arabic: ArabicManifest,
  locale: string,
  revision = "4.2",
  every = 5,
): Promise<TranslationManifest> {
  const shards: TranslationManifest["shards"] = [];
  let passageCount = 0;
  for (const source of arabic.shards) {
    const passages: ArabicRow[] = JSON.parse(
      new TextDecoder().decode(await artifacts.read(source.pack)),
    );
    const translations = passages
      .filter((_, i) => (source.firstPosition + i) % every === 0)
      .map(({ canonicalId, sourceRecordId }): TranslationRow => ({
        canonicalId,
        sourceRecordId: `${locale}:${sourceRecordId}`,
        printedNumbers: [],
        text: `Synthetic ${locale} sentence for ${sourceRecordId} revision ${revision}. `
          .repeat(5)
          .trim(),
      }));
    if (translations.length === 0) continue;
    shards.push({
      ...(await artifacts.pack(source.volumeId, translations)),
      arabicIndexSHA256: source.index.sha256,
    });
    passageCount += translations.length;
  }
  return {
    ...manifestFields(arabic.collectionId, {
      ...verifiedLicense,
      sourceKey: `example-${locale}`,
    }),
    kind: "pack",
    locale,
    passageCount,
    shards,
    arabicContentSHA256: await arabicContentSHA256(arabic),
    edition: {
      editionId: `example-${locale.toLowerCase()}-print`,
      publisher: "Synthetic translation publisher",
      sourceUrl: example,
      revision,
      snapshotSHA256: "b".repeat(64),
    },
  };
}

export async function grantRelease(
  manifest: LayerManifest,
  expiresAt = fixtureTime + 100_000,
): Promise<LayerRelease> {
  return {
    manifest,
    currentLicense: manifest.license,
    grant: {
      manifestSHA256: (await layerManifestReceipt(manifest)).sha256,
      expiresAt,
    },
  };
}

export function fixtureTranslationReviews(
  volumes: VolumeInput[],
  layer: TranslationManifest,
  every: number,
) {
  const passages = volumes.flatMap((volume) => volume.passages);
  const ids = new Set(passages.map((row) => row.canonicalId));
  return reviewedAliasLookup(
    passages
      .filter((_, i) => (i + 1) % every === 0)
      .map(({ canonicalId, sourceRecordId }) => ({
        collectionId: layer.collectionId,
        canonicalId,
        reviewRef: "synthetic-alignment",
        arabicContentSHA256: layer.arabicContentSHA256,
        address: {
          kind: "edition",
          collectionId: layer.collectionId,
          editionId: layer.edition.editionId,
          snapshotSHA256: layer.edition.snapshotSHA256,
          sourceRecordId: `${layer.locale}:${sourceRecordId}`,
        },
      })),
    (collectionId, canonicalId) => collectionId === layer.collectionId && ids.has(canonicalId),
  );
}
