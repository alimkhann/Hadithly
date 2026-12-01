/// <reference types="vite/client" />

import { createHash } from "node:crypto";
import { convexTest } from "convex-test";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";

const deployment = () => convexTest(schema, import.meta.glob("./**/*.ts"));
type Deployment = ReturnType<typeof deployment>;
const collectionSlug = "sample-collection";
const canonicalId = "abcdef12-3456-7890-abcd-1234567890ab";
const otherCanonicalId = "11111111-2222-3333-4444-555555555555";
const origin = "https://content.example.test";
const sourceKey = "sample-release-rights";
const receipt = "e".repeat(64);
const hash = (text: string) => createHash("sha256").update(text, "utf8").digest("hex");
const object = (value: unknown) => {
  const text = JSON.stringify(value);
  return { text, sha256: hash(text), byteSize: Buffer.byteLength(text) };
};

async function releaseFixture(
  db: Deployment, version: string, arabicText: string, publishedRussian = false, previousVersion: string | null = null,
) {
  const contentVersion = "od2:" + hash(version);
  const now = Date.now();
  const offlineAccessUntil = now + 86_400_000;
  const editions = [
    { locale: "ar", edition: "example-ar", version, snapshotSHA256: hash(version + "ar"), count: 1 },
    ...(publishedRussian ? [{ locale: "ru", edition: "example-ru", version, snapshotSHA256: hash(version + "ru"), count: 1 }] : []),
  ];
  const sourceEditions = Object.fromEntries(editions.map(({ locale, ...edition }) => [locale, [{
    source: { ...edition, publisher: "Synthetic publisher", collection: "Sample", number: "1" },
    rights: { id: sourceKey, display: true, freeAccess: true, offline: true },
    text: locale === "ar" ? null : "Изданный перевод.",
  }]]));
  const chunk = object({
    format: "hadithly-content", schemaVersion: 2, collectionSlug, contentVersion: "od2:" + hash("chunk-" + version),
    license: { sourceKey }, hadiths: [{ collectionSlug, canonicalId, providerHadithId: "1", arabicText, sourceEditions }],
  });
  const index = object([{ canonicalId, number: "1", sha256: chunk.sha256, byteSize: chunk.byteSize }]);
  const pack = { sha256: hash(version + "pack"), byteSize: 300 };
  const scope = { collectionSlug, contentVersion, offlineAccessUntil,
    indexSHA256: index.sha256, packSHA256: pack.sha256, editions };
  const grantId = await db.run(async ctx => {
    const existing = await ctx.db.query("licenseRecords").withIndex("by_source_key", q => q.eq("sourceKey", sourceKey)).unique();
    const licenseId = existing?._id ?? await ctx.db.insert("licenseRecords", {
      sourceKey, sourceName: "Synthetic license", sourceUrl: "https://publisher.example.test",
      terms: {
        kind: "verified", licenseName: "Synthetic terms", licenseUrl: "https://publisher.example.test/terms",
        permitsDisplay: true, permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: now,
      },
      createdAt: now, updatedAt: now,
    });
    return ctx.db.insert("contentReleaseGrants", { licenseId, scope });
  });
  const releaseId = await db.mutation(internal.contentReleases.stage, { release: {
    collectionSlug, collectionName: "Synthetic collection", contentVersion, minAppVersion: "0.1.0",
    generatedAt: now, offlineAccessUntil, pack, index: { sha256: index.sha256, byteSize: index.byteSize, count: 1 },
    editions, licenseSourceKey: sourceKey, grantId,
  } });
  await db.mutation(internal.contentReleases.activate, { releaseId, expectedActiveVersion: previousVersion });
  const manifest = new Map([
    [origin + "/index-" + index.sha256 + ".json", index.text],
    [origin + "/chunk-" + chunk.sha256 + ".json", chunk.text],
  ]);
  const fetchAsset = vi.fn(async (input: RequestInfo | URL) => {
    const text = manifest.get(String(input));
    if (text === undefined) return new Response("not available", { status: 404 });
    return new Response(text);
  });
  vi.stubGlobal("fetch", fetchAsset);
  const target = { collectionSlug, contentVersion, canonicalId };
  const register = async () => {
    const id = await db.action(internal.v2Translations.registerPassage, target);
    const row = await db.run(ctx => ctx.db.get("v2TranslationSources", id));
    if (!row) throw new Error("Missing passage receipt");
    return row;
  };
  return { ...target, target, register, releaseId, fetchAsset };
}

const resolve = (db: Deployment, contentVersion: string, locale = "ru") =>
  db.query(api.v2Translations.resolve, { collectionSlug, contentVersion, canonicalIds: [canonicalId], locale });

beforeEach(() => {
  vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
  vi.stubEnv("HADITHLY_CONTENT_DELIVERY_ENABLED", "true");
});
afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

test("binds lookup to an authorized original, shares the exact approved translation, and prefers a later publisher", async () => {
  vi.useFakeTimers();
  const db = deployment();
  const first = await releaseFixture(db, "v1", "نص أصلي للتجربة");
  expect(await resolve(db, first.contentVersion)).toMatchObject([{ outcome: { state: "unavailable" } }]);
  expect(first.fetchAsset).not.toHaveBeenCalled();
  const source = await first.register();
  expect(source.originalRevision).toBe(hash("نص أصلي للتجربة"));
  expect(await first.register()).toEqual(source);
  expect(await resolve(db, first.contentVersion)).toMatchObject([{ outcome: { state: "missing" } }]);

  const content = "Синтетический перевод.";
  const grantId = await db.mutation(internal.v2Translations.recordSharingGrant, {
    ...first.target, approvalReceipt: receipt, expiresAt: Date.now() + 90_000,
    scope: { originalKey: source.originalKey, locale: "ru", kind: "gemini_ai", contentSHA256: hash(content) },
  });
  await expect(db.mutation(internal.v2Translations.publishApproved, {
    ...first.target, grantId, expectedRevision: null, content: "Different text",
  })).rejects.toThrow("V2_TRANSLATION_SHARING_GRANT_MISMATCH");
  const revision = await db.mutation(internal.v2Translations.publishApproved, {
    ...first.target, grantId, expectedRevision: null, content,
  });
  expect(await db.mutation(internal.v2Translations.publishApproved, {
    ...first.target, grantId, expectedRevision: null, content,
  })).toBe(revision);

  const reader = db.withIdentity({ subject: "reader-two", tokenIdentifier: "fixture:reader-two" });
  expect(await reader.query(api.v2Translations.resolve, {
    collectionSlug, contentVersion: first.contentVersion, canonicalIds: [canonicalId, otherCanonicalId], locale: "ru",
  })).toEqual([
    { canonicalId, outcome: { state: "shared", translation: {
      revisionId: revision, originalRevision: source.originalRevision, locale: "ru", kind: "gemini_ai",
      content, validUntil: Date.now() + 90_000,
    } } },
    { canonicalId: otherCanonicalId, outcome: { state: "unavailable" } },
  ]);
  expect(await resolve(db, first.contentVersion, "ru-RU")).toMatchObject([{ outcome: { state: "missing" } }]);
  expect(first.fetchAsset).toHaveBeenCalledTimes(4);
  expect(await db.run(ctx => ctx.db.query("aiSpendReservations").take(1))).toEqual([]);

  const second = await releaseFixture(db, "v2", "نص أصلي للتجربة", true, first.contentVersion);
  expect((await second.register()).originalKey).toBe(source.originalKey);
  expect(await resolve(db, second.contentVersion)).toMatchObject([{ outcome: { state: "publisher" } }]);
  expect(await resolve(db, first.contentVersion)).toMatchObject([{ outcome: { state: "unavailable" } }]);
  await expect(db.mutation(internal.v2Translations.publishApproved, {
    ...second.target, grantId, expectedRevision: null, content,
  })).rejects.toThrow("V2_TRANSLATION_SHARING_GRANT_MISMATCH");

  const changed = await releaseFixture(db, "v3", "نص مراجع للتجربة", false, second.contentVersion);
  expect((await changed.register()).originalKey).not.toBe(source.originalKey);
  expect(await resolve(db, changed.contentVersion)).toMatchObject([{ outcome: { state: "missing" } }]);
  await db.mutation(internal.contentReleases.activate, { releaseId: first.releaseId, expectedActiveVersion: changed.contentVersion });
  await db.mutation(internal.v2Translations.revokeSharing, { grantId });
  expect(await resolve(db, first.contentVersion)).toMatchObject([{ outcome: { state: "missing" } }]);
});

test("rejects wrong bytes and fails closed when a release changes between verification and registration", async () => {
  vi.useFakeTimers();
  const db = deployment();
  const first = await releaseFixture(db, "v1", "نص أصلي");
  first.fetchAsset.mockImplementationOnce(async () => new Response("[]"));
  await expect(first.register()).rejects.toThrow("V2_TRANSLATION_SOURCE_MISMATCH");
  const fetchChunk = first.fetchAsset.getMockImplementation();
  if (!fetchChunk) throw new Error("Missing asset fixture");
  first.fetchAsset.mockImplementation(async input => {
    if (String(input).includes("/chunk-")) {
      await db.mutation(internal.contentReleases.withdraw, { releaseId: first.releaseId });
    }
    return fetchChunk(input);
  });
  await expect(first.register()).rejects.toThrow("V2_TRANSLATION_RELEASE_UNAVAILABLE");
  expect(await db.run(ctx => ctx.db.query("v2TranslationSources").take(1))).toEqual([]);
});

test("an approved correction wins by compare-and-swap and expiry cannot restore the prior revision", async () => {
  vi.useFakeTimers();
  const db = deployment();
  const first = await releaseFixture(db, "v1", "نص أصلي");
  const source = await first.register();
  async function approval(content: string, kind: "gemini_ai" | "community", duration: number) {
    return db.mutation(internal.v2Translations.recordSharingGrant, {
      ...first.target, approvalReceipt: receipt, expiresAt: Date.now() + duration,
      scope: { originalKey: source.originalKey, locale: "ru", kind, contentSHA256: hash(content) },
    });
  }
  const firstText = "Initial synthetic translation.";
  const initial = await approval(firstText, "gemini_ai", 90_000);
  const previous = await db.mutation(internal.v2Translations.publishApproved, {
    ...first.target, grantId: initial, expectedRevision: null, content: firstText,
  });
  const content = "Approved synthetic correction.";
  const correction = await approval(content, "community", 45_000);
  await expect(db.mutation(internal.v2Translations.publishApproved, {
    ...first.target, grantId: correction, expectedRevision: null, content,
  })).rejects.toThrow("V2_TRANSLATION_REVISION_CHANGED");
  await db.mutation(internal.v2Translations.publishApproved, {
    ...first.target, grantId: correction, expectedRevision: previous, content,
  });
  expect(await resolve(db, first.contentVersion)).toMatchObject([{
    outcome: { state: "shared", translation: { content, kind: "community" } },
  }]);
  await expect(db.mutation(internal.v2Translations.publishApproved, {
    ...first.target, grantId: initial, expectedRevision: null, content: firstText,
  })).rejects.toThrow("V2_TRANSLATION_ALREADY_SUPERSEDED");
  vi.setSystemTime(Date.now() + 45_000);
  expect(await resolve(db, first.contentVersion)).toMatchObject([{ outcome: { state: "missing" } }]);
});

test("requires a separate processing grant and rejects an original fetched after revocation", async () => {
  vi.useFakeTimers();
  const db = deployment();
  const arabic = "نص أصلي للتجربة";
  const first = await releaseFixture(db, "v1", arabic);
  const source = await first.register();
  const target = { ...first.target, locale: "ru" };
  expect(await db.query(internal.v2Translations.getProcessingContext, target)).toBeNull();

  await expect(db.mutation(internal.v2Translations.recordProcessingGrant, {
    ...target, locale: "ar", termsReceipt: receipt, expiresAt: Date.now() + 60_000,
  })).rejects.toThrow("INVALID_V2_TRANSLATION_PROCESSING_GRANT");
  const grantId = await db.mutation(internal.v2Translations.recordProcessingGrant, {
    ...target, termsReceipt: receipt, expiresAt: Date.now() + 60_000,
  });
  expect(await db.query(internal.v2Translations.getProcessingContext, target)).toEqual({
    grantId, originalKey: source.originalKey, originalRevision: source.originalRevision,
  });
  await expect(db.action(internal.v2Translations.readSourceForProcessing, {
    ...target, locale: "ru-RU", grantId,
  })).rejects.toThrow("V2_TRANSLATION_PROCESSING_UNAVAILABLE");
  expect(first.fetchAsset).toHaveBeenCalledTimes(2);
  expect(await db.action(internal.v2Translations.readSourceForProcessing, { ...target, grantId })).toBe(arabic);
  expect(await resolve(db, first.contentVersion)).toMatchObject([{ outcome: { state: "missing" } }]);

  const fetchAsset = first.fetchAsset.getMockImplementation();
  if (!fetchAsset) throw new Error("Missing asset fixture");
  first.fetchAsset.mockImplementation(async input => {
    if (String(input).includes("/chunk-")) {
      await db.mutation(internal.v2Translations.revokeProcessingGrant, { grantId });
    }
    return fetchAsset(input);
  });
  await expect(db.action(internal.v2Translations.readSourceForProcessing, {
    ...target, grantId,
  })).rejects.toThrow("V2_TRANSLATION_PROCESSING_UNAVAILABLE");
  expect(await db.query(internal.v2Translations.getProcessingContext, target)).toBeNull();
  expect(first.fetchAsset).toHaveBeenCalledTimes(6);

  const next = await releaseFixture(db, "v2", arabic, false, first.contentVersion);
  expect((await next.register()).originalKey).toBe(source.originalKey);
  expect(await db.query(internal.v2Translations.getProcessingContext, { ...next.target, locale: "ru" })).toBeNull();
  expect(await db.run(ctx => ctx.db.query("aiSpendReservations").take(1))).toEqual([]);
});
