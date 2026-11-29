import { describe, expect, test } from "vitest";
import { developmentContentManifest } from "./lib/developmentContent";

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
    chunks: ["1751", "4303", "4560"].map((number, index) => ({
      number, canonicalId: `00000000-0000-0000-0000-00000000000${index}`, byteSize: 10,
      sha256: checksum, path: `chunk-${checksum}.json`,
    })),
  };
}

describe("development manifest authorization", () => {
  test("binds static URLs to the operator manifest's immutable object names", () => {
    const result = developmentContentManifest(endpoint, JSON.stringify(fixture()));
    expect(result?.downloadUrl).toBe(`http://127.0.0.1:8745/pack-${checksum}.json`);
    expect(result?.chunks.map(chunk => chunk.number)).toEqual(["1751", "4303", "4560"]);
    expect(result?.chunks[0].downloadUrl).toBe(`http://127.0.0.1:8745/chunk-${checksum}.json`);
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
    valid.chunks[1].canonicalId = valid.chunks[0].canonicalId;
    expect(developmentContentManifest(endpoint, JSON.stringify(valid))).toBeNull();
  });
});
