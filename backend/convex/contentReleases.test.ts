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

async function fixture(db: Deployment, collectionSlug: string, revision: "a" | "b" = "a", expired = false,
  audience?: string | string[]) {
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
  const licenseId = await db.run(async ctx => {
    const found = await ctx.db.query("licenseRecords").withIndex("by_source_key", q =>
      q.eq("sourceKey", licenseSourceKey),
    ).unique();
    return found?._id ?? await ctx.db.insert("licenseRecords", {
      sourceKey: licenseSourceKey, sourceName: "Example source",
      sourceUrl: "https://publisher.example.test",
      terms: {
        kind: "verified", licenseName: "Example verified grant", licenseUrl: "https://publisher.example.test/terms",
        permitsDisplay: true, permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: now,
      },
      createdAt: now, updatedAt: now,
    });
  });
  const grantId = audience
    ? await db.mutation(operator.issueProtectedGrant, {
      licenseId, scope: { ...grantScope, audience: typeof audience === "string"
        ? { kind: "account", tokenIdentifier: audience } : { kind: "accounts", tokenIdentifiers: audience } },
    })
    : await db.run(ctx => ctx.db.insert("contentReleaseGrants", { licenseId, scope: grantScope }));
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
    const pointer = () => db.run(ctx => ctx.db.query("contentReleasePointers")
      .withIndex("by_collection", q => q.eq("collectionSlug", release.collectionSlug)).unique());
    expect(await pointer()).toMatchObject({ active: true, releaseId });
    expect(await db.run(ctx => ctx.db.get("contentReleases", releaseId))).not.toHaveProperty("expiredAt");
    await db.finishAllScheduledFunctions(() => vi.runAllTimers());
    expect(await db.query(delivery.getPublishedManifest, { collectionSlug: release.collectionSlug })).toBeNull();
    expect(await db.query(delivery.listPublishedCatalog, {})).toEqual({ items: [], next: null });
    const expiredPointer = await pointer();
    expect(expiredPointer).toMatchObject({ collectionSlug: release.collectionSlug, active: false });
    expect(expiredPointer).not.toHaveProperty("releaseId");
    const expiredRelease = await db.run(ctx => ctx.db.get("contentReleases", releaseId));
    expect(expiredRelease).toMatchObject({ _id: releaseId, contentVersion: release.contentVersion });
    expect(expiredRelease?.expiredAt).toBeGreaterThanOrEqual(release.offlineAccessUntil);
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

  test("keeps one immutable release scoped to exact QA subjects through updates and rollback", async () => {
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    vi.stubEnv("HADITHLY_PROTECTED_CONTENT_ORIGIN", "https://controlled.example.test");
    vi.stubEnv("HADITHLY_PROTECTED_CONTENT_ENABLED", "true");
    const db = deployment();
    const issuer = "https://issuer.example.test";
    const members = ["owner", "qa-reader", "qa-reviewer"].map(subject => ({
      subject, tokenIdentifier: `${issuer}|${subject}`,
    }));
    const unauthorized = db.withIdentity({ subject: members[0].subject, tokenIdentifier: "https://other.example.test|owner" });
    const accounts = members.map(member => member.tokenIdentifier);
    await expect(fixture(db, "bad-cohort", "a", false, [accounts[0], accounts[0]]))
      .rejects.toThrow("INVALID_PROTECTED_CONTENT_GRANT");
    const original = await fixture(db, "protected-cohort", "a", false, accounts);
    const correction = await fixture(db, "protected-cohort", "b", false, accounts[0]);
    const first = await db.mutation(operator.stage, { release: original });
    const second = await db.mutation(operator.stage, { release: correction });
    const scope = { collectionSlug: original.collectionSlug, accountRestricted: true };
    const oldAccess = { ...scope, contentVersion: original.contentVersion };
    const catalog = { accountRestricted: true };
    const activate = (releaseId: typeof first, expectedActiveVersion: string | null) =>
      db.mutation(operator.activate, { releaseId, expectedActiveVersion });
    const selectedByOrigin = (tokenIdentifier: string) => db.query(operator.authorizeProtectedArtifactVersion, {
      collectionSlug: original.collectionSlug,
      contentVersions: [original.contentVersion, correction.contentVersion], tokenIdentifier,
    });
    const readbacks = () => db.run(ctx => ctx.db.query("contentReleaseAccountPointers").take(members.length + 1));
    await activate(first, null);
    for (const member of members) {
      const client = db.withIdentity(member);
      expect(await client.query(delivery.getPublishedManifest, scope)).toMatchObject({
        contentVersion: original.contentVersion, restrictedToAccount: true, protectedAccountSubject: member.subject,
      });
      expect((await client.query(delivery.listPublishedCatalog, catalog)).items).toMatchObject([
        { collectionSlug: scope.collectionSlug, protectedAccountSubject: member.subject },
      ]);
      expect(await selectedByOrigin(member.tokenIdentifier)).toBe(original.contentVersion);
    }
    expect(await readbacks()).toHaveLength(3);
    for (const client of [db, unauthorized]) {
      expect(await client.query(delivery.listPublishedCatalog, catalog)).toEqual({ items: [], next: null });
      expect(await client.query(delivery.getPublishedManifest, scope)).toBeNull();
      expect(await client.query(delivery.getInstalledAccess, oldAccess)).toBeNull();
    }
    await activate(second, original.contentVersion);
    const removed = db.withIdentity(members[1]);
    expect(await readbacks()).toHaveLength(0);
    expect(await removed.query(delivery.listPublishedCatalog, catalog)).toEqual({ items: [], next: null });
    expect(await removed.query(delivery.getPublishedManifest, scope)).toBeNull();
    expect(await removed.query(delivery.getInstalledAccess, oldAccess)).not.toBeNull();
    expect(await selectedByOrigin(accounts[1])).toBeNull();
    await activate(first, correction.contentVersion);
    expect(await selectedByOrigin(accounts[1])).toBe(original.contentVersion);
    await db.mutation(operator.withdraw, { releaseId: first });
    expect(await readbacks()).toHaveLength(0);
    expect(await removed.query(delivery.getInstalledAccess, oldAccess)).toBeNull();
  });

  test("renews an expired protected release without changing its audience, bytes, or Saved references", async () => {
    vi.useFakeTimers();
    vi.stubEnv("HADITHLY_PROTECTED_CONTENT_ORIGIN", "https://controlled.example.test");
    vi.stubEnv("HADITHLY_PROTECTED_CONTENT_ENABLED", "true");
    vi.stubEnv("CONVEX_SITE_URL", "https://qa.convex.site");
    const db = deployment();
    const issuer = "https://issuer.example.test";
    const members = ["owner", "reader"].map(subject => ({ subject, tokenIdentifier: `${issuer}|${subject}` }));
    const release = await fixture(db, "protected-replay", "a", false, members.map(member => member.tokenIdentifier));
    const originalGrant = await db.run(ctx => ctx.db.get("contentReleaseGrants", release.grantId));
    if (!originalGrant || "kind" in originalGrant.scope) throw new Error("Missing protected release grant");
    const unattachedGrantId = await db.mutation(operator.issueProtectedGrant, {
      licenseId: originalGrant.licenseId, scope: originalGrant.scope,
    });
    const saved = JSON.stringify({ indexSHA256: release.index.sha256, ids: ["kept-anchor"] });
    const savedReferences = {
      storageId: await db.run(ctx => ctx.storage.store(new Blob([saved], { type: "application/json" }))),
      sha256: createHash("sha256").update(saved).digest("hex"),
      byteSize: new TextEncoder().encode(saved).byteLength,
    };
    const releaseId = await db.mutation(operator.stage, { release: { ...release, savedReferences } });
    const args = { collectionSlug: release.collectionSlug, accountRestricted: true };
    const access = { ...args, contentVersion: release.contentVersion };
    const reader = db.withIdentity(members[0]);
    const outsider = db.withIdentity({ subject: members[0].subject, tokenIdentifier: "https://other.example.test|owner" });
    await db.mutation(operator.activate, { releaseId, expectedActiveVersion: null });
    const oldManifest = await reader.query(delivery.getPublishedManifest, args);
    expect(oldManifest?.savedReferences?.sha256).toBe(savedReferences.sha256);
    const renewal = {
      releaseId, expectedGrantId: release.grantId, offlineAccessUntil: release.offlineAccessUntil + 30_000,
    };
    await expect(db.mutation(operator.renewExpiredProtectedGrant, renewal))
      .rejects.toThrow("PROTECTED_CONTENT_GRANT_NOT_RENEWABLE");

    // Reopen before the old expiry job has removed the pointer.
    vi.setSystemTime(release.offlineAccessUntil);
    const nextGrant = await db.mutation(operator.renewExpiredProtectedGrant, renewal);
    expect(nextGrant).not.toBe(release.grantId);
    expect(await db.mutation(operator.renewExpiredProtectedGrant, renewal)).toBe(nextGrant);
    await expect(db.mutation(operator.renewExpiredProtectedGrant, {
      ...renewal, expectedGrantId: unattachedGrantId,
    })).rejects.toThrow("PROTECTED_CONTENT_GRANT_CHANGED");
    await expect(db.mutation(operator.renewExpiredProtectedGrant, {
      ...renewal, offlineAccessUntil: renewal.offlineAccessUntil + 1,
    })).rejects.toThrow("PROTECTED_CONTENT_GRANT_CHANGED");
    expect(await db.query(delivery.getPublishedManifest, args)).toBeNull();
    expect(await reader.query(delivery.getPublishedManifest, args)).toBeNull();
    expect(await reader.query(delivery.getInstalledAccess, access)).toBeNull();
    expect(await db.run(ctx => ctx.db.query("contentReleaseAccountPointers").take(3))).toHaveLength(0);

    const activation = { releaseId, expectedActiveVersion: null };
    await expect(db.mutation(operator.activate, activation)).rejects.toThrow("PROTECTED_CONTENT_GRANT_CHANGED");
    await expect(db.mutation(operator.activate, { ...activation, expectedGrantId: release.grantId }))
      .rejects.toThrow("PROTECTED_CONTENT_GRANT_CHANGED");
    await db.mutation(operator.activate, { ...activation, expectedGrantId: nextGrant });
    await db.mutation(operator.expireActive, { releaseId });
    const renewedManifest = await reader.query(delivery.getPublishedManifest, args);
    expect(renewedManifest).toEqual({ ...oldManifest, offlineAccessUntil: renewal.offlineAccessUntil });
    expect(await db.withIdentity(members[1]).query(delivery.getInstalledAccess, access)).toEqual({
      indexSHA256: release.index.sha256, packSHA256: release.pack.sha256, offlineAccessUntil: renewal.offlineAccessUntil,
    });
    for (const client of [db, outsider]) {
      expect(await client.query(delivery.getPublishedManifest, args)).toBeNull();
      expect((await client.query(delivery.listPublishedCatalog, { accountRestricted: true })).items).toHaveLength(0);
    }

    await vi.advanceTimersByTimeAsync(30_000);
    await db.finishInProgressScheduledFunctions();
    expect(await reader.query(delivery.getInstalledAccess, access)).toBeNull();
    expect(await db.run(ctx => ctx.db.query("contentReleaseAccountPointers").take(3))).toHaveLength(0);
  });

  test("rejects renewals for public, withdrawn, revoked, or differently scoped releases", async () => {
    vi.useFakeTimers();
    const db = deployment();
    const audience = "https://issuer.example.test|owner";
    const publicRelease = await fixture(db, "public-replay");
    const withdrawn = await fixture(db, "withdrawn-replay", "a", false, audience);
    const revoked = await fixture(db, "revoked-replay", "a", false, audience);
    const other = await fixture(db, "other-replay", "a", false, audience);
    const entries = await Promise.all([publicRelease, withdrawn, revoked, other].map(async release => ({
      release, releaseId: await db.mutation(operator.stage, { release }),
    })));
    await db.mutation(operator.withdraw, { releaseId: entries[1].releaseId });
    await db.run(ctx => ctx.db.patch("contentReleaseGrants", revoked.grantId, { revokedAt: Date.now() }));
    vi.setSystemTime(other.offlineAccessUntil);
    const offlineAccessUntil = Date.now() + 60_000;
    for (const [position, entry] of entries.entries()) {
      const expectedGrantId = position === 3 ? withdrawn.grantId : entry.release.grantId;
      await expect(db.mutation(operator.renewExpiredProtectedGrant, {
        releaseId: entry.releaseId, expectedGrantId, offlineAccessUntil,
      })).rejects.toThrow("PROTECTED_CONTENT_GRANT_NOT_RENEWABLE");
    }
    await expect(db.mutation(operator.renewExpiredProtectedGrant, {
      releaseId: entries[3].releaseId, expectedGrantId: other.grantId, offlineAccessUntil: Date.now() + 86_400_001,
    })).rejects.toThrow("INVALID_PROTECTED_CONTENT_RENEWAL");
  });

  test("rejects an oversized cohort imported with its release", async () => {
    vi.stubEnv("HADITHLY_PROTECTED_CONTENT_ORIGIN", "https://controlled.example.test");
    vi.stubEnv("HADITHLY_PROTECTED_CONTENT_ENABLED", "true");
    const db = deployment();
    const release = await fixture(db, "imported-cohort", "a", false, "https://issuer.example.test|owner");
    await db.run(async ctx => {
      const grant = await ctx.db.get("contentReleaseGrants", release.grantId);
      if (!grant || "kind" in grant.scope) throw new Error("Fixture grant missing");
      await ctx.db.patch("contentReleaseGrants", grant._id, {
        scope: { ...grant.scope, audience: {
          kind: "accounts",
          tokenIdentifiers: Array.from({ length: 17 }, (_, index) => `https://issuer.example.test|member-${index}`),
        } },
      });
    });
    await expect(db.mutation(operator.stage, { release })).rejects.toThrow("CONTENT_RELEASE_GRANT_MISMATCH");
    const imported = await db.run(ctx => ctx.db.insert("contentReleases", release));
    await expect(db.mutation(operator.activate, { releaseId: imported, expectedActiveVersion: null }))
      .rejects.toThrow("CONTENT_RELEASE_UNAVAILABLE");
    expect(await db.run(ctx => ctx.db.query("contentReleaseAccountPointers").first())).toBeNull();
  });

  test("restricts catalog, manifests, installed receipts, and live artifacts to a verified account", async () => {
    vi.stubEnv("HADITHLY_PUBLISHED_CONTENT_ORIGIN", origin);
    vi.stubEnv("HADITHLY_PROTECTED_CONTENT_ORIGIN", "https://controlled.example.test");
    vi.stubEnv("HADITHLY_PROTECTED_CONTENT_ENABLED", "true");
    vi.stubEnv("CONVEX_SITE_URL", "https://test-123.eu-west-1.convex.site");
    const db = deployment();
    const account = "https://issuer.example.test|reader";
    const owner = db.withIdentity({ tokenIdentifier: account });
    const wrong = db.withIdentity({ tokenIdentifier: "https://issuer.example.test|wrong" });
    const original = await fixture(db, "restricted", "a", false, account);
    const correction = await fixture(db, "restricted", "b", false, account);
    const map = JSON.stringify({ indexSHA256: original.index.sha256, ids: ["fixture-id"] });
    const storageId = await db.run(ctx => ctx.storage.store(new Blob([map], { type: "application/json" })));
    const savedReferences = { storageId, sha256: createHash("sha256").update(map).digest("hex"),
      byteSize: new TextEncoder().encode(map).length };
    const first = await db.mutation(operator.stage, { release: { ...original, savedReferences } });
    const next = await db.mutation(operator.stage, { release: correction });
    const selection = { collectionSlug: original.collectionSlug, accountRestricted: true };
    const receipt = { ...selection, contentVersion: original.contentVersion };
    expect(await owner.query(delivery.getPublishedManifest, selection)).toBeNull();
    await db.mutation(operator.activate, { releaseId: first, expectedActiveVersion: null });
    for (const reader of [db, wrong]) {
      expect(await reader.query(delivery.getPublishedManifest, selection)).toBeNull();
      expect(await reader.query(delivery.getInstalledAccess, receipt)).toBeNull();
      expect(await reader.query(delivery.listPublishedCatalog, { accountRestricted: true })).toEqual({
        items: [], next: null,
      });
    }
    expect(await owner.query(delivery.getPublishedManifest, { collectionSlug: original.collectionSlug })).toBeNull();
    expect(await owner.query(delivery.listPublishedCatalog, {})).toEqual({ items: [], next: null });
    const manifest = await owner.query(delivery.getPublishedManifest, selection);
    expect(manifest).toMatchObject({
      contentVersion: original.contentVersion, restrictedToAccount: true,
      downloadUrl: `https://controlled.example.test/pack-${original.pack.sha256}.json`,
    });
    const savedURL = new URL(manifest!.savedReferences!.downloadUrl);
    expect(savedURL.origin).toBe("https://test-123.eu-west-1.convex.site");
    expect(savedURL.pathname).toBe("/content/v2/saved");
    const savedPath = savedURL.pathname + savedURL.search;
    expect((await db.fetch(savedPath)).status).toBe(404);
    expect((await wrong.fetch(savedPath)).status).toBe(404);
    const ownerResponse = await owner.fetch(savedPath);
    expect(ownerResponse.status).toBe(200);
    expect(ownerResponse.headers.get("Cache-Control")).toBe("no-store");
    expect(await ownerResponse.text()).toBe(map);
    expect((await owner.query(delivery.listPublishedCatalog, { accountRestricted: true })).items).toHaveLength(1);
    expect(await owner.query(delivery.getInstalledAccess, receipt)).not.toBeNull();
    const verify = (tokenIdentifier: string, contentVersion = original.contentVersion) =>
      db.query(operator.authorizeProtectedArtifact, { collectionSlug: original.collectionSlug, contentVersion, tokenIdentifier });
    const edgeRequest = (reader: Pick<Deployment, "fetch">) => reader.fetch("/content/v2/access", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ collectionSlug: original.collectionSlug, contentVersion: original.contentVersion }),
    });
    expect((await edgeRequest(db)).status).toBe(404);
    expect((await edgeRequest(wrong)).status).toBe(404);
    expect((await edgeRequest(owner)).status).toBe(204);
    const edgeVersion = async (contentVersions: string[]) => owner.fetch("/content/v2/access", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ collectionSlug: original.collectionSlug, contentVersions }),
    });
    expect((await edgeVersion([original.contentVersion, correction.contentVersion])).headers
      .get("X-Hadithly-Content-Version")).toBe(original.contentVersion);
    expect(await verify(account)).toBe(true);
    expect(await verify("different")).toBe(false);
    await db.mutation(operator.activate, { releaseId: next, expectedActiveVersion: original.contentVersion });
    expect((await edgeVersion([original.contentVersion])).status).toBe(404);
    expect((await edgeVersion([original.contentVersion, correction.contentVersion])).headers
      .get("X-Hadithly-Content-Version")).toBe(correction.contentVersion);
    expect(await verify(account)).toBe(false);
    expect(await verify(account, correction.contentVersion)).toBe(true);
    expect(await owner.query(delivery.getInstalledAccess, receipt)).not.toBeNull();
    await db.mutation(operator.activate, { releaseId: first, expectedActiveVersion: correction.contentVersion });
    expect(await verify(account)).toBe(true);
    await db.mutation(operator.withdraw, { releaseId: first });
    expect((await edgeVersion([original.contentVersion, correction.contentVersion])).status).toBe(404);
    expect(await verify(account)).toBe(false);
    expect((await owner.fetch(savedPath)).status).toBe(404);
    expect(await owner.query(delivery.getInstalledAccess, receipt)).toBeNull();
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
