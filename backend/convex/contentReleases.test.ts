/// <reference types="vite/client" />

import { createHash } from "node:crypto";
import { convexTest } from "convex-test";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";

const deployment = () => convexTest(schema, import.meta.glob("./**/*.ts"));
type Deployment = ReturnType<typeof deployment>;
const operator = internal.contentReleases;
const delivery = api.contentReleases;
const origin = "https://content.example.test";
const hash = (digit: string) => digit.repeat(64);

async function fixture(db: Deployment, collectionSlug: string, revision: "a" | "b" = "a", expired = false) {
  const editions = [
    { locale: "ar", edition: "example-ar", version: "1.0.0", snapshotSHA256: hash(revision), count: 3581 },
    { locale: "en", edition: "example-en", version: "1.0.0", snapshotSHA256: hash("e"), count: 2326 },
  ];
  const pack = { sha256: hash("1"), byteSize: 44_221_112 };
  const index = { sha256: hash(revision), byteSize: 1_036_868, count: 3581 };
  const now = Date.now();
  const generatedAt = expired ? now - 10_000 : now;
  const offlineAccessUntil = expired ? now - 1 : now + 60_000;
  const contentVersion = `od2:${hash(revision)}`;
  const licenseSourceKey = `example:${collectionSlug}`;
  const grantScope = { collectionSlug, contentVersion, offlineAccessUntil,
    indexSHA256: index.sha256, packSHA256: pack.sha256, editions };
  const grantId = await db.run(async ctx => {
    const found = await ctx.db.query("licenseRecords").withIndex("by_source_key", q =>
      q.eq("sourceKey", licenseSourceKey),
    ).unique();
    const licenseId = found?._id ?? await ctx.db.insert("licenseRecords", {
      sourceKey: licenseSourceKey, sourceName: "Example source",
      sourceUrl: "https://publisher.example.test",
      terms: {
        kind: "verified", licenseName: "Example verified grant", licenseUrl: "https://publisher.example.test/terms",
        permitsDisplay: true, permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: now,
      },
      createdAt: now, updatedAt: now,
    });
    return await ctx.db.insert("contentReleaseGrants", { licenseId, scope: grantScope });
  });
  return {
    collectionSlug, collectionName: `Catalog ${collectionSlug}`, contentVersion,
    generatedAt, offlineAccessUntil, minAppVersion: "0.1.0", pack, index, editions, licenseSourceKey, grantId,
  };
}

beforeEach(() => {
  vi.stubEnv("HADITHLY_CONTENT_DELIVERY_ENABLED", "true");
});

afterEach(() => {
  vi.unstubAllEnvs();
  vi.useRealTimers();
});

describe("versioned content releases", () => {
  test("stages immutable receipts and discovers two authorized collections", async () => {
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    const db = deployment();
    const item = await fixture(db, "curated-a");
    const id = await db.mutation(operator.stage, { release: item });
    expect(await db.mutation(operator.stage, { release: item })).toBe(id);
    await expect(db.mutation(operator.stage, { release: { ...item, collectionName: "changed" } }))
      .rejects.toThrow("IMMUTABLE_CONTENT_RELEASE");
    expect(await db.query(delivery.getPublishedManifest, { collectionSlug: item.collectionSlug })).toBeNull();
    const other = await fixture(db, "curated-b");
    const otherId = await db.mutation(operator.stage, { release: other });
    await db.mutation(operator.activate, { releaseId: otherId, expectedActiveVersion: null });
    await db.mutation(operator.activate, { releaseId: id, expectedActiveVersion: null });
    const catalog = await db.query(delivery.listPublishedCatalog, {});
    expect(catalog.items.map(entry => entry.collectionSlug)).toEqual(["curated-a", "curated-b"]);
    expect(catalog.next).toBeNull();
    const manifest = await db.query(delivery.getPublishedManifest, { collectionSlug: item.collectionSlug });
    expect(manifest?.index).toMatchObject({ count: 3581, downloadUrl: `${origin}/index-${item.index.sha256}.json` });
    expect(manifest?.editions).toEqual(item.editions);
    expect(manifest?.offlineAccessUntil).toBe(item.offlineAccessUntil);
    vi.stubEnv("HADITHLY_CONTENT_DELIVERY_ENABLED", "");
    expect(await db.query(operator.getManifest, { collectionSlug: item.collectionSlug })).toEqual(manifest);
    expect(await db.query(operator.listCatalog, {})).toEqual(catalog);
    expect(await db.query(delivery.getPublishedManifest, { collectionSlug: item.collectionSlug })).toBeNull();
    expect(await db.query(delivery.listPublishedCatalog, {})).toEqual({ items: [], next: null });
    expect(await db.query(delivery.getInstalledAccess, {
      collectionSlug: item.collectionSlug, contentVersion: item.contentVersion,
    })).toBeNull();
  });

  test("activates corrections by compare-and-swap, rolls back and permanently withdraws a version", async () => {
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    const db = deployment();
    const original = await fixture(db, "curated-a");
    const corrected = await fixture(db, "curated-a", "b");
    const firstId = await db.mutation(operator.stage, { release: original });
    const secondId = await db.mutation(operator.stage, { release: corrected });
    await db.mutation(operator.activate, { releaseId: firstId, expectedActiveVersion: null });
    await expect(db.mutation(operator.activate, { releaseId: secondId, expectedActiveVersion: null }))
      .rejects.toThrow("CONTENT_POINTER_CHANGED");
    await db.mutation(operator.activate, { releaseId: secondId, expectedActiveVersion: original.contentVersion });
    await db.mutation(operator.activate, { releaseId: secondId, expectedActiveVersion: original.contentVersion });
    expect((await db.query(delivery.getPublishedManifest, { collectionSlug: original.collectionSlug }))?.contentVersion)
      .toBe(corrected.contentVersion);
    await db.mutation(operator.activate, { releaseId: firstId, expectedActiveVersion: corrected.contentVersion });
    await db.mutation(operator.withdraw, { releaseId: secondId });
    expect(await db.query(delivery.getInstalledAccess, {
      collectionSlug: corrected.collectionSlug, contentVersion: corrected.contentVersion,
    })).toBeNull();
    expect((await db.query(delivery.getPublishedManifest, { collectionSlug: original.collectionSlug }))?.contentVersion)
      .toBe(original.contentVersion);
    await expect(db.mutation(operator.activate, { releaseId: secondId, expectedActiveVersion: original.contentVersion }))
      .rejects.toThrow("CONTENT_RELEASE_UNAVAILABLE");
    await db.mutation(operator.withdraw, { releaseId: firstId });
    expect(await db.query(delivery.getPublishedManifest, { collectionSlug: original.collectionSlug })).toBeNull();
    expect(await db.query(delivery.listPublishedCatalog, {})).toEqual({ items: [], next: null });
  });

  test("binds eligibility to exact editions and immutable bytes and rechecks it on reads", async () => {
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    const db = deployment();
    const release = await fixture(db, "curated-a");
    const changedPack = { ...release, pack: { ...release.pack, sha256: hash("2") } };
    await expect(db.mutation(operator.stage, { release: changedPack })).rejects.toThrow("CONTENT_RELEASE_GRANT_MISMATCH");
    await expect(db.mutation(operator.stage, { release: { ...release, offlineAccessUntil: release.offlineAccessUntil + 60_000 } }))
      .rejects.toThrow("CONTENT_RELEASE_GRANT_MISMATCH");
    const changedEdition = { ...release.editions[1], snapshotSHA256: hash("4") };
    await expect(db.mutation(operator.stage, { release: { ...release, editions: [release.editions[0], changedEdition] } }))
      .rejects.toThrow("CONTENT_RELEASE_GRANT_MISMATCH");
    const id = await db.mutation(operator.stage, { release });
    await db.mutation(operator.activate, { releaseId: id, expectedActiveVersion: null });
    await db.run(async ctx => {
      const grant = await ctx.db.get("contentReleaseGrants", release.grantId);
      if (!grant) throw new Error("Fixture grant missing");
      await ctx.db.patch("licenseRecords", grant.licenseId, { terms: { kind: "unverified" } });
    });
    expect(await db.query(delivery.getPublishedManifest, { collectionSlug: release.collectionSlug })).toBeNull();
    expect(await db.query(delivery.listPublishedCatalog, {})).toEqual({ items: [], next: null });
  });

  test("requires a configured origin and refuses activation beyond the approved offline window", async () => {
    const db = deployment();
    const release = await fixture(db, "curated-a");
    const id = await db.mutation(operator.stage, { release });
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", "https://content.example.test/elsewhere");
    await expect(db.mutation(operator.activate, { releaseId: id, expectedActiveVersion: null }))
      .rejects.toThrow("CONTENT_RELEASE_UNAVAILABLE");
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    const past = await fixture(db, "curated-a", "b", true);
    const expired = await db.mutation(operator.stage, { release: past });
    await expect(db.mutation(operator.activate, { releaseId: expired, expectedActiveVersion: null }))
      .rejects.toThrow("CONTENT_RELEASE_UNAVAILABLE");
    expect(await db.query(delivery.listPublishedCatalog, {})).toEqual({ items: [], next: null });
  });

  test("automatically removes an expired active pointer", async () => {
    vi.useFakeTimers();
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    const db = deployment();
    const release = await fixture(db, "curated-a");
    const releaseId = await db.mutation(operator.stage, { release });
    await db.mutation(operator.activate, { releaseId, expectedActiveVersion: null });
    expect(await db.query(delivery.getPublishedManifest, { collectionSlug: release.collectionSlug })).not.toBeNull();
    await db.finishAllScheduledFunctions(() => vi.runAllTimers());
    expect(await db.query(delivery.getPublishedManifest, { collectionSlug: release.collectionSlug })).toBeNull();
    expect(await db.query(delivery.listPublishedCatalog, {})).toEqual({ items: [], next: null });
  });

  test("serves deployment-local Saved references from verified Convex storage", async () => {
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    const db = deployment();
    const release = await fixture(db, "curated-a");
    const payload = JSON.stringify({ indexSHA256: release.index.sha256, ids: ["a".repeat(32)] });
    const storageId = await db.run(ctx => ctx.storage.store(new Blob([payload], { type: "application/json" })));
    const sha256 = createHash("sha256").update(payload).digest("hex");
    const references = { storageId, sha256, byteSize: Buffer.byteLength(payload) };
    await expect(db.mutation(operator.stage, {
      release: { ...release, savedReferences: { ...references, sha256: hash("c") } },
    })).rejects.toThrow("CONTENT_SAVED_REFERENCE_MISMATCH");

    const releaseId = await db.mutation(operator.stage, { release: { ...release, savedReferences: references } });
    await db.mutation(operator.activate, { releaseId, expectedActiveVersion: null });
    const manifest = await db.query(delivery.getPublishedManifest, { collectionSlug: release.collectionSlug });
    expect(manifest?.savedReferences).toMatchObject({ sha256, byteSize: references.byteSize });
    expect(manifest?.savedReferences?.downloadUrl).toContain("/api/storage/");
    expect(manifest?.index.downloadUrl).toMatch(new RegExp(`^${origin}/`));
    expect(manifest?.savedReferences).not.toHaveProperty("storageId");
    expect((await db.query(delivery.listPublishedCatalog, {})).items[0]).not.toHaveProperty("savedReferences");

    await db.run(ctx => ctx.storage.delete(storageId));
    expect(await db.query(delivery.getPublishedManifest, { collectionSlug: release.collectionSlug })).toBeNull();
  });

  test("checks exact installed access separately from the active release", async () => {
    vi.useFakeTimers();
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    const db = deployment();
    const original = await fixture(db, "curated-a");
    const originalId = await db.mutation(operator.stage, { release: original });
    const originalAccess = { collectionSlug: original.collectionSlug, contentVersion: original.contentVersion };
    expect(await db.query(delivery.getInstalledAccess, originalAccess)).toBeNull();
    await db.mutation(operator.activate, { releaseId: originalId, expectedActiveVersion: null });

    vi.advanceTimersByTime(1_000);
    const corrected = await fixture(db, "curated-a", "b");
    const correctedId = await db.mutation(operator.stage, { release: corrected });
    await db.mutation(operator.activate, { releaseId: correctedId, expectedActiveVersion: original.contentVersion });
    const correctedAccess = { collectionSlug: corrected.collectionSlug, contentVersion: corrected.contentVersion };
    expect(await db.query(delivery.getInstalledAccess, originalAccess)).toEqual({
      indexSHA256: original.index.sha256, packSHA256: original.pack.sha256, offlineAccessUntil: original.offlineAccessUntil,
    });
    expect(await db.query(delivery.getInstalledAccess, {
      collectionSlug: "curated-b", contentVersion: original.contentVersion,
    })).toBeNull();

    await vi.advanceTimersByTimeAsync(original.offlineAccessUntil - Date.now());
    await db.finishInProgressScheduledFunctions();
    expect(await db.query(delivery.getInstalledAccess, originalAccess)).toBeNull();
    expect(await db.query(delivery.getInstalledAccess, correctedAccess)).not.toBeNull();
    expect((await db.query(delivery.getPublishedManifest, { collectionSlug: corrected.collectionSlug }))?.contentVersion)
      .toBe(corrected.contentVersion);

    await db.run(ctx => ctx.db.patch("contentReleaseGrants", corrected.grantId, { revokedAt: Date.now() }));
    expect(await db.query(delivery.getInstalledAccess, correctedAccess)).toBeNull();
    expect(await db.query(delivery.getPublishedManifest, { collectionSlug: corrected.collectionSlug })).toBeNull();
  });

  test("paginates published collections independently of their passage counts", async () => {
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    const db = deployment();
    for (let position = 1; position <= 17; position++) {
      const release = await fixture(db, `curated-${String(position).padStart(2, "0")}`);
      const id = await db.mutation(operator.stage, { release });
      await db.mutation(operator.activate, { releaseId: id, expectedActiveVersion: null });
    }
    const first = await db.query(delivery.listPublishedCatalog, {});
    expect(first.items).toHaveLength(16);
    expect(first.next).toBe("curated-16");
    const last = await db.query(delivery.listPublishedCatalog, { after: first.next! });
    expect(last.items.map(item => item.collectionSlug)).toEqual(["curated-17"]);
    expect(last.next).toBeNull();
  });
});

test("catalog continues after sixteen filtered entries with zero visible results", async () => {
  vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
  const db = deployment();
  for (let i = 1; i <= 19; i++) {
    const item = await fixture(db, `paged-${String(i).padStart(2, "0")}`);
    const releaseId = await db.mutation(operator.stage, { release: item });
    await db.mutation(operator.activate, { releaseId, expectedActiveVersion: null });
    if (i <= 16) {
      await db.run(async ctx => {
        const grant = await ctx.db.get("contentReleaseGrants", item.grantId);
        if (!grant) throw new Error("Fixture grant missing");
        await ctx.db.patch("licenseRecords", grant.licenseId, { terms: { kind: "unverified" } });
      });
    }
  }
  const first = await db.query(delivery.listPublishedCatalog, {});
  expect(first).toEqual({ items: [], next: "paged-16" });
  const second = await db.query(delivery.listPublishedCatalog, { after: first.next ?? undefined });
  expect(second.items.map(item => item.collectionSlug)).toEqual(["paged-17", "paged-18", "paged-19"]);
  expect(second.next).toBeNull();
});
