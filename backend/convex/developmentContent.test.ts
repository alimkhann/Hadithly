/// <reference types="vite/client" />

import { convexTest } from "convex-test";
import { describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";
import { developmentContentManifest } from "./lib/developmentContent";
import identities from "./lib/developmentContentIdentities.json";

const endpoint = "http://127.0.0.1:3210";
const checksum = "f".repeat(64);

function fixture() {
  return {
    format: "hadithly-offline-manifest", schemaVersion: 2, kind: "base",
    collectionSlug: "hadeethenc-pilot", collectionName: "HadeethEnc · Curated pilot",
    contentVersion: `od2:${checksum}`, sha256: checksum, byteSize: 24,
    packPath: `pack-${checksum}.json`, minAppVersion: "0.1.0", generatedAt: 100,
    compatiblePacks: [],
    license: {
      sourceKey: "hadeethenc-free-pilot-2026-11-29", sourceName: "HadeethEnc.com",
      sourceUrl: "https://hadeethenc.com/en/home",
      terms: {
        kind: "verified", licenseName: "HadeethEnc publisher terms", licenseUrl: "https://hadeethenc.com/en/home",
        permitsDisplay: true, permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: 100,
      },
    },
    chunks: Object.entries(identities).map(([number, canonicalId]) => ({
      number, canonicalId, byteSize: 10,
      sha256: checksum, path: `chunk-${checksum}.json`,
    })),
  };
}

function indexedFixture() {
  const { chunks: _chunks, ...manifest } = fixture();
  return {
    ...manifest,
    collectionName: "HadeethEnc · Curated encyclopedia",
    byteSize: 44_221_112,
    index: { sha256: "e".repeat(64), byteSize: 1_219_499, count: 3581 },
    locales: [
      { locale: "ar", version: "v1.8.0", count: 3581 },
      { locale: "en", version: "v1.25.0", count: 2326 },
      { locale: "ru", version: "v2.25.0", count: 2222 },
    ],
  };
}

describe("development manifest authorization", () => {
  test("binds static URLs to the operator manifest's immutable object names", () => {
    const result = developmentContentManifest(endpoint, JSON.stringify(fixture()));
    expect(result?.downloadUrl).toBe(`http://127.0.0.1:8745/pack-${checksum}.json`);
    expect(result?.chunks.map(chunk => chunk.number)).toEqual(["1751", "4303", "4560"]);
    expect(result?.chunks[0].downloadUrl).toBe(`http://127.0.0.1:8745/chunk-${checksum}.json`);
  });

  test("serves a bounded indexed catalog without per-passage reference records", async () => {
    const wire = indexedFixture();
    vi.stubEnv("CONVEX_CLOUD_URL", endpoint);
    vi.stubEnv("HADITHLY_DEVELOPMENT_CONTENT", JSON.stringify(wire));
    vi.stubEnv("HADITHLY_CONTENT_ARTIFACT_ORIGIN", "https://content.example.test");
    try {
      const deployment = convexTest(schema, import.meta.glob("./**/*.ts"));
      const manifest = await deployment.query(api.offlineDumps.getDevelopmentContentManifest, {});
      expect(manifest?.chunks).toEqual([]);
      expect(manifest?.index).toEqual({
        ...wire.index,
        downloadUrl: `https://content.example.test/index-${wire.index.sha256}.json`,
      });
      expect(manifest?.locales).toEqual(wire.locales);
      expect(JSON.stringify(manifest).length).toBeLessThan(2048);
      vi.stubEnv("HADITHLY_DEVELOPMENT_CONTENT", "withdrawn");
      expect(await deployment.query(api.offlineDumps.getDevelopmentContentManifest, {})).toBeNull();
    } finally {
      vi.unstubAllEnvs();
    }
  });

  test("binds Saved references to the local control plane even with an HTTPS content origin", () => {
    const wire = indexedFixture();
    const savedReferences = { sha256: "a".repeat(64), byteSize: 122_000 };
    const read = (manifest: Record<string, unknown>) =>
      developmentContentManifest(endpoint, JSON.stringify(manifest), "https://content.example.test");
    const result = read({ ...wire, savedReferences });
    expect(result?.index?.downloadUrl).toMatch(/^https:\/\/content\.example\.test\/index-/);
    expect(result?.savedReferences).toEqual({
      ...savedReferences, downloadUrl: `http://127.0.0.1:8746/references-${savedReferences.sha256}.json`,
    });
    expect(read({ ...fixture(), savedReferences })).toBeNull();
    expect(read({ ...wire, savedReferences: { ...savedReferences, byteSize: 300_001 } })).toBeNull();
  });

  test("rejects ambiguous or oversized indexes and unapproved origin forms", () => {
    const wire = indexedFixture();
    const parse = (input: unknown, origin?: string) =>
      developmentContentManifest(endpoint, JSON.stringify(input), origin);
    expect(parse({ ...wire, index: { ...wire.index, count: 4097 } })).toBeNull();
    expect(parse({ ...wire, index: { ...wire.index, byteSize: 2_097_153 } })).toBeNull();
    expect(parse({ ...wire, locales: wire.locales.slice(1) })).toBeNull();
    expect(parse({ ...wire, locales: [...wire.locales, wire.locales[1]] })).toBeNull();
    expect(parse({ ...wire, chunks: [] })).toBeNull();
    expect(parse(wire, "http://content.example.test")).toBeNull();
    expect(parse(wire, "https://content.example.test/prefix")).toBeNull();
  });

  test("withholds malformed, revoked, drifted, and hosted manifests", () => {
    const valid = fixture();
    expect(developmentContentManifest("https://a.convex.cloud", JSON.stringify(valid))).toBeNull();
    expect(developmentContentManifest(endpoint, undefined)).toBeNull();
    expect(developmentContentManifest(endpoint, "{")).toBeNull();
    expect(developmentContentManifest(endpoint, JSON.stringify({ ...valid, packPath: "../pack.json" }))).toBeNull();
    valid.license.terms.permitsOfflineDistribution = false;
    expect(developmentContentManifest(endpoint, JSON.stringify(valid))).toBeNull();
    valid.license.terms.permitsOfflineDistribution = true;
    valid.chunks[1].canonicalId = "00000000-0000-0000-0000-000000000000";
    expect(developmentContentManifest(endpoint, JSON.stringify(valid))).toBeNull();
  });
});

test("the existing private library uses pilot references without storing passage text", async () => {
  vi.stubEnv("CONVEX_CLOUD_URL", endpoint);
  vi.stubEnv("HADITHLY_DEVELOPMENT_CONTENT", JSON.stringify(fixture()));
  try {
    const deployment = convexTest(schema, import.meta.glob("./**/*.ts"));
    await expect(deployment.query(api.offlineDumps.getDevelopmentContentManifest, {})).rejects.toThrow("reference unavailable");
    const seeded = await deployment.mutation(internal.offlineDumps.prepareDevelopmentContentReferences, {});
    expect(await deployment.mutation(internal.offlineDumps.prepareDevelopmentContentReferences, {})).toEqual(seeded);
    const manifest = await deployment.query(api.offlineDumps.getDevelopmentContentManifest, {});
    expect(manifest?.chunks.map(chunk => chunk.savedHadithId)).toEqual(seeded);
    const reader = deployment.withIdentity({ subject: "first-owner", tokenIdentifier: "test:first-owner" });
    const other = deployment.withIdentity({ subject: "other-owner", tokenIdentifier: "test:other-owner" });
    await reader.mutation(api.users.ensureCurrentUser, {});
    await other.mutation(api.users.ensureCurrentUser, {});
    await reader.mutation(api.library.toggleSavedBookmark, { hadithId: seeded[1] });
    await reader.mutation(api.library.saveReadingProgress, { position: {
      schemaVersion: 1,
      anchor: { provider: "local_dump", collectionSlug: "hadeethenc-pilot", providerHadithId: "4303" },
      contentVersion: "cv1:pilot", pageKey: "pg1:two", volumeId: "1", displayPageIndex: 2,
      rawPageOffset: 5, normalizedOffset: 0.2, layoutSignature: "ls1:pilot", updatedAt: 100,
    } });
    expect(JSON.stringify(await reader.query(api.library.listSavedSnapshot, {}))).toContain(seeded[1]);
    expect(JSON.stringify(await reader.query(api.library.listReadingProgressDetailed, {}))).toContain("4303");
    expect(JSON.stringify(await other.query(api.library.listSavedSnapshot, {}))).not.toContain(seeded[1]);
    expect(JSON.stringify(await other.query(api.library.listReadingProgressDetailed, {}))).not.toContain("4303");
    const stored = await deployment.run(async ctx => await ctx.db.get(seeded[1]));
    expect(stored?.canonicalId).toBe(manifest?.chunks[1].canonicalId);
    expect(stored?.arabicText).toBe("");
    vi.stubEnv("HADITHLY_DEVELOPMENT_CONTENT", "broken");
    await expect(deployment.query(api.offlineDumps.getDevelopmentContentManifest, {})).rejects.toThrow("manifest unavailable");
    vi.stubEnv("HADITHLY_DEVELOPMENT_CONTENT", "withdrawn");
    expect(await deployment.query(api.offlineDumps.getDevelopmentContentManifest, {})).toBeNull();
  } finally {
    vi.unstubAllEnvs();
  }
});
