/// <reference types="vite/client" />

import { execFileSync } from "node:child_process";
import { convexTest } from "convex-test";
import { makeFunctionReference } from "convex/server";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import schema from "./schema";
import { layerObjects, locatorBucket } from "./lib/layeredRelease";
import { describeArtifact, encodeLayeredJSON, layerManifestReceipt } from "./lib/layeredContent";
import { authorizeArtifact } from "./layeredContent";
import type { LayerManifest } from "./lib/layeredContentContract";
import {
  buildArabic, buildTranslation, FixtureArtifacts, fixtureTime, syntheticVolumes, verifiedLicense,
} from "./lib/layeredContent.test-helper";

const deployment = () => convexTest(schema, import.meta.glob("./**/*.ts"));
type Deployment = ReturnType<typeof deployment>;
const admin = internal.layeredContentAdmin;
const reader = api.layeredContent;
const wire = { schemaVersion: 3 } as const;
const owner = { subject: "reader-a", tokenIdentifier: "https://fixture.example|reader-a" };
const other = { subject: "reader-b", tokenIdentifier: "https://fixture.example|reader-b" };

beforeEach(() => {
  vi.stubEnv("HADITHLY_LAYERED_CONTENT_ENABLED", "true");
  vi.stubEnv("CONVEX_CLOUD_URL", "http://127.0.0.1:3210");
  vi.useFakeTimers();
  vi.setSystemTime(fixtureTime);
});
afterEach(() => {
  vi.unstubAllEnvs();
  vi.useRealTimers();
});

function insertLicense(t: Deployment, license: LayerManifest["license"]) {
  return t.run(ctx => ctx.db.insert("licenseRecords", { ...license, createdAt: fixtureTime, updatedAt: fixtureTime }));
}

async function upload(t: Deployment, artifacts: FixtureArtifacts, receipt: { sha256: string; byteSize: number }) {
  const bytes = await artifacts.read(receipt);
  const storageId = await t.run(ctx => ctx.storage.store(new Blob([Uint8Array.from(bytes)], { type: "application/json" })));
  return { ...receipt, storageId };
}

function sunnahFixtureEdition(locale: "ar" | "en") {
  return {
    editionId: `sunnah-now-bukhari-${locale}`,
    publisher: "Sunnah.now",
    revision: "v0.1.1",
    sourceUrl: "https://github.com/sunnah-now/database/releases/download/v0.1.1/bukhari.zip",
    snapshotSHA256: "a".repeat(64),
  };
}

async function fixture(t: Deployment, count = 20, source: "synthetic" | "sunnah" = "synthetic", rowsPerVolume?: number) {
  const artifacts = new FixtureArtifacts();
  const original = syntheticVolumes(count);
  const volumes = rowsPerVolume ? Array.from({ length: Math.ceil(count / rowsPerVolume) }, (_, index) => {
    const id = `fixture-volume-${index}`, bookId = `${id}-book`, chapterId = `${id}-chapter`;
    return {
      id,
      outline: [{ kind: "volume" as const, id, title: "Synthetic volume" },
        { kind: "book" as const, id: bookId, title: "Synthetic book" },
        { kind: "chapter" as const, id: chapterId, bookId, title: "Synthetic chapter" }],
      passages: original.flatMap(volume => volume.passages)
        .slice(index * rowsPerVolume, (index + 1) * rowsPerVolume).map(row => ({ ...row, bookId, chapterId })),
    };
  }) : original;
  const arabic = await buildArabic(
    artifacts, volumes, verifiedLicense, source === "sunnah" ? "bukhari" : undefined
  );
  const base = source === "sunnah" ? { ...arabic, edition: sunnahFixtureEdition("ar") } : arabic;
  const stage = async (
    manifest: LayerManifest,
    options: {
      account?: string; expiresAt?: number; skipUpload?: boolean;
      arabicReleaseId?: Id<"layeredContentReleases">;
      brokenReview?: boolean; reviewEvery?: number;
    } = {},
  ) => {
    const { sha256 } = await layerManifestReceipt(manifest);
    const licenseId = await insertLicense(t, manifest.license);
    const grantId = await t.mutation(admin.issueLayerGrant, {
      licenseId, manifestSHA256: sha256, expiresAt: options.expiresAt ?? fixtureTime + 10_000,
      audience: options.account ? { kind: "account", tokenIdentifier: options.account } : { kind: "public" },
    });
    const unique = new Map(layerObjects(manifest).map(receipt => [receipt.sha256, receipt]));
    const objects = options.skipUpload ? [] : await Promise.all([...unique.values()].map(receipt => upload(t, artifacts, receipt)));
    let reviewReceipt;
    if (manifest.kind === "pack") {
      const aliases = volumes.flatMap(volume => volume.passages).filter((_, i) => (i + 1) % (options.reviewEvery ?? 5) === 0)
        .map((row, i) => ({
          address: { kind: "edition", collectionId: base.collectionId, editionId: manifest.edition.editionId,
            snapshotSHA256: manifest.edition.snapshotSHA256, sourceRecordId: `${manifest.locale}:${row.sourceRecordId}` },
          collectionId: base.collectionId,
          canonicalId: options.brokenReview && i === 0 ? volumes[0].passages[0].canonicalId : row.canonicalId,
          arabicContentSHA256: manifest.arabicContentSHA256, reviewRef: "fixture-reviewed-alignment",
        }));
      reviewReceipt = await upload(t, artifacts, await artifacts.store(aliases));
    }
    const id = await t.action(admin.stageLayer, {
      manifest, grantId, objects, arabicReleaseId: options.arabicReleaseId, reviewReceipt,
    });
    return { id, sha256, licenseId, grantId, reviewReceipt };
  };
  const publish = (releaseId: Id<"layeredContentReleases">, previous: string | null = null) =>
    t.mutation(admin.activateLayer, { releaseId, expectedActiveManifestSHA256: previous });
  return { artifacts, base, volumes, stage, publish };
}

function asset(arabic: string, edition: string, object: string) {
  return `/content/layered/${arabic}/${edition}/${object}`;
}

test("activates only the granted publisher correction and reuses verified shards on replay and rollback", async () => {
  const t = deployment();
  const { artifacts, publish } = await fixture(t);
  const layers: { manifest: LayerManifest; objects: unknown[] }[] = JSON.parse(execFileSync(
    "python3", ["-B", "../scripts/content/test_schedule_hadeethenc.py", "--fixture"],
    { encoding: "utf8", maxBuffer: 2_000_000, timeout: 30_000 },
  ));
  const [original, correction] = layers;
  const licenseId = await insertLicense(t, original.manifest.license);
  await expect(t.mutation(admin.issueLayerGrant, {
    licenseId, manifestSHA256: (await layerManifestReceipt(original.manifest)).sha256,
    expiresAt: fixtureTime + 10_000, audience: { kind: "public" },
  })).rejects.toThrow("INVALID_LAYER_RIGHTS");
  const known = new Set<string>();
  async function prepare(layer: typeof original) {
    for (const object of layer.objects) await artifacts.store(object);
    const manifest = { ...layer.manifest, license: { ...layer.manifest.license, terms: verifiedLicense.terms } };
    const { sha256 } = await layerManifestReceipt(manifest);
    const licenseId = await insertLicense(t, manifest.license);
    const grantId = await t.mutation(admin.issueLayerGrant, {
      licenseId, manifestSHA256: sha256, expiresAt: fixtureTime + 10_000, audience: { kind: "public" },
    });
    const missing = layerObjects(manifest).filter(receipt => !known.has(receipt.sha256));
    const objects = await Promise.all(missing.map(receipt => upload(t, artifacts, receipt)));
    for (const receipt of missing) known.add(receipt.sha256);
    return { sha256, args: { manifest, grantId, objects } };
  }
  const read = async (sha: string, text: string) => {
    const active = await t.query(reader.getLayeredManifest, { ...wire, collectionId: original.manifest.collectionId });
    if (!active) throw new Error("Missing active publisher manifest");
    expect(active.arabic.access.manifestSHA256).toBe(sha);
    const response = await t.fetch(asset(sha, sha, active.arabic.manifest.shards[0].pack.sha256));
    expect(response.status).toBe(200);
    expect((await response.json())[0]).toMatchObject({
      text, canonicalId: "7fffad46-0f3b-4b48-a5df-a2dfe734cf9b", publisherDetails: { attribution: "Publisher" },
    });
  };
  const first = await prepare(original);
  const prior = await t.action(admin.stageLayer, first.args);
  await publish(prior);
  const next = await prepare(correction);
  expect(first.args.objects).toHaveLength(5);
  expect(next.args.objects).toHaveLength(2);
  await expect(t.action(admin.stageLayer, { ...next.args, grantId: first.args.grantId }))
    .rejects.toThrow("LAYER_GRANT_MISMATCH");
  await expect(t.action(admin.stageLayer, { ...next.args, objects: next.args.objects.slice(1) }))
    .rejects.toThrow("MISSING_LAYER_OBJECT");
  await read(first.sha256, "Original");
  const updated = await t.action(admin.stageLayer, next.args);
  expect(await t.action(admin.stageLayer, { ...next.args, objects: [] })).toBe(updated);
  await expect(publish(updated)).rejects.toThrow("LAYER_POINTER_CHANGED");
  await read(first.sha256, "Original");
  await publish(updated, first.sha256);
  await publish(updated, first.sha256);
  await read(next.sha256, "Correction");
  await publish(prior, next.sha256);
  await read(first.sha256, "Original");
}, 40_000);

test("serves translated chapter titles only as exact private English manifest members", async () => {
  const t = deployment();
  const f = await fixture(t, 20, "sunnah");
  const base = await f.stage(f.base, { account: owner.tokenIdentifier });
  await f.publish(base.id);
  const english = { ...await buildTranslation(f.artifacts, f.base, "en"), edition: sunnahFixtureEdition("en") };
  const legacy = await f.stage(english, { arabicReleaseId: base.id, account: owner.tokenIdentifier });
  await f.publish(legacy.id);
  const french = await buildTranslation(f.artifacts, f.base, "fr");
  const differentLocale = await f.stage(french, { arabicReleaseId: base.id });
  await f.publish(differentLocale.id);
  const arabicHeading = f.volumes[0].outline.find(heading => heading.kind === "chapter")!;
  const original = f.base.outline[0];
  const rows = [{ headingId: arabicHeading.id, title: " Exact source title " }];
  const translatedObject = await f.artifacts.store(rows);
  const translatedOutline = [{
    volumeId: original.volumeId,
    arabicOutlineSHA256: original.object.sha256,
    count: 1,
    object: translatedObject,
  }];
  const pack = { ...english, minAppVersion: "0.1.1", translatedOutline };
  await expect(f.stage(pack, { arabicReleaseId: base.id })).rejects.toThrow("LAYER_GRANT_MISMATCH");

  const expiresAt = fixtureTime + 5_000;
  const staged = await f.stage(pack, {
    account: owner.tokenIdentifier, arabicReleaseId: base.id, expiresAt,
  });
  const wrongAudience = await f.stage({ ...pack, minAppVersion: "0.1.2" }, {
    account: other.tokenIdentifier, arabicReleaseId: base.id,
  });
  await expect(f.publish(wrongAudience.id)).rejects.toThrow("INELIGIBLE_TRANSLATED_OUTLINE_AUDIENCE");

  const ownerView = t.withIdentity(owner);
  const args = { ...wire, collectionId: f.base.collectionId, locale: "en" };
  const optIn = { ...args, translatedOutlineVersion: 1 } as const;
  expect((await ownerView.query(reader.getLayeredManifest, optIn))?.translation?.access.manifestSHA256)
    .toBe(legacy.sha256);
  const url = asset(base.sha256, staged.sha256, translatedObject.sha256);
  expect((await ownerView.fetch(url)).status).toBe(404);
  await expect(f.publish(staged.id, legacy.sha256)).rejects.toThrow("LAYER_POINTER_CHANGED");
  await f.publish(staged.id);
  const oldApp = await ownerView.query(reader.getLayeredManifest, args);
  expect(oldApp?.translation?.access.manifestSHA256).toBe(legacy.sha256);
  expect(oldApp?.translation?.manifest).not.toHaveProperty("translatedOutline");
  const updatedApp = await ownerView.query(reader.getLayeredManifest, optIn);
  expect(updatedApp?.translation).toMatchObject({
    manifest: { translatedOutline }, access: { manifestSHA256: staged.sha256, protectedAccountSubject: owner.subject },
  });
  expect(updatedApp?.arabic).toEqual(oldApp?.arabic);
  const rankArgs = { ...wire, locale: "en", candidates: [
    { collectionId: f.base.collectionId, arabicManifestSHA256: base.sha256 },
    { collectionId: "unknown-edition", arabicManifestSHA256: "0".repeat(64) },
  ] };
  const rank = reader.getLayeredDefaultTranslationCoverage;
  const ranked = await ownerView.query(rank, rankArgs);
  expect(ranked).toEqual([{
    collectionId: f.base.collectionId, locale: "en", total: 20,
    translated: oldApp?.translation?.manifest.passageCount,
    arabicAccess: oldApp?.arabic.access, translationAccess: oldApp?.translation?.access,
    arabicMinAppVersion: oldApp?.arabic.manifest.minAppVersion,
    translationMinAppVersion: oldApp?.translation?.manifest.minAppVersion,
  }]);
  expect(await ownerView.query(rank, { ...rankArgs, translatedOutlineVersion: 1 })).toMatchObject([{
    translationAccess: { manifestSHA256: staged.sha256, protectedAccountSubject: owner.subject },
    translationMinAppVersion: "0.1.1",
  }]);
  expect(await t.withIdentity(other).query(rank, rankArgs)).toEqual([]);
  expect(await t.query(rank, rankArgs)).toEqual([]);
  expect(await ownerView.query(rank, { ...rankArgs, locale: "ar" })).toEqual([]);
  expect(await ownerView.query(rank, { ...rankArgs, locale: "EN" })).toEqual([]);
  expect(await ownerView.query(rank, { ...rankArgs, candidates: [rankArgs.candidates[0], rankArgs.candidates[0]] }))
    .toEqual([]);
  const catalog = { ...wire, arabicManifestSHA256: base.sha256 };
  const lookup = { ...catalog, locale: "en" };
  const outlineOptIn = { translatedOutlineVersion: 1 } as const;
  const discovery = reader.listLayeredLocales;
  const translation = reader.getLayeredReadingTranslation;
  expect((await ownerView.query(discovery, catalog)).items[0]?.manifestSHA256).toBe(legacy.sha256);
  expect((await ownerView.query(discovery, { ...catalog, ...outlineOptIn })).items[0]?.manifestSHA256)
    .toBe(staged.sha256);
  expect(await ownerView.query(translation, { ...lookup, ...outlineOptIn })).toMatchObject({
    status: "ready", translation: { access: { manifestSHA256: staged.sha256 } },
  });
  expect(await ownerView.query(translation, { ...lookup, expectedTranslationManifestSHA256: staged.sha256 }))
    .toEqual({ status: "accessUnavailable" });
  expect(await ownerView.query(translation, { ...lookup, ...outlineOptIn, expectedTranslationManifestSHA256: legacy.sha256 }))
    .toMatchObject({ status: "ready", translation: { access: { manifestSHA256: legacy.sha256 } } });
  expect(await t.withIdentity(other).query(discovery, { ...catalog, ...outlineOptIn })).toEqual({ items: [], next: null });
  expect((await ownerView.query(reader.getLayeredManifest, { ...optIn, locale: "fr" }))
    ?.translation?.access.manifestSHA256).toBe(differentLocale.sha256);
  expect(await t.withIdentity(other).query(reader.getLayeredManifest, optIn)).toBeNull();
  expect(await t.query(reader.getLayeredManifest, optIn)).toBeNull();
  const response = await ownerView.fetch(url);
  expect(response.status).toBe(200);
  expect(await response.json()).toEqual(rows);
  expect((await t.fetch(url)).status).toBe(404);
  expect((await t.withIdentity(other).fetch(url)).status).toBe(404);
  expect((await ownerView.fetch(asset(base.sha256, differentLocale.sha256, translatedObject.sha256))).status).toBe(404);
  expect((await ownerView.fetch(asset(base.sha256, base.sha256, translatedObject.sha256))).status).toBe(404);
  expect((await ownerView.fetch(asset(base.sha256, staged.sha256, "0".repeat(64)))).status).toBe(404);
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  expect((await ownerView.fetch(url)).status).toBe(404);
  vi.stubEnv("CONVEX_CLOUD_URL", "http://127.0.0.1:3210");
  vi.setSystemTime(expiresAt);
  expect(await ownerView.query(rank, { ...rankArgs, translatedOutlineVersion: 1 })).toMatchObject([{
    translationAccess: { manifestSHA256: legacy.sha256 },
  }]);
  expect((await ownerView.fetch(url)).status).toBe(404);
  expect(await ownerView.query(translation, { ...lookup, ...outlineOptIn, expectedTranslationManifestSHA256: staged.sha256 }))
    .toEqual({ status: "accessUnavailable" });
  expect((await ownerView.query(reader.getLayeredManifest, optIn))?.translation?.access.manifestSHA256)
    .toBe(legacy.sha256);
  await t.mutation(admin.expireLayer, { releaseId: staged.id });
  expect((await ownerView.query(reader.getLayeredManifest, args))?.translation?.access.manifestSHA256)
    .toBe(legacy.sha256);
});

test("rejects unbound, non-English, duplicated, and non-chapter translated outline inputs", async () => {
  const t = deployment();
  const f = await fixture(t, 20, "sunnah");
  const base = await f.stage(f.base);
  const english = await buildTranslation(f.artifacts, f.base, "en");
  const original = f.base.outline[0];
  const chapter = f.volumes[0].outline.find(heading => heading.kind === "chapter")!;
  const book = f.volumes[0].outline.find(heading => heading.kind === "book")!;
  const object = await f.artifacts.store([{ headingId: chapter.id, title: "Chapter" }]);
  const shard = { volumeId: original.volumeId, arabicOutlineSHA256: original.object.sha256, count: 1, object };
  const pack = { ...english, edition: sunnahFixtureEdition("en"), translatedOutline: [shard] };
  const options = { account: owner.tokenIdentifier, arabicReleaseId: base.id };
  await expect(f.stage({ ...pack, locale: "en-GB" }, options)).rejects.toThrow("LAYER_GRANT_MISMATCH");
  await expect(f.stage({ ...pack, translatedOutline: [shard, shard] }, options))
    .rejects.toThrow("LAYER_GRANT_MISMATCH");
  await expect(f.stage({ ...pack, translatedOutline: [{ ...shard, arabicOutlineSHA256: "0".repeat(64) }] }, options))
    .rejects.toThrow("translated outline Arabic shard membership");
  const repeated = await f.artifacts.store([
    { headingId: chapter.id, title: "First title" }, { headingId: chapter.id, title: "Second title" },
  ]);
  await expect(f.stage({ ...pack, translatedOutline: [{ ...shard, count: 2, object: repeated }] }, options))
    .rejects.toThrow("translated outline chapter membership");
  const bookObject = await f.artifacts.store([{ headingId: book.id, title: "Book" }]);
  await expect(f.stage({ ...pack, translatedOutline: [{ ...shard, object: bookObject }] }, options))
    .rejects.toThrow("translated outline chapter membership");
  await expect(f.stage({ ...pack, edition: { ...pack.edition, snapshotSHA256: "b".repeat(64) } }, options))
    .rejects.toThrow("translated outline Arabic edition");
});

test("renews an expired private grant for the same immutable edition without reactivating it", async () => {
  const t = deployment();
  const f = await fixture(t, 100, "synthetic", 2);
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_ENABLED", "true");
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_EPOCH", "d".repeat(64));
  const expiry = fixtureTime + 5_000;
  const base = await f.stage(f.base, { account: owner.tokenIdentifier, expiresAt: expiry });
  await f.publish(base.id);
  const ownerView = t.withIdentity(owner);
  const authority = () => t.run(ctx => ctx.db.query("layeredArtifactAuthorities").withIndex("by_release", q => q.eq("releaseId", base.id)).unique());
  const path = asset(base.sha256, base.sha256, f.base.shards[0].pack.sha256);
  const initialAuthority = await authority();
  expect(initialAuthority?.grantId).toBe(base.grantId);
  expect((await ownerView.fetch(path)).status).toBe(200);
  const args = { ...wire, collectionId: f.base.collectionId, locale: "ar" };
  expect(await ownerView.query(reader.getLayeredManifest, args)).not.toBeNull();
  const renewal = { manifestSHA256: base.sha256, expectedGrantId: base.grantId, expiresAt: expiry + 10_000 };
  await expect(t.mutation(admin.renewExpiredLayerGrant, renewal)).rejects.toThrow("LAYER_GRANT_NOT_RENEWABLE");
  vi.setSystemTime(expiry + 1);
  expect((await ownerView.fetch(path)).status).toBe(404);
  await t.mutation(admin.expireLayer, { releaseId: base.id });
  expect(await authority()).toBeNull();
  expect(await ownerView.query(reader.getLayeredManifest, args)).toBeNull();
  const grantId = await t.mutation(admin.renewExpiredLayerGrant, renewal);
  expect(grantId).not.toBe(base.grantId);
  expect(await authority()).toBeNull();
  expect((await ownerView.fetch(path)).status).toBe(404);
  expect(await t.mutation(admin.renewExpiredLayerGrant, renewal)).toBe(grantId);
  expect(await ownerView.query(reader.getLayeredManifest, args)).toBeNull();
  await t.mutation(admin.expireLayer, { releaseId: base.id });
  await f.publish(base.id);
  const renewedAuthority = await authority();
  expect(renewedAuthority?.grantId).toBe(grantId);
  expect((await ownerView.fetch(path)).status).toBe(200);
  if (!initialAuthority || !renewedAuthority) throw new Error("Expected both verified projections");
  // Model a pre-projection writer renewing and reactivating the same release in the old epoch.
  await t.run(ctx => ctx.db.patch("layeredArtifactAuthorities", renewedAuthority._id, {
    grantId: initialAuthority.grantId, anchorExpiresAt: initialAuthority.anchorExpiresAt, publishedAt: initialAuthority.publishedAt,
  }));
  expect((await ownerView.fetch(path)).status).toBe(200); // Falls back to the live new grant, not the expired proof.
  await f.publish(base.id);
  expect((await authority())?.grantId).toBe(grantId);
  expect(await ownerView.query(reader.getLayeredManifest, args)).toMatchObject({
    arabic: { access: { manifestSHA256: base.sha256, expiresAt: renewal.expiresAt } },
  });
  expect(await t.query(reader.getLayeredManifest, args)).toBeNull();
  expect(await t.withIdentity(other).query(reader.getLayeredManifest, args)).toBeNull();
  await t.mutation(admin.withdrawLayer, { releaseId: base.id });
  expect(await authority()).toBeNull();
  expect((await ownerView.fetch(path)).status).toBe(404);
  vi.setSystemTime(renewal.expiresAt + 1);
  await expect(t.mutation(admin.renewExpiredLayerGrant, {
    ...renewal, expectedGrantId: grantId, expiresAt: renewal.expiresAt + 5_000,
  })).rejects.toThrow("LAYER_GRANT_NOT_RENEWABLE");
});

test("uses current primary pointers even when an older writer leaves a same-epoch projection behind", async () => {
  const t = deployment(), f = await fixture(t, 250, "synthetic", 5);
  const expiry = fixtureTime + 50_000;
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_ENABLED", "true");
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_EPOCH", "d".repeat(64));
  const scope = { account: owner.tokenIdentifier, expiresAt: expiry };
  const base = await f.stage(f.base, scope);
  await f.publish(base.id);
  const source = await buildTranslation(f.artifacts, f.base, "en");
  const primary = await f.stage(source, { ...scope, arabicReleaseId: base.id });
  await f.publish(primary.id);
  const another = await f.stage({ ...source, edition: { ...source.edition, editionId: "other-en" } },
    { ...scope, arabicReleaseId: base.id });
  const ownerView = t.withIdentity(owner), invited = t.withIdentity(other);
  const approve = internal.layeredInvitations.approveInvitations, invite = internal.layeredInvitations.inviteReader;
  for (const release of [base, primary]) {
    await t.mutation(approve, { manifestSHA256: release.sha256, permissionRef: "https://fixture.invalid/reader-approval",
      approvalRevision: "a".repeat(64), expiresAt: expiry });
    await t.mutation(invite, { manifestSHA256: release.sha256, tokenIdentifier: other.tokenIdentifier, expiresAt: expiry });
  }
  const authority = (id: Id<"layeredContentReleases">) => t.run(ctx => ctx.db.query("layeredArtifactAuthorities")
    .withIndex("by_release", q => q.eq("releaseId", id)).unique());
  const primaryHash = source.shards[0].pack.sha256;
  const path = asset(base.sha256, primary.sha256, primaryHash);
  const args = { arabicManifestSHA256: base.sha256, layerManifestSHA256: primary.sha256, sha256: primaryHash };
  const trace = () => ownerView.run(async ctx => {
    const queries = vi.spyOn(ctx.db, "query");
    try {
      const result = await authorizeArtifact(ctx, args);
      return { result, manifestReads: queries.mock.calls.filter(call => call[0] === "layeredContentReleases").length,
        bucketReads: queries.mock.calls.filter(call => call[0] === "layeredArtifactBuckets").length };
    } finally { queries.mockRestore(); }
  });
  expect(await trace()).toMatchObject({ result: { sha256: primaryHash }, manifestReads: 0, bucketReads: 1 });
  expect((await invited.fetch(path)).status).toBe(200);
  await f.publish(another.id, primary.sha256);
  expect(await authority(primary.id)).not.toBeNull();
  // Historical direct grants remain available via the full release, never the stale proof.
  expect(await trace()).toMatchObject({ result: { sha256: primaryHash }, manifestReads: 1, bucketReads: 0 });
  expect((await invited.fetch(path)).status).toBe(404);
  await t.mutation(admin.setReadingAlternatives, { primaryManifestSHA256: another.sha256, releaseIds: [primary.id] });
  expect((await invited.fetch(path)).status).toBe(200);
  // The old withdrawal writer leaves an alternate ID in the pointer and has no projection invalidation.
  await t.run(ctx => ctx.db.patch("layeredContentReleases", primary.id, { withdrawnAt: Date.now() }));
  expect(await authority(primary.id)).not.toBeNull();
  expect((await ownerView.fetch(path)).status).toBe(404);
  expect((await invited.fetch(path)).status).toBe(404);
  const anotherPath = asset(base.sha256, another.sha256, primaryHash);
  expect((await ownerView.fetch(anotherPath)).status).toBe(200);
  // Old current-primary withdrawal updates the pointer and release atomically, but leaves its proof.
  await t.run(async ctx => {
    const pointer = await ctx.db.query("layeredContentLocales").withIndex("by_collection_arabic_locale", q =>
      q.eq("collectionId", f.base.collectionId).eq("arabicContentSHA256", source.arabicContentSHA256).eq("locale", "en")).unique();
    if (!pointer || pointer.releaseId !== another.id) throw new Error("Expected primary translation pointer");
    await ctx.db.patch("layeredContentReleases", another.id, { withdrawnAt: Date.now() });
    await ctx.db.patch("layeredContentLocales", pointer._id, { releaseId: undefined });
  });
  expect(await authority(another.id)).not.toBeNull();
  expect((await ownerView.fetch(anotherPath)).status).toBe(404);

  const basePath = asset(base.sha256, base.sha256, f.base.shards[0].pack.sha256);
  expect((await ownerView.fetch(basePath)).status).toBe(200);
  await t.run(async ctx => {
    const pointer = await ctx.db.query("contentReleasePointers").withIndex("by_collection", q =>
      q.eq("collectionSlug", f.base.collectionId)).unique();
    if (!pointer || pointer.layeredArabicReleaseId !== base.id) throw new Error("Expected primary Arabic pointer");
    await ctx.db.patch("layeredContentReleases", base.id, { withdrawnAt: Date.now() });
    await ctx.db.patch("contentReleasePointers", pointer._id, { layeredActive: false, layeredArabicReleaseId: undefined, layeredVisibleTo: undefined });
  });
  expect(await authority(base.id)).not.toBeNull();
  expect((await ownerView.fetch(basePath)).status).toBe(404);
  expect((await invited.fetch(basePath)).status).toBe(404);
});

test("delivers a verified search index only with its exact grant and withdraws it independently", async () => {
  const t = deployment();
  const f = await fixture(t);
  const expiry = fixtureTime + 5_000;
  const base = await f.stage(f.base, { account: owner.tokenIdentifier, expiresAt: expiry });
  const bytes = new Uint8Array(4_096);
  bytes.set(new TextEncoder().encode("SQLite format 3\x00"));
  const receipt = await describeArtifact(bytes);
  const storageId = await t.run(ctx => ctx.storage.store(new Blob([bytes])));
  const index = {
    searchSchemaVersion: 1 as const, manifestSHA256: base.sha256, indexSHA256: receipt.sha256,
    byteSize: receipt.byteSize, chunks: [receipt],
  };
  const permissionRef = "https://publisher.example/permissions#search";
  const objects = [{ ...receipt, storageId }];
  const stageIndex = internal.layeredSearchAdmin.stageIndex;
  const approve = internal.layeredContent.approveLayeredSearch;
  await expect(t.action(stageIndex, { index, objects })).rejects.toThrow("LAYERED_SEARCH_APPROVAL_MISMATCH");
  await t.mutation(approve, { index, permissionRef });
  const wrongIndex = { ...index, indexSHA256: "0".repeat(64) };
  await expect(t.action(stageIndex, { index: wrongIndex, objects })).rejects.toThrow("LAYERED_SEARCH_APPROVAL_MISMATCH");
  await expect(t.mutation(internal.layeredContent.commitLayeredSearch, { index: wrongIndex }))
    .rejects.toThrow("LAYERED_SEARCH_APPROVAL_MISMATCH");
  await t.action(stageIndex, { index, objects });
  await t.action(stageIndex, { index, objects: [] });
  const args = { ...wire, arabicManifestSHA256: base.sha256 };
  const authorized = t.withIdentity(owner);
  const target = asset(base.sha256, base.sha256, receipt.sha256);
  expect(await authorized.query(reader.getLayeredSearchIndexes, args)).toEqual([]);
  await f.publish(base.id);
  const views = await authorized.query(reader.getLayeredSearchIndexes, args);
  expect(views).toMatchObject([{ index, locale: "ar", access: { protectedAccountSubject: owner.subject } }]);
  const manifestArgs = { ...wire, collectionId: f.base.collectionId };
  const row = f.volumes[0].passages[0];
  const address = { kind: "legacy", provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "1" } as const;
  await t.run(ctx => ctx.db.insert("hadiths", {
    provider: address.provider, collectionSlug: address.collectionSlug, providerHadithId: address.providerHadithId,
    arabicText: "Synthetic", referenceDisplay: "Synthetic 1", collectionName: "Synthetic", createdAt: fixtureTime,
  }));
  await t.mutation(admin.recordLayerAlias, {
    arabicManifestSHA256: base.sha256, address, canonicalId: row.canonicalId, reviewRef: "fixture-link",
  });
  const linkArgs = { ...args, target: address };
  const pack = f.base.shards[0].pack;
  const packPath = asset(base.sha256, base.sha256, pack.sha256);
  expect((await authorized.query(reader.listLayeredCatalog, wire)).items)
    .toMatchObject([{ collectionId: f.base.collectionId }]);
  expect((await authorized.query(reader.getLayeredManifest, manifestArgs))?.arabic.manifest).toEqual(f.base);
  expect(await authorized.query(reader.locateLayeredPassage, linkArgs))
    .toMatchObject({ canonicalId: row.canonicalId, row: 0 });
  const download = await authorized.fetch(packPath);
  expect(download.status).toBe(200);
  const downloadedBytes = new Uint8Array(await download.arrayBuffer());
  expect(await describeArtifact(downloadedBytes)).toEqual(pack);
  expect(JSON.parse(new TextDecoder().decode(downloadedBytes))[0]).toEqual(row);

  await t.run(ctx => ctx.db.patch("licenseRecords", base.licenseId, { terms: { kind: "unverified" } }));
  expect(await authorized.query(reader.listLayeredCatalog, wire)).toEqual({ items: [], next: null });
  expect(await authorized.query(reader.getLayeredManifest, manifestArgs)).toBeNull();
  expect(await authorized.query(reader.getLayeredSearchIndexes, args)).toEqual([]);
  expect(await authorized.query(reader.locateLayeredPassage, linkArgs)).toBeNull();
  expect((await authorized.fetch(target)).status).toBe(404);
  expect((await authorized.fetch(packPath, { headers: { "If-None-Match": `"${pack.sha256}"` } })).status)
    .toBe(404);
  await t.run(ctx => ctx.db.patch("licenseRecords", base.licenseId, { terms: f.base.license.terms }));

  expect(await authorized.query(reader.getLayeredSearchIndexes, { ...args, locale: "en" })).toEqual(views);
  expect(await authorized.query(reader.getLayeredSearchIndexes, { ...args, locale: "ENG" })).toEqual([]);
  expect(await t.query(reader.getLayeredSearchIndexes, args)).toEqual([]);
  expect(await t.withIdentity(other).query(reader.getLayeredSearchIndexes, args)).toEqual([]);
  expect((await t.fetch(target)).status).toBe(404);
  expect((await t.withIdentity(other).fetch(target)).status).toBe(404);
  const response = await authorized.fetch(target, { headers: { Range: "bytes=0-15" } });
  expect(response.status).toBe(206);
  expect(response.headers.get("Content-Type")).toBe("application/octet-stream");
  expect(new Uint8Array(await response.arrayBuffer())).toEqual(bytes.slice(0, 16));
  vi.setSystemTime(expiry + 1);
  await t.mutation(admin.renewExpiredLayerGrant, {
    manifestSHA256: base.sha256, expectedGrantId: base.grantId, expiresAt: expiry + 10_000,
  });
  await f.publish(base.id);
  expect(await authorized.query(reader.getLayeredSearchIndexes, args)).toEqual([]);
  expect((await authorized.fetch(target)).status).toBe(404);
  await expect(t.action(stageIndex, { index, objects: [] })).rejects.toThrow("LAYERED_SEARCH_APPROVAL_MISMATCH");
  await t.mutation(approve, { index, permissionRef });
  expect(await authorized.query(reader.getLayeredSearchIndexes, args)).toEqual([]);
  await t.action(stageIndex, { index, objects: [] });
  expect(await authorized.query(reader.getLayeredSearchIndexes, args)).toMatchObject([{ index }]);
  expect((await authorized.fetch(target)).status).toBe(200);
  await t.mutation(internal.layeredContent.withdrawLayeredSearch, { digest: base.sha256 });
  expect(await authorized.query(reader.getLayeredSearchIndexes, args)).toEqual([]);
  expect((await authorized.fetch(target)).status).toBe(404);
  const passage = f.base.shards[0].pack.sha256;
  expect((await authorized.fetch(asset(base.sha256, base.sha256, passage))).status).toBe(200);
  await expect(t.action(stageIndex, { index, objects: [] }))
    .rejects.toThrow("WITHDRAWN_LAYERED_SEARCH_INDEX");
});

test("serves heading counts and exact landings one authorized outline shard at a time", async () => {
  const t = deployment();
  const f = await fixture(t);
  const stage = await f.stage(f.base, { account: owner.tokenIdentifier });
  await f.publish(stage.id);
  const contents = makeFunctionReference<"query">("layeredContent:getLayeredContents");
  const args = { ...wire, arabicManifestSHA256: stage.sha256, outlineShard: 1 };
  const ownerView = t.withIdentity(owner);
  expect(await t.query(contents, args)).toBeNull();
  expect(await t.withIdentity(other).query(contents, args)).toBeNull();
  const first = { canonicalId: f.volumes[1].passages[0].canonicalId, shard: 1, row: 0 };
  expect(await ownerView.query(contents, args)).toEqual([
    { headingId: "volume-2-book", count: 10, first },
    { headingId: "volume-2-book-contents", count: 10, first },
  ]);
  expect(await ownerView.query(contents, { ...args, outlineShard: 2 })).toBeNull();
  await t.mutation(admin.withdrawLayer, { releaseId: stage.id });
  expect(await ownerView.query(contents, args)).toBeNull();
});

test("rejects publisher metadata that native passages cannot decode", async () => {
  const t = deployment();
  const f = await fixture(t);
  f.volumes[0].passages[0].publisherDetails = {
    title: "Source title", explanation: "Source explanation", gradeLabel: "Source grade",
    attribution: "Publisher", categories: [{ id: 4.5, title: "Category" }],
  };
  const malformed = await buildArabic(f.artifacts, f.volumes);
  await expect(f.stage(malformed)).rejects.toThrow("publisher details integers");

  f.volumes[0].passages[0].publisherDetails.categories[0].id = 4;
  f.volumes[0].passages[0].publisherDetails.sourceUrl = "http://publisher.example/entry";
  const insecure = await buildArabic(f.artifacts, f.volumes);
  await expect(f.stage(insecure)).rejects.toThrow("publisher details source URL");
});

test("publishes an exact Arabic revision and serves only the authorized selected language", async () => {
  const t = deployment();
  const f = await fixture(t);
  const stage = await f.stage(f.base);
  await f.publish(stage.id);
  const english = await buildTranslation(f.artifacts, f.base, "en");
  const russian = await buildTranslation(f.artifacts, f.base, "ru");
  await expect(f.stage(english, { arabicReleaseId: stage.id, brokenReview: true }))
    .rejects.toThrow("reviewed translation membership");
  const en = await f.stage(english, { arabicReleaseId: stage.id, account: owner.tokenIdentifier });
  const ru = await f.stage(russian, { arabicReleaseId: stage.id });
  await f.publish(en.id);
  await f.publish(ru.id);
  const ownerView = t.withIdentity(owner);
  const otherView = t.withIdentity(other);
  const args = { ...wire, collectionId: f.base.collectionId, locale: "en" };
  const selected = await ownerView.query(reader.getLayeredManifest, args);
  expect(selected?.translation?.manifest).toMatchObject({ locale: "en", passageCount: 4 });
  expect((await t.query(reader.getLayeredManifest, args))?.translation).toBeNull();
  expect((await otherView.query(reader.getLayeredManifest, args))?.translation).toBeNull();
  const switchResult = await ownerView.query(reader.getLayeredManifest, { ...args, locale: "ru" });
  expect(switchResult?.arabic).toEqual(selected?.arabic);
  expect(switchResult?.translation?.manifest.locale).toBe("ru");
  expect((await ownerView.query(reader.getLayeredManifest, { ...args, locale: "en-GB" }))?.translation).toBeNull();

  const pack = english.shards[0].pack;
  const uri = asset(stage.sha256, en.sha256, pack.sha256);
  expect((await t.fetch(uri)).status).toBe(404);
  expect((await otherView.fetch(uri)).status).toBe(404);
  const response = await ownerView.fetch(uri, { headers: { Range: "bytes=0-7" } });
  expect(response.status).toBe(206);
  expect(response.headers.get("content-range")).toBe(`bytes 0-7/${pack.byteSize}`);
  expect(new Uint8Array(await response.arrayBuffer())).toEqual((await f.artifacts.read(pack)).slice(0, 8));
  const headers = { "If-None-Match": `"${pack.sha256}"` };
  expect((await ownerView.fetch(uri, { headers })).status).toBe(304);
  expect((await ownerView.fetch(asset(stage.sha256, en.sha256, russian.shards[0].pack.sha256))).status).toBe(404);
  await t.mutation(admin.revokeLayerGrant, { grantId: en.grantId });
  expect((await ownerView.fetch(uri, { headers })).status).toBe(404);
  expect((await ownerView.query(reader.getLayeredInstalledAccess, {
    ...wire, arabicManifestSHA256: stage.sha256, translationManifestSHA256: en.sha256,
  }))?.translation).toBeNull();

  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  expect(await ownerView.query(reader.getLayeredManifest, args)).toBeNull();
  expect((await t.fetch(asset(stage.sha256, stage.sha256, f.base.shards[0].pack.sha256))).status).toBe(404);
});

test("keeps each layer's expiry independent and permits eligible rollback only", async () => {
  const t = deployment();
  const f = await fixture(t);
  const base = await f.stage(f.base);
  await f.publish(base.id);
  const english = await buildTranslation(f.artifacts, f.base, "en");
  const original = await f.stage(english, { arabicReleaseId: base.id });
  await f.publish(original.id);
  const corrected = await f.stage(await buildTranslation(f.artifacts, f.base, "en", "4.3"), {
    arabicReleaseId: base.id, expiresAt: fixtureTime + 100,
  });
  await expect(f.publish(corrected.id)).rejects.toThrow("LAYER_POINTER_CHANGED");
  await f.publish(corrected.id, original.sha256);
  vi.advanceTimersByTime(101);
  await t.finishInProgressScheduledFunctions();
  const access = await t.query(reader.getLayeredInstalledAccess, {
    ...wire, arabicManifestSHA256: base.sha256, translationManifestSHA256: corrected.sha256,
  });
  expect(access).toMatchObject({ arabic: { expiresAt: fixtureTime + 10_000 }, translation: null });
  await f.publish(original.id);
  await expect(f.publish(corrected.id, original.sha256)).rejects.toThrow("LAYER_UNAVAILABLE");

  const revised = await f.stage({ ...f.base, edition: { ...f.base.edition, revision: "new-arabic" } }, { skipUpload: true });
  const before = await t.query(reader.getLayeredManifest, { ...wire, collectionId: f.base.collectionId, locale: "en" });
  await f.publish(revised.id, base.sha256);
  const current = await t.query(reader.getLayeredManifest, { ...wire, collectionId: f.base.collectionId, locale: "en" });
  expect(current?.translation).toBeNull();
  expect(await t.query(reader.getLayeredManifest, {
    ...wire, collectionId: f.base.collectionId, expectedArabicContentSHA256: before?.arabicContentSHA256,
  })).toBeNull();
  await expect(f.publish(original.id)).rejects.toThrow("INELIGIBLE_ARABIC_DEPENDENCY");
  await f.publish(base.id, revised.sha256);
  expect((await t.query(reader.getLayeredManifest, {
    ...wire, collectionId: f.base.collectionId, locale: "en",
  }))?.translation?.access.manifestSHA256).toBe(original.sha256);
  await t.mutation(admin.withdrawLayer, { releaseId: base.id });
  expect(await t.query(reader.getLayeredManifest, { ...wire, collectionId: f.base.collectionId })).toBeNull();
  expect((await t.fetch(asset(base.sha256, original.sha256, english.shards[0].pack.sha256))).status).toBe(404);
  await expect(f.publish(base.id)).rejects.toThrow("LAYER_UNAVAILABLE");
});

test("resolves an exact translation on a pinned base without replacing a selected revision", async () => {
  const t = deployment();
  const f = await fixture(t);
  const base = await f.stage(f.base);
  await f.publish(base.id);
  const original = await f.stage(await buildTranslation(f.artifacts, f.base, "en"), {
    arabicReleaseId: base.id, account: owner.tokenIdentifier,
  });
  await f.publish(original.id);
  const revised = await f.stage(await buildTranslation(f.artifacts, f.base, "en", "4.3"), {
    arabicReleaseId: base.id, account: owner.tokenIdentifier,
  });
  await f.publish(revised.id, original.sha256);
  const args = { ...wire, arabicManifestSHA256: base.sha256, locale: "en" };
  const pinned = { ...args, expectedTranslationManifestSHA256: original.sha256 };
  const ownerView = t.withIdentity(owner);
  const read = reader.getLayeredReadingTranslation;

  expect(await ownerView.query(read, args)).toMatchObject({
    status: "ready", translation: { access: { manifestSHA256: revised.sha256 } },
  });
  expect(await ownerView.query(read, pinned)).toMatchObject({
    status: "ready", translation: { access: { manifestSHA256: original.sha256 } },
  });
  const listing = { ...wire, arabicManifestSHA256: base.sha256 };
  expect(await ownerView.query(reader.listLayeredLocales, listing)).toMatchObject({
    items: [{ locale: "en", manifestSHA256: revised.sha256 }], next: null,
  });
  expect(await t.withIdentity(other).query(reader.listLayeredLocales, listing)).toEqual({ items: [], next: null });
  expect(await ownerView.query(read, { ...args, locale: "ru" })).toEqual({ status: "unavailable" });
  expect(await ownerView.query(read, { ...pinned, locale: "ru" })).toEqual({ status: "accessUnavailable" });
  expect(await t.withIdentity(other).query(read, args)).toEqual({ status: "unavailable" });
  expect(await t.withIdentity(other).query(read, pinned)).toEqual({ status: "accessUnavailable" });
  expect(await t.query(read, pinned)).toEqual({ status: "accessUnavailable" });

  await t.mutation(admin.revokeLayerGrant, { grantId: original.grantId });
  expect(await ownerView.query(read, pinned)).toEqual({ status: "accessUnavailable" });
  expect(await ownerView.query(read, args)).toMatchObject({
    status: "ready", translation: { access: { manifestSHA256: revised.sha256 } },
  });
  await t.mutation(admin.withdrawLayer, { releaseId: base.id });
  expect(await ownerView.query(read, args)).toEqual({ status: "accessUnavailable" });
});

test("offers only explicitly named same-reference alternatives to the authorized reader", async () => {
  const t = deployment();
  const f = await fixture(t);
  const base = await f.stage(f.base);
  await f.publish(base.id);
  const source = await buildTranslation(f.artifacts, f.base, "en");
  const alternateManifest = {
    ...source, edition: { ...source.edition, editionId: "independent-english-print" },
  };
  const alternate = await f.stage(alternateManifest, {
    arabicReleaseId: base.id, account: owner.tokenIdentifier,
  });
  const primary = await f.stage(source, { arabicReleaseId: base.id });
  await f.publish(primary.id);
  const selection = { primaryManifestSHA256: primary.sha256, releaseIds: [alternate.id] };
  await expect(t.mutation(admin.setReadingAlternatives, selection)).rejects.toThrow("INELIGIBLE_READING_ALTERNATIVE");
  await f.publish(alternate.id, primary.sha256);
  await f.publish(primary.id, alternate.sha256);

  const ownerView = t.withIdentity(owner);
  const args = { ...wire, arabicManifestSHA256: base.sha256, includeAlternatives: true };
  const query = reader.listLayeredLocales;
  expect((await ownerView.query(query, args)).items.map(item => item.manifestSHA256)).toEqual([primary.sha256]);
  await t.mutation(admin.setReadingAlternatives, selection);
  expect((await ownerView.query(query, args)).items).toMatchObject([
    { locale: "en", manifestSHA256: primary.sha256, isDefault: true },
    { locale: "en", manifestSHA256: alternate.sha256, isDefault: false },
  ]);
  expect((await ownerView.query(query, { ...args, includeAlternatives: false })).items.map(item => item.manifestSHA256))
    .toEqual([primary.sha256]);
  expect((await t.withIdentity(other).query(query, args)).items.map(item => item.manifestSHA256))
    .toEqual([primary.sha256]);
  await expect(t.mutation(admin.setReadingAlternatives, { ...selection, releaseIds: [primary.id] }))
    .rejects.toThrow("INELIGIBLE_READING_ALTERNATIVE");
  await t.mutation(admin.revokeLayerGrant, { grantId: primary.grantId });
  expect((await ownerView.query(query, args)).items).toMatchObject([
    { manifestSHA256: alternate.sha256, isDefault: false },
  ]);
  const read = { ...wire, arabicManifestSHA256: base.sha256, locale: "en" };
  expect(await ownerView.query(reader.getLayeredReadingTranslation, read)).toEqual({ status: "unavailable" });
  expect(await ownerView.query(reader.getLayeredReadingTranslation, { ...read, expectedTranslationManifestSHA256: alternate.sha256 }))
    .toMatchObject({ status: "ready" });
  await t.mutation(admin.revokeLayerGrant, { grantId: alternate.grantId });
  expect((await ownerView.query(query, args)).items).toEqual([]);
});

test("reports a verified canonical union only for currently authorized publisher editions", async () => {
  const t = deployment();
  const f = await fixture(t, 20);
  const base = await f.stage(f.base);
  await f.publish(base.id);
  const english = await buildTranslation(f.artifacts, f.base, "en", "2026-01", 2);
  const alternatePack = await buildTranslation(f.artifacts, f.base, "en", "2026-02", 3);
  const alternateManifest = { ...alternatePack, edition: { ...alternatePack.edition, editionId: "alternative-english-print" } };
  const alternate = await f.stage(alternateManifest, {
    arabicReleaseId: base.id, reviewEvery: 3, account: owner.tokenIdentifier, expiresAt: fixtureTime + 3_000,
  });
  await f.publish(alternate.id);
  const primary = await f.stage(english, { arabicReleaseId: base.id, reviewEvery: 2 });
  await f.publish(primary.id, alternate.sha256);
  await t.mutation(admin.setReadingAlternatives, { primaryManifestSHA256: primary.sha256, releaseIds: [alternate.id] });
  const russian = await f.stage(await buildTranslation(f.artifacts, f.base, "ru", "2026-01", 4),
    { arabicReleaseId: base.id, reviewEvery: 4 });
  await f.publish(russian.id);

  const args = { ...wire, arabicManifestSHA256: base.sha256, includeAlternatives: true, includeCoverage: true } as const;
  const read = () => t.withIdentity(owner).query(reader.listLayeredLocales, args);
  expect((await read()).coverage).toEqual([
    { locale: "en", manifests: [primary.sha256, alternate.sha256], publishedCount: 13, validUntil: fixtureTime + 3_000 },
    { locale: "ru", manifests: [russian.sha256], publishedCount: 5, validUntil: fixtureTime + 10_000 },
  ]);
  expect((await t.withIdentity(other).query(reader.listLayeredLocales, args)).coverage?.[0]).toEqual({
    locale: "en", manifests: [primary.sha256], publishedCount: 10, validUntil: fixtureTime + 10_000,
  });
  const rankArgs = { ...wire, locale: "en", candidates: [{ collectionId: f.base.collectionId, arabicManifestSHA256: base.sha256 }] };
  const rank = () => t.withIdentity(owner).query(reader.getLayeredDefaultTranslationCoverage, rankArgs);
  // The union is 13, but default Reader fallback is opt-in, so rank the actual default pack, not the union.
  expect(await rank()).toMatchObject([{
    collectionId: f.base.collectionId, locale: "en", total: 20, translated: 10,
    arabicAccess: { manifestSHA256: base.sha256 }, translationAccess: { manifestSHA256: primary.sha256 },
  }]);
  expect(await t.withIdentity(owner).query(reader.getLayeredDefaultTranslationCoverage, {
    ...rankArgs, locale: "ru",
  })).toMatchObject([{ total: 20, translated: 5, translationAccess: { manifestSHA256: russian.sha256 } }]);
  expect(await t.withIdentity(owner).query(reader.getLayeredDefaultTranslationCoverage, {
    ...rankArgs, candidates: [{ collectionId: f.base.collectionId, arabicManifestSHA256: "0".repeat(64) }],
  })).toEqual([]);
  expect(await t.withIdentity(owner).query(reader.getLayeredDefaultTranslationCoverage, {
    ...rankArgs, candidates: Array(9).fill(rankArgs.candidates[0]),
  })).toEqual([]);
  expect((await t.withIdentity(owner).query(reader.listLayeredLocales, { ...args, includeCoverage: undefined })).coverage).toBeUndefined();
  expect((await t.withIdentity(owner).query(reader.listLayeredLocales, { ...args, arabicManifestSHA256: "0".repeat(64) })).coverage).toBeUndefined();

  const membership = await t.run(ctx => ctx.db.query("layeredPublisherCoverage").withIndex("by_release", q => q.eq("releaseId", alternate.id)).unique());
  if (!membership) throw new Error("Expected staged membership");
  expect(membership.bits.byteLength).toBe(3);
  await t.run(ctx => ctx.db.patch(membership._id, { arabicContentSHA256: "f".repeat(64) }));
  expect((await read()).coverage?.[0].publishedCount).toBeUndefined();
  await t.run(ctx => ctx.db.patch(membership._id, { arabicContentSHA256: membership.arabicContentSHA256 }));
  await t.run(ctx => ctx.db.delete(membership._id)); // historical release without an exact projection
  expect((await read()).coverage?.[0].publishedCount).toBeUndefined();
  expect(await t.action(admin.stageLayer, {
    manifest: alternateManifest, grantId: alternate.grantId, objects: [],
    arabicReleaseId: base.id, reviewReceipt: alternate.reviewReceipt,
  })).toBe(alternate.id);
  expect((await read()).coverage?.[0].publishedCount).toBe(13);
  vi.setSystemTime(fixtureTime + 3_000);
  expect((await read()).coverage?.[0]).toEqual({
    locale: "en", manifests: [primary.sha256], publishedCount: 10, validUntil: fixtureTime + 10_000,
  });
  await t.mutation(admin.revokeLayerGrant, { grantId: alternate.grantId });
  expect((await read()).coverage?.[0]).toEqual({
    locale: "en", manifests: [primary.sha256], publishedCount: 10, validUntil: fixtureTime + 10_000,
  });
  await t.mutation(admin.withdrawLayer, { releaseId: primary.id });
  expect(await rank()).toEqual([]);
  expect((await read()).coverage).toEqual([
    { locale: "ru", manifests: [russian.sha256], publishedCount: 5, validUntil: fixtureTime + 10_000 },
  ]);
  await t.mutation(admin.revokeLayerGrant, { grantId: base.grantId });
  expect(await rank()).toEqual([]);
  expect(await read()).toEqual({ items: [], next: null });
});

test("publishes a staged owner-only reading alternative without replacing the default", async () => {
  const t = deployment(), f = await fixture(t);
  const base = await f.stage(f.base, { account: owner.tokenIdentifier });
  await f.publish(base.id);
  const scope = { arabicReleaseId: base.id, account: owner.tokenIdentifier };
  const source = await buildTranslation(f.artifacts, f.base, "en");
  const primary = await f.stage(source, scope);
  await f.publish(primary.id);
  const sparse = await buildTranslation(f.artifacts, f.base, "en", "alt", 4);
  const alternate = await f.stage({ ...sparse, edition: { ...sparse.edition, editionId: "alternate-en" } },
    { ...scope, reviewEvery: 4, expiresAt: fixtureTime + 5_000 });
  const args = { releaseId: alternate.id, expectedAlternateManifestSHA256: alternate.sha256,
    expectedPrimaryManifestSHA256: primary.sha256, expectedAlternativeReleaseIds: [] };
  const read = { ...wire, arabicManifestSHA256: base.sha256, locale: "en" };
  const list = { ...wire, arabicManifestSHA256: base.sha256, includeAlternatives: true };
  const ownerView = t.withIdentity(owner);
  const current = () => ownerView.query(reader.getLayeredReadingTranslation, read);
  const listHashes = async () => (await ownerView.query(reader.listLayeredLocales, list)).items
    .map(row => [row.manifestSHA256, row.isDefault]);

  await expect(t.mutation(admin.setReadingAlternatives, {
    primaryManifestSHA256: primary.sha256, releaseIds: [alternate.id],
  })).rejects.toThrow("INELIGIBLE_READING_ALTERNATIVE");
  const pinned = { ...read, expectedTranslationManifestSHA256: alternate.sha256 };
  expect(await ownerView.query(reader.getLayeredReadingTranslation, pinned)).toEqual({ status: "accessUnavailable" });
  expect(await listHashes()).toEqual([[primary.sha256, true]]);

  await t.mutation(admin.publishLocalReadingAlternative, args);
  expect(await listHashes()).toEqual([[primary.sha256, true], [alternate.sha256, false]]);
  expect(await current()).toMatchObject({ status: "ready", translation: { access: { manifestSHA256: primary.sha256 } } });
  expect(await ownerView.query(reader.getLayeredReadingTranslation, pinned)).toMatchObject({
    status: "ready", translation: { access: { manifestSHA256: alternate.sha256 } },
  });
  expect(await t.withIdentity(other).query(reader.getLayeredReadingTranslation, pinned))
    .toEqual({ status: "accessUnavailable" });
  expect(await t.query(reader.listLayeredLocales, list)).toEqual({ items: [], next: null });
  const readPack = async (manifest: typeof source) =>
    JSON.parse(new TextDecoder().decode(await f.artifacts.read(manifest.shards[0].pack)));
  const baseRows = f.volumes[0].passages;
  const primaryRows = await readPack(source), alternativeRows = await readPack(sparse);
  expect(primaryRows.some((row: { canonicalId: string }) => row.canonicalId === baseRows[3].canonicalId)).toBe(false);
  expect(alternativeRows.some((row: { canonicalId: string }) => row.canonicalId === baseRows[3].canonicalId)).toBe(true);
  expect(primaryRows.some((row: { canonicalId: string }) => row.canonicalId === baseRows[4].canonicalId)).toBe(true);

  const another = (editionId: string) => f.stage({ ...source, edition: { ...source.edition, editionId } }, scope);
  const second = await another("second-en");
  const next = { ...args, releaseId: second.id, expectedAlternateManifestSHA256: second.sha256 };
  await expect(t.mutation(admin.publishLocalReadingAlternative, next)).rejects.toThrow("LAYER_POINTER_CHANGED");
  await t.mutation(admin.publishLocalReadingAlternative, { ...next, expectedAlternativeReleaseIds: [alternate.id] });
  expect(await listHashes()).toEqual([[primary.sha256, true], [alternate.sha256, false], [second.sha256, false]]);
  const third = await another("third-en");
  await expect(t.mutation(admin.publishLocalReadingAlternative, {
    ...next, releaseId: third.id, expectedAlternateManifestSHA256: third.sha256,
    expectedAlternativeReleaseIds: [alternate.id, second.id],
  })).rejects.toThrow("INVALID_READING_ALTERNATIVES");
  vi.setSystemTime(fixtureTime + 5_001);
  await t.mutation(admin.expireLayer, { releaseId: alternate.id });
  expect(await listHashes()).toEqual([[primary.sha256, true], [second.sha256, false]]);
  expect(await current()).toMatchObject({ translation: { access: { manifestSHA256: primary.sha256 } } });
});

test("local reading alternative rejects wrong scope and unreviewable staged data", async () => {
  const t = deployment(), f = await fixture(t);
  const base = await f.stage(f.base, { account: owner.tokenIdentifier });
  await f.publish(base.id);
  const scope = { arabicReleaseId: base.id, account: owner.tokenIdentifier };
  const source = await buildTranslation(f.artifacts, f.base, "en");
  const primary = await f.stage(source, scope);
  await f.publish(primary.id);
  const variant = (editionId: string) => ({ ...source, edition: { ...source.edition, editionId } });
  const publish = (release: { id: typeof primary.id; sha256: string }, primarySha = primary.sha256) =>
    t.mutation(admin.publishLocalReadingAlternative, { releaseId: release.id,
      expectedAlternateManifestSHA256: release.sha256, expectedPrimaryManifestSHA256: primarySha, expectedAlternativeReleaseIds: [] });
  const wrongOwner = await f.stage(variant("wrong-owner-en"), { ...scope, account: other.tokenIdentifier });
  await expect(publish(wrongOwner)).rejects.toThrow("INELIGIBLE_LOCAL_READING_ALTERNATIVE");
  const publicPack = await f.stage(variant("public-en"), { arabicReleaseId: base.id });
  await expect(publish(publicPack)).rejects.toThrow("INELIGIBLE_LOCAL_READING_ALTERNATIVE");
  const alternate = await f.stage(variant("tested-en"), scope);
  await expect(publish(alternate, "a".repeat(64))).rejects.toThrow("LAYER_POINTER_CHANGED");
  await expect(publish({ ...alternate, sha256: "a".repeat(64) })).rejects.toThrow("LAYER_MANIFEST_CHANGED");
  const otherLocale = await f.stage(await buildTranslation(f.artifacts, f.base, "ru"), scope);
  await expect(publish(otherLocale)).rejects.toThrow("INELIGIBLE_LOCAL_READING_ALTERNATIVE");
  vi.stubEnv("CONVEX_CLOUD_URL", "https://example.convex.cloud");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  await expect(publish(alternate)).rejects.toThrow("LOCAL_READING_ALTERNATIVE_ONLY");
  vi.stubEnv("CONVEX_CLOUD_URL", "http://127.0.0.1:3210");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "false");
  await t.run(ctx => ctx.storage.delete(alternate.reviewReceipt!.storageId));
  await expect(publish(alternate)).rejects.toThrow("LAYER_REVIEW_UNAVAILABLE");
  await t.mutation(admin.revokeLayerGrant, { grantId: primary.grantId });
  await expect(publish(alternate)).rejects.toThrow("INELIGIBLE_LOCAL_READING_ALTERNATIVE");
});

test("a damaged retained release cannot activate until the exact artifact is restored", async () => {
  const t = deployment();
  const f = await fixture(t);
  const base = await f.stage(f.base);
  const receipt = f.base.shards[0].pack;
  const [stored] = await t.query(admin.reusableObjects, { digests: [receipt.sha256] });
  if (!stored || !("storageId" in stored)) throw new Error("Expected a Convex storage fixture");
  const { storageId } = stored;
  await t.run(ctx => ctx.storage.delete(storageId));
  await expect(f.publish(base.id)).rejects.toThrow("LAYER_ARTIFACT_UNAVAILABLE");
  expect(await t.query(admin.reusableObjects, { digests: [receipt.sha256] })).toEqual([]);
  const restored = await upload(t, f.artifacts, receipt);
  expect(await t.action(admin.stageLayer, { manifest: f.base, grantId: base.grantId, objects: [restored] }))
    .toBe(base.id);
  await f.publish(base.id);
  expect((await t.fetch(asset(base.sha256, base.sha256, receipt.sha256))).status).toBe(200);
});

test("retries an identical translation review and repairs a deleted review receipt", async () => {
  const t = deployment();
  const f = await fixture(t);
  const base = await f.stage(f.base, { account: owner.tokenIdentifier });
  await f.publish(base.id);
  const manifest = await buildTranslation(f.artifacts, f.base, "en");
  const original = await f.stage(manifest, { arabicReleaseId: base.id });
  const review = original.reviewReceipt!;
  const replacement = await upload(t, f.artifacts, review);
  const retry = () => t.action(admin.stageLayer, { manifest, grantId: original.grantId, objects: [],
    arabicReleaseId: base.id, reviewReceipt: replacement });
  expect(await retry()).toBe(original.id);
  const query = { manifestSHA256: original.sha256, sha256: review.sha256, byteSize: review.byteSize };
  expect(await t.query(admin.reusableReview, query)).toEqual(review);
  await expect(t.query(admin.reusableReview, { ...query, sha256: "a".repeat(64) }))
    .rejects.toThrow("IMMUTABLE_LAYER_REVIEW");
  await t.run(ctx => ctx.storage.delete(review.storageId));
  await expect(f.publish(original.id)).rejects.toThrow("LAYER_REVIEW_UNAVAILABLE");
  expect(await retry()).toBe(original.id);
  expect(await t.query(admin.reusableReview, query)).toEqual(replacement);
  await f.publish(original.id);
  const path = asset(base.sha256, original.sha256, manifest.shards[0].pack.sha256);
  expect((await t.withIdentity(owner).fetch(path)).status).toBe(200);
  expect((await t.withIdentity(other).fetch(path)).status).toBe(404);
  expect(await t.withIdentity(other).query(reader.getLayeredInstalledAccess, { ...wire,
    arabicManifestSHA256: base.sha256, translationManifestSHA256: original.sha256 })).toBeNull();
});

test("hosted opt-in serves exact layer bytes only to a verified account", async () => {
  const t = deployment();
  const f = await fixture(t);
  const publicBase = await f.stage(f.base);
  const publicPath = asset(publicBase.sha256, publicBase.sha256, f.base.shards[0].pack.sha256);
  await f.publish(publicBase.id);
  expect((await t.fetch(publicPath)).status).toBe(200);

  vi.stubEnv("CONVEX_CLOUD_URL", "https://hosted.example.convex.cloud");
  const readerA = t.withIdentity(owner);
  const readerB = t.withIdentity(other);
  expect((await readerA.fetch(publicPath)).status).toBe(404);
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  expect((await readerA.fetch(publicPath)).status).toBe(404);
  await expect(f.stage(f.base)).rejects.toThrow("INVALID_LAYER_GRANT");

  const manifest = { ...f.base, collectionId: "private-hosted-layer" };
  const hosted = await f.stage(manifest, { account: owner.tokenIdentifier });
  const hash = manifest.shards[0].pack.sha256;
  const path = asset(hosted.sha256, hosted.sha256, hash);
  await f.publish(hosted.id);
  const installed = { ...wire, arabicManifestSHA256: hosted.sha256 };
  for (const denied of [t, readerB]) {
    expect(await denied.query(reader.listLayeredCatalog, wire)).toEqual({ items: [], next: null });
    expect(await denied.query(reader.getLayeredManifest, { ...wire, collectionId: manifest.collectionId })).toBeNull();
    expect(await denied.query(reader.getLayeredInstalledAccess, installed)).toBeNull();
    expect(await denied.query(reader.getLayeredReadingTranslation, { ...installed, locale: "en" }))
      .toEqual({ status: "accessUnavailable" });
    expect((await denied.fetch(path, {headers: {"If-None-Match": `"${hash}"`}})).status).toBe(404);
  }
  expect((await readerA.query(reader.listLayeredCatalog, wire)).items)
    .toMatchObject([{ collectionId: manifest.collectionId, protectedAccountSubject: owner.subject }]);
  expect((await readerA.query(reader.getLayeredManifest, { ...wire, collectionId: manifest.collectionId }))
    ?.arabic.access).toMatchObject({ manifestSHA256: hosted.sha256, protectedAccountSubject: owner.subject });
  expect((await readerA.query(reader.getLayeredInstalledAccess, installed))
    ?.arabic).toMatchObject({ manifestSHA256: hosted.sha256, protectedAccountSubject: owner.subject });
  expect(await readerA.query(reader.getLayeredReadingTranslation, { ...installed, locale: "en" }))
    .toEqual({ status: "unavailable" });
  expect((await readerA.fetch(path, {headers: {Range: "bytes=0-7"}})).status).toBe(206);
  await t.mutation(admin.withdrawLayer, { releaseId: hosted.id });
  expect((await readerA.fetch(path)).status).toBe(404);
  expect(await readerA.query(reader.listLayeredCatalog, wire)).toEqual({ items: [], next: null });
});

test("invited hosted readers share immutable content with isolated grants, revocation and expiry", async () => {
  const t = deployment();
  const f = await fixture(t, 250, "synthetic", 5);
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_ENABLED", "true");
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_EPOCH", "a".repeat(64));
  const invite = internal.layeredInvitations.inviteReader;
  const revoke = internal.layeredInvitations.revokeReader;
  const expiry = fixtureTime + 50_000;
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  const base = await f.stage(f.base, { account: owner.tokenIdentifier, expiresAt: expiry });
  const english = await buildTranslation(f.artifacts, f.base, "en");
  const pack = await f.stage(english, { account: owner.tokenIdentifier, expiresAt: expiry, arabicReleaseId: base.id });
  const identityB = { subject: "reader-c", tokenIdentifier: "https://fixture.example|reader-c" };
  const identityC = { subject: "reader-d", tokenIdentifier: "https://fixture.example|reader-d" };
  const a = t.withIdentity(other), b = t.withIdentity(identityB), c = t.withIdentity(identityC), anchor = t.withIdentity(owner);
  const ticket = { manifestSHA256: base.sha256, tokenIdentifier: other.tokenIdentifier, expiresAt: fixtureTime + 20_000 };
  await expect(t.mutation(invite, ticket)).rejects.toThrow("LAYER_INVITATION_UNAVAILABLE");
  await f.publish(base.id);
  await f.publish(pack.id);
  expect(await t.run(async ctx => {
    const baseAuthority = await ctx.db.query("layeredArtifactAuthorities").withIndex("by_release", q => q.eq("releaseId", base.id)).unique();
    const packAuthority = await ctx.db.query("layeredArtifactAuthorities").withIndex("by_release", q => q.eq("releaseId", pack.id)).unique();
    return [!!baseAuthority, !!packAuthority];
  })).toEqual([true, true]);
  await expect(t.mutation(invite, ticket)).rejects.toThrow("LAYER_INVITATION_APPROVAL_REQUIRED");
  const policy = { manifestSHA256: base.sha256, permissionRef: "https://fixture.invalid/reader-approval", approvalRevision: "a".repeat(64), expiresAt: expiry };
  const approveInvitations = internal.layeredInvitations.approveInvitations;
  const generation = await t.mutation(approveInvitations, policy);
  expect(await t.mutation(approveInvitations, policy)).toBe(generation);
  await t.mutation(approveInvitations, { ...policy, manifestSHA256: pack.sha256 });
  const installed = { ...wire, arabicManifestSHA256: base.sha256, translationManifestSHA256: pack.sha256 };
  const manifestArgs = { ...wire, collectionId: f.base.collectionId, locale: "en" };
  const basePath = asset(base.sha256, base.sha256, f.base.shards[0].pack.sha256);
  const packPath = asset(base.sha256, pack.sha256, english.shards[0].pack.sha256);
  const indexBytes = new Uint8Array(4096);
  indexBytes.set(new TextEncoder().encode("SQLite format 3\x00"));
  const receipt = await describeArtifact(indexBytes);
  const index = { searchSchemaVersion: 1 as const, manifestSHA256: base.sha256, indexSHA256: receipt.sha256,
    byteSize: receipt.byteSize, chunks: [receipt] };
  const storageId = await t.run(ctx => ctx.storage.store(new Blob([indexBytes])));
  await t.mutation(internal.layeredContent.approveLayeredSearch, { index, permissionRef: "https://fixture.invalid/lexical" });
  await t.action(internal.layeredSearchAdmin.stageIndex, { index, objects: [{ ...receipt, storageId }] });
  const searchPath = asset(base.sha256, base.sha256, receipt.sha256);
  const passage = f.volumes[0].passages[0].canonicalId;
  const exact = { ...wire, arabicManifestSHA256: base.sha256, target: { canonicalId: passage } };
  await expect(t.mutation(invite, { ...ticket, expiresAt: expiry + 1 })).rejects.toThrow("LAYER_INVITATION_APPROVAL_REQUIRED");
  const first = await t.mutation(invite, ticket);
  expect(await t.mutation(invite, ticket)).toBe(first);
  const second = await t.mutation(invite, { ...ticket, tokenIdentifier: identityB.tokenIdentifier, expiresAt: fixtureTime + 40_000 });
  expect(second).not.toBe(first);
  expect((await a.query(reader.getLayeredManifest, manifestArgs))?.translation).toBeNull();
  for (const [identity, client, effectiveExpiry] of [[other, a, fixtureTime + 20_000], [identityB, b, fixtureTime + 40_000]] as const) {
    await t.mutation(invite, { manifestSHA256: pack.sha256, tokenIdentifier: identity.tokenIdentifier, expiresAt: expiry });
    expect((await client.query(reader.listLayeredCatalog, wire)).items).toMatchObject([{
      collectionId: f.base.collectionId, manifestSHA256: base.sha256, protectedAccountSubject: identity.subject,
    }]);
    expect(await client.query(reader.getLayeredManifest, manifestArgs)).toMatchObject({
      arabic: { access: { manifestSHA256: base.sha256, expiresAt: effectiveExpiry, protectedAccountSubject: identity.subject } },
      translation: { access: { manifestSHA256: pack.sha256, expiresAt: effectiveExpiry, protectedAccountSubject: identity.subject } },
    });
    expect(await client.query(reader.getLayeredInstalledAccess, installed)).toMatchObject({
      arabic: { expiresAt: effectiveExpiry }, translation: { expiresAt: effectiveExpiry },
    });
    expect(await client.query(reader.locateLayeredPassage, exact)).toMatchObject({ canonicalId: passage });
    expect(await client.query(reader.getLayeredSearchIndexes, installed)).toMatchObject([{ index }]);
    for (const path of [basePath, packPath, searchPath]) expect((await client.fetch(path)).status).toBe(200);
  }
  const compactArgs = { arabicManifestSHA256: base.sha256, layerManifestSHA256: pack.sha256, sha256: english.shards[0].pack.sha256 };
  const trace = () => a.run(async ctx => {
    const queries = vi.spyOn(ctx.db, "query"), gets = vi.spyOn(ctx.db, "get");
    try {
      const result = await authorizeArtifact(ctx, compactArgs);
      return { result, manifestQueries: queries.mock.calls.filter(call => call[0] === "layeredContentReleases").length,
        manifestGets: gets.mock.calls.filter(call => call[0] === "layeredContentReleases" || call[0] === base.id || call[0] === pack.id).length,
        pointerReads: queries.mock.calls.filter(call => call[0] === "contentReleasePointers" || call[0] === "layeredContentLocales").length,
        bucketReads: queries.mock.calls.filter(call => call[0] === "layeredArtifactBuckets").length };
    } finally { queries.mockRestore(); gets.mockRestore(); }
  });
  const compactTrace = await trace();
  expect(compactTrace.result).not.toBeNull();
  expect(compactTrace.manifestQueries + compactTrace.manifestGets).toBe(0);
  expect(compactTrace.bucketReads).toBe(1);
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_EPOCH", "b".repeat(64));
  const fallbackTrace = await trace();
  expect(fallbackTrace.result).toEqual(compactTrace.result);
  expect(fallbackTrace.manifestQueries + fallbackTrace.manifestGets).toBeGreaterThanOrEqual(2);
  expect(fallbackTrace.bucketReads).toBe(0);
  expect(compactTrace.pointerReads - fallbackTrace.pointerReads).toBe(2);
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_EPOCH", "a".repeat(64));
  await t.mutation(invite, { manifestSHA256: pack.sha256, tokenIdentifier: identityC.tokenIdentifier, expiresAt: expiry });
  for (const denied of [t, c]) {
    expect(await denied.query(reader.listLayeredCatalog, wire)).toEqual({ items: [], next: null });
    expect(await denied.query(reader.getLayeredManifest, manifestArgs)).toBeNull();
    expect(await denied.query(reader.getLayeredInstalledAccess, installed)).toBeNull();
    expect(await denied.query(reader.locateLayeredPassage, exact)).toBeNull();
    expect(await denied.query(reader.getLayeredSearchIndexes, installed)).toEqual([]);
    for (const path of [basePath, packPath, searchPath]) expect((await denied.fetch(path)).status).toBe(404);
  }
  const revokeA = { manifestSHA256: base.sha256, tokenIdentifier: other.tokenIdentifier, expectedGrantId: first };
  expect(await t.mutation(revoke, revokeA)).toBe(true);
  expect(await a.query(reader.getLayeredManifest, manifestArgs)).toBeNull();
  expect((await a.fetch(packPath)).status).toBe(404);
  expect((await b.fetch(packPath)).status).toBe(200);
  expect((await anchor.fetch(basePath)).status).toBe(200);
  const renewed = await t.mutation(invite, { ...ticket, expiresAt: fixtureTime + 30_000 });
  expect(renewed).not.toBe(first);
  expect(await t.mutation(revoke, revokeA)).toBe(false);
  expect((await a.fetch(packPath)).status).toBe(200);
  vi.setSystemTime(fixtureTime + 30_000);
  expect((await a.fetch(basePath)).status).toBe(404);
  expect((await b.fetch(basePath)).status).toBe(200);
  const replacement = await f.stage({ ...f.base, edition: { ...f.base.edition, revision: "replacement" } },
    { account: owner.tokenIdentifier, expiresAt: expiry });
  await f.publish(replacement.id, base.sha256);
  expect((await b.fetch(basePath)).status).toBe(404);
  expect(await b.query(reader.getLayeredManifest, manifestArgs)).toBeNull();
  expect(await b.query(reader.listLayeredCatalog, wire)).toEqual({ items: [], next: null });
  await f.publish(base.id, replacement.sha256);
  expect((await b.fetch(basePath)).status).toBe(200);
  expect(await t.mutation(internal.layeredInvitations.revokeInvitations, {
    manifestSHA256: base.sha256, expectedGeneration: generation,
  })).toBe(true);
  expect((await b.fetch(basePath)).status).toBe(404);
  expect((await anchor.fetch(basePath)).status).toBe(200);
  await expect(t.mutation(approveInvitations, policy)).rejects.toThrow("IMMUTABLE_LAYER_INVITATION_APPROVAL");
  const nextGeneration = await t.mutation(approveInvitations, { ...policy, approvalRevision: "b".repeat(64) });
  expect(nextGeneration).toBe(generation + 1);
  expect((await b.fetch(basePath)).status).toBe(404);
  await t.mutation(invite, { ...ticket, tokenIdentifier: identityB.tokenIdentifier, expiresAt: fixtureTime + 40_000 });
  expect((await b.fetch(basePath)).status).toBe(200);
  expect(await t.mutation(internal.layeredInvitations.revokeInvitations, {
    manifestSHA256: base.sha256, expectedGeneration: generation,
  })).toBe(false);
  await t.mutation(admin.withdrawLayer, { releaseId: base.id });
  expect((await b.fetch(basePath)).status).toBe(404);
  expect((await anchor.fetch(basePath)).status).toBe(404);
});

test("requires grant scope and independently verified rights before opening artifacts", async () => {
  const t = deployment();
  const f = await fixture(t);
  const base = await f.stage(f.base);
  const falseDigest = "9".repeat(64);
  const falseGrant = await t.mutation(admin.issueLayerGrant, {
    licenseId: base.licenseId, manifestSHA256: falseDigest, expiresAt: fixtureTime + 1000, audience: { kind: "public" },
  });
  expect(await t.query(admin.checkStagingGrant, {
    manifest: f.base, manifestSHA256: falseDigest, grantId: falseGrant,
  })).toBe(false);
  const localOnly = { ...f.base, license: { ...f.base.license, terms: { kind: "unverified" } } } as const;
  const licenseId = await insertLicense(t, localOnly.license);
  await expect(t.mutation(admin.issueLayerGrant, {
    manifestSHA256: (await layerManifestReceipt(localOnly)).sha256, expiresAt: fixtureTime + 1000,
    licenseId, audience: { kind: "public" },
  })).rejects.toThrow("INVALID_LAYER_RIGHTS");
  await expect(t.action(admin.stageLayer, {
    manifest: localOnly, grantId: base.grantId, objects: [],
  })).rejects.toThrow("LAYER_GRANT_MISMATCH");
  await f.publish(base.id);
  const path = asset(base.sha256, base.sha256, f.base.shards[0].pack.sha256);
  expect((await t.fetch(path)).status).toBe(200);
  await t.run(ctx => ctx.db.patch("licenseRecords", base.licenseId, { terms: { kind: "unverified" } }));
  expect((await t.fetch(path, { headers: { "If-None-Match": `"${f.base.shards[0].pack.sha256}"` } })).status).toBe(404);
  await t.run(ctx => ctx.db.delete("licenseRecords", base.licenseId));
  expect(await t.query(reader.listLayeredCatalog, wire)).toEqual({ items: [], next: null });
  expect(await t.query(reader.getLayeredManifest, { ...wire, collectionId: f.base.collectionId })).toBeNull();
  expect((await t.fetch(path)).status).toBe(404);
});

test("registers and activates exact R2 artifacts, then denies unauthorized or corrupted reads", async () => {
  const t = deployment();
  const { base, artifacts } = await fixture(t, 100, "synthetic", 2);
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_ENABLED", "true");
  vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_EPOCH", "c".repeat(64));
  const account = "a".repeat(32);
  vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  vi.stubEnv("HADITHLY_LAYERED_R2_ENABLED", "true");
  vi.stubEnv("HADITHLY_LAYERED_R2_ACCOUNT", account);
  vi.stubEnv("HADITHLY_LAYERED_R2_BUCKET", "fixture-content");
  vi.stubEnv("HADITHLY_LAYERED_R2_ACCESS_KEY_ID", "fixture-id");
  vi.stubEnv("HADITHLY_LAYERED_R2_SECRET_ACCESS_KEY", "fixture-secret");
  const objects = layerObjects(base).map(receipt => ({ ...receipt, storage: "r2" as const }));
  const receipts = new Map(objects.map(receipt => [receipt.sha256, receipt]));
  const hash = base.shards[0].pack.sha256;
  let corrupt = false;
  let missing = false;
  let wrongLength = false;
  const origin = vi.spyOn(globalThis, "fetch").mockImplementation(async (request, options) => {
    const url = new URL(request instanceof Request ? request.url : request);
    const digest = url.pathname.split("/").at(-1)?.replace(/\.json$/, "");
    const receipt = digest && receipts.get(digest);
    expect(url.origin).toBe(`https://${account}.r2.cloudflarestorage.com`);
    expect(url.pathname).toBe(`/fixture-content/corpus/v3/by-hash/${digest}.json`);
    expect(options?.redirect ?? (request instanceof Request && request.redirect)).toBe("error");
    expect(request instanceof Request && request.headers.get("Authorization")).toContain("AWS4-HMAC-SHA256");
    expect(request instanceof Request && request.headers.get("Accept-Encoding")).toBe("identity");
    if (!receipt || missing && digest === hash) return new Response(null, { status: 404 });
    const bytes = Uint8Array.from(await artifacts.read(receipt));
    if (corrupt && digest === hash) bytes[0] ^= 1;
    return new Response(bytes, { headers: wrongLength ? { "Content-Length": String(bytes.length + 1) } : {} });
  });
  try {
    const { sha256: manifestSHA256 } = await layerManifestReceipt(base);
    const grantId = await t.mutation(admin.issueLayerGrant, {
      licenseId: await insertLicense(t, base.license), manifestSHA256, expiresAt: fixtureTime + 10_000,
      audience: { kind: "account", tokenIdentifier: owner.tokenIdentifier },
    });
    corrupt = true;
    await expect(t.action(admin.stageLayer, { manifest: base, grantId, objects })).rejects.toThrow("MISSING_LAYER_OBJECT");
    expect(await t.query(admin.reusableObjects, { digests: [hash] })).toEqual([]);
    corrupt = false;
    wrongLength = true;
    await expect(t.action(admin.stageLayer, { manifest: base, grantId, objects })).rejects.toThrow("MISSING_LAYER_OBJECT");
    wrongLength = false;
    const releaseId = await t.action(admin.stageLayer, { manifest: base, grantId, objects });
    const activation = { releaseId, expectedActiveManifestSHA256: null };
    await expect(t.mutation(admin.activateLayer, activation)).rejects.toThrow("LAYER_R2_ACTIVATION_UNAVAILABLE");
    corrupt = true;
    await expect(t.action(admin.activateHostedLayer, activation)).rejects.toThrow("LAYER_ARTIFACT_UNAVAILABLE");
    expect(await t.withIdentity(owner).query(reader.getLayeredManifest, { ...wire, collectionId: base.collectionId }))
      .toBeNull();
    corrupt = false;
    missing = true;
    expect(await t.query(admin.reusableObjects, { digests: [hash] })).toEqual([receipts.get(hash)]);
    await expect(t.action(admin.stageLayer, { manifest: base, grantId, objects: [] })).rejects.toThrow("MISSING_LAYER_OBJECT");
    await expect(t.action(admin.activateHostedLayer, activation)).rejects.toThrow("LAYER_ARTIFACT_UNAVAILABLE");
    missing = false;
    expect(await t.action(admin.stageLayer, { manifest: base, grantId, objects })).toBe(releaseId);
    await t.action(admin.activateHostedLayer, activation);
    const projection = await t.run(async ctx => {
      const authority = await ctx.db.query("layeredArtifactAuthorities").withIndex("by_release", q => q.eq("releaseId", releaseId)).unique();
      const bucket = await ctx.db.query("layeredArtifactBuckets").withIndex("by_release_bucket", q =>
        q.eq("releaseId", releaseId).eq("bucket", hash[0])).unique();
      if (!authority || !bucket) throw new Error("Expected bounded publication proof");
      const stored = await ctx.db.get("layeredContentReleases", releaseId);
      const pointer = await ctx.db.query("contentReleasePointers").withIndex("by_collection", q =>
        q.eq("collectionSlug", base.collectionId)).unique();
      return { authority, bucket, manifestBytes: encodeLayeredJSON(stored).byteLength,
        projectedBytes: encodeLayeredJSON(authority).byteLength + encodeLayeredJSON(bucket).byteLength + encodeLayeredJSON(pointer).byteLength };
    });
    expect(projection.projectedBytes).toBeLessThan(projection.manifestBytes * 0.75);
    const path = asset(manifestSHA256, manifestSHA256, hash);
    origin.mockClear();
    expect((await t.fetch(path)).status).toBe(404);
    expect((await t.withIdentity(other).fetch(path)).status).toBe(404);
    expect(origin).not.toHaveBeenCalled();
    const readerA = t.withIdentity(owner);
    const edgePath = path.replace("/content/layered/", "/content/layered-access/");
    expect((await readerA.fetch(edgePath)).status).toBe(404); // Opt-in only.
    vi.stubEnv("HADITHLY_LAYERED_EDGE_ENABLED", "true");
    vi.stubEnv("CONVEX_CLOUD_URL", "https://giddy-ox-648.eu-west-1.convex.cloud");
    vi.stubEnv("HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED", "false");
    expect((await readerA.fetch(edgePath)).status).toBe(404);
    vi.stubEnv("HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED", "true");
    expect((await t.fetch(edgePath)).status).toBe(404);
    expect((await t.withIdentity(other).fetch(edgePath)).status).toBe(404);
    expect((await readerA.fetch(edgePath.replace(hash, "e".repeat(64)))).status).toBe(404);
    expect((await readerA.fetch(edgePath, { headers: { "X-Hadithly-Local-QA": "x" } })).status).toBe(404);
    const productionEdge = await readerA.fetch(edgePath);
    expect(productionEdge.status).toBe(204);
    expect(productionEdge.headers.get("X-Hadithly-Artifact-SHA256")).toBe(hash);
    expect(productionEdge.headers.get("X-Hadithly-Artifact-Bytes")).toBe(String(receipts.get(hash)!.byteSize));
    expect((await productionEdge.arrayBuffer()).byteLength).toBe(0);
    expect(origin).not.toHaveBeenCalled();
    vi.stubEnv("CONVEX_CLOUD_URL", "https://unrelated.eu-west-1.convex.cloud");
    expect((await readerA.fetch(edgePath)).status).toBe(404);
    vi.stubEnv("HADITHLY_LAYERED_EDGE_ENABLED", "false");
    vi.stubEnv("CONVEX_CLOUD_URL", "https://giddy-ox-648.eu-west-1.convex.cloud");
    expect((await readerA.fetch(edgePath)).status).toBe(404);
    vi.stubEnv("HADITHLY_LAYERED_EDGE_ENABLED", "true");
    vi.stubEnv("HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED", "false");
    vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud");
    expect((await t.fetch(edgePath)).status).toBe(404);
    expect((await t.withIdentity(other).fetch(edgePath)).status).toBe(404);
    expect((await readerA.fetch(edgePath.replace(hash, "e".repeat(64)))).status).toBe(404);
    expect((await readerA.fetch(edgePath, { headers: { "X-Hadithly-Local-QA": "x" } })).status).toBe(404);
    const edge = await readerA.fetch(edgePath);
    expect(edge.status).toBe(204);
    expect(edge.headers.get("X-Hadithly-Artifact-SHA256")).toBe(hash);
    expect(edge.headers.get("X-Hadithly-Artifact-Bytes")).toBe(String(receipts.get(hash)!.byteSize));
    expect(edge.headers.get("X-Hadithly-Artifact-Until")).toBe(String(fixtureTime + 10_000));
    expect(edge.headers.get("X-Hadithly-Artifact-Type")).toBe("application/json");
    expect((await edge.arrayBuffer()).byteLength).toBe(0);
    expect(origin).not.toHaveBeenCalled();
    await t.run(ctx => ctx.db.patch("layeredArtifactBuckets", projection.bucket._id, { receipts: [] }));
    expect((await readerA.fetch(edgePath)).status).toBe(404);
    expect((await readerA.fetch(path)).status).toBe(404);
    expect(origin).not.toHaveBeenCalled();
    await t.run(ctx => ctx.db.patch("layeredArtifactBuckets", projection.bucket._id, { receipts: projection.bucket.receipts }));
    vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_ENABLED", "false");
    expect((await readerA.fetch(edgePath)).status).toBe(204);
    vi.stubEnv("HADITHLY_LAYERED_ARTIFACT_AUTHORITY_ENABLED", "true");
    expect(origin).not.toHaveBeenCalled();
    const invalidRange = { Range: `bytes=${base.shards[0].pack.byteSize}-` };
    const rejectedRange = await readerA.fetch(path, { headers: invalidRange });
    expect(rejectedRange.status).toBe(416);
    expect(rejectedRange.headers.get("Content-Range")).toBe(`bytes */${base.shards[0].pack.byteSize}`);
    expect((await rejectedRange.arrayBuffer()).byteLength).toBe(0);
    expect((await readerA.fetch(path, { headers: { Range: "bytes=wrong" } })).status).toBe(416);
    expect((await t.withIdentity(other).fetch(path, { headers: invalidRange })).status).toBe(404);
    vi.stubEnv("HADITHLY_LAYERED_R2_ENABLED", "false");
    expect((await readerA.fetch(path, { headers: invalidRange })).status).toBe(404);
    vi.stubEnv("HADITHLY_LAYERED_R2_ENABLED", "true");
    expect(origin).not.toHaveBeenCalled();

    const full = await readerA.fetch(path, { headers: { ...invalidRange, "If-Range": '"previous"' } });
    expect(full.status).toBe(200);
    expect(new Uint8Array(await full.arrayBuffer())).toEqual(Uint8Array.from(await artifacts.read(receipts.get(hash)!)));
    expect(origin).toHaveBeenCalledTimes(1);
    const response = await readerA.fetch(path, { headers: { Range: "bytes=0-7" } });
    expect(response.status).toBe(206);
    expect(new Uint8Array(await response.arrayBuffer())).toEqual(
      Uint8Array.from(await artifacts.read(receipts.get(hash)!)).slice(0, 8),
    );
    expect(origin).toHaveBeenCalledTimes(2);
    corrupt = true;
    expect((await readerA.fetch(path, { headers: { "If-None-Match": `"${hash}"` } })).status).toBe(404);
    await t.mutation(admin.withdrawLayer, { releaseId });
    expect(await t.run(ctx => ctx.db.query("layeredArtifactAuthorities").withIndex("by_release", q => q.eq("releaseId", releaseId)).unique())).toBeNull();
    // The old writer makes the same release/pointer writes but does not delete the proof.
    const { _id, _creationTime, ...staleProof } = projection.authority;
    await t.run(ctx => ctx.db.insert("layeredArtifactAuthorities", staleProof));
    origin.mockClear();
    expect((await readerA.fetch(edgePath, { headers: { "If-None-Match": `"${hash}"` } })).status).toBe(404);
    expect((await readerA.fetch(path)).status).toBe(404);
    vi.stubEnv("CONVEX_CLOUD_URL", "https://giddy-ox-648.eu-west-1.convex.cloud");
    vi.stubEnv("HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED", "true");
    expect((await readerA.fetch(edgePath)).status).toBe(404);
    expect((await readerA.fetch(path)).status).toBe(404);
    expect(origin).not.toHaveBeenCalled();
  } finally {
    origin.mockRestore();
  }
});

test("uses a reviewed exact alias for legacy Saved IDs without converting crosswalks into aliases", async () => {
  const t = deployment();
  const f = await fixture(t);
  const base = await f.stage(f.base);
  await f.publish(base.id);
  const address = { kind: "legacy", provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "1" } as const;
  const savedHadithId = await t.run(ctx => ctx.db.insert("hadiths", {
    provider: address.provider, collectionSlug: address.collectionSlug, providerHadithId: address.providerHadithId,
    arabicText: "Synthetic", referenceDisplay: "Synthetic 1", collectionName: "Synthetic", createdAt: 1,
  }));
  const passage = f.volumes[1].passages[0];
  const locate = (target: typeof address | { canonicalId: string }) => t.query(reader.locateLayeredPassage, {
    ...wire, arabicManifestSHA256: base.sha256, target,
  });
  await t.mutation(admin.recordLayerCrosswalk, { decision: {
    from: [address], to: [
      { kind: "edition", collectionId: f.base.collectionId, editionId: f.base.edition.editionId,
        snapshotSHA256: f.base.edition.snapshotSHA256, sourceRecordId: passage.sourceRecordId },
      { kind: "edition", collectionId: f.base.collectionId, editionId: f.base.edition.editionId,
        snapshotSHA256: f.base.edition.snapshotSHA256, sourceRecordId: f.volumes[1].passages[1].sourceRecordId },
    ],
    relation: "split", reviewRef: "comparison-without-alias",
  } });
  expect(await locate(address)).toBeNull();
  expect(await locate({ canonicalId: passage.canonicalId })).toMatchObject({
    volumeId: "volume-2", row: 0, savedHadithId: null, legacyAnchor: null,
  });
  await t.mutation(admin.recordLayerAlias, { arabicManifestSHA256: base.sha256, address,
    canonicalId: passage.canonicalId, reviewRef: "separate-fixture-exact-review" });
  expect(await locate(address)).toMatchObject({ canonicalId: passage.canonicalId, savedHadithId, shard: 1, row: 0 });
  await t.mutation(admin.recordLayerAlias, { arabicManifestSHA256: base.sha256,
    address: { kind: "edition", collectionId: f.base.collectionId, editionId: f.base.edition.editionId,
      snapshotSHA256: f.base.edition.snapshotSHA256, sourceRecordId: passage.sourceRecordId },
    canonicalId: passage.canonicalId, reviewRef: "edition-exact" });
  expect(await locate({ canonicalId: passage.canonicalId })).toMatchObject({ savedHadithId, legacyAnchor: {
    provider: address.provider, collectionSlug: address.collectionSlug, providerHadithId: address.providerHadithId,
  } });
  const ordinary = (canonicalIds: string[]) => t.query(reader.getLayeredLegacyAnchors, {
    ...wire, arabicManifestSHA256: base.sha256, canonicalIds,
  });
  expect(await ordinary([passage.canonicalId, f.volumes[1].passages[1].canonicalId]))
    .toEqual([await locate({ canonicalId: passage.canonicalId })]);
  expect(await ordinary(Array(33).fill(passage.canonicalId))).toEqual([]);
  const reviewSnapshot = () => t.query(reader.listLayeredReviewedAliases, {
    ...wire, arabicManifestSHA256: base.sha256,
  });
  expect(await reviewSnapshot()).toEqual({ items: [{ location: await locate(address), canonical: true }], next: null });
  await expect(t.mutation(admin.recordLayerAlias, { arabicManifestSHA256: base.sha256, address,
    canonicalId: f.volumes[1].passages[1].canonicalId, reviewRef: "different" })).rejects.toThrow("IMMUTABLE_LAYER_ALIAS");
  await t.mutation(admin.withdrawLayer, { releaseId: base.id });
  expect(await reviewSnapshot()).toBeNull();
});

test("an empty filtered catalog page preserves its raw continuation and leaves schema 2 visibility separate", async () => {
  const t = deployment();
  const f = await fixture(t, 2);
  for (let i = 1; i <= 19; i++) {
    const collectionId = `page-${String(i).padStart(2, "0")}`;
    const release = await f.stage({ ...f.base, collectionId }, {
      expiresAt: fixtureTime + (i <= 16 ? 100 : 10_000), skipUpload: i > 1,
    });
    await f.publish(release.id);
  }
  vi.setSystemTime(fixtureTime + 100);
  expect(await t.query(reader.listLayeredCatalog, wire)).toEqual({ items: [], next: "page-16" });
  const next = await t.query(reader.listLayeredCatalog, { ...wire, after: "page-16" });
  expect(next.items.map(item => item.collectionId)).toEqual(["page-17", "page-18", "page-19"]);
  expect(next.next).toBeNull();
  vi.stubEnv("HADITHLY_CONTENT_DELIVERY_ENABLED", "true");
  vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", "https://fixture.example");
  expect(await t.query(api.contentReleases.listPublishedCatalog, {})).toEqual({ items: [], next: null });
});

test("pages local editions across public and account indexes without scanning other accounts", async () => {
  const t = deployment();
  const f = await fixture(t, 2);
  for (let i = 0; i < 36; i++) {
    const collectionId = `layer-${String(i).padStart(2, "0")}`;
    const account = i < 17 ? other.tokenIdentifier : i % 2 === 0 ? owner.tokenIdentifier : undefined;
    const next = await f.stage({ ...f.base, collectionId }, { account, skipUpload: i > 0 });
    await f.publish(next.id);
  }
  await t.run(async ctx => {
    const pointer = await ctx.db.query("contentReleasePointers")
      .withIndex("by_collection", q => q.eq("collectionSlug", "layer-00")).unique();
    if (!pointer) throw new Error("Missing fixture pointer");
    await ctx.db.patch(pointer._id, { layeredVisibleTo: undefined });
  });
  const account = t.withIdentity(owner);
  const first = await account.query(reader.listLayeredCatalog, wire);
  expect(first.items.map(item => item.collectionId)).toEqual(
    Array.from({ length: 15 }, (_, i) => `layer-${17 + i}`),
  );
  expect(first.next).toBe("layer-31");
  const last = await account.query(reader.listLayeredCatalog, { ...wire, after: first.next ?? undefined });
  expect(last.items.map(item => item.collectionId)).toEqual(["layer-32", "layer-33", "layer-34", "layer-35"]);
  expect(last.next).toBeNull();
  const guest = await t.query(reader.listLayeredCatalog, wire);
  expect(guest.items.map(item => item.collectionId)).toEqual(
    Array.from({ length: 10 }, (_, i) => `layer-${17 + i * 2}`),
  );
  expect(guest.next).toBeNull();
  const otherAccount = await t.withIdentity(other).query(reader.listLayeredCatalog, wire);
  expect(otherAccount.items[0]).toMatchObject({ collectionId: "layer-00", protectedAccountSubject: other.subject });
});

test("schema 2 and schema 3 can coexist on the same catalog row through schema 3 withdrawal", async () => {
  vi.stubEnv("HADITHLY_CONTENT_DELIVERY_ENABLED", "true");
  vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", "https://fixture.example");
  const t = deployment();
  const f = await fixture(t, 2);
  const collectionSlug = f.base.collectionId;
  const index = { sha256: "1".repeat(64), byteSize: 1_000, count: 2 };
  const pack = { sha256: "2".repeat(64), byteSize: 2_000 };
  const editions = [{ locale: "ar", edition: "legacy-fixture", version: "1.0",
    snapshotSHA256: "3".repeat(64), count: 2 }];
  const contentVersion = `od2:${"4".repeat(64)}`;
  const offlineAccessUntil = fixtureTime + 6_000;
  const licenseId = await insertLicense(t, verifiedLicense);
  const grantId = await t.run(ctx => ctx.db.insert("contentReleaseGrants", { licenseId, scope: {
    collectionSlug, contentVersion, offlineAccessUntil, indexSHA256: index.sha256, packSHA256: pack.sha256, editions,
  } }));
  const releaseId = await t.mutation(internal.contentReleases.stage, { release: {
    collectionSlug, collectionName: "Existing release", contentVersion, index, pack, editions, offlineAccessUntil,
    generatedAt: fixtureTime, minAppVersion: "0.1.0", licenseSourceKey: verifiedLicense.sourceKey, grantId,
  } });
  await t.mutation(internal.contentReleases.activate, { releaseId, expectedActiveVersion: null });
  const baseline = await t.query(api.contentReleases.getPublishedManifest, { collectionSlug });
  expect(baseline).toMatchObject({ schemaVersion: 2, contentVersion, editions });

  const layered = await f.stage(f.base);
  await f.publish(layered.id);
  expect(await t.query(api.contentReleases.getPublishedManifest, { collectionSlug })).toEqual(baseline);
  expect((await t.query(api.contentReleases.listPublishedCatalog, {})).items.map(item => item.collectionSlug))
    .toEqual([collectionSlug]);
  expect((await t.query(reader.listLayeredCatalog, wire)).items.map(item => item.collectionId))
    .toEqual([collectionSlug]);
  await t.mutation(admin.withdrawLayer, { releaseId: layered.id });
  expect(await t.query(api.contentReleases.getPublishedManifest, { collectionSlug })).toEqual(baseline);
  expect(await t.query(reader.listLayeredCatalog, wire)).toEqual({ items: [], next: null });
});

test("local QA shares only reviewed delivery grants across builds without impersonating an account", async () => {
  const t = deployment();
  const f = await fixture(t);
  const base = await f.stage(f.base, { account: owner.tokenIdentifier });
  await f.publish(base.id);
  const pack = await f.stage(await buildTranslation(f.artifacts, f.base, "en"), {
    arabicReleaseId: base.id, account: owner.tokenIdentifier,
  });
  await f.publish(pack.id);
  const localQaKey = "b".repeat(64);
  const args = { ...wire, localQaKey, collectionId: f.base.collectionId, locale: "en" };
  const url = asset(base.sha256, base.sha256, f.base.shards[0].pack.sha256);
  const headers = { "X-Hadithly-Local-QA": localQaKey };
  const keyHash = (await describeArtifact(new TextEncoder().encode(localQaKey))).sha256;
  vi.stubEnv("HADITHLY_LOCAL_QA_KEY_SHA256", keyHash);
  expect(await t.query(reader.getLayeredManifest, args)).toBeNull();
  const entry = (id: string) => f.base.collectionId + ":" + id;
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS", entry(base.grantId));
  for (const build of [t, t.withIdentity(owner), t.withIdentity(other)]) {
    const page = await build.query(reader.listLayeredCatalog, { ...wire, localQaKey });
    expect(page.items.map(item => item.manifestSHA256)).toEqual([base.sha256]);
    const selection = await build.query(reader.getLayeredManifest, args);
    expect(selection?.arabic.access.manifestSHA256).toBe(base.sha256);
    expect((await build.fetch(url, { headers })).status).toBe(200);
  }
  expect((await t.query(reader.getLayeredManifest, args))?.translation).toBeNull();
  expect((await t.fetch(url)).status).toBe(404);
  expect(await t.withIdentity(other).query(reader.getLayeredManifest, { ...args, localQaKey: "a".repeat(64) })).toBeNull();
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS_2", entry(pack.grantId));
  expect((await t.query(reader.getLayeredManifest, args))?.translation?.access.manifestSHA256).toBe(pack.sha256);
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS_2", entry(pack.grantId) + ",malformed");
  expect(await t.withIdentity(other).query(reader.getLayeredManifest, args)).toBeNull();
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS_2", undefined);
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS", [base.grantId, pack.grantId].map(entry).join(","));
  expect((await t.query(reader.getLayeredManifest, args))?.translation?.access).toEqual({
    manifestSHA256: pack.sha256, expiresAt: fixtureTime + 10_000,
  });
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS", entry(base.grantId));
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS_2", entry(pack.grantId));
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  expect(await t.withIdentity(other).query(reader.getLayeredManifest, args)).toBeNull();
  expect((await t.fetch(url, { headers })).status).toBe(404);
  vi.stubEnv("CONVEX_CLOUD_URL", "http://127.0.0.1:3210");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "false");
  await t.mutation(admin.withdrawLayer, { releaseId: base.id });
  expect((await t.fetch(url, { headers })).status).toBe(404);
  expect(await t.query(reader.getLayeredManifest, args)).toBeNull();
});

test("reviewed alias pages and ordinary Reader windows preserve exact matches across shared locator buckets", async () => {
  const t = deployment();
  const f = await fixture(t, 224);
  const base = await f.stage(f.base, { account: owner.tokenIdentifier });
  await f.publish(base.id);
  const release = await t.run(ctx => ctx.db.get("layeredContentReleases", base.id));
  const locator = release?.locator;
  if (!locator) throw new Error("Missing verified locator");
  const ids = f.volumes.flatMap(volume => volume.passages.map(passage => passage.canonicalId));
  const bucket = locatorBucket(ids[0], locator.bits);
  const [shared, sharedAgain] = ids.filter(id => id !== ids[0] && locatorBucket(id, locator.bits) === bucket);
  const separate = ids.find(id => locatorBucket(id, locator.bits) !== bucket);
  const absent = ids.find(id => id !== ids[0] && id !== shared && id !== sharedAgain && id !== separate);
  if (!shared || !sharedAgain || !separate || !absent) throw new Error("Missing locator fixture");

  for (const [index, canonicalId] of [ids[0], ids[0], shared, sharedAgain, separate].entries()) {
    const address = {
      kind: "legacy", provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: String(index + 1),
    } as const;
    await t.run(ctx => ctx.db.insert("hadiths", {
      provider: address.provider, collectionSlug: address.collectionSlug, providerHadithId: address.providerHadithId,
      arabicText: "Synthetic", referenceDisplay: "Synthetic", collectionName: "Synthetic", createdAt: 1,
    }));
    await t.mutation(admin.recordLayerAlias, {
      arabicManifestSHA256: base.sha256, address, canonicalId, reviewRef: "fixture-exact-reviewed-alias",
    });
  }
  const args = { ...wire, arabicManifestSHA256: base.sha256 };
  const view = t.withIdentity(owner);
  const snapshot = () => view.query(reader.listLayeredReviewedAliases, args);
  const canonicalIds = [sharedAgain, ids[0], shared, sharedAgain, absent, separate];
  const ordinaryArgs = { ...args, canonicalIds };
  const ordinary = () => view.query(reader.getLayeredLegacyAnchors, ordinaryArgs);
  const before = await snapshot();
  if (!before) throw new Error("Missing reviewed alias fixture");
  expect(before.items.map(({ location, canonical }) => [location.canonicalId, canonical])).toEqual([
    [ids[0], false], [ids[0], false], [shared, true], [sharedAgain, true], [separate, true],
  ]);
  expect(before.next).toBeNull();
  const runtime = Reflect.get(globalThis, "Convex") as { asyncSyscall(op: string, args: string): Promise<string> };
  const run = runtime.asyncSyscall.bind(runtime);
  const bucketRows: number[] = [];
  const observe = vi.spyOn(runtime, "asyncSyscall").mockImplementation(async (op, args) => {
    const response = await run(op, args);
    if (op === "1.0/queryStreamNext") {
      const row = JSON.parse(response)?.value;
      if (row?.locatorSHA256 === locator.sha256 && typeof row.bucket === "number" && Array.isArray(row.records)) {
        bucketRows.push(row.bucket);
      }
    }
    return response;
  });
  try {
    expect(await ordinary()).toEqual([before.items[3].location, before.items[2].location, before.items[4].location]);
    expect(bucketRows.sort((a, b) => a - b)).toEqual([bucket, locatorBucket(separate, locator.bits)].sort((a, b) => a - b));
  } finally { observe.mockRestore(); }
  expect(await t.withIdentity(other).query(reader.listLayeredReviewedAliases, args)).toBeNull();
  expect(await t.withIdentity(other).query(reader.getLayeredLegacyAnchors, ordinaryArgs)).toEqual([]);

  const duplicate = await t.run(async ctx => {
    const original = await ctx.db.query("layeredContentLocations")
      .withIndex("by_locator_bucket", q => q.eq("locatorSHA256", locator.sha256).eq("bucket", bucket)).unique();
    if (!original) throw new Error("Missing locator bucket fixture");
    const extra = await ctx.db.insert("layeredContentLocations", {
      locatorSHA256: locator.sha256, bucket, records: original.records,
    });
    return { original: original._id, extra };
  });
  await expect(snapshot()).rejects.toThrow(/unique/i);
  await expect(ordinary()).rejects.toThrow(/unique/i);
  await t.run(async ctx => {
    await ctx.db.delete("layeredContentLocations", duplicate.extra);
    await ctx.db.delete("layeredContentLocations", duplicate.original);
  });
  expect(await snapshot()).toEqual({ items: [before.items[4]], next: null });
  expect(await ordinary()).toEqual([before.items[4].location]);
  await t.mutation(admin.withdrawLayer, { releaseId: base.id });
  expect(await snapshot()).toBeNull();
  expect(await ordinary()).toEqual([]);
});
