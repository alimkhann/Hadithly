import { v } from "convex/values";
import { internalMutation, internalQuery, query, type QueryCtx } from "./_generated/server";
import type { Doc, Id } from "./_generated/dataModel";
import { findPointer } from "./contentReleases";
import { layerManifestValidator } from "./lib/layeredContentContract";
import { addressKey, corpusAddress, type CorpusAddress } from "./lib/layeredContentReferences";
import { canonicalizeLocaleTag } from "./lib/preferences";
import {
  CORPUS_ID, LAYERED_ARTIFACT_PATH, SHA256, layerAccess, layeredHeadingSummary, layerObjects,
  layeredContentEnabled, layeredGrant, layeredHostedAccountOnly, locatorBucket, passageLocation, readableLayer, r2LayerObject,
  storedLayerObject, layerReader, type LayerReader, type LayerGrantAuthority,
} from "./lib/layeredRelease";
import { type LayeredSearchIndex, layeredSearchIndex, requireSearchPermissionRef, validateLayeredSearchIndex } from "./lib/layeredSearch";
import { isLocalContentBackend } from "./lib/developmentContent";
import { dailyMaximum, hostedMeaningApproval, meaningWorker, meaningIndex, type MeaningWorkerBinding } from "./lib/semanticSearch";
import { canonicalJson } from "./lib/offlineDumps";
import { exactPublisherUnion } from "./lib/layeredCoverage";
import { describeArtifact } from "./lib/layeredContent";
import type { ArtifactReceipt } from "./lib/layeredContentContract";
import {
  artifactAuthorityByManifest, artifactMembership, compactArtifactAuthorityEnabled,
  fromArtifactAuthority, loadArtifactAuthority,
} from "./lib/layeredArtifactAuthority";

export function findLayer(ctx: QueryCtx, digest: string) {
  return ctx.db.query("layeredContentReleases")
    .withIndex("by_manifest", q => q.eq("manifestSHA256", digest)).unique();
}

export function findLayeredLocale(ctx: QueryCtx, collectionId: string, arabicContentSHA256: string, locale: string) {
  return ctx.db.query("layeredContentLocales")
    .withIndex("by_collection_arabic_locale", q => q.eq("collectionId", collectionId)
      .eq("arabicContentSHA256", arabicContentSHA256).eq("locale", locale)).unique();
}

export function findLayerObject(ctx: QueryCtx, digest: string) {
  return ctx.db.query("layeredContentObjects").withIndex("by_sha256", q => q.eq("sha256", digest)).unique();
}

export function findLocationBucket(ctx: QueryCtx, locatorSHA256: string, bucket: number) {
  return ctx.db.query("layeredContentLocations").withIndex("by_locator_bucket", q =>
    q.eq("locatorSHA256", locatorSHA256).eq("bucket", bucket)).unique();
}

export function findLayeredOutline(ctx: QueryCtx, arabicContentSHA256: string, outlineShard: number) {
  return ctx.db.query("layeredContentOutline").withIndex("by_arabic_outline", q =>
    q.eq("arabicContentSHA256", arabicContentSHA256).eq("outlineShard", outlineShard)).unique();
}

type LocatorBucketReads = Map<string, ReturnType<typeof findLocationBucket>>;

export async function findPassage(ctx: QueryCtx, release: Doc<"layeredContentReleases">, canonicalId: string,
  bucketReads?: LocatorBucketReads) {
  if (!release.locator || !CORPUS_ID.test(canonicalId)) return null;
  const { sha256, bits } = release.locator;
  const number = locatorBucket(canonicalId, bits);
  const key = `${sha256}:${number}`;
  let pending = bucketReads?.get(key);
  if (!pending) {
    pending = findLocationBucket(ctx, sha256, number);
    bucketReads?.set(key, pending);
  }
  const bucket = await pending;
  return bucket?.records.find(record => record.canonicalId === canonicalId) ?? null;
}

export function findAlias(ctx: QueryCtx, key: string) {
  return ctx.db.query("layeredContentAliases").withIndex("by_address", q => q.eq("addressKey", key)).unique();
}

export function findLegacyHadith(ctx: QueryCtx, address: Extract<CorpusAddress, {kind: "legacy"}>) {
  return ctx.db.query("hadiths").withIndex("by_provider_ref", q => q.eq("provider", address.provider)
    .eq("collectionSlug", address.collectionSlug).eq("providerHadithId", address.providerHadithId)).unique();
}

const loaded = (ctx: QueryCtx, id: Id<"layeredContentReleases"> | undefined) =>
  id ? ctx.db.get("layeredContentReleases", id) : null;

const readArabic = async (ctx: QueryCtx, collectionId: string, reader: LayerReader, now: number) => {
  const pointer = await findPointer(ctx, collectionId);
  const authorized = await readableLayer(ctx, await loaded(ctx, pointer?.layeredArabicReleaseId), reader, now);
  return authorized?.release.manifest.kind === "base" &&
    authorized.release.manifest.collectionId === collectionId ? authorized : null;
};

export function isTranslation(release: LayerGrantAuthority, base: LayerGrantAuthority) {
  return release.manifest.kind === "pack" && release.manifest.collectionId === base.manifest.collectionId &&
    release.arabicContentSHA256 === base.arabicContentSHA256;
}

function hasTranslatedOutline(manifest: LayerGrantAuthority["manifest"]) {
  return manifest.kind === "pack" && manifest.translatedOutline !== undefined;
}

function sameProtectedSubject(base?: string, pack?: string) {
  return base !== undefined && base === pack;
}

async function chooseCurrentTranslation(
  ctx: QueryCtx,
  base: NonNullable<Awaited<ReturnType<typeof readArabic>>>,
  pointer: Doc<"layeredContentLocales"> | null,
  locale: string | undefined,
  translatedOutlineVersion: 1 | undefined,
  reader: LayerReader,
  now: number,
) {
  const compatible = locale === "en" && translatedOutlineVersion === 1 &&
    base.access.protectedAccountSubject !== undefined
    ? await readableLayer(ctx, await loaded(ctx, pointer?.translatedOutlineReleaseId), reader, now)
    : null;
  if (compatible && hasTranslatedOutline(compatible.release.manifest) &&
    sameProtectedSubject(base.access.protectedAccountSubject, compatible.access.protectedAccountSubject) &&
    isTranslation(compatible.release, base.release) && compatible.release.manifest.locale === locale) return compatible;

  const current = await readableLayer(ctx, await loaded(ctx, pointer?.releaseId), reader, now);
  return current && !hasTranslatedOutline(current.release.manifest) &&
    isTranslation(current.release, base.release) && current.release.manifest.locale === locale ? current : null;
}

const localQaKey = v.optional(v.string());

export const layeredManifestArgs = {
  localQaKey,
  schemaVersion: v.literal(3),
  collectionId: v.string(),
  locale: v.optional(v.string()),
  expectedArabicContentSHA256: v.optional(v.string()),
  translatedOutlineVersion: v.optional(v.literal(1)),
};
const layerResponse = v.object({ manifest: layerManifestValidator, access: layerAccess });

export async function selectLayeredManifest(ctx: QueryCtx, args: {
  localQaKey?: string; collectionId: string; locale?: string; expectedArabicContentSHA256?: string; translatedOutlineVersion?: 1;
}) {
  if (!layeredContentEnabled() || !CORPUS_ID.test(args.collectionId) ||
    args.locale !== undefined && canonicalizeLocaleTag(args.locale) !== args.locale ||
    args.expectedArabicContentSHA256 !== undefined && !SHA256.test(args.expectedArabicContentSHA256)) return null;
  const reader = await layerReader(ctx, args.localQaKey);
  if (layeredHostedAccountOnly() && !reader.identity?.subject) return null;
  const now = Date.now();
  const base = await readArabic(ctx, args.collectionId, reader, now);
  if (!base || args.expectedArabicContentSHA256 !== undefined &&
    args.expectedArabicContentSHA256 !== base.release.arabicContentSHA256) return null;

  const localePointer = args.locale && args.locale !== "ar"
    ? await findLayeredLocale(ctx, args.collectionId, base.release.arabicContentSHA256, args.locale) : null;
  const selected = await chooseCurrentTranslation(
    ctx, base, localePointer, args.locale, args.translatedOutlineVersion, reader, now,
  );
  const translation = selected && { manifest: selected.release.manifest, access: selected.access };
  return {
    arabic: { manifest: base.release.manifest, access: base.access },
    arabicContentSHA256: base.release.arabicContentSHA256,
    translation,
    artifactPath: LAYERED_ARTIFACT_PATH,
  } as const;
}

export const getLayeredManifest = query({
  args: layeredManifestArgs,
  returns: v.union(v.null(), v.object({
    arabic: layerResponse, arabicContentSHA256: v.string(), translation: v.union(v.null(), layerResponse),
    artifactPath: v.literal(LAYERED_ARTIFACT_PATH),
  })),
  handler: selectLayeredManifest,
});

// Compact one-work ranking. Only active, authorized default reader packs
// count here; optional publisher alternatives belong to the coverage sheet.
const readingCoverageCandidate = v.object({ collectionId: v.string(), arabicManifestSHA256: v.string() });
const readingCoverage = v.object({
  collectionId: v.string(), locale: v.string(),
  arabicAccess: layerAccess, translationAccess: layerAccess,
  total: v.number(), translated: v.number(),
  arabicMinAppVersion: v.string(), translationMinAppVersion: v.string(),
});

export const getLayeredDefaultTranslationCoverage = query({
  args: { localQaKey, schemaVersion: v.literal(3), locale: v.string(),
    candidates: v.array(readingCoverageCandidate), translatedOutlineVersion: v.optional(v.literal(1)) },
  returns: v.array(readingCoverage),
  handler: async (ctx, { localQaKey, locale, candidates, translatedOutlineVersion }) => {
    if (!layeredContentEnabled() || locale === "ar" || canonicalizeLocaleTag(locale) !== locale ||
      candidates.length > 8 || new Set(candidates.map(row => row.collectionId)).size !== candidates.length ||
      candidates.some(row => !CORPUS_ID.test(row.collectionId) || !SHA256.test(row.arabicManifestSHA256))) return [];
    const viewer = await layerReader(ctx, localQaKey);
    if (layeredHostedAccountOnly() && !viewer.identity?.subject) return [];
    const now = Date.now();
    const rows = await Promise.all(candidates.map(async ({ collectionId, arabicManifestSHA256 }) => {
      const base = await readArabic(ctx, collectionId, viewer, now);
      if (!base || base.access.manifestSHA256 !== arabicManifestSHA256) return null;
      const pointer = await findLayeredLocale(ctx, collectionId, base.release.arabicContentSHA256, locale);
      const pack = await chooseCurrentTranslation(ctx, base, pointer, locale, translatedOutlineVersion, viewer, now);
      if (!pack) return null;
      const total = base.release.manifest.passageCount;
      const translated = pack.release.manifest.passageCount;
      if (!Number.isSafeInteger(total) || total < 1 || total > 131_072 ||
        !Number.isSafeInteger(translated) || translated < 1 || translated > total) return null;
      return { collectionId, locale, total, translated, arabicAccess: base.access, translationAccess: pack.access,
        arabicMinAppVersion: base.release.manifest.minAppVersion, translationMinAppVersion: pack.release.manifest.minAppVersion };
    }));
    return rows.filter(row => row !== null);
  },
});

const catalogItem = v.object({
  collectionId: v.string(), collectionName: v.string(), editionId: v.string(),
  manifestSHA256: v.string(), passageCount: v.number(), offlineAccessUntil: v.number(),
  protectedAccountSubject: v.optional(v.string()),
});
const layeredCatalogPageSize = 16;

async function catalogPointers(ctx: QueryCtx, after: string, viewerTokenIdentifier: string | undefined, hosted: boolean) {
  const forAudience = (tokenIdentifier: string | undefined) => ctx.db.query("contentReleasePointers")
    .withIndex("by_layered_audience_collection", q =>
      q.eq("layeredActive", true).eq("layeredVisibleTo", tokenIdentifier).gt("collectionSlug", after));
  const limit = layeredCatalogPageSize + 1;
  if (hosted || viewerTokenIdentifier === undefined) return forAudience(viewerTokenIdentifier).take(limit);

  const publicPointers = forAudience(undefined)[Symbol.asyncIterator]();
  const accountPointers = forAudience(viewerTokenIdentifier)[Symbol.asyncIterator]();
  const rows: Doc<"contentReleasePointers">[] = [];
  try {
    let publicRow = await publicPointers.next();
    let accountRow = await accountPointers.next();
    while (rows.length < limit && (!publicRow.done || !accountRow.done)) {
      if (!publicRow.done && (accountRow.done || publicRow.value.collectionSlug < accountRow.value.collectionSlug)) {
        rows.push(publicRow.value);
        if (rows.length < limit) publicRow = await publicPointers.next();
      } else if (!accountRow.done) {
        rows.push(accountRow.value);
        if (rows.length < limit) accountRow = await accountPointers.next();
      }
    }
    return rows;
  } finally {
    await publicPointers.return?.();
    await accountPointers.return?.();
  }
}

export async function readLayeredCatalog(ctx: QueryCtx, after: string | undefined, localQaKey?: string) {
  if (!layeredContentEnabled() || after !== undefined && !CORPUS_ID.test(after)) return { items: [], next: null };
  const now = Date.now();
  const reader = await layerReader(ctx, localQaKey);
  const hosted = layeredHostedAccountOnly();
  if (hosted && !reader.identity) return { items: [], next: null };
  const rows = await catalogPointers(ctx, after ?? "", reader.identity?.tokenIdentifier, hosted);
  const pointers = new Map(rows.map(row => [row.collectionSlug, row]));
  const collections = new Set(pointers.keys());
  const invitedPointers = new Map<string, Id<"layeredContentReleases">>();
  if (hosted && reader.identity?.tokenIdentifier) {
    const invited = await ctx.db.query("layeredReaderCatalog").withIndex("by_reader_collection", q =>
      q.eq("tokenIdentifier", reader.identity!.tokenIdentifier).gt("collectionId", after ?? "")).take(layeredCatalogPageSize + 1);
    for (const row of invited) {
      collections.add(row.collectionId);
      invitedPointers.set(row.collectionId, row.releaseId);
    }
  }
  for (const slug of reader.localGrants?.values() ?? []) {
    if (slug > (after ?? "")) collections.add(slug);
  }
  const page = [...collections].sort().slice(0, layeredCatalogPageSize);
  const items = await Promise.all(page.map(async slug => {
    const row = pointers.get(slug) ?? await findPointer(ctx, slug);
    if (!row?.layeredActive || hosted && !pointers.has(slug) && invitedPointers.get(slug) !== row.layeredArabicReleaseId) return null;
    const layer = await readableLayer(ctx, await loaded(ctx, row.layeredArabicReleaseId), reader, now);
    if (!layer || layer.release.manifest.kind !== "base") return null;
    const { collectionId, collectionName, edition, passageCount } = layer.release.manifest;
    const { manifestSHA256, expiresAt, protectedAccountSubject } = layer.access;
    return { collectionId, collectionName, editionId: edition.editionId, passageCount,
      manifestSHA256, offlineAccessUntil: expiresAt,
      ...(protectedAccountSubject === undefined ? {} : { protectedAccountSubject }) };
  }));
  return {
    items: items.filter(item => item !== null),
    next: collections.size > layeredCatalogPageSize ? page[layeredCatalogPageSize - 1] : null,
  };
}
export const listLayeredCatalog = query({
  args: { localQaKey, schemaVersion: v.literal(3), after: v.optional(v.string()) },
  returns: v.object({ items: v.array(catalogItem), next: v.union(v.string(), v.null()) }),
  handler: (ctx, { localQaKey, after }) => readLayeredCatalog(ctx, after, localQaKey),
});

export async function readInstalledLayers(ctx: QueryCtx, localQaKey: string | undefined,
  arabicManifestSHA256: string, translationManifestSHA256?: string) {
  if (!layeredContentEnabled() || !SHA256.test(arabicManifestSHA256) ||
    translationManifestSHA256 !== undefined && !SHA256.test(translationManifestSHA256)) return null;
  return readInstalledLayersForReader(ctx, await layerReader(ctx, localQaKey), arabicManifestSHA256, translationManifestSHA256);
}

export async function readInstalledLayersForReader(ctx: QueryCtx, reader: LayerReader,
  arabicManifestSHA256: string, translationManifestSHA256?: string) {
  if (!layeredContentEnabled() || !SHA256.test(arabicManifestSHA256) ||
    translationManifestSHA256 !== undefined && !SHA256.test(translationManifestSHA256)) return null;
  const now = Date.now();
  if (layeredHostedAccountOnly() && !reader.identity?.subject) return null;
  const arabic = await readableLayer(ctx, await findLayer(ctx, arabicManifestSHA256), reader, now);
  if (!arabic || arabic.release.manifest.kind !== "base") return null;
  const layer = translationManifestSHA256 ? await findLayer(ctx, translationManifestSHA256) : null;
  const translation = layer && isTranslation(layer, arabic.release)
    ? await readableLayer(ctx, layer, reader, now) : null;
  if (translation && hasTranslatedOutline(translation.release.manifest) &&
    !sameProtectedSubject(arabic.access.protectedAccountSubject, translation.access.protectedAccountSubject)) {
    return { arabic, translation: null };
  }
  return { arabic, translation };
}

export const getLayeredReadingTranslation = query({
  args: {
    localQaKey, schemaVersion: v.literal(3),
    arabicManifestSHA256: v.string(),
    locale: v.string(),
    expectedTranslationManifestSHA256: v.optional(v.string()),
    translatedOutlineVersion: v.optional(v.literal(1)),
  },
  returns: v.union(
    v.object({ status: v.literal("ready"), translation: layerResponse, artifactPath: v.literal(LAYERED_ARTIFACT_PATH) }),
    v.object({ status: v.literal("unavailable") }),
    v.object({ status: v.literal("accessUnavailable") }),
  ),
  handler: async (ctx, { localQaKey, arabicManifestSHA256, locale, expectedTranslationManifestSHA256, translatedOutlineVersion }) => {
    const unavailable = { status: "unavailable" } as const;
    const accessUnavailable = { status: "accessUnavailable" } as const;
    if (!layeredContentEnabled() || !SHA256.test(arabicManifestSHA256) || locale === "ar" ||
      canonicalizeLocaleTag(locale) !== locale ||
      expectedTranslationManifestSHA256 !== undefined && !SHA256.test(expectedTranslationManifestSHA256)) {
      return unavailable;
    }

    const reader = await layerReader(ctx, localQaKey);
    if (layeredHostedAccountOnly() && !reader.identity?.subject) return accessUnavailable;
    const now = Date.now();
    const base = await readableLayer(ctx, await findLayer(ctx, arabicManifestSHA256), reader, now);
    if (!base || base.release.manifest.kind !== "base") return accessUnavailable;
    if (!expectedTranslationManifestSHA256) {
      const pointer = await findLayeredLocale(ctx, base.release.manifest.collectionId, base.release.arabicContentSHA256, locale);
      const current = await chooseCurrentTranslation(ctx, base, pointer, locale, translatedOutlineVersion, reader, now);
      return current ? {
        status: "ready", translation: { manifest: current.release.manifest, access: current.access },
        artifactPath: LAYERED_ARTIFACT_PATH,
      } as const : unavailable;
    }

    const translation = await findLayer(ctx, expectedTranslationManifestSHA256);
    if (!translation || !isTranslation(translation, base.release) || translation.manifest.locale !== locale) {
      return accessUnavailable;
    }
    const authorized = await readableLayer(ctx, translation, reader, now);
    if (!authorized || hasTranslatedOutline(translation.manifest) &&
      (translatedOutlineVersion !== 1 ||
        !sameProtectedSubject(base.access.protectedAccountSubject, authorized.access.protectedAccountSubject))) {
      return accessUnavailable;
    }
    return {
      status: "ready",
      translation: { manifest: translation.manifest, access: authorized.access },
      artifactPath: LAYERED_ARTIFACT_PATH,
    } as const;
  },
});

const localeCoverage = v.object({
  locale: v.string(), editionId: v.string(), publisher: v.string(), revision: v.string(), passageCount: v.number(),
  manifestSHA256: v.string(), isDefault: v.optional(v.boolean()),
});

const publisherCoverage = v.object({
  locale: v.string(), manifests: v.array(v.string()), validUntil: v.number(),
  publishedCount: v.optional(v.number()),
});

export const listLayeredLocales = query({
  args: {
    localQaKey, schemaVersion: v.literal(3), arabicManifestSHA256: v.string(), after: v.optional(v.string()),
    translatedOutlineVersion: v.optional(v.literal(1)), includeAlternatives: v.optional(v.boolean()),
    includeCoverage: v.optional(v.literal(true)),
  },
  returns: v.object({ items: v.array(localeCoverage), next: v.union(v.string(), v.null()), coverage: v.optional(v.array(publisherCoverage)) }),
  handler: async (ctx, { localQaKey, arabicManifestSHA256, after, translatedOutlineVersion, includeAlternatives, includeCoverage }) => {
    if (after !== undefined && canonicalizeLocaleTag(after) !== after) return { items: [], next: null };
    const authorized = await readInstalledLayers(ctx, localQaKey, arabicManifestSHA256);
    if (!authorized) return { items: [], next: null };
    const base = authorized.arabic.release;
    const reader = await layerReader(ctx, localQaKey);
    const now = Date.now();
    const pageSize = includeAlternatives ? 8 : 16;
    const pointers = await ctx.db.query("layeredContentLocales")
      .withIndex("by_collection_arabic_locale", q => q.eq("collectionId", base.manifest.collectionId)
        .eq("arabicContentSHA256", base.arabicContentSHA256).gt("locale", after ?? ""))
      .take(pageSize + 1);
    type Authorized = NonNullable<Awaited<ReturnType<typeof chooseCurrentTranslation>>>;
    const describe = ({ release, access }: Authorized, isDefault: boolean) => {
      const { locale, edition, passageCount } = release.manifest;
      return {
        locale, editionId: edition.editionId, publisher: edition.publisher, revision: edition.revision,
        passageCount, manifestSHA256: access.manifestSHA256, ...(includeAlternatives ? { isDefault } : {}),
      };
    };
    const visible = await Promise.all(pointers.slice(0, pageSize).map(async pointer => {
      const primary = await chooseCurrentTranslation(
        ctx, authorized.arabic, pointer, pointer.locale, translatedOutlineVersion, reader, now,
      );
      const items = primary ? [describe(primary, true)] : [];
      if (!includeAlternatives) return { items, coverage: null };
      const selected = primary ? [primary] : [];

      const editions = new Set(primary ? [primary.release.manifest.edition.editionId] : []);
      for (const id of (pointer.readingAlternativeIds ?? []).slice(0, 2)) {
        const candidate = await readableLayer(ctx, await loaded(ctx, id), reader, now);
        if (!candidate || !isTranslation(candidate.release, base) ||
          candidate.release.manifest.locale !== pointer.locale || hasTranslatedOutline(candidate.release.manifest) ||
          editions.has(candidate.release.manifest.edition.editionId)) continue;
        editions.add(candidate.release.manifest.edition.editionId);
        items.push(describe(candidate, false));
        selected.push(candidate);
      }
      const coverage = includeCoverage && selected.length ? {
        locale: pointer.locale,
        manifests: selected.map(layer => layer.access.manifestSHA256),
        validUntil: Math.min(authorized.arabic.access.expiresAt, ...selected.map(layer => layer.access.expiresAt)),
        publishedCount: await exactPublisherUnion(ctx, base, selected.map(layer => layer.release)),
      } : null;
      return { items, coverage };
    }));
    return {
      items: visible.flatMap(row => row.items),
      next: pointers.length > pageSize ? pointers[pageSize - 1].locale : null,
      ...(includeCoverage && includeAlternatives ? { coverage: visible.flatMap(row => row.coverage ? [row.coverage] : []) } : {}),
    };
  },
});

export const getLayeredInstalledAccess = query({
  args: { localQaKey, schemaVersion: v.literal(3), arabicManifestSHA256: v.string(), translationManifestSHA256: v.optional(v.string()) },
  returns: v.union(v.null(), v.object({ arabic: layerAccess, translation: v.union(v.null(), layerAccess) })),
  handler: async (ctx, { localQaKey, arabicManifestSHA256, translationManifestSHA256 }) => {
    const result = await readInstalledLayers(ctx, localQaKey, arabicManifestSHA256, translationManifestSHA256);
    return result && { arabic: result.arabic.access, translation: result.translation?.access ?? null };
  },
});

export const getLayeredContents = query({
  args: { localQaKey, schemaVersion: v.literal(3), arabicManifestSHA256: v.string(), outlineShard: v.number() },
  returns: v.union(v.null(), v.array(layeredHeadingSummary)),
  handler: async (ctx, { localQaKey, arabicManifestSHA256, outlineShard }) => {
    if (!Number.isSafeInteger(outlineShard) || outlineShard < 0) return null;
    const selection = await readInstalledLayers(ctx, localQaKey, arabicManifestSHA256);
    if (!selection) return null;
    const { manifest, arabicContentSHA256 } = selection.arabic.release;
    if (manifest.kind !== "base" || !manifest.outline[outlineShard]) return null;
    return (await findLayeredOutline(ctx, arabicContentSHA256, outlineShard))?.headings ?? null;
  },
});

function findLayeredSearch(ctx: QueryCtx, digest: string) {
  return ctx.db.query("layeredContentSearchIndexes")
    .withIndex("by_manifest", q => q.eq("index.manifestSHA256", digest)).unique();
}

export async function authorizedMeaning(ctx: QueryCtx, digest: string, key?: string) {
  const meaning = meaningIndex(digest);
  const local = isLocalContentBackend(process.env.CONVEX_CLOUD_URL);
  const hosted = layeredHostedAccountOnly();
  const worker = meaningWorker();
  if (!meaning || !worker || !local && !hosted || hosted && (key !== undefined || !(await ctx.auth.getUserIdentity())?.subject)) return null;
  const layers = await readInstalledLayers(ctx, key, digest);
  if (!layers) return null;
  const index = await findLayeredSearch(ctx, digest);
  if (!index?.stagedAt || index.withdrawnAt !== undefined || index.grantId !== layers.arabic.release.grantId) return null;
  const approval = local ? null : hostedMeaningApproval({
    manifestSHA256: digest, grantId: layers.arabic.release.grantId, readerGrantId: layers.arabic.grantId,
    indexSHA256: index.index.indexSHA256, lexicalPermissionRef: index.permissionRef,
  }, Date.now());
  if (hosted && !approval) return null;
  const binding: MeaningWorkerBinding | null = approval ? {
    workerVersion: approval.workerVersion, vectorMutation: approval.vectorMutation,
    vectorCount: approval.vectorCount, modelRevision: approval.modelRevision,
  } : null;
  const { sha256: meaningReceipt } = await describeArtifact(new TextEncoder().encode(canonicalJson({
    manifestSHA256: digest, grantId: layers.arabic.release.grantId, readerGrantId: layers.arabic.grantId, grantExpiresAt: layers.arabic.access.expiresAt,
    lexicalIndex: index.index.indexSHA256, lexicalPermissionRef: index.permissionRef,
    workerHost: worker.host, local, approval,
  })));
  return { layer: layers.arabic, locales: approval?.locales ?? meaning.locales,
    expiresAt: approval?.expiresAt ?? layers.arabic.access.expiresAt, meaningReceipt, binding, workerHost: worker.host };

}

export async function nextMeaningRequest(ctx: QueryCtx) {
  const day = Math.floor(Date.now() / 86_400_000);
  const counter = await ctx.db.query("semanticSearchUsage").unique();
  return { counter, day, requests: counter?.day === day ? counter.requests + 1 : 1 };
}

export const getMeaningLocales = query({
  args: { localQaKey, schemaVersion: v.literal(3), arabicManifestSHA256: v.string() },
  returns: v.array(v.string()),
  handler: async (ctx, { localQaKey, arabicManifestSHA256 }) => {
    if (!meaningWorker()) return [];
    const approval = await authorizedMeaning(ctx, arabicManifestSHA256, localQaKey);
    return approval && (await nextMeaningRequest(ctx)).requests <= dailyMaximum ? [...approval.locales] : [];
  },
});

export const validateMeaningAccess = query({
  args: { localQaKey, schemaVersion: v.literal(3), arabicManifestSHA256: v.string(), locale: v.string(), meaningReceipt: v.string() },
  returns: v.boolean(),
  handler: async (ctx, { localQaKey, arabicManifestSHA256, locale, meaningReceipt }) => {
    if (!SHA256.test(meaningReceipt)) return false;
    const approval = await authorizedMeaning(ctx, arabicManifestSHA256, localQaKey);
    return approval?.meaningReceipt === meaningReceipt && approval.locales.includes(locale);
  },
});

async function searchStageGrant(ctx: QueryCtx, digest: string) {
  if (!layeredContentEnabled() || !SHA256.test(digest)) return null;
  const layer = await findLayer(ctx, digest);
  return layer && await layeredGrant(ctx, layer, Date.now()) ? layer.grantId : null;
}

async function requireApprovedSearch(ctx: QueryCtx, index: LayeredSearchIndex) {
  validateLayeredSearchIndex(index);
  const grantId = await searchStageGrant(ctx, index.manifestSHA256);
  if (!grantId) throw new Error("LAYERED_SEARCH_GRANT_MISMATCH");
  const approval = await findLayeredSearch(ctx, index.manifestSHA256);
  if (approval?.withdrawnAt !== undefined) throw new Error("WITHDRAWN_LAYERED_SEARCH_INDEX");
  if (!approval || approval.grantId !== grantId || canonicalJson(approval.index) !== canonicalJson(index)) {
    throw new Error("LAYERED_SEARCH_APPROVAL_MISMATCH");
  }
  return approval;
}

export const approveLayeredSearch = internalMutation({
  args: { index: layeredSearchIndex, permissionRef: v.string() }, returns: v.null(),
  handler: async (ctx, { index, permissionRef }) => {
    validateLayeredSearchIndex(index);
    requireSearchPermissionRef(permissionRef);
    const grantId = await searchStageGrant(ctx, index.manifestSHA256);
    if (!grantId) throw new Error("LAYERED_SEARCH_GRANT_MISMATCH");
    const prior = await findLayeredSearch(ctx, index.manifestSHA256);
    if (prior?.withdrawnAt !== undefined) throw new Error("WITHDRAWN_LAYERED_SEARCH_INDEX");
    if (!prior) await ctx.db.insert("layeredContentSearchIndexes", { index, grantId, permissionRef });
    else if (canonicalJson(prior.index) !== canonicalJson(index) || prior.permissionRef !== permissionRef) {
      throw new Error("IMMUTABLE_LAYERED_SEARCH_INDEX");
    } else if (prior.grantId !== grantId) {
      await ctx.db.patch("layeredContentSearchIndexes", prior._id, { grantId, stagedAt: undefined });
    }
    return null;
  },
});

export const checkLayeredSearchApproval = internalQuery({
  args: { index: layeredSearchIndex }, returns: v.null(),
  handler: async (ctx, { index }) => {
    await requireApprovedSearch(ctx, index);
    return null;
  },
});

export const commitLayeredSearch = internalMutation({
  args: { index: layeredSearchIndex }, returns: v.null(),
  handler: async (ctx, { index }) => {
    const approved = await requireApprovedSearch(ctx, index);
    for (const chunk of index.chunks) {
      if ((await findLayerObject(ctx, chunk.sha256))?.byteSize !== chunk.byteSize) {
        throw new Error("LAYERED_SEARCH_CHUNK_UNAVAILABLE");
      }
    }
    if (approved.stagedAt === undefined) {
      await ctx.db.patch("layeredContentSearchIndexes", approved._id, { stagedAt: Date.now() });
    }
    return null;
  },
});

export const withdrawLayeredSearch = internalMutation({
  args: { digest: v.string() }, returns: v.null(),
  handler: async (ctx, { digest }) => {
    if (!layeredContentEnabled()) throw new Error("LAYERED_CONTENT_DISABLED");
    if (!SHA256.test(digest)) throw new Error("INVALID_LAYERED_SEARCH_INDEX");
    const existing = await findLayeredSearch(ctx, digest);
    if (existing && existing.withdrawnAt === undefined) {
      await ctx.db.patch("layeredContentSearchIndexes", existing._id, { withdrawnAt: Date.now() });
    }
    return null;
  },
});

const selectableSearchIndex = v.object({
  index: layeredSearchIndex, access: layerAccess, locale: v.string(), publisher: v.string(),
});
export const getLayeredSearchIndexes = query({
  args: {
    localQaKey, schemaVersion: v.literal(3), arabicManifestSHA256: v.string(), translationManifestSHA256: v.optional(v.string()),
    locale: v.optional(v.string()),
  },
  returns: v.array(selectableSearchIndex),
  handler: async (ctx, { localQaKey, arabicManifestSHA256, translationManifestSHA256, locale }) => {
    if (locale !== undefined && canonicalizeLocaleTag(locale) !== locale) return [];
    const selection = await readInstalledLayers(ctx, localQaKey, arabicManifestSHA256, translationManifestSHA256);
    if (!selection) return [];
    const base = selection.arabic.release;
    let translation = selection.translation;
    if (!translationManifestSHA256 && locale && locale !== "ar") {
      const pointer = await findLayeredLocale(ctx, base.manifest.collectionId, base.arabicContentSHA256, locale);
      const layer = await loaded(ctx, pointer?.releaseId);
      if (layer && isTranslation(layer, base)) {
        translation = await readableLayer(ctx, layer, await layerReader(ctx, localQaKey), Date.now());
      }
    }
    const indexes = [];
    for (const layer of [selection.arabic, translation]) {
      if (!layer || layer.release.manifest.kind === "pack" && locale && layer.release.manifest.locale !== locale) continue;
      const registered = await findLayeredSearch(ctx, layer.release.manifestSHA256);
      if (registered?.stagedAt !== undefined && registered.withdrawnAt === undefined &&
        registered.grantId === layer.release.grantId) indexes.push({
        index: registered.index,
        access: { ...layer.access, expiresAt: Math.min(selection.arabic.access.expiresAt, layer.access.expiresAt) },
        locale: layer.release.manifest.locale,
        publisher: layer.release.manifest.edition.publisher,
      });
    }
    return indexes;
  },
});

async function registeredArtifactForGrant(ctx: QueryCtx, layerManifestSHA256: string,
  grantId: Id<"contentReleaseGrants">, sha256: string, corpusObject: ArtifactReceipt | undefined, authorizedUntil: number) {
  const search = corpusObject ? null : await findLayeredSearch(ctx, layerManifestSHA256);
  const searchObject = search?.stagedAt !== undefined && search.withdrawnAt === undefined &&
    search.grantId === grantId ? search.index.chunks.find(object => object.sha256 === sha256) : undefined;
  const receipt = corpusObject ?? searchObject;
  if (!receipt) return null;
  const object = await findLayerObject(ctx, sha256);
  if (!object || object.byteSize !== receipt.byteSize) return null;
  return {
    ...receipt,
    ...("storage" in object ? { storage: object.storage } : { storageId: object.storageId }),
    authorizedUntil,
    ...(corpusObject ? {} : { binary: true as const }),
  };
}

type ArtifactAuthorization = {
  localQaKey?: string;
  arabicManifestSHA256: string;
  layerManifestSHA256: string;
  sha256: string;
};

async function authorizeCompactArtifact(ctx: QueryCtx, args: ArtifactAuthorization) {
  const { arabicManifestSHA256, layerManifestSHA256, sha256 } = args;
  const baseObject = arabicManifestSHA256 === layerManifestSHA256;
  if (!compactArtifactAuthorityEnabled()) return undefined;
  const reader = await layerReader(ctx, args.localQaKey);
  if (!reader.identity?.subject) return null;
  const baseCompact = await artifactAuthorityByManifest(ctx, arabicManifestSHA256);
  const baseFull = baseCompact ? null : await findLayer(ctx, arabicManifestSHA256);
  const base = baseCompact ? fromArtifactAuthority(baseCompact) : baseFull;
  if (!base || base.manifest.kind !== "base") return null;
  const now = Date.now();
  const readBase = (queryCtx: QueryCtx, id: Id<"layeredContentReleases">) =>
    id === base._id ? Promise.resolve(base) : loadArtifactAuthority(queryCtx, id);
  const arabic = await readableLayer(ctx, base, reader, now, readBase);
  if (!arabic) return null;
  const selectedCompact = baseObject ? baseCompact : await artifactAuthorityByManifest(ctx, layerManifestSHA256);
  const selectedFull = baseObject ? baseFull : selectedCompact ? null : await findLayer(ctx, layerManifestSHA256);
  const selected = baseObject ? base : selectedCompact ? fromArtifactAuthority(selectedCompact) : selectedFull;
  if (!selected || !baseObject && !isTranslation(selected, base)) return null;
  const layer = baseObject ? arabic : await readableLayer(ctx, selected, reader, now, readBase);
  if (!layer || !baseObject && hasTranslatedOutline(selected.manifest) &&
      !sameProtectedSubject(arabic.access.protectedAccountSubject, layer.access.protectedAccountSubject)) return null;
  let corpusObject: ArtifactReceipt | undefined;
  if (selectedCompact) {
    const membership = await artifactMembership(ctx, selectedCompact, sha256);
    if (membership.state === "invalid") return null;
    if (membership.state === "found") corpusObject = membership.receipt;
  } else if (selectedFull) {
    corpusObject = layerObjects(selectedFull.manifest).find(object => object.sha256 === sha256);
  }
  return registeredArtifactForGrant(ctx, layerManifestSHA256, layer.release.grantId, sha256, corpusObject,
    Math.min(layer.access.expiresAt, arabic.access.expiresAt));
}

export async function authorizeArtifact(ctx: QueryCtx, args: ArtifactAuthorization) {
  const { localQaKey, arabicManifestSHA256, layerManifestSHA256, sha256 } = args;
  if (!layeredContentEnabled() || ![arabicManifestSHA256, layerManifestSHA256, sha256].every(digest => SHA256.test(digest))) return null;
  const compact = await authorizeCompactArtifact(ctx, args);
  if (compact !== undefined) return compact;
  const baseObject = arabicManifestSHA256 === layerManifestSHA256;
  const access = await readInstalledLayers(ctx, localQaKey, arabicManifestSHA256, baseObject ? undefined : layerManifestSHA256);
  const layer = baseObject ? access?.arabic : access?.translation;
  if (!access || !layer) return null;
  const corpusObject = layerObjects(layer.release.manifest).find(object => object.sha256 === sha256);
  return registeredArtifactForGrant(ctx, layerManifestSHA256, layer.release.grantId, sha256, corpusObject,
    Math.min(layer.access.expiresAt, access.arabic.access.expiresAt));
}

export const authorizeLayeredArtifact = internalQuery({
  args: { localQaKey, arabicManifestSHA256: v.string(), layerManifestSHA256: v.string(), sha256: v.string() },
  returns: v.union(v.null(),
    v.object({ ...storedLayerObject.fields, authorizedUntil: v.number(), binary: v.optional(v.literal(true)) }),
    v.object({ ...r2LayerObject.fields, authorizedUntil: v.number(), binary: v.optional(v.literal(true)) })),
  handler: authorizeArtifact,
});

const resolvedPassage = v.object({
  ...passageLocation.fields, indexSHA256: v.string(), volumeId: v.string(),
  savedHadithId: v.union(v.id("hadiths"), v.null()),
  legacyAnchor: v.union(v.null(), v.object({
    provider: v.string(), collectionSlug: v.string(), providerHadithId: v.string(),
  })),
});

async function unambiguousLegacy(ctx: QueryCtx, collectionId: string, canonicalId: string) {
  const matches = await ctx.db.query("layeredContentAliases").withIndex("by_passage_kind", q =>
    q.eq("collectionId", collectionId).eq("canonicalId", canonicalId).eq("address.kind", "legacy")).take(2);
  return matches.length === 1 && matches[0].address.kind === "legacy" ? matches[0].address : null;
}

async function resolvePassage(ctx: QueryCtx, release: Doc<"layeredContentReleases">,
  canonicalId: string, legacy: Extract<CorpusAddress, {kind: "legacy"}> | null, bucketReads?: LocatorBucketReads) {
  const location = await findPassage(ctx, release, canonicalId, bucketReads);
  const shard = location && release.manifest.shards[location.shard];
  if (!location || !shard) return null;
  const saved = legacy ? await findLegacyHadith(ctx, legacy) : null;
  const legacyAnchor = legacy && saved ? {
    provider: legacy.provider, collectionSlug: legacy.collectionSlug, providerHadithId: legacy.providerHadithId,
  } : null;
  return { ...location, indexSHA256: shard.index.sha256, volumeId: shard.volumeId,
    savedHadithId: saved?._id ?? null, legacyAnchor };
}

export const getLayeredLegacyAnchors = query({
  args: { localQaKey, schemaVersion: v.literal(3), arabicManifestSHA256: v.string(), canonicalIds: v.array(v.string()) },
  returns: v.array(resolvedPassage),
  handler: async (ctx, { localQaKey, arabicManifestSHA256, canonicalIds }) => {
    if (canonicalIds.length > 32 || canonicalIds.some(id => !CORPUS_ID.test(id))) return [];
    const installed = await readInstalledLayers(ctx, localQaKey, arabicManifestSHA256);
    if (!installed) return [];
    const { release } = installed.arabic;
    const bucketReads: LocatorBucketReads = new Map();
    const matches = await Promise.all([...new Set(canonicalIds)].map(async canonicalId => {
      const legacy = await unambiguousLegacy(ctx, release.manifest.collectionId, canonicalId);
      return legacy ? resolvePassage(ctx, release, canonicalId, legacy, bucketReads) : null;
    }));
    return matches.flatMap(match => match?.legacyAnchor ? [match] : []);
  },
});

export const listLayeredReviewedAliases = query({
  args: { localQaKey, schemaVersion: v.literal(3), arabicManifestSHA256: v.string(), after: v.optional(v.string()) },
  returns: v.union(v.null(), v.object({
    items: v.array(v.object({ location: resolvedPassage, canonical: v.boolean() })),
    next: v.union(v.null(), v.string()),
  })),
  handler: async (ctx, { localQaKey, arabicManifestSHA256, after }) => {
    if (after !== undefined && after.length > 4096) return null;
    const installed = await readInstalledLayers(ctx, localQaKey, arabicManifestSHA256);
    if (!installed) return null;
    const { release } = installed.arabic;
    const collectionId = release.manifest.collectionId;
    const page = await ctx.db.query("layeredContentAliases").withIndex("by_collection_kind", q =>
      q.eq("collectionId", collectionId).eq("address.kind", "legacy"))
      .paginate({ cursor: after ?? null, numItems: 32 });
    const bucketReads: LocatorBucketReads = new Map();
    const items = await Promise.all(page.page.map(async alias => {
      if (alias.address.kind !== "legacy") return null;
      const location = await resolvePassage(ctx, release, alias.canonicalId, alias.address, bucketReads);
      if (!location?.legacyAnchor) return null;
      return { location, canonical: await unambiguousLegacy(ctx, collectionId, alias.canonicalId) !== null };
    }));
    return { items: items.filter(item => item !== null), next: page.isDone ? null : page.continueCursor };
  },
});

export const locateLayeredPassage = query({
  args: { localQaKey, schemaVersion: v.literal(3), arabicManifestSHA256: v.string(),
    target: v.union(v.object({ canonicalId: v.string() }), corpusAddress) },
  returns: v.union(v.null(), resolvedPassage),
  handler: async (ctx, { localQaKey, arabicManifestSHA256, target }) => {
    const installed = await readInstalledLayers(ctx, localQaKey, arabicManifestSHA256);
    if (!installed) return null;
    const { release } = installed.arabic;
    let key;
    try { key = "kind" in target ? addressKey(target) : null; } catch { return null; }
    const alias = key ? await findAlias(ctx, key) : null;
    if (key && (!alias || alias.collectionId !== release.manifest.collectionId)) return null;
    const canonicalId = "canonicalId" in target ? target.canonicalId : alias?.canonicalId;
    if (!canonicalId || !CORPUS_ID.test(canonicalId)) return null;

    // A canonical passage may have several reviewed aliases. Return an old
    // Saved ID only for the exact address or one unambiguous legacy address.
    const legacy = alias?.address.kind === "legacy" ? alias.address :
      await unambiguousLegacy(ctx, release.manifest.collectionId, canonicalId);
    return resolvePassage(ctx, release, canonicalId, legacy);
  },
});
