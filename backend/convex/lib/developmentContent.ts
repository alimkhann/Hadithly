import { v } from "convex/values";
import type { Infer } from "convex/values";
import type { QueryCtx } from "../_generated/server";

import { licenseRecordDescriptorValidator } from "./contentLicense";

const chunkValidator = v.object({
  number: v.string(),
  canonicalId: v.string(),
  byteSize: v.number(),
  sha256: v.string(),
  downloadUrl: v.string(),
  savedHadithId: v.optional(v.id("hadiths")),
});

export const developmentContentManifestValidator = v.object({
  format: v.literal("hadithly-offline-manifest"),
  schemaVersion: v.literal(2),
  kind: v.literal("base"),
  collectionSlug: v.literal("hadeethenc-pilot"),
  collectionName: v.string(),
  contentVersion: v.string(),
  byteSize: v.number(),
  sha256: v.string(),
  generatedAt: v.number(),
  minAppVersion: v.string(),
  license: licenseRecordDescriptorValidator,
  compatiblePacks: v.array(v.string()),
  downloadUrl: v.string(),
  chunks: v.array(chunkValidator),
});

export type DevelopmentContentManifest = Infer<typeof developmentContentManifestValidator>;
const slug = "hadeethenc-pilot";
const sourceKey = "hadeethenc-free-pilot-2026-11-29";
const terms = "https://hadeethenc.com/en/home";
const origin = "http://127.0.0.1:8745";
const loopback = /^http:\/\/(?:127\.0\.0\.1|localhost):\d+$/;
export const isLocalContentBackend = (url: string | undefined): boolean => url !== undefined && loopback.test(url);
const hex = /^[0-9a-f]{64}$/;
const identity = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/;
const pilotNumbers = ["1751", "4303", "4560"];

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

const positiveInteger = (value: unknown): value is number =>
  typeof value === "number" && Number.isSafeInteger(value) && value > 0;

function objectUrl(value: Record<string, unknown>, field: string, kind: "pack" | "chunk"): string | null {
  const { sha256 } = value;
  if (typeof sha256 !== "string" || !hex.test(sha256) || value[field] !== `${kind}-${sha256}.json`) return null;
  return `${origin}/${value[field]}`;
}

/** A local operator supplies the generated manifest. Cloud deployments cannot enable it. */
export function developmentContentManifest(cloudUrl: string | undefined, input: string | undefined): DevelopmentContentManifest | null {
  if (!isLocalContentBackend(cloudUrl) || !input || input.length > 8192) return null;
  let wire: unknown;
  try {
    wire = JSON.parse(input);
  } catch {
    return null;
  }
  if (!isObject(wire) || wire.format !== "hadithly-offline-manifest" || wire.schemaVersion !== 2 ||
    wire.kind !== "base" || wire.collectionSlug !== slug || wire.collectionName !== "HadeethEnc · Curated pilot" ||
    typeof wire.contentVersion !== "string" || !/^od2:[0-9a-f]{64}$/.test(wire.contentVersion) ||
    typeof wire.sha256 !== "string" || !positiveInteger(wire.byteSize) || wire.byteSize > 1_000_000 ||
    !positiveInteger(wire.generatedAt) || wire.minAppVersion !== "0.1.0" ||
    !Array.isArray(wire.chunks) || wire.chunks.length !== pilotNumbers.length ||
    !Array.isArray(wire.compatiblePacks) || wire.compatiblePacks.length !== 0) return null;

  if (!isObject(wire.license) || wire.license.sourceKey !== sourceKey || wire.license.sourceName !== "HadeethEnc.com" ||
    wire.license.sourceUrl !== terms || !isObject(wire.license.terms)) return null;
  const grant = wire.license.terms;
  if (grant.kind !== "verified" || grant.licenseName !== "HadeethEnc publisher terms" || grant.licenseUrl !== terms ||
    grant.permitsDisplay !== true || grant.permitsRedistribution !== true ||
    grant.permitsOfflineDistribution !== true || !positiveInteger(grant.verifiedAt)) return null;

  const downloadUrl = objectUrl(wire, "packPath", "pack");
  if (!downloadUrl) return null;
  const chunks: DevelopmentContentManifest["chunks"] = [];
  for (const [index, chunk] of wire.chunks.entries()) {
    if (!isObject(chunk) || typeof chunk.number !== "string" || chunk.number !== pilotNumbers[index] ||
      typeof chunk.canonicalId !== "string" || !identity.test(chunk.canonicalId) ||
      typeof chunk.sha256 !== "string" || !positiveInteger(chunk.byteSize) || chunk.byteSize > 256_000) return null;
    const url = objectUrl(chunk, "path", "chunk");
    if (!url) return null;
    chunks.push({ number: chunk.number, canonicalId: chunk.canonicalId, byteSize: chunk.byteSize,
      sha256: chunk.sha256, downloadUrl: url });
  }
  if (new Set(chunks.map(chunk => chunk.canonicalId)).size !== chunks.length) return null;
  return {
    format: wire.format, schemaVersion: wire.schemaVersion, kind: wire.kind,
    collectionSlug: slug, collectionName: wire.collectionName, contentVersion: wire.contentVersion,
    byteSize: wire.byteSize, sha256: wire.sha256, generatedAt: wire.generatedAt, minAppVersion: wire.minAppVersion,
    compatiblePacks: [], downloadUrl, chunks,
    license: {
      sourceKey, sourceName: wire.license.sourceName, sourceUrl: terms,
      terms: { kind: grant.kind, licenseName: grant.licenseName, licenseUrl: terms, permitsDisplay: true,
        permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: grant.verifiedAt },
    },
  };
}

export async function findDevelopmentReference(ctx: QueryCtx, collectionSlug: string, number: string) {
  return await ctx.db.query("hadiths").withIndex("by_provider_ref", q =>
    q.eq("provider", "local_dump").eq("collectionSlug", collectionSlug).eq("providerHadithId", number),
  ).unique();
}
