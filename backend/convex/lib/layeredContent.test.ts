import { readFile } from "node:fs/promises";
import process from "node:process";
import { gzipSync } from "node:zlib";
import { getDocumentSize } from "convex/values";
import { beforeAll, describe, expect, test } from "vitest";
import { parseCanonicalLink } from "./canonicalLinks";
import type { LicenseRecordDescriptor } from "./contentLicense";
import { canonicalHadithIdentity } from "./contentPolicy";
import {
  arabicContentSHA256,
  encodeLayeredJSON,
  layerManifestReceipt,
  validateLayerManifest,
  verifyArabicLayer,
  verifyTranslationLayer,
} from "./layeredContent";
import { planLayerDownload } from "./layeredContentAccess";
import {
  reviewedAliasLookup,
  validateReviewedCrosswalk,
  validateSavedReferenceShard,
} from "./layeredContentReferences";
import { LAYERED_LIMITS, type ArabicManifest, type TranslationManifest } from "./layeredContentContract";
import {
  buildArabic,
  buildTranslation,
  FixtureArtifacts,
  fixtureTime,
  grantRelease,
  syntheticVolumes,
  verifiedLicense,
  fixtureTranslationReviews,
  type VolumeInput,
} from "./layeredContent.test-helper";
import { OFFLINE_MANIFEST_FORMAT } from "./offlineManifestContract";

describe("layered corpus manifest", () => {
  test("does not reinterpret a v2 manifest as a layered release", () => {
    expect(() =>
      validateLayerManifest({
        format: OFFLINE_MANIFEST_FORMAT,
        schemaVersion: 2,
      }),
    ).toThrow("manifest");
  });

  const artifacts = new FixtureArtifacts();
  const volumes = syntheticVolumes(7_277);
  let arabic: ArabicManifest;
  let english: TranslationManifest;
  let russian: TranslationManifest;

  beforeAll(async () => {
    arabic = await buildArabic(artifacts, volumes);
    english = await buildTranslation(artifacts, arabic, "en");
    russian = await buildTranslation(artifacts, arabic, "ru", "2.0", 17);
  });

  test("validates a full multi-volume Arabic edition and editions with different coverage", async () => {
    const verified = await verifyArabicLayer(arabic, artifacts.read);
    expect(arabic.passageCount).toBe(7_277);
    expect(arabic.shards).toHaveLength(16);
    expect(arabic.shards[8]).toMatchObject({
      volumeId: "volume-2",
      firstPosition: 3_640,
    });
    expect(volumes[0].passages[0].printedNumbers).toEqual(volumes[0].passages[1].printedNumbers);
    expect(volumes[0].passages[2]).toMatchObject({
      printedNumbers: [],
      grades: [],
    });
    expect(volumes[0].outline[2]).toMatchObject({ title: "Empty chapter" });
    expect(volumes[0].passages.some((row) => row.chapterId === volumes[0].outline[2].id)).toBe(false);
    expect(english.passageCount).toBe(1_455);
    expect(russian.passageCount).toBe(428);
    await verifyTranslationLayer(
      english,
      artifacts.read,
      verified,
      fixtureTranslationReviews(volumes, english, 5),
    );
    await verifyTranslationLayer(
      russian,
      artifacts.read,
      verified,
      fixtureTranslationReviews(volumes, russian, 17),
    );
    const reordered = syntheticVolumes(8);
    const id = reordered[0].passages[0].canonicalId;
    [reordered[0].passages[0], reordered[0].passages[1]] = [
      reordered[0].passages[1],
      reordered[0].passages[0],
    ];
    const changed = await buildArabic(artifacts, reordered);
    const changedIndex = await verifyArabicLayer(changed, artifacts.read);
    expect(changedIndex.indexes.get(changed.shards[0].index.sha256)?.ids.get(id)).toBe(1);
  });

  test("preserves a book and chapter that continue into the next volume", async () => {
    const [first, second] = syntheticVolumes(4);
    second.outline = [second.outline[0], ...first.outline.slice(1)];
    second.passages = second.passages.map((row) => ({
      ...row,
      bookId: first.passages[0].bookId,
      chapterId: first.passages[0].chapterId,
    }));
    const manifest = await buildArabic(artifacts, [first, second]);
    expect((await verifyArabicLayer(manifest, artifacts.read)).indexes.size).toBe(2);
    expect(manifest.shards.map((shard) => shard.volumeId)).toEqual([first.id, second.id]);
  });

  test("retains publisher sequence when passages return to an earlier Contents book", async () => {
    const [first, second] = syntheticVolumes(6);
    for (const volume of [first, second]) {
      volume.outline = volume.outline.filter((heading) => heading.kind !== "chapter");
      volume.passages = volume.passages.map(({ chapterId: _chapterId, ...row }) => row);
    }
    const revisitedBook = first.passages[0].bookId;
    const interveningBook = "publisher-book";
    first.outline.push({ kind: "book", id: interveningBook, title: "Publisher book" });
    first.passages[1].bookId = interveningBook;
    const grouped = await buildArabic(artifacts, [first, second]);
    await expect(verifyArabicLayer(grouped, artifacts.read)).rejects.toThrow("passage book order");

    const manifest = { ...grouped, passageOrder: "source" } as const;
    const verified = await verifyArabicLayer(manifest, artifacts.read);
    const firstIndex = verified.indexes.get(manifest.shards[0].index.sha256);
    expect(first.passages[2].bookId).toBe(revisitedBook);
    expect([...firstIndex!.ids.keys()]).toEqual(first.passages.map((row) => row.canonicalId));
    expect(verified.contentSHA256).not.toBe(await arabicContentSHA256(grouped));

    const wrongBook = { ...first, passages: [{ ...first.passages[0], bookId: "undeclared" }] };
    const wrongBase = await buildArabic(artifacts, [wrongBook]);
    await expect(
      verifyArabicLayer({ ...wrongBase, passageOrder: "source" }, artifacts.read),
    ).rejects.toThrow("membership");
    const chaptered = await buildArabic(artifacts, syntheticVolumes(4));
    await expect(
      verifyArabicLayer({ ...chaptered, passageOrder: "source" }, artifacts.read),
    ).rejects.toThrow("source order chapter");
    await expect(
      verifyArabicLayer({
        ...manifest,
        shards: [
          { ...manifest.shards[1], firstPosition: 1 },
          { ...manifest.shards[0], firstPosition: manifest.shards[1].count + 1 },
        ],
      }, artifacts.read),
    ).rejects.toThrow("passage book order");
  });

  test("keeps Saved IDs outside static content and binds each map to one Arabic index", () => {
    const first = arabic.shards[0];
    const ids = Array.from(
      { length: first.count },
      (_, i) => `fixturedeploymentdatabase${String(i).padStart(8, "0")}`,
    );
    const sample = { indexSHA256: first.index.sha256, ids };
    expect(validateSavedReferenceShard(sample, first)).toEqual(sample);
    expect(() => validateSavedReferenceShard(sample, arabic.shards[1])).toThrow("binding");
    expect(() =>
      validateSavedReferenceShard({ ...sample, ids: [...ids.slice(0, -1), ids[0]] }, first),
    ).toThrow("binding");
    expect(() => validateLayerManifest({ ...arabic, savedReferences: sample })).toThrow(
      "manifest shape",
    );
  });

  test("rejects oversized receipts, bad ranges, wrong hierarchy, duplicate identities and altered bytes", async () => {
    const volume = syntheticVolumes(3)[0];
    const base = await buildArabic(artifacts, [volume]);
    const shard = base.shards[0];
    for (const modified of [
      { ...shard, count: LAYERED_LIMITS.rowsPerShard + 1 },
      {
        ...shard,
        index: { ...shard.index, byteSize: LAYERED_LIMITS.indexBytes + 1 },
      },
      {
        ...shard,
        pack: { ...shard.pack, byteSize: LAYERED_LIMITS.packBytes + 1 },
      },
      { ...shard, firstPosition: 2 },
    ]) {
      expect(() => validateLayerManifest({ ...base, shards: [modified] })).toThrow();
    }

    const index = JSON.parse(new TextDecoder().decode(await artifacts.read(shard.index)));
    index[0].offset++;
    const brokenRange = {
      ...base,
      shards: [{ ...shard, index: await artifacts.store(index) }],
    };
    await expect(verifyArabicLayer(brokenRange, artifacts.read)).rejects.toThrow("byte range");
    await expect(
      verifyArabicLayer(base, async (receipt) => {
        const bytes = await artifacts.read(receipt);
        return bytes.map((byte, i) => (i === 3 ? byte ^ 1 : byte));
      }),
    ).rejects.toThrow("digest");

    const duplicate = {
      ...volume.passages[1],
      canonicalId: volume.passages[0].canonicalId,
    };
    const wrongChapter = {
      ...volume.passages[1],
      chapterId: "missing-chapter",
    };
    for (const [invalid, problem] of [
      [duplicate, "duplicate"],
      [wrongChapter, "membership"],
    ] as const) {
      const broken = await buildArabic(artifacts, [
        { ...volume, passages: [volume.passages[0], invalid] },
      ]);
      await expect(verifyArabicLayer(broken, artifacts.read)).rejects.toThrow(problem);
    }
    const invalidOutline = await buildArabic(artifacts, [
      {
        ...volume,
        outline: volume.outline.filter((heading) => heading.kind !== "book"),
      },
    ]);
    await expect(verifyArabicLayer(invalidOutline, artifacts.read)).rejects.toThrow("chapter book");
  });

  test("rejects extra translation content, incompatible Arabic revisions and exact-locale fallback", async () => {
    const arabicReadback = await verifyArabicLayer(arabic, artifacts.read);
    const reviewed = fixtureTranslationReviews(volumes, english, 5);
    await expect(
      verifyTranslationLayer(
        { ...english, arabicContentSHA256: "5".repeat(64) },
        artifacts.read,
        arabicReadback,
        reviewed,
      ),
    ).rejects.toThrow("Arabic revision");

    const shard = english.shards[0];
    const punctured = await artifacts.pack(shard.volumeId, [
      {
        canonicalId: "absent-in-arabic",
        sourceRecordId: "synthetic-999",
        printedNumbers: [],
        text: "Test",
      },
    ]);
    await expect(
      verifyTranslationLayer(
        {
          ...english,
          passageCount: 1,
          shards: [{ ...punctured, arabicIndexSHA256: shard.arabicIndexSHA256 }],
        },
        artifacts.read,
        arabicReadback,
        reviewed,
      ),
    ).rejects.toThrow("passage membership");
    const firstTranslation = volumes[0].passages[4];
    const misaligned = await artifacts.pack(shard.volumeId, [
      {
        canonicalId: volumes[0].passages[5].canonicalId,
        sourceRecordId: `en:${firstTranslation.sourceRecordId}`,
        printedNumbers: [],
        text: "Text attached to the wrong existing Arabic passage",
      },
    ]);
    await expect(
      verifyTranslationLayer(
        {
          ...english,
          passageCount: 1,
          shards: [{ ...misaligned, arabicIndexSHA256: shard.arabicIndexSHA256 }],
        },
        artifacts.read,
        arabicReadback,
        reviewed,
      ),
    ).rejects.toThrow("reviewed translation membership");

    const updated = await verifyArabicLayer(
      { ...arabic, edition: { ...arabic.edition, revision: "2026-02" } },
      artifacts.read,
    );
    await expect(
      verifyTranslationLayer(
        { ...english, arabicContentSHA256: updated.contentSHA256 },
        artifacts.read,
        updated,
        reviewed,
      ),
    ).rejects.toThrow("reviewed translation membership");

    const base = await grantRelease(arabic);
    const release = await grantRelease(english);
    expect(
      await planLayerDownload(base, { locale: "en-GB", release }, new Set(), fixtureTime),
    ).toBeNull();
  });

  test("allows a translation to split one Arabic shard without losing passage order", async () => {
    const candidates = volumes[0].passages.slice(0, 10);
    const source = english.shards[0];
    const rows = [candidates[4], candidates[9]].map((row) => ({
      canonicalId: row.canonicalId,
      sourceRecordId: `en:${row.sourceRecordId}`,
      printedNumbers: [],
      text: "Synthetic translation",
    }));
    const shards = await Promise.all(
      rows.map(async (row) => ({
        ...(await artifacts.pack(source.volumeId, [row])),
        arabicIndexSHA256: source.arabicIndexSHA256,
      })),
    );
    const edition = { ...english, passageCount: 2, shards };
    const base = await verifyArabicLayer(arabic, artifacts.read);
    const reviewed = fixtureTranslationReviews(volumes, english, 5);
    await verifyTranslationLayer(edition, artifacts.read, base, reviewed);
    await expect(
      verifyTranslationLayer(
        { ...edition, shards: [...shards].reverse() },
        artifacts.read,
        base,
        reviewed,
      ),
    ).rejects.toThrow("passage membership");
    expect(
      await planLayerDownload(
        await grantRelease(arabic),
        { locale: "en", release: await grantRelease(edition) },
        new Set(),
        fixtureTime,
      ),
    ).not.toBeNull();
  });

  test("plans Arabic once, a selected locale only, and a translation-only update", async () => {
    const base = await grantRelease(arabic);
    const selected = {
      locale: "en",
      release: await grantRelease(english, fixtureTime + 1_000),
    };
    const noCache = new Set<string>();
    const arabicOnly = (await planLayerDownload(base, null, noCache, fixtureTime))!;
    const cold = (await planLayerDownload(base, selected, noCache, fixtureTime))!;
    const arabicCached = new Set(arabicOnly.missing.map((object) => object.sha256));
    const selectedReceipts = english.shards.flatMap((shard) => [shard.index, shard.pack]);
    expect(cold.offlineAccessUntil).toBe(fixtureTime + 1_000);
    expect(cold.arabicAccess).toEqual(base.grant);
    expect(cold.translationAccess).toEqual(selected.release.grant);
    expect(
      await planLayerDownload(base, selected, arabicCached, cold.translationAccess!.expiresAt),
    ).toBeNull();
    expect(
      await planLayerDownload(base, null, arabicCached, cold.translationAccess!.expiresAt),
    ).toMatchObject({
      arabicAccess: base.grant,
      translationAccess: null,
      missing: [],
    });
    expect(cold.missing).toEqual([...arabicOnly.missing, ...selectedReceipts]);
    expect((await planLayerDownload(base, selected, arabicCached, fixtureTime))?.missing).toEqual(
      selectedReceipts,
    );
    const installed = new Set(cold.missing.map((object) => object.sha256));
    expect((await planLayerDownload(base, selected, installed, fixtureTime))?.missing).toEqual([]);
    const correction = await buildTranslation(artifacts, arabic, "en", "4.3");
    const corrected = { locale: "en", release: await grantRelease(correction) };
    const update = (await planLayerDownload(base, corrected, installed, fixtureTime))!;
    expect(update.missing).toEqual(correction.shards.flatMap((shard) => [shard.index, shard.pack]));
    // Reuse a retained, independently eligible prior translation on rollback.
    expect((await planLayerDownload(base, selected, installed, fixtureTime))?.missing).toEqual([]);
    expect(
      await planLayerDownload(
        base,
        {
          ...selected,
          release: { ...selected.release, withdrawnAt: fixtureTime },
        },
        installed,
        fixtureTime,
      ),
    ).toBeNull();
  });

  test("checks current rights and exact release receipts even when every artifact is cached", async () => {
    const base = await grantRelease(arabic);
    const installed = new Set(
      (await planLayerDownload(base, null, new Set(), fixtureTime))!.missing.map((r) => r.sha256),
    );
    expect(await planLayerDownload(base, null, installed, base.grant.expiresAt)).toBeNull();
    expect(
      await planLayerDownload(
        { ...base, grant: { ...base.grant, revokedAt: fixtureTime } },
        null,
        installed,
        fixtureTime,
      ),
    ).toBeNull();
    expect(
      await planLayerDownload(
        {
          ...base,
          currentLicense: {
            ...verifiedLicense,
            terms: {
              ...verifiedLicense.terms,
              permitsOfflineDistribution: false,
            },
          },
        },
        null,
        installed,
        fixtureTime,
      ),
    ).toBeNull();
    expect(
      await planLayerDownload(
        {
          ...base,
          manifest: {
            ...arabic,
            edition: { ...arabic.edition, revision: "altered" },
          },
        },
        null,
        installed,
        fixtureTime,
      ),
    ).toBeNull();
    const differentArabic = await grantRelease({
      ...arabic,
      edition: { ...arabic.edition, snapshotSHA256: "4".repeat(64) },
    });
    expect(
      await planLayerDownload(
        differentArabic,
        { locale: "en", release: await grantRelease(english) },
        installed,
        fixtureTime,
      ),
    ).toBeNull();
  });

  test("preserves legacy routes and provider keys unless an exact alias is explicitly reviewed", () => {
    const legacy = {
      kind: "legacy",
      provider: "sunnah_now",
      collectionSlug: "bukhari",
      providerHadithId: "1000",
    } as const;
    const introduction = {
      ...legacy,
      collectionSlug: "muslim",
      providerHadithId: "0",
    };
    const canonicalId = volumes[0].passages[0].canonicalId;
    const editionAddress = {
      kind: "edition",
      collectionId: arabic.collectionId,
      editionId: arabic.edition.editionId,
      snapshotSHA256: arabic.edition.snapshotSHA256,
      sourceRecordId: volumes[0].passages[0].sourceRecordId,
    } as const;
    const alias = {
      address: legacy,
      collectionId: arabic.collectionId,
      canonicalId,
      reviewRef: "synthetic-review-1",
    };
    const member = (collection: string, passage: string) =>
      collection === arabic.collectionId && passage === canonicalId;
    const lookup = reviewedAliasLookup([alias], member);
    expect(parseCanonicalLink("https://hadithly.app/hadith/bukhari/1000")).toEqual({
      collectionSlug: "bukhari",
      providerHadithId: "1000",
    });
    expect(parseCanonicalLink("https://hadithly.app/hadith/muslim/0")).toEqual({
      collectionSlug: "muslim",
      providerHadithId: "0",
    });
    expect(canonicalHadithIdentity(legacy).canonicalId).toBe("sunnah_now:bukhari:1000");
    expect(canonicalHadithIdentity(introduction).canonicalId).toBe("sunnah_now:muslim:0");
    expect(lookup(legacy)).toEqual({
      collectionId: arabic.collectionId,
      canonicalId,
    });
    expect(lookup(introduction)).toBeNull();
    expect(() =>
      reviewedAliasLookup([{ ...alias, address: { ...legacy, providerHadithId: "1000/" } }], member),
    ).toThrow("legacy corpus address");
    expect(() => reviewedAliasLookup([alias, alias], member)).toThrow("ambiguous");
    expect(() => reviewedAliasLookup([{ ...alias, reviewRef: "" }], member)).toThrow("alias");
    expect(
      validateReviewedCrosswalk({
        from: [legacy],
        to: ["separate-source-a", "separate-source-b"].map((sourceRecordId) => ({
          ...editionAddress,
          sourceRecordId,
          editionId: "comparison-edition",
        })),
        relation: "split",
        reviewRef: "synthetic-review-2",
      }).relation,
    ).toBe("split");
    expect(lookup(editionAddress)).toBeNull();
  });

  test("records reproducible manifest, shard, network and reference-map sizes", async () => {
    const referenceSizes = volumes.flatMap((volume) => volume.passages.map((row) => row.canonicalId));
    const priorReferences = referenceSizes.map(
      (_, i) => `fixturedeploymentdatabase${String(i).padStart(8, "0")}`,
    );
    const referenceMapBytes = encodeLayeredJSON({
      indexSHA256: "a".repeat(64),
      ids: priorReferences,
    }).length;
    const perShardReferenceBytes = Math.max(
      ...arabic.shards.map(
        (shard) =>
          encodeLayeredJSON({
            indexSHA256: shard.index.sha256,
            ids: priorReferences.slice(shard.firstPosition - 1, shard.firstPosition - 1 + shard.count),
          }).length,
      ),
    );
    const layers = [arabic, english, russian];
    const receipt = await Promise.all(layers.map((layer) => layerManifestReceipt(layer)));
    const allObjects = layers.flatMap((layer) => [
      ...(layer.kind === "base" ? layer.outline.map((shard) => shard.object) : []),
      ...layer.shards.flatMap((shard) => [shard.index, shard.pack]),
    ]);
    const grants = await Promise.all(layers.map((layer) => grantRelease(layer)));
    const databaseRows = [
      getDocumentSize({
        collectionId: arabic.collectionId,
        arabicRelease: "fixturebaseeditionrow12345678901",
        selectedRelease: "fixturetranslationrow123456789012",
      }),
      ...grants.slice(0, 2).flatMap((release) => [
        getDocumentSize({ manifest: release.manifest, grantId: "fixturegrantrow12345678901234567" }),
        getDocumentSize({
          manifestSHA256: release.grant.manifestSHA256,
          expiresAt: release.grant.expiresAt,
          licenseId: "fixturelicenserow123456789012345",
        }),
        getDocumentSize(release.currentLicense),
      ]),
    ];
    const locatorBytes = getDocumentSize({
      collectionId: arabic.collectionId,
      arabicContentSHA256: "a".repeat(64),
      canonicalId: volumes[0].passages[0].canonicalId,
      indexSHA256: arabic.shards[0].index.sha256,
      position: 1,
    });
    const sample = {
      databaseRows,
      databaseBytes: databaseRows.reduce((total, bytes) => total + bytes, 0),
      locatorBytes,
      estimatedLocatorEditionBytes: locatorBytes * arabic.passageCount,
      manifestBytes: receipt.map((r) => r.byteSize),
      maxArabicIndexBytes: Math.max(...arabic.shards.map((shard) => shard.index.byteSize)),
      maxArabicPackBytes: Math.max(...arabic.shards.map((shard) => shard.pack.byteSize)),
      maxTranslationIndexBytes: Math.max(
        ...[...english.shards, ...russian.shards].map((shard) => shard.index.byteSize),
      ),
      maxTranslationPackBytes: Math.max(
        ...[...english.shards, ...russian.shards].map((shard) => shard.pack.byteSize),
      ),
      maxOutlineBytes: Math.max(...arabic.outline.map((shard) => shard.object.byteSize)),
      referenceMapBytes,
      perShardReferenceBytes,
      layerCosts: await Promise.all(
        layers.map(async (layer) => {
          const indexes = [
            ...(layer.kind === "base" ? layer.outline.map((shard) => shard.object) : []),
            ...layer.shards.map((shard) => shard.index),
          ];
          const gzipBytes = await Promise.all(
            indexes.map(async (index) => gzipSync(await artifacts.read(index)).length),
          );
          const packBytes = layer.shards.reduce((sum, shard) => sum + shard.pack.byteSize, 0);
          return {
            objects: indexes.length + layer.shards.length,
            indexAndOutlineDecodedBytes: indexes.reduce((sum, index) => sum + index.byteSize, 0),
            transferBytes: gzipBytes.reduce((sum, bytes) => sum + bytes, packBytes),
          };
        }),
      ),
      uniqueObjects: new Set(allObjects.map((r) => r.sha256)).size,
    };
    expect(sample.referenceMapBytes).toBeGreaterThan(250_000);
    expect(sample.perShardReferenceBytes).toBeLessThan(20_000);
    expect(sample.manifestBytes.every((bytes) => bytes < LAYERED_LIMITS.manifestBytes)).toBe(true);
    expect(sample.maxArabicIndexBytes).toBeLessThan(LAYERED_LIMITS.indexBytes);
    if (process.env.HAD66_MEASURE === "1") console.info(JSON.stringify(sample));
  });

  test.runIf(Boolean(process.env.HAD66_LOCAL_STRUCTURE))(
    "reads the private HAD-61 edition projection without a delivery grant",
    async () => {
      const path = process.env.HAD66_LOCAL_STRUCTURE!;
      const projection: {
        volumes: VolumeInput[];
        edition: ArabicManifest["edition"];
        license: LicenseRecordDescriptor;
        summary: unknown;
      } = JSON.parse(await readFile(path, "utf8"));
      const local = await buildArabic(
        artifacts,
        projection.volumes,
        projection.license,
        "local-validation-only",
      );
      local.edition = projection.edition;
      expect((await verifyArabicLayer(local, artifacts.read)).indexes.size).toBe(4);
      expect(local.passageCount).toBe(1_903);
      expect(projection.volumes.map((volume) => volume.passages.length)).toEqual([982, 921]);
      expect(
        projection.volumes
          .flatMap((volume) => volume.outline)
          .filter((heading) => heading.kind === "book"),
      ).toHaveLength(61);
      expect(projection.summary).toEqual({
        volumes: [982, 921],
        books: 61,
        chapters: 701,
        emptyChapters: 46,
        unnumbered: 71,
        repeatedBookNumbers: 5,
      });
      expect(projection.license.terms.kind).toBe("unverified");
      expect(
        await planLayerDownload(await grantRelease(local), null, new Set(), fixtureTime),
      ).toBeNull();
    },
  );
});
