import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { internalAction, internalMutation, internalQuery, type MutationCtx, type QueryCtx } from "./_generated/server";
import { findPointer } from "./contentReleases";
import {
  findAlias, findLayer, findLayeredLocale, findLayerObject, findLayeredOutline, findLegacyHadith,
  findLocationBucket, findPassage,
} from "./layeredContent";
import {
  describeArtifact, encodeLayeredJSON, layerManifestReceipt, validateLayerManifest, verifyArabicLayer, verifyTranslationLayer,
} from "./lib/layeredContent";
import { publisherMembership, recordPublisherMembership } from "./lib/layeredCoverage";
import { LAYERED_LIMITS, type ArabicManifest, type ArtifactReceipt, layerManifestValidator } from "./lib/layeredContentContract";
import {
  addressKey, corpusAddress, reviewedAliasLookup, reviewedCrosswalk, validateReviewedCrosswalk,
} from "./lib/layeredContentReferences";
import { layeredR2Available, readLayeredR2 } from "./lib/layeredR2";
import {
  SHA256, layeredAudience, layeredContentEnabled, layeredGrant, layeredHeadingSummary, layeredHostedAccountOnly,
  layeredReleaseFields,
  layerObjects, locatorBucket, passageLocation, registeredLayerObject, storageDigest, storedLayerObject,
} from "./lib/layeredRelease";
import { canonicalJson } from "./lib/offlineDumps";
import { invalidateArtifactAuthority, materializeArtifactAuthority } from "./lib/layeredArtifactAuthority";
import { isLocalContentBackend } from "./lib/developmentContent";

type Location = Infer<typeof passageLocation>;
type Stored = Infer<typeof registeredLayerObject>;
const locationBatch = v.object({ bucket: v.number(), records: v.array(passageLocation) });
const baseStageFields = {
  manifest: layerManifestValidator, manifestSHA256: v.string(), grantId: v.id("contentReleaseGrants"),
};
const maxObjects = LAYERED_LIMITS.shardsPerLayer * 3;
const maxReviewBytes = 8 * 1024 * 1024;
const BATCH_SIZE = 16;

function requireLayeredContent() {
  if (!layeredContentEnabled()) throw new Error("LAYERED_CONTENT_DISABLED");
}

export const writeOutlineBatch = internalMutation({
  args: {
    arabicContentSHA256: v.string(),
    firstShard: v.number(),
    summaries: v.array(v.array(layeredHeadingSummary)),
  },
  returns: v.null(),
  handler: async (ctx, { arabicContentSHA256, firstShard, summaries }) => {
    requireLayeredContent();
    if (!SHA256.test(arabicContentSHA256) || !Number.isSafeInteger(firstShard) || firstShard < 0 ||
      firstShard + summaries.length > LAYERED_LIMITS.shardsPerLayer || summaries.length > BATCH_SIZE ||
      summaries.some(headings => headings.length > LAYERED_LIMITS.rowsPerShard)) {
      throw new Error("LAYERED_OUTLINE_SIZE");
    }
    for (const [offset, headings] of summaries.entries()) {
      const outlineShard = firstShard + offset;
      const existing = await findLayeredOutline(ctx, arabicContentSHA256, outlineShard);
      if (existing && canonicalJson(existing.headings) !== canonicalJson(headings)) {
        throw new Error("IMMUTABLE_LAYER_OUTLINE");
      }
      if (!existing) await ctx.db.insert("layeredContentOutline", { arabicContentSHA256, outlineShard, headings });
    }
    return null;
  },
});

async function recordMetrics(ctx: MutationCtx, operation: string) {
  if (process.env.HADITHLY_LAYERED_CONTENT_METRICS === "true") {
    console.info(JSON.stringify({ layeredContentMetrics: operation, ...(await ctx.meta.getTransactionMetrics()) }));
  }
}

export const issueLayerGrant = internalMutation({
  args: { licenseId: v.id("licenseRecords"), manifestSHA256: v.string(), expiresAt: v.number(), audience: layeredAudience },
  returns: v.id("contentReleaseGrants"),
  handler: async (ctx, { licenseId, manifestSHA256, expiresAt, audience }) => {
    requireLayeredContent();
    const now = Date.now();
    if (!SHA256.test(manifestSHA256) || !Number.isSafeInteger(expiresAt) || expiresAt <= now ||
      layeredHostedAccountOnly() && audience.kind !== "account" ||
      audience.kind === "account" && (!audience.tokenIdentifier.trim() || audience.tokenIdentifier.length > 512)) {
      throw new Error("INVALID_LAYER_GRANT");
    }
    const license = await ctx.db.get("licenseRecords", licenseId);
    const terms = license?.terms;
    if (terms?.kind !== "verified" || terms.verifiedAt > now || !terms.permitsDisplay ||
      !terms.permitsRedistribution || !terms.permitsOfflineDistribution) throw new Error("INVALID_LAYER_RIGHTS");
    const id = await ctx.db.insert("contentReleaseGrants", { licenseId, scope: {
      kind: "layer", manifestSHA256, expiresAt, audience,
    } });
    await recordMetrics(ctx, "issueGrant");
    return id;
  },
});

export const revokeLayerGrant = internalMutation({
  args: { grantId: v.id("contentReleaseGrants") },
  returns: v.null(),
  handler: async (ctx, { grantId }) => {
    requireLayeredContent();
    const grant = await ctx.db.get("contentReleaseGrants", grantId);
    if (grant && "kind" in grant.scope && grant.revokedAt === undefined) {
      await ctx.db.patch("contentReleaseGrants", grantId, { revokedAt: Date.now() });
    }
    return null;
  },
});

export const checkStagingGrant = internalQuery({
  args: baseStageFields,
  returns: v.boolean(),
  handler: async (ctx, release) => {
    requireLayeredContent();
    if (!await layeredGrant(ctx, release, Date.now())) return false;
    try {
      const receipt = await layerManifestReceipt(validateLayerManifest(release.manifest));
      return receipt.sha256 === release.manifestSHA256;
    } catch {
      return false;
    }
  },
});

export const stagingBaseManifest = internalQuery({
  args: { releaseId: v.id("layeredContentReleases"), arabicContentSHA256: v.string() },
  returns: v.union(v.null(), layerManifestValidator),
  handler: async (ctx, { releaseId, arabicContentSHA256 }) => {
    requireLayeredContent();
    const release = await ctx.db.get("layeredContentReleases", releaseId);
    return release?.manifest.kind === "base" && release.arabicContentSHA256 === arabicContentSHA256 &&
      await layeredGrant(ctx, release, Date.now()) ? release.manifest : null;
  },
});

async function availableObject(ctx: QueryCtx, object: Stored | null | undefined): Promise<Stored | null> {
  if (!object) return null;
  const { sha256, byteSize } = object;
  if ("storage" in object) return layeredR2Available() ? { sha256, byteSize, storage: "r2" } : null;
  const file = await ctx.db.system.get("_storage", object.storageId);
  return file?.size === byteSize && file.sha256 === storageDigest(sha256)
    ? { sha256, byteSize, storageId: object.storageId } : null;
}

export const reusableObjects = internalQuery({
  args: { digests: v.array(v.string()) },
  returns: v.array(registeredLayerObject),
  handler: async (ctx, { digests }) => {
    requireLayeredContent();
    if (digests.length > maxObjects || digests.some(digest => !SHA256.test(digest))) {
      throw new Error("INVALID_LAYER_OBJECT_BATCH");
    }
    const objects = [];
    for (let start = 0; start < digests.length; start += BATCH_SIZE) {
      const batch = await Promise.all(digests.slice(start, start + BATCH_SIZE).map(async digest => {
        return availableObject(ctx, await findLayerObject(ctx, digest));
      }));
      objects.push(...batch.filter(object => object !== null));
    }
    return objects;
  },
});

export const registerLayerObjects = internalMutation({
  args: { objects: v.array(registeredLayerObject) },
  returns: v.null(),
  handler: async (ctx, { objects }) => {
    requireLayeredContent();
    if (objects.length > BATCH_SIZE) throw new Error("INVALID_LAYER_OBJECT_BATCH");
    for (const object of objects) {
      if (!SHA256.test(object.sha256) || !Number.isSafeInteger(object.byteSize) ||
        object.byteSize <= 0 || object.byteSize > LAYERED_LIMITS.packBytes || !await availableObject(ctx, object)) {
        throw new Error("LAYER_STORAGE_RECEIPT_MISMATCH");
      }
      const existing = await findLayerObject(ctx, object.sha256);
      if (!existing) await ctx.db.insert("layeredContentObjects", object);
      else if (existing.byteSize !== object.byteSize) throw new Error("LAYER_STORAGE_RECEIPT_MISMATCH");
      else if (!await availableObject(ctx, existing)) {
        await ctx.db.replace("layeredContentObjects", existing._id, object);
      }
    }
    await recordMetrics(ctx, "registerObjects");
    return null;
  },
});

export const writeLocationBatch = internalMutation({
  args: { locatorSHA256: v.string(), locations: v.array(locationBatch) },
  returns: v.null(),
  handler: async (ctx, { locatorSHA256, locations }) => {
    requireLayeredContent();
    if (locations.length > BATCH_SIZE || !SHA256.test(locatorSHA256) ||
      locations.some(batch => batch.records.length > LAYERED_LIMITS.rowsPerShard)) throw new Error("INVALID_LOCATION_BATCH");
    for (const location of locations) {
      const existing = await findLocationBucket(ctx, locatorSHA256, location.bucket);
      if (!existing) await ctx.db.insert("layeredContentLocations", { locatorSHA256, ...location });
      else if (canonicalJson(existing.records) !== canonicalJson(location.records)) throw new Error("IMMUTABLE_LOCATOR");
    }
    await recordMetrics(ctx, "writeLocator");
    return null;
  },
});

export const reusableReview = internalQuery({
  args: { manifestSHA256: v.string(), sha256: v.string(), byteSize: v.number() },
  returns: v.union(v.null(), storedLayerObject),
  handler: async (ctx, { manifestSHA256, sha256, byteSize }) => {
    requireLayeredContent();
    if (!SHA256.test(manifestSHA256) || !SHA256.test(sha256)) return null;
    const release = await findLayer(ctx, manifestSHA256);
    const receipt = release?.reviewReceipt;
    if (release && (receipt?.sha256 !== sha256 || receipt.byteSize !== byteSize)) {
      throw new Error("IMMUTABLE_LAYER_REVIEW");
    }
    const file = receipt ? await ctx.db.system.get("_storage", receipt.storageId) : null;
    return receipt?.sha256 === sha256 && receipt.byteSize === byteSize &&
      file?.size === byteSize && file.sha256 === storageDigest(sha256) ? receipt : null;
  },
});

export const commitLayer = internalMutation({
  args: { release: v.object(layeredReleaseFields), membership: v.optional(publisherMembership) },
  returns: v.id("layeredContentReleases"),
  handler: async (ctx, { release, membership }) => {
    requireLayeredContent();
    if (!await layeredGrant(ctx, release, Date.now())) throw new Error("LAYER_GRANT_MISMATCH");
    const existing = await findLayer(ctx, release.manifestSHA256);
    const { reviewReceipt, ...metadata } = release;
    if (reviewReceipt) {
      const file = await ctx.db.system.get("_storage", reviewReceipt.storageId);
      if (file?.size !== reviewReceipt.byteSize || file.sha256 !== storageDigest(reviewReceipt.sha256)) {
        throw new Error("LAYER_REVIEW_UNAVAILABLE");
      }
    }
    if (existing) {
      const { _id, _creationTime, publishedAt, withdrawnAt, expiredAt, reviewReceipt: priorReview, ...stored } = existing;
      if (canonicalJson(stored) !== canonicalJson(metadata) ||
        priorReview?.sha256 !== reviewReceipt?.sha256 || priorReview?.byteSize !== reviewReceipt?.byteSize) {
        throw new Error("IMMUTABLE_LAYER_RELEASE");
      }
      if (reviewReceipt && priorReview && reviewReceipt.storageId !== priorReview.storageId &&
        !await ctx.db.system.get("_storage", priorReview.storageId)) {
        await ctx.db.patch("layeredContentReleases", _id, { reviewReceipt });
      }
      await recordPublisherMembership(ctx, _id, release, membership);
      return _id;
    }
    const id = await ctx.db.insert("layeredContentReleases", release);
    await recordPublisherMembership(ctx, id, release, membership);
    await recordMetrics(ctx, "commitLayer");
    return id;
  },
});

function buildLocations(indexes: Awaited<ReturnType<typeof verifyArabicLayer>>["indexes"]) {
  const records = [...indexes.values()].flatMap(index => [...index.ids].map(([canonicalId, row]) => ({
    canonicalId, row, shard: index.order,
  })));
  for (let bits = 5; bits <= 12; bits++) {
    const buckets = new Map<number, Location[]>();
    for (const record of records) {
      const key = locatorBucket(record.canonicalId, bits);
      const bucket = buckets.get(key);
      if (bucket) bucket.push(record);
      else buckets.set(key, [record]);
    }
    if ([...buckets.values()].every(bucket => bucket.length <= LAYERED_LIMITS.rowsPerShard)) {
      return { bits, locations: [...buckets].map(([bucket, members]) => ({ bucket, records: members })) };
    }
  }
  throw new Error("LOCATOR_BUCKET_LIMIT");
}

export const stageLayer = internalAction({
  args: { manifest: layerManifestValidator, grantId: v.id("contentReleaseGrants"), objects: v.array(registeredLayerObject),
    arabicReleaseId: v.optional(v.id("layeredContentReleases")), reviewReceipt: v.optional(storedLayerObject) },
  returns: v.id("layeredContentReleases"),
  handler: async (ctx, { manifest, grantId, objects, arabicReleaseId, reviewReceipt }): Promise<Id<"layeredContentReleases">> => {
    requireLayeredContent();
    if (objects.length > maxObjects || manifest.shards.length > LAYERED_LIMITS.shardsPerLayer ||
      manifest.kind === "base" && manifest.outline.length > LAYERED_LIMITS.shardsPerLayer) throw new Error("LAYER_SIZE_LIMIT");
    const { sha256: manifestSHA256, byteSize } = await layerManifestReceipt(manifest);
    if (byteSize > LAYERED_LIMITS.manifestBytes) throw new Error("LAYER_SIZE_LIMIT");
    const staging = { manifest, manifestSHA256, grantId };
    if (!await ctx.runQuery(internal.layeredContentAdmin.checkStagingGrant, staging)) throw new Error("LAYER_GRANT_MISMATCH");

    const requested = new Map(layerObjects(manifest).map(receipt => [receipt.sha256, receipt]));
    const inputs = new Map(objects.map(object => [object.sha256, object]));
    if (inputs.size !== objects.length || objects.some(object => requested.get(object.sha256)?.byteSize !== object.byteSize)) {
      throw new Error("LAYER_OBJECT_MISMATCH");
    }
    const getReusable = async (receipts: ArtifactReceipt[]): Promise<Stored[]> => {
      return await ctx.runQuery(internal.layeredContentAdmin.reusableObjects, { digests: receipts.map(receipt => receipt.sha256) });
    };
    const read = async (receipt: ArtifactReceipt): Promise<Uint8Array> => {
      const source = inputs.get(receipt.sha256);
      if (source && "storage" in source) {
        const data = await readLayeredR2(receipt);
        if (!data) throw new Error("MISSING_LAYER_OBJECT");
        return data;
      }
      const blob = source ? await ctx.storage.get(source.storageId) : null;
      if (!blob || blob.size !== receipt.byteSize) throw new Error("MISSING_LAYER_OBJECT");
      return new Uint8Array(await blob.arrayBuffer());
    };
    const known = await getReusable([...requested.values()].filter(receipt => !inputs.has(receipt.sha256)));
    for (const object of known) inputs.set(object.sha256, object);

    let baseDigest: string;
    let membership: Awaited<ReturnType<typeof verifyTranslationLayer>> | undefined;
    let locationIndex: ReturnType<typeof buildLocations> | undefined;
    let outlineSummaries: Awaited<ReturnType<typeof verifyArabicLayer>>["outlineSummaries"] = [];
    if (manifest.kind === "base") {
      if (arabicReleaseId || reviewReceipt) throw new Error("UNEXPECTED_ARABIC_DEPENDENCY");
      const verified = await verifyArabicLayer(manifest, read);
      baseDigest = verified.contentSHA256;
      locationIndex = buildLocations(verified.indexes);
      outlineSummaries = verified.outlineSummaries;
    } else {
      if (!arabicReleaseId || !reviewReceipt || !SHA256.test(reviewReceipt.sha256) ||
        reviewReceipt.byteSize <= 0 || reviewReceipt.byteSize > maxReviewBytes) throw new Error("MISSING_TRANSLATION_REVIEW");
      const arabic = await ctx.runQuery(internal.layeredContentAdmin.stagingBaseManifest, {
        releaseId: arabicReleaseId, arabicContentSHA256: manifest.arabicContentSHA256,
      }) as ArabicManifest | null;
      if (!arabic) throw new Error("INELIGIBLE_ARABIC_DEPENDENCY");
      for (const object of await getReusable(layerObjects(arabic))) {
        inputs.set(object.sha256, object);
      }
      const verified = await verifyArabicLayer(arabic, read);
      const blob = await ctx.storage.get(reviewReceipt.storageId);
      if (!blob || blob.size !== reviewReceipt.byteSize) throw new Error("MISSING_TRANSLATION_REVIEW");
      const reviewBytes = new Uint8Array(await blob.arrayBuffer());
      const digest = await crypto.subtle.digest("SHA-256", reviewBytes);
      if (btoa(String.fromCharCode(...new Uint8Array(digest))) !== storageDigest(reviewReceipt.sha256)) {
        throw new Error("TRANSLATION_REVIEW_DIGEST_MISMATCH");
      }
      const passages = new Set([...verified.indexes.values()].flatMap(index => [...index.ids.keys()]));
      const reviewed = reviewedAliasLookup(JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(reviewBytes)),
        (collectionId, canonicalId) => collectionId === arabic.collectionId && passages.has(canonicalId));
      membership = await verifyTranslationLayer(manifest, read, verified, reviewed);
      baseDigest = verified.contentSHA256;
    }
    for (let start = 0; start < objects.length; start += BATCH_SIZE) {
      await ctx.runMutation(internal.layeredContentAdmin.registerLayerObjects, { objects: objects.slice(start, start + BATCH_SIZE) });
    }
    for (let firstShard = 0; firstShard < outlineSummaries.length; firstShard += BATCH_SIZE) {
      await ctx.runMutation(internal.layeredContentAdmin.writeOutlineBatch, {
        arabicContentSHA256: baseDigest, firstShard, summaries: outlineSummaries.slice(firstShard, firstShard + BATCH_SIZE),
      });
    }
    let locator;
    if (locationIndex) {
      const { sha256 } = await describeArtifact(encodeLayeredJSON(manifest.shards.map(shard => shard.index.sha256)));
      locator = { sha256, bits: locationIndex.bits };
      for (let start = 0; start < locationIndex.locations.length; start += BATCH_SIZE) {
        await ctx.runMutation(internal.layeredContentAdmin.writeLocationBatch, {
          locatorSHA256: locator.sha256, locations: locationIndex.locations.slice(start, start + BATCH_SIZE),
        });
      }
    }
    return await ctx.runMutation(internal.layeredContentAdmin.commitLayer, { release: {
      ...staging, arabicContentSHA256: baseDigest, locator, reviewReceipt,
    }, membership });
  },
});

async function layerPointer(ctx: MutationCtx, release: Doc<"layeredContentReleases">) {
  const { collectionId, kind, locale } = release.manifest;
  if (kind === "base") {
    const pointer = await findPointer(ctx, collectionId);
    return { releaseId: pointer?.layeredArabicReleaseId,
      set: async (releaseId?: Id<"layeredContentReleases">, layeredVisibleTo?: string) => {
        const selection = { layeredActive: !!releaseId, layeredArabicReleaseId: releaseId, layeredVisibleTo };
        if (pointer) await ctx.db.patch("contentReleasePointers", pointer._id, selection);
        else if (releaseId) await ctx.db.insert("contentReleasePointers", {
          collectionSlug: collectionId, active: false, ...selection,
        });
      } };
  }
  const pointer = await findLayeredLocale(ctx, collectionId, release.arabicContentSHA256, locale);
  const slot = release.manifest.translatedOutline === undefined ? "releaseId" : "translatedOutlineReleaseId";
  return { releaseId: pointer?.[slot], set: async (releaseId?: Id<"layeredContentReleases">) => {
    const selection = { [slot]: releaseId };
    if (pointer) await ctx.db.patch("layeredContentLocales", pointer._id, selection);
    else if (releaseId) await ctx.db.insert("layeredContentLocales", {
      collectionId, arabicContentSHA256: release.arabicContentSHA256, locale, ...selection,
    });
  } };
}

async function availableReleaseObjects(ctx: QueryCtx, release: Doc<"layeredContentReleases">): Promise<Stored[]> {
  const unique = [...new Map(layerObjects(release.manifest).map(object => [object.sha256, object])).values()];
  const objects: Stored[] = [];
  for (let start = 0; start < unique.length; start += BATCH_SIZE) {
    const batch = unique.slice(start, start + BATCH_SIZE);
    const present = await Promise.all(batch.map(async receipt => {
      const object = await findLayerObject(ctx, receipt.sha256);
      return object?.byteSize === receipt.byteSize ? availableObject(ctx, object) : null;
    }));
    for (const object of present) {
      if (!object) throw new Error("LAYER_ARTIFACT_UNAVAILABLE");
      objects.push(object);
    }
  }
  if (release.reviewReceipt) {
    const { sha256, byteSize, storageId } = release.reviewReceipt;
    const file = await ctx.db.system.get("_storage", storageId);
    if (file?.size !== byteSize || file.sha256 !== storageDigest(sha256)) throw new Error("LAYER_REVIEW_UNAVAILABLE");
  }
  return objects;
}

async function activationCandidate(ctx: QueryCtx, releaseId: Id<"layeredContentReleases">, now: number) {
  const release = await ctx.db.get("layeredContentReleases", releaseId);
  const grant = release ? await layeredGrant(ctx, release, now) : null;
  if (!release || !grant) throw new Error("LAYER_UNAVAILABLE");
  let objects = await availableReleaseObjects(ctx, release);
  if (release.manifest.kind === "pack") {
    const pointer = await findPointer(ctx, release.manifest.collectionId);
    const base = pointer?.layeredArabicReleaseId ? await ctx.db.get("layeredContentReleases", pointer.layeredArabicReleaseId) : null;
    const baseGrant = base && await layeredGrant(ctx, base, now);
    if (!base || base.arabicContentSHA256 !== release.arabicContentSHA256 || !baseGrant) {
      throw new Error("INELIGIBLE_ARABIC_DEPENDENCY");
    }
    if (release.manifest.translatedOutline !== undefined && (
      grant.audience.kind !== "account" || baseGrant.audience.kind !== "account" ||
      baseGrant.audience.tokenIdentifier !== grant.audience.tokenIdentifier
    )) throw new Error("INELIGIBLE_TRANSLATED_OUTLINE_AUDIENCE");
    objects = objects.concat(await availableReleaseObjects(ctx, base));
  }
  const r2 = new Map(objects.filter(object => "storage" in object).map(({ sha256, byteSize }) =>
    [sha256, { sha256, byteSize, storage: "r2" as const }]));
  return { release, grant, r2: [...r2.values()].sort((left, right) => left.sha256.localeCompare(right.sha256)) };
}

async function patchLayerLifecycle(ctx: MutationCtx, releaseId: Id<"layeredContentReleases">,
  values: Partial<Pick<Doc<"layeredContentReleases">, "grantId" | "publishedAt" | "withdrawnAt" | "expiredAt">>) {
  await invalidateArtifactAuthority(ctx, releaseId);
  await ctx.db.patch("layeredContentReleases", releaseId, values);
}

export const renewExpiredLayerGrant = internalMutation({
  args: {
    manifestSHA256: v.string(), expectedGrantId: v.id("contentReleaseGrants"), expiresAt: v.number(),
  },
  returns: v.id("contentReleaseGrants"),
  handler: async (ctx, { manifestSHA256, expectedGrantId, expiresAt }) => {
    requireLayeredContent();
    const now = Date.now();
    if (!SHA256.test(manifestSHA256) || !Number.isSafeInteger(expiresAt) ||
      expiresAt <= now || expiresAt - now > 24 * 60 * 60 * 1000) throw new Error("INVALID_LAYER_RENEWAL");
    const release = await findLayer(ctx, manifestSHA256);
    const prior = await ctx.db.get("contentReleaseGrants", expectedGrantId);
    if (!release || release.withdrawnAt !== undefined || !prior || prior.revokedAt !== undefined ||
      !("kind" in prior.scope) || prior.scope.manifestSHA256 !== manifestSHA256 ||
      prior.scope.audience.kind !== "account" || prior.scope.expiresAt > now) {
      throw new Error("LAYER_GRANT_NOT_RENEWABLE");
    }
    if (release.grantId !== expectedGrantId) {
      const current = await layeredGrant(ctx, release, now);
      if (current?.expiresAt === expiresAt && canonicalJson(current.audience) === canonicalJson(prior.scope.audience)) {
        return release.grantId;
      }
      throw new Error("LAYER_GRANT_CHANGED");
    }
    const grantId = await ctx.db.insert("contentReleaseGrants", {
      licenseId: prior.licenseId, scope: { ...prior.scope, expiresAt },
    });
    if (!await layeredGrant(ctx, { ...release, expiredAt: undefined, grantId }, now)) {
      throw new Error("INVALID_LAYER_RIGHTS");
    }
    const pointer = await layerPointer(ctx, release);
    if (pointer.releaseId === release._id) await pointer.set();
    await patchLayerLifecycle(ctx, release._id, { grantId, expiredAt: undefined, publishedAt: undefined });
    await recordMetrics(ctx, "renewExpiredGrant");
    return grantId;
  },
});

export const activationR2Objects = internalQuery({
  args: { releaseId: v.id("layeredContentReleases") },
  returns: v.array(registeredLayerObject),
  handler: async (ctx, { releaseId }) => {
    requireLayeredContent();
    return (await activationCandidate(ctx, releaseId, Date.now())).r2;
  },
});

const activationArgs = {
  releaseId: v.id("layeredContentReleases"), expectedActiveManifestSHA256: v.union(v.null(), v.string()),
};

export const activateHostedLayer = internalAction({
  args: activationArgs,
  returns: v.null(),
  handler: async (ctx, args): Promise<null> => {
    const r2 = await ctx.runQuery(internal.layeredContentAdmin.activationR2Objects, { releaseId: args.releaseId });
    if (!r2.length) throw new Error("LAYER_R2_ACTIVATION_UNAVAILABLE");
    for (let start = 0; start < r2.length; start += 4) {
      const verified = await Promise.all(r2.slice(start, start + 4).map(readLayeredR2));
      if (verified.includes(null)) throw new Error("LAYER_ARTIFACT_UNAVAILABLE");
    }
    const proof = await describeArtifact(encodeLayeredJSON(r2));
    return ctx.runMutation(internal.layeredContentAdmin.activateLayer, {
      ...args, r2Receipt: { sha256: proof.sha256, verifiedAt: Date.now() },
    });
  },
});

export const activateLayer = internalMutation({
  args: { ...activationArgs, r2Receipt: v.optional(v.object({ sha256: v.string(), verifiedAt: v.number() })) },
  returns: v.null(),
  handler: async (ctx, { releaseId, expectedActiveManifestSHA256, r2Receipt }) => {
    requireLayeredContent();
    const now = Date.now();
    const { release, grant, r2 } = await activationCandidate(ctx, releaseId, now);
    if (r2.length && (!r2Receipt || r2Receipt.verifiedAt > now || now - r2Receipt.verifiedAt > 60_000 ||
      (await describeArtifact(encodeLayeredJSON(r2))).sha256 !== r2Receipt.sha256)) throw new Error("LAYER_R2_ACTIVATION_UNAVAILABLE");
    const pointer = await layerPointer(ctx, release);
    if (pointer.releaseId === releaseId) {
      await materializeArtifactAuthority(ctx, release, grant.expiresAt);
      return null;
    }
    const current = pointer.releaseId ? await ctx.db.get("layeredContentReleases", pointer.releaseId) : null;
    if ((current?.manifestSHA256 ?? null) !== expectedActiveManifestSHA256) throw new Error("LAYER_POINTER_CHANGED");
    await pointer.set(releaseId, grant.audience.kind === "account" ? grant.audience.tokenIdentifier : undefined);
    if (release.publishedAt === undefined) {
      await patchLayerLifecycle(ctx, releaseId, { publishedAt: now });
      await ctx.scheduler.runAt(grant.expiresAt, internal.layeredContentAdmin.expireLayer, { releaseId });
    }
    await materializeArtifactAuthority(ctx, { ...release, publishedAt: release.publishedAt ?? now }, grant.expiresAt);
    await recordMetrics(ctx, "activateLayer");
    return null;
  },
});

export const publishLocalReadingAlternative = internalMutation({
  args: {
    releaseId: v.id("layeredContentReleases"),
    expectedAlternateManifestSHA256: v.string(),
    expectedPrimaryManifestSHA256: v.string(),
    expectedAlternativeReleaseIds: v.array(v.id("layeredContentReleases")),
  },
  returns: v.null(),
  handler: async (ctx, { releaseId, expectedAlternateManifestSHA256, expectedPrimaryManifestSHA256,
    expectedAlternativeReleaseIds }) => {
    if (!isLocalContentBackend(process.env.CONVEX_CLOUD_URL) ||
      process.env.HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY === "true") throw new Error("LOCAL_READING_ALTERNATIVE_ONLY");
    requireLayeredContent();
    if (!SHA256.test(expectedPrimaryManifestSHA256) || !SHA256.test(expectedAlternateManifestSHA256) ||
      expectedAlternativeReleaseIds.length > 2) throw new Error("INVALID_READING_ALTERNATIVES");
    const now = Date.now();
    const release = await ctx.db.get("layeredContentReleases", releaseId);
    if (release?.manifestSHA256 !== expectedAlternateManifestSHA256) throw new Error("LAYER_MANIFEST_CHANGED");
    const primary = await findLayer(ctx, expectedPrimaryManifestSHA256);
    if (!primary) throw new Error("LAYER_POINTER_CHANGED");
    if (primary.publishedAt === undefined || primary.manifest.kind !== "pack" || primary.manifest.translatedOutline ||
      release.publishedAt !== undefined || release.manifest.kind !== "pack" || release.manifest.translatedOutline ||
      !release.reviewReceipt || release.manifest.collectionId !== primary.manifest.collectionId ||
      release.manifest.locale !== primary.manifest.locale || release.arabicContentSHA256 !== primary.arabicContentSHA256 ||
      release.manifest.edition.editionId === primary.manifest.edition.editionId) {
      throw new Error("INELIGIBLE_LOCAL_READING_ALTERNATIVE");
    }
    const { collectionId, locale, edition } = release.manifest;
    const pointer = await findLayeredLocale(ctx, collectionId, release.arabicContentSHA256, locale);
    const previous = pointer?.readingAlternativeIds ?? [];
    if (!pointer || pointer.releaseId !== primary._id || previous.length !== expectedAlternativeReleaseIds.length ||
      previous.some((id, i) => id !== expectedAlternativeReleaseIds[i])) throw new Error("LAYER_POINTER_CHANGED");
    if (previous.length >= 2 || previous.includes(releaseId)) throw new Error("INVALID_READING_ALTERNATIVES");
    for (const id of previous) {
      const alternative = await ctx.db.get("layeredContentReleases", id);
      if (!alternative || alternative.manifest.edition.editionId === edition.editionId) {
        throw new Error("INELIGIBLE_LOCAL_READING_ALTERNATIVE");
      }
    }

    const basePointer = await findPointer(ctx, collectionId);
    const baseId = basePointer?.layeredArabicReleaseId;
    const base = baseId ? await ctx.db.get("layeredContentReleases", baseId) : null;
    const [baseGrant, primaryGrant, alternateGrant] = await Promise.all([
      base ? layeredGrant(ctx, base, now) : null, layeredGrant(ctx, primary, now), layeredGrant(ctx, release, now),
    ]);
    if (!basePointer?.layeredActive || !base || base.publishedAt === undefined || base.manifest.kind !== "base" ||
      base.manifest.collectionId !== collectionId || base.arabicContentSHA256 !== release.arabicContentSHA256 ||
      baseGrant?.audience.kind !== "account" || primaryGrant?.audience.kind !== "account" ||
      alternateGrant?.audience.kind !== "account" ||
      basePointer.layeredVisibleTo !== baseGrant.audience.tokenIdentifier ||
      baseGrant.audience.tokenIdentifier !== primaryGrant.audience.tokenIdentifier ||
      baseGrant.audience.tokenIdentifier !== alternateGrant.audience.tokenIdentifier) {
      throw new Error("INELIGIBLE_LOCAL_READING_ALTERNATIVE");
    }

    const { r2 } = await activationCandidate(ctx, releaseId, now);
    if (r2.length) throw new Error("LOCAL_READING_ALTERNATIVE_ONLY");
    await ctx.db.patch("layeredContentLocales", pointer._id, { readingAlternativeIds: [...previous, releaseId] });
    await patchLayerLifecycle(ctx, releaseId, { publishedAt: now });
    await ctx.scheduler.runAt(alternateGrant.expiresAt, internal.layeredContentAdmin.expireLayer, { releaseId });
    await recordMetrics(ctx, "publishLocalReadingAlternative");
    return null;
  },
});

export const setReadingAlternatives = internalMutation({
  args: {
    primaryManifestSHA256: v.string(),
    releaseIds: v.array(v.id("layeredContentReleases")),
  },
  returns: v.null(),
  handler: async (ctx, { primaryManifestSHA256, releaseIds }) => {
    requireLayeredContent();
    if (releaseIds.length > 2 || new Set(releaseIds).size !== releaseIds.length) {
      throw new Error("INVALID_READING_ALTERNATIVES");
    }
    const now = Date.now();
    const primary = await findLayer(ctx, primaryManifestSHA256);
    if (!primary || primary.manifest.kind !== "pack" || primary.manifest.translatedOutline ||
      !await layeredGrant(ctx, primary, now)) throw new Error("LAYER_UNAVAILABLE");

    const { collectionId, locale } = primary.manifest;
    const pointer = await findLayeredLocale(ctx, collectionId, primary.arabicContentSHA256, locale);
    if (!pointer || pointer.releaseId !== primary._id) throw new Error("LAYER_POINTER_CHANGED");

    const editions = new Set([primary.manifest.edition.editionId]);
    for (const id of releaseIds) {
      const alternate = await ctx.db.get("layeredContentReleases", id);
      if (!alternate || alternate.publishedAt === undefined || alternate.manifest.kind !== "pack" ||
        alternate.manifest.translatedOutline || alternate.manifest.collectionId !== collectionId ||
        alternate.manifest.locale !== locale || alternate.arabicContentSHA256 !== primary.arabicContentSHA256 ||
        editions.has(alternate.manifest.edition.editionId) || !await layeredGrant(ctx, alternate, now)) {
        throw new Error("INELIGIBLE_READING_ALTERNATIVE");
      }
      editions.add(alternate.manifest.edition.editionId);
    }
    await ctx.db.patch("layeredContentLocales", pointer._id, { readingAlternativeIds: releaseIds });
    return null;
  },
});

export const expireLayer = internalMutation({
  args: { releaseId: v.id("layeredContentReleases") },
  returns: v.null(),
  handler: async (ctx, { releaseId }) => {
    // Scheduled jobs must clear their pointers even when delivery is disabled.
    const release = await ctx.db.get("layeredContentReleases", releaseId);
    if (!release || release.expiredAt !== undefined) return null;
    const grant = await ctx.db.get("contentReleaseGrants", release.grantId);
    if (!grant || !("kind" in grant.scope) || grant.scope.expiresAt > Date.now()) return null;
    await patchLayerLifecycle(ctx, releaseId, { expiredAt: Date.now() });
    const pointer = await layerPointer(ctx, release);
    if (pointer.releaseId === releaseId) await pointer.set();
    return null;
  },
});

export const withdrawLayer = internalMutation({
  args: { releaseId: v.id("layeredContentReleases") },
  returns: v.null(),
  handler: async (ctx, { releaseId }) => {
    requireLayeredContent();
    const release = await ctx.db.get("layeredContentReleases", releaseId);
    if (!release || release.withdrawnAt !== undefined) return null;
    await patchLayerLifecycle(ctx, releaseId, { withdrawnAt: Date.now() });
    const pointer = await layerPointer(ctx, release);
    if (pointer.releaseId === releaseId) await pointer.set();
    return null;
  },
});

export const recordLayerAlias = internalMutation({
  args: { arabicManifestSHA256: v.string(), address: corpusAddress, canonicalId: v.string(), reviewRef: v.string() },
  returns: v.null(),
  handler: async (ctx, { arabicManifestSHA256, address, canonicalId, reviewRef }) => {
    requireLayeredContent();
    const release = await findLayer(ctx, arabicManifestSHA256);
    if (release?.manifest.kind !== "base" || !await findPassage(ctx, release, canonicalId) ||
      !await layeredGrant(ctx, release, Date.now())) throw new Error("UNKNOWN_LAYER_PASSAGE");
    if (address.kind === "legacy" && !await findLegacyHadith(ctx, address)) throw new Error("UNKNOWN_LEGACY_PASSAGE");
    const alias = { address, collectionId: release.manifest.collectionId, canonicalId, reviewRef };
    reviewedAliasLookup([alias], () => true);
    const key = addressKey(address);
    const existing = await findAlias(ctx, key);
    if (!existing) await ctx.db.insert("layeredContentAliases", { ...alias, addressKey: key });
    else if (existing.collectionId !== alias.collectionId || existing.canonicalId !== canonicalId ||
      existing.reviewRef !== reviewRef) throw new Error("IMMUTABLE_LAYER_ALIAS");
    return null;
  },
});

export const recordLayerCrosswalk = internalMutation({
  args: { decision: reviewedCrosswalk },
  returns: v.null(),
  handler: async (ctx, { decision }) => {
    requireLayeredContent();
    const verified = validateReviewedCrosswalk(decision);
    const { sha256 } = await describeArtifact(encodeLayeredJSON(verified));
    const existing = await ctx.db.query("layeredContentCrosswalks").withIndex("by_sha256", q => q.eq("sha256", sha256)).unique();
    if (!existing) await ctx.db.insert("layeredContentCrosswalks", { decision, sha256 });
    return null;
  },
});
