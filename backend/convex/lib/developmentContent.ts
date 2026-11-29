import { v } from "convex/values";
import type { Infer } from "convex/values";
import type { QueryCtx } from "../_generated/server";

import { licenseRecordDescriptorValidator } from "./contentLicense";
import identities from "./developmentContentIdentities.json";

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
  index: v.optional(v.object({
    sha256: v.string(), byteSize: v.number(), count: v.number(), downloadUrl: v.string(),
  })),
  savedReferences: v.optional(v.object({
    sha256: v.string(), byteSize: v.number(), downloadUrl: v.string(),
  })),
  locales: v.optional(v.array(v.object({ locale: v.string(), version: v.string(), count: v.number() }))),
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
const localReferenceOrigin = "http://127.0.0.1:8746";
const loopback = /^http:\/\/(?:127\.0\.0\.1|localhost):\d+$/;
export const isLocalContentBackend = (url: string | undefined): boolean => url !== undefined && loopback.test(url);
const hex = /^[0-9a-f]{64}$/;
const pilotIdentities = Object.entries(identities);
const versionPattern = /^v[0-9]+(?:\.[0-9]+){2}$/;
const localePattern = /^[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$/;
const maxEntries = 4096;

export function developmentContentOrigin(configured: string | undefined): string | null {
  if (configured === undefined) return origin;
  try {
    const url = new URL(configured);
    return url.protocol === "https:" && url.origin === configured && url.hostname.includes(".")
      ? url.origin : null;
  } catch {
    return null;
  }
}

function isObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

const positiveInteger = (value: unknown): value is number =>
  typeof value === "number" && Number.isSafeInteger(value) && value > 0;

function objectUrl(
  value: Record<string, unknown>, field: string, kind: "pack" | "chunk", artifactOrigin: string,
): string | null {
  const { sha256 } = value;
  if (typeof sha256 !== "string" || !hex.test(sha256) || value[field] !== `${kind}-${sha256}.json`) return null;
  return `${artifactOrigin}/${value[field]}`;
}

/** A local operator supplies the generated manifest. Cloud deployments cannot enable it. */
export function developmentContentManifest(
  cloudUrl: string | undefined, input: string | undefined, configuredOrigin?: string,
): DevelopmentContentManifest | null {
  const artifactOrigin = developmentContentOrigin(configuredOrigin);
  if (!isLocalContentBackend(cloudUrl) || !artifactOrigin || !input || input.length > 8192) return null;
  let wire: unknown;
  try {
    wire = JSON.parse(input);
  } catch {
    return null;
  }
  if (!isObject(wire)) return null;
  const indexed = wire.index !== undefined;
  if (wire.format !== "hadithly-offline-manifest" || wire.schemaVersion !== 2 ||
    wire.kind !== "base" || wire.collectionSlug !== slug || typeof wire.collectionName !== "string" ||
    wire.collectionName.trim().length === 0 || wire.collectionName.length > 120 ||
    typeof wire.contentVersion !== "string" || !/^od2:[0-9a-f]{64}$/.test(wire.contentVersion) ||
    typeof wire.sha256 !== "string" || !positiveInteger(wire.byteSize) || wire.byteSize > (indexed ? 96_000_000 : 1_000_000) ||
    !positiveInteger(wire.generatedAt) || wire.minAppVersion !== "0.1.0" ||
    (indexed ? wire.chunks !== undefined : !Array.isArray(wire.chunks) || wire.chunks.length !== pilotIdentities.length) ||
    !Array.isArray(wire.compatiblePacks) || wire.compatiblePacks.length !== 0) return null;

  if (!isObject(wire.license) || wire.license.sourceKey !== sourceKey || wire.license.sourceName !== "HadeethEnc.com" ||
    wire.license.sourceUrl !== terms || !isObject(wire.license.terms)) return null;
  const grant = wire.license.terms;
  if (grant.kind !== "verified" || grant.licenseName !== "HadeethEnc publisher terms" || grant.licenseUrl !== terms ||
    grant.permitsDisplay !== true || grant.permitsRedistribution !== true ||
    grant.permitsOfflineDistribution !== true || !positiveInteger(grant.verifiedAt)) return null;

  const downloadUrl = objectUrl(wire, "packPath", "pack", artifactOrigin);
  if (!downloadUrl) return null;
  const chunks: DevelopmentContentManifest["chunks"] = [];
  for (const [index, chunk] of (Array.isArray(wire.chunks) ? wire.chunks : []).entries()) {
    const [number, canonicalId] = pilotIdentities[index];
    if (!isObject(chunk) || chunk.number !== number || chunk.canonicalId !== canonicalId ||
      typeof chunk.sha256 !== "string" || !positiveInteger(chunk.byteSize) || chunk.byteSize > 256_000) return null;
    const url = objectUrl(chunk, "path", "chunk", artifactOrigin);
    if (!url) return null;
    chunks.push({ number, canonicalId, byteSize: chunk.byteSize,
      sha256: chunk.sha256, downloadUrl: url });
  }
  let index: DevelopmentContentManifest["index"];
  let locales: DevelopmentContentManifest["locales"];
  let savedReferences: DevelopmentContentManifest["savedReferences"];
  if (indexed) {
    const value = wire.index;
    if (!isObject(value) || typeof value.sha256 !== "string" || !hex.test(value.sha256) ||
      !positiveInteger(value.byteSize) || value.byteSize > 2_097_152 ||
      !positiveInteger(value.count) || value.count > maxEntries) return null;
    index = {
      sha256: value.sha256, byteSize: value.byteSize, count: value.count,
      downloadUrl: `${artifactOrigin}/index-${value.sha256}.json`,
    };
    locales = parseLocales(wire.locales, value.count);
    if (!locales) return null;
  }
  if (wire.savedReferences !== undefined) {
    const value = wire.savedReferences;
    if (!index || !isObject(value) || typeof value.sha256 !== "string" || !hex.test(value.sha256) ||
      !positiveInteger(value.byteSize) || value.byteSize > 300_000) return null;
    savedReferences = {
      sha256: value.sha256, byteSize: value.byteSize,
      downloadUrl: `${localReferenceOrigin}/references-${value.sha256}.json`,
    };
  }
  return {
    format: wire.format, schemaVersion: wire.schemaVersion, kind: wire.kind,
    collectionSlug: slug, collectionName: wire.collectionName, contentVersion: wire.contentVersion,
    byteSize: wire.byteSize, sha256: wire.sha256, generatedAt: wire.generatedAt, minAppVersion: wire.minAppVersion,
    compatiblePacks: [], downloadUrl, chunks, ...(index && locales ? { index, locales } : {}),
    ...(savedReferences ? { savedReferences } : {}),
    license: {
      sourceKey, sourceName: wire.license.sourceName, sourceUrl: terms,
      terms: { kind: grant.kind, licenseName: grant.licenseName, licenseUrl: terms, permitsDisplay: true,
        permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: grant.verifiedAt },
    },
  };
}

function parseLocales(value: unknown, count: number): DevelopmentContentManifest["locales"] {
  if (!Array.isArray(value) || value.length < 1 || value.length > 80) return undefined;
  const editions: NonNullable<DevelopmentContentManifest["locales"]> = [];
  const seen = new Set<string>();
  for (const item of value) {
    if (!isObject(item) || typeof item.locale !== "string" || !localePattern.test(item.locale) ||
      typeof item.version !== "string" || !versionPattern.test(item.version) || !positiveInteger(item.count) ||
      item.count > count || seen.has(item.locale)) return undefined;
    seen.add(item.locale);
    editions.push({ locale: item.locale, version: item.version, count: item.count });
  }
  return editions.find(item => item.locale === "ar")?.count === count ? editions : undefined;
}

export function isDevelopmentReference(number: string, canonicalId: string): boolean {
  const known = (identities as Record<string, string>)[number];
  return /^[1-9][0-9]{0,11}$/.test(number) &&
    /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(canonicalId) &&
    (known === undefined || known === canonicalId);
}

export async function findDevelopmentReference(ctx: QueryCtx, collectionSlug: string, number: string) {
  return await ctx.db.query("hadiths").withIndex("by_provider_ref", q =>
    q.eq("provider", "local_dump").eq("collectionSlug", collectionSlug).eq("providerHadithId", number),
  ).unique();
}
