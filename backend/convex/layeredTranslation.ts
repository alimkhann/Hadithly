import { v, type Infer } from "convex/values";
import { api, internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { action, internalAction, internalMutation, internalQuery, type ActionCtx, type QueryCtx, type MutationCtx } from "./_generated/server";
import { findPointer } from "./contentReleases";
import { findLayer, findLayeredLocale, findLayerObject, findPassage, isTranslation } from "./layeredContent";
import { optionalIdentity } from "./lib/identity";
import { aiProcessingProhibited, GENERATION_MODEL, translationLocaleApproved } from "./lib/generationPolicy";
import { readVerifiedJSON } from "./lib/layeredContent";
import { artifactReceipt, type ArtifactReceipt } from "./lib/layeredContentContract";
import { CORPUS_ID, layeredContentEnabled, layerReader, readerGrantForAccountDigest, publishedLayerGrant, registeredLayerObject, SHA256 } from "./lib/layeredRelease";
import { readLayeredR2 } from "./lib/layeredR2";
import { backgroundRequest, layeredGenerationTarget, supportsV2GenerationLocale, type LayeredGenerationTarget } from "./lib/v2Generation";
import { exactTranslationLocale, translationTextDigest } from "./lib/v2Translation";
import type { LayeredInspection } from "./v2TranslationJobs";
import { outcomeFor, sourceFor } from "./v2Translations";

const artifactArgs = { target: layeredGenerationTarget, accountDigest: v.string() };
const publisherSelection = { expectedTranslationManifestSHA256: v.optional(v.string()) };
const publisherLayer = v.object({ digest: v.string(), shards: v.array(v.object({ index: artifactReceipt, pack: artifactReceipt })) });
export const translationSourceArtifacts = v.object({
  index: registeredLayerObject,
  pack: registeredLayerObject,
  row: v.number(),
  deliveryGrantId: v.id("contentReleaseGrants"),
  publishers: v.array(publisherLayer),
});
type Artifact = Infer<typeof registeredLayerObject>;

export async function sourceBinding(ctx: QueryCtx, target: LayeredGenerationTarget, accountDigest: string,
  expectedTranslationManifestSHA256?: string, localQaKey?: string, now = Date.now()) {
  if ((accountDigest !== "public" && !SHA256.test(accountDigest)) || !layeredContentEnabled() || !SHA256.test(target.arabicManifestSHA256) ||
    !CORPUS_ID.test(target.canonicalId) || !CORPUS_ID.test(target.collectionId) ||
    !target.editionId || target.editionId.length > 256 || !exactTranslationLocale(target.locale) || target.locale === "ar") {
    return { state: "source_missing" } as const;
  }
  const release = await findLayer(ctx, target.arabicManifestSHA256);
  if (!release || release.manifest.kind !== "base" || release.manifest.collectionId !== target.collectionId ||
    release.manifest.edition.editionId !== target.editionId) return { state: "source_missing" } as const;
  const reader = localQaKey ? await layerReader(ctx, localQaKey) : undefined;
  const deliveryGrant = async (layer: Doc<"layeredContentReleases">) => {
    if (!reader) return readerGrantForAccountDigest(ctx, layer, now, accountDigest);
    // Only the existing loopback QA read path can use the shared owner grant.
    const scope = await publishedLayerGrant(ctx, layer, now, reader);
    return scope ? { scope, grantId: layer.grantId } : readerGrantForAccountDigest(ctx, layer, now, accountDigest);
  };
  const effective = await deliveryGrant(release);
  if (!effective) return { state: "source_missing" } as const;
  const delivery = effective.scope;
  const deliveryGrantId = effective.grantId;
  const pointer = await findPointer(ctx, target.collectionId);
  if (pointer?.layeredArabicReleaseId !== release._id) return { state: "source_changed" } as const;
  const location = await findPassage(ctx, release, target.canonicalId);
  const shard = location && release.manifest.shards[location.shard];
  if (!location || !shard || location.row < 0 || location.row >= shard.count) return { state: "source_missing" } as const;
  const locale = await findLayeredLocale(ctx, target.collectionId, release.arabicContentSHA256, target.locale);
  const explicit = expectedTranslationManifestSHA256 && SHA256.test(expectedTranslationManifestSHA256)
    ? await findLayer(ctx, expectedTranslationManifestSHA256) : null;
  if (expectedTranslationManifestSHA256 !== undefined && !explicit) return { state: "source_missing" } as const;
  const ids = [locale?.releaseId, locale?.translatedOutlineReleaseId, ...(locale?.readingAlternativeIds ?? []).slice(0, 2), explicit?._id];
  let selectedDigest: string | null = null;
  const publishers = [];
  for (const id of new Set(ids)) {
    if (!id) continue;
    const pack = explicit?._id === id ? explicit : await ctx.db.get("layeredContentReleases", id);
    if (!pack || !isTranslation(pack, release) || pack.manifest.kind !== "pack" || pack.manifest.locale !== target.locale) continue;
    const grant = await deliveryGrant(pack);
    if (!grant || pack.manifest.translatedOutline &&
      (delivery.audience.kind !== "account" || grant.scope.audience.kind !== "account")) continue;
    if (explicit ? id === explicit._id : id === locale?.releaseId && !pack.manifest.translatedOutline) {
      selectedDigest = pack.manifestSHA256;
    }
    const shards = pack.manifest.shards.filter(item => item.arabicIndexSHA256 === shard.index.sha256);
    if (shards.length) publishers.push({ digest: pack.manifestSHA256, shards });
  }
  if (explicit && !selectedDigest) return { state: "source_missing" } as const;
  return {
    state: "bound", release, delivery, deliveryGrantId, location, shard, publishers, selectedDigest,
    primaryUnavailable: !!locale?.releaseId && !selectedDigest,
  } as const;
}

type BoundSource = Extract<Awaited<ReturnType<typeof sourceBinding>>, { state: "bound" }>;

async function registeredArtifact(ctx: QueryCtx, receipt: ArtifactReceipt): Promise<Artifact> {
  const value = await findLayerObject(ctx, receipt.sha256);
  if (!value || value.byteSize !== receipt.byteSize) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
  return "storageId" in value
    ? { sha256: value.sha256, byteSize: value.byteSize, storageId: value.storageId }
    : { sha256: value.sha256, byteSize: value.byteSize, storage: value.storage };
}

export async function sourceArtifactReceipts(ctx: QueryCtx, binding: BoundSource): Promise<Infer<typeof translationSourceArtifacts>> {
  return {
    index: await registeredArtifact(ctx, binding.shard.index), pack: await registeredArtifact(ctx, binding.shard.pack),
    row: binding.location.row, deliveryGrantId: binding.deliveryGrantId,
    publishers: binding.publishers.map(({ digest, shards }) => ({ digest, shards: shards.map(({ index, pack }) => ({ index, pack })) })),
  };
}

export const publisherIndex = internalQuery({
  args: { receipt: artifactReceipt },
  returns: registeredLayerObject,
  handler: (ctx, { receipt }) => registeredArtifact(ctx, receipt),
});

export const sourceArtifacts = internalQuery({
  args: { ...artifactArgs, ...publisherSelection, localQaKey: v.optional(v.string()) },
  returns: v.union(translationSourceArtifacts, v.null()),
  handler: async (ctx, { target, accountDigest, expectedTranslationManifestSHA256, localQaKey }) => {
    const binding = await sourceBinding(ctx, target, accountDigest, expectedTranslationManifestSHA256, localQaKey);
    return binding.state === "bound" ? sourceArtifactReceipts(ctx, binding) : null;
  },
});

function record(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? Object.fromEntries(Object.entries(value)) : null;
}

function explanationText(passage: Record<string, unknown>) {
  const text = record(passage.publisherDetails)?.explanation;
  return typeof text === "string" && text.trim() ? text : undefined;
}

async function verifiedSource(ctx: ActionCtx, target: LayeredGenerationTarget, accountDigest: string,
  expectedTranslationManifestSHA256?: string, localQaKey?: string) {
  const receipts = await ctx.runQuery(internal.layeredTranslation.sourceArtifacts, { target, accountDigest, expectedTranslationManifestSHA256, localQaKey });
  if (!receipts) throw new Error("AI_SOURCE_UNAVAILABLE");
  return verifyArtifacts(ctx, target, receipts, expectedTranslationManifestSHA256);
}

async function verifyArtifacts(ctx: ActionCtx, target: LayeredGenerationTarget,
  receipts: Infer<typeof translationSourceArtifacts>, expectedTranslationManifestSHA256?: string) {
  const json = (artifact: Artifact) => readVerifiedJSON(artifact, async () => {
    if ("storage" in artifact) {
      const bytes = await readLayeredR2(artifact);
      if (bytes) return bytes;
    } else {
      const blob = await ctx.storage.get(artifact.storageId);
      if (blob?.size === artifact.byteSize) return new Uint8Array(await blob.arrayBuffer());
    }
    throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
  });
  const [index, pack] = await Promise.all([json(receipts.index), json(receipts.pack)]);
  const indexRow = Array.isArray(index) ? record(index[receipts.row]) : null;
  const passage = Array.isArray(pack) ? record(pack[receipts.row]) : null;
  if (indexRow?.canonicalId !== target.canonicalId || passage?.canonicalId !== target.canonicalId ||
    typeof passage.text !== "string" || !passage.text.trim()) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
  const translatingExplanation = target.profile === "publisher-explanation-v1";
  const explanation = translatingExplanation ? explanationText(passage) : undefined;
  if (translatingExplanation && !explanation) throw new Error("AI_SOURCE_UNAVAILABLE");
  const positions = new Map<string, number>();
  if (!Array.isArray(index)) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
  for (const [position, row] of index.entries()) {
    const id = record(row)?.canonicalId;
    if (typeof id !== "string" || positions.has(id)) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
    positions.set(id, position);
  }
  let publisher: string | null = null;
  for (const layer of receipts.publishers) {
    if (expectedTranslationManifestSHA256 && layer.digest !== expectedTranslationManifestSHA256) continue;
    let low = 0;
    let high = layer.shards.length;
    while (low < high) {
      const middle = Math.floor((low + high) / 2);
      const { index: receipt, pack } = layer.shards[middle];
      const object = await ctx.runQuery(internal.layeredTranslation.publisherIndex, { receipt });
      const rows = await json(object);
      if (!Array.isArray(rows) || !rows.length) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
      const first = record(rows[0])?.canonicalId;
      const last = record(rows[rows.length - 1])?.canonicalId;
      const start = typeof first === "string" ? positions.get(first) : undefined;
      const end = typeof last === "string" ? positions.get(last) : undefined;
      if (start === undefined || end === undefined || start > end) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
      if (receipts.row < start) high = middle;
      else if (receipts.row > end) low = middle + 1;
      else {
        const position = rows.findIndex(row => record(row)?.canonicalId === target.canonicalId);
        if (position < 0) break;
        if (translatingExplanation) {
          const bytes = await ctx.runQuery(internal.layeredTranslation.publisherIndex, { receipt: pack });
          const translated = await json(bytes);
          const row = Array.isArray(translated) ? record(translated[position]) : null;
          if (row?.canonicalId !== target.canonicalId) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
          if (!explanationText(row)) break;
        }
        publisher = layer.digest;
        break;
      }
    }
    if (publisher) break;
  }
  return { arabicText: passage.text, explanation, publisher, publisherDigests: receipts.publishers.map(({ digest }) => digest), deliveryGrantId: receipts.deliveryGrantId };
}

function blockedSource(manifest: Doc<"layeredContentReleases">["manifest"]) {
  return aiProcessingProhibited(manifest.collectionId, manifest.edition.editionId,
    manifest.edition.publisher, manifest.edition.sourceUrl, manifest.license.sourceKey,
    manifest.license.sourceName, manifest.license.sourceUrl,
    manifest.license.terms.kind === "verified" ? manifest.license.terms.licenseUrl : undefined);
}

const sameDigests = (a: readonly string[], b: readonly string[]) =>
  a.length === b.length && a.every((value, index) => value === b[index]);

const approvalArgs = { target: layeredGenerationTarget, termsReceipt: v.string(), expiresAt: v.number(),
  expectedGrantId: v.union(v.id("v2TranslationProcessingGrants"), v.null()),
  expectedRevokedAt: v.union(v.number(), v.null()) };

export const ownerForSubject = internalQuery({
  args: { subject: v.string() },
  returns: v.union(v.null(), v.id("users")),
  handler: async (ctx, { subject }) => (await ctx.db.query("users").withIndex("by_clerk_id", q =>
    q.eq("clerkId", subject)).unique())?._id ?? null,
});

export const approveProcessing = internalAction({
  args: { ...approvalArgs, account: v.string() },
  returns: v.id("v2TranslationProcessingGrants"),
  handler: async (ctx, { target, account, termsReceipt, expiresAt, expectedGrantId, expectedRevokedAt }): Promise<Id<"v2TranslationProcessingGrants">> => {
    if (!SHA256.test(termsReceipt) || !supportsV2GenerationLocale(target.locale)) throw new Error("AI_PROCESSING_DENIED");
    const separator = account.lastIndexOf("|");
    if (separator < 1 || separator === account.length - 1 || account.length > 512) throw new Error("AI_PROCESSING_DENIED");
    const accountDigest = await translationTextDigest(account);
    const ownerId = await ctx.runQuery(internal.layeredTranslation.ownerForSubject, { subject: account.slice(separator + 1) });
    if (!ownerId) throw new Error("AI_PROCESSING_DENIED");
    const source = await verifiedSource(ctx, target, accountDigest);
    if (source.publisher) throw new Error("AI_PUBLISHER_AVAILABLE");
    return await ctx.runMutation(internal.layeredTranslation.recordApproval, {
      target, accountDigest, ownerId, termsReceipt, expiresAt, expectedGrantId, expectedRevokedAt, deliveryGrantId: source.deliveryGrantId, publisherDigests: source.publisherDigests.sort(),
      originalRevision: await translationTextDigest(source.arabicText),
      explanationRevision: source.explanation && await translationTextDigest(source.explanation),
    });
  },
});

export const recordApproval = internalMutation({
  args: { ...approvalArgs, deliveryGrantId: v.id("contentReleaseGrants"), explanationRevision: v.optional(v.string()), accountDigest: v.string(), ownerId: v.id("users"), publisherDigests: v.array(v.string()), originalRevision: v.string() },
  returns: v.id("v2TranslationProcessingGrants"),
  handler: async (ctx, { target, accountDigest, ownerId, termsReceipt, expiresAt, expectedGrantId, expectedRevokedAt, deliveryGrantId, publisherDigests, originalRevision, explanationRevision }) => {
    if (target.profile === "publisher-explanation-v1" ? !explanationRevision || !SHA256.test(explanationRevision) : explanationRevision !== undefined) {
      throw new Error("AI_PROCESSING_DENIED");
    }
    const binding = await sourceBinding(ctx, target, accountDigest);
    if (binding.state !== "bound" || binding.deliveryGrantId !== deliveryGrantId || binding.primaryUnavailable || blockedSource(binding.release.manifest) || !sameDigests(publisherDigests, binding.publishers.map(row => row.digest).sort()) ||
      !Number.isSafeInteger(expiresAt) || expiresAt <= Date.now() || expiresAt > binding.delivery.expiresAt ||
      !SHA256.test(termsReceipt) || !SHA256.test(originalRevision) || !supportsV2GenerationLocale(target.locale)) {
      throw new Error("AI_PROCESSING_DENIED");
    }
    if (!await ctx.db.get("users", ownerId)) throw new Error("AI_PROCESSING_DENIED");
    const sourceId = await ensureTranslationSource(ctx, binding.release, target, originalRevision);
    const existing = await latestLayeredGrant(ctx, sourceId, accountDigest, target);
    if (existing && existing.explanationRevision === explanationRevision && existing.layeredOwnerId === ownerId && existing.revokedAt === undefined && existing.termsReceipt === termsReceipt &&
      existing.expiresAt === expiresAt && existing.expiresAt > Date.now() &&
      (existing.layeredDeliveryGrantId ?? binding.release.grantId) === deliveryGrantId &&
      sameDigests(existing.publisherDigests ?? [], publisherDigests)) return existing._id;
    if ((existing?._id ?? null) !== expectedGrantId || (existing?.revokedAt ?? null) !== expectedRevokedAt) {
      throw new Error("AI_PROCESSING_APPROVAL_CHANGED");
    }
    const usedReceipt = await ctx.db.query("v2TranslationProcessingGrants").withIndex("by_source_account_locale_receipt", q =>
      q.eq("sourceId", sourceId).eq("layeredAccount", accountDigest).eq("locale", target.locale).eq("termsReceipt", termsReceipt)
    ).first();
    if (usedReceipt) throw new Error("AI_PROCESSING_APPROVAL_REPLAY");
    return ctx.db.insert("v2TranslationProcessingGrants", {
      sourceId, locale: target.locale, processorModel: GENERATION_MODEL, termsReceipt, permitsPrivateDisplay: true,
      explanationRevision, explanationProfile: target.profile === "publisher-explanation-v1" ? target.profile : undefined,
      expiresAt, layeredAccount: accountDigest, layeredOwnerId: ownerId, publisherDigests, layeredDeliveryGrantId: deliveryGrantId,
    });
  },
});

export function layeredOriginalKey(release: Doc<"layeredContentReleases">,
  canonicalId: string, originalRevision: string) {
  return translationTextDigest(JSON.stringify([
    3, release.manifest.collectionId, release.manifest.edition.editionId,
    release.manifestSHA256, canonicalId, originalRevision,
  ]));
}

async function ensureTranslationSource(ctx: MutationCtx, release: Doc<"layeredContentReleases">,
  target: LayeredGenerationTarget, originalRevision: string) {
  const prior = await sourceFor(ctx, release._id, target.canonicalId);
  const originalKey = await layeredOriginalKey(release, target.canonicalId, originalRevision);
  if (prior && (prior.originalKey !== originalKey || prior.originalRevision !== originalRevision)) {
    throw new Error("AI_SOURCE_CHANGED");
  }
  return prior?._id ?? await ctx.db.insert("v2TranslationSources", {
    releaseId: release._id, canonicalId: target.canonicalId, originalKey, originalRevision,
    passageNumber: "", publishedLocales: [],
  });
}

const policyApprovalArgs = {
  target: layeredGenerationTarget, termsReceipt: v.string(), expiresAt: v.number(),
  audience: v.literal("signed_in_readers"),
  expectedPolicyId: v.union(v.id("v2TranslationProcessingPolicies"), v.null()),
  expectedRevokedAt: v.union(v.number(), v.null()),
};

function latestProcessingPolicy(ctx: QueryCtx, sourceId: Id<"v2TranslationSources">, target: LayeredGenerationTarget) {
  return ctx.db.query("v2TranslationProcessingPolicies").withIndex("by_source_locale_model_profile", q =>
    q.eq("sourceId", sourceId).eq("locale", target.locale).eq("processorModel", GENERATION_MODEL)
      .eq("explanationProfile", target.profile === "publisher-explanation-v1" ? target.profile : undefined),
  ).order("desc").first();
}

export const approveProcessingPolicy = internalAction({
  args: { ...policyApprovalArgs, verificationAccount: v.optional(v.string()) },
  returns: v.id("v2TranslationProcessingPolicies"),
  handler: async (ctx, { verificationAccount, ...args }): Promise<Id<"v2TranslationProcessingPolicies">> => {
    if (!SHA256.test(args.termsReceipt) || !supportsV2GenerationLocale(args.target.locale)) throw new Error("AI_PROCESSING_DENIED");
    if (verificationAccount !== undefined && (verificationAccount.length > 512 || !verificationAccount.includes("|"))) {
      throw new Error("AI_PROCESSING_DENIED");
    }
    const accountDigest = verificationAccount ? await translationTextDigest(verificationAccount) : "public";
    const source = await verifiedSource(ctx, args.target, accountDigest);
    if (source.publisher) throw new Error("AI_PUBLISHER_AVAILABLE");
    return ctx.runMutation(internal.layeredTranslation.recordProcessingPolicy, {
      ...args, accountDigest, deliveryGrantId: source.deliveryGrantId, originalRevision: await translationTextDigest(source.arabicText),
      explanationRevision: source.explanation && await translationTextDigest(source.explanation),
      publisherDigests: source.publisherDigests.sort(),
    });
  },
});

export const recordProcessingPolicy = internalMutation({
  args: { ...policyApprovalArgs, deliveryGrantId: v.id("contentReleaseGrants"), accountDigest: v.string(), explanationRevision: v.optional(v.string()), originalRevision: v.string(), publisherDigests: v.array(v.string()) },
  returns: v.id("v2TranslationProcessingPolicies"),
  handler: async (ctx, { target, termsReceipt, expiresAt, audience, expectedPolicyId, expectedRevokedAt, originalRevision,
    explanationRevision, publisherDigests, accountDigest, deliveryGrantId }) => {
    const explanation = target.profile === "publisher-explanation-v1";
    const binding = await sourceBinding(ctx, target, accountDigest);
    if (binding.state !== "bound" || deliveryGrantId !== binding.release.grantId || binding.deliveryGrantId !== deliveryGrantId || binding.primaryUnavailable || blockedSource(binding.release.manifest) ||
      !sameDigests(publisherDigests, binding.publishers.map(row => row.digest).sort()) ||
      !Number.isSafeInteger(expiresAt) || expiresAt <= Date.now() || expiresAt > binding.delivery.expiresAt ||
      !SHA256.test(termsReceipt) || !SHA256.test(originalRevision) || !supportsV2GenerationLocale(target.locale) ||
      (explanation ? !explanationRevision || !SHA256.test(explanationRevision) : explanationRevision !== undefined)) {
      throw new Error("AI_PROCESSING_DENIED");
    }
    const sourceId = await ensureTranslationSource(ctx, binding.release, target, originalRevision);
    const existing = await latestProcessingPolicy(ctx, sourceId, target);
    if (existing && existing.revokedAt === undefined && existing.termsReceipt === termsReceipt &&
      existing.explanationRevision === explanationRevision && existing.expiresAt === expiresAt &&
      existing.deliveryGrantId === binding.release.grantId && sameDigests(existing.publisherDigests, publisherDigests)) return existing._id;
    if ((existing?._id ?? null) !== expectedPolicyId || (existing?.revokedAt ?? null) !== expectedRevokedAt) {
      throw new Error("AI_PROCESSING_APPROVAL_CHANGED");
    }
    const used = await ctx.db.query("v2TranslationProcessingPolicies").withIndex("by_source_locale_receipt", q =>
      q.eq("sourceId", sourceId).eq("locale", target.locale).eq("termsReceipt", termsReceipt)).first();
    if (used) throw new Error("AI_PROCESSING_APPROVAL_REPLAY");
    return ctx.db.insert("v2TranslationProcessingPolicies", {
      sourceId, locale: target.locale, processorModel: GENERATION_MODEL, audience, deliveryGrantId: binding.release.grantId, termsReceipt, expiresAt,
      explanationRevision, explanationProfile: explanation ? "publisher-explanation-v1" : undefined, publisherDigests,
    });
  },
});

export const revokeProcessingPolicy = internalMutation({
  args: { policyId: v.id("v2TranslationProcessingPolicies") },
  returns: v.boolean(),
  handler: async (ctx, { policyId }) => {
    const row = await ctx.db.get("v2TranslationProcessingPolicies", policyId);
    if (!row || row.revokedAt !== undefined) return false;
    await ctx.db.patch("v2TranslationProcessingPolicies", policyId, { revokedAt: Date.now() });
    return true;
  },
});

function latestLayeredGrant(ctx: QueryCtx, sourceId: Id<"v2TranslationSources">, accountDigest: string, target: LayeredGenerationTarget) {
  return ctx.db.query("v2TranslationProcessingGrants").withIndex("by_source_account_locale_model", q =>
    q.eq("sourceId", sourceId).eq("layeredAccount", accountDigest).eq("locale", target.locale).eq("processorModel", GENERATION_MODEL)
      .eq("explanationProfile", target.profile === "publisher-explanation-v1" ? target.profile : undefined),
  ).order("desc").first();
}

export async function layeredProcessingContext(ctx: QueryCtx, target: LayeredGenerationTarget, accountDigest: string) {
  const binding = await sourceBinding(ctx, target, accountDigest);
  if (binding.state !== "bound") return binding;
  if (binding.primaryUnavailable) return { state: "source_missing" } as const;
  return processingForBoundSource(ctx, target, accountDigest, binding,
    await sourceFor(ctx, binding.release._id, target.canonicalId));
}

export async function processingForBoundSource(ctx: QueryCtx, target: LayeredGenerationTarget, accountDigest: string,
  binding: BoundSource, source: Doc<"v2TranslationSources"> | null, now = Date.now()) {
  const explanation = target.profile === "publisher-explanation-v1";
  if (source && !explanation) {
    const outcome = await outcomeFor(ctx, { offlineAccessUntil: binding.delivery.expiresAt }, source, target.locale, now);
    if (outcome.state === "shared") return outcome;
    if (outcome.state !== "missing") return { state: "processing_denied" } as const;
  }
  if (blockedSource(binding.release.manifest) || !translationLocaleApproved(target.locale, explanation ? "explanation" : "hadith")) {
    return { state: "processing_denied" } as const;
  }
  const grant = source && await latestLayeredGrant(ctx, source._id, accountDigest, target);
  const publisherDigests = binding.publishers.map(row => row.digest).sort();
  const invited = binding.deliveryGrantId !== binding.release.grantId;
  const candidate = !invited && source && (!grant || grant.processingPolicyId) ? await latestProcessingPolicy(ctx, source._id, target) : null;
  const policy = candidate && candidate.revokedAt === undefined && candidate.expiresAt > now &&
    candidate.deliveryGrantId === binding.release.grantId &&
    sameDigests(candidate.publisherDigests, publisherDigests) ? candidate : null;
  const linkedPolicyValid = !grant?.processingPolicyId || policy?._id === grant.processingPolicyId &&
    policy.explanationRevision === grant.explanationRevision && policy.expiresAt >= grant.expiresAt;
  if (!source || !grant?.layeredOwnerId || !await ctx.db.get("users", grant.layeredOwnerId) || grant.revokedAt !== undefined || grant.expiresAt <= now ||
    (grant.layeredDeliveryGrantId ?? binding.release.grantId) !== binding.deliveryGrantId ||
    !grant.publisherDigests || !sameDigests(grant.publisherDigests, publisherDigests) || !linkedPolicyValid) {
    if (source && policy && (!grant || grant.processingPolicyId && grant.processingPolicyId !== policy._id && grant.revokedAt === undefined)) {
      return { state: "policy_available", policy, expiresAt: Math.min(policy.expiresAt, binding.delivery.expiresAt) } as const;
    }
    return { state: "processing_denied" } as const;
  }
  const originalRevision = explanation ? grant.explanationRevision : source.originalRevision;
  if (!originalRevision) return { state: "processing_denied" } as const;
  const originalKey = explanation ? await translationTextDigest(JSON.stringify([source.originalKey, target.profile, originalRevision])) : source.originalKey;
  return { state: "ready", grant: {
    grantId: grant._id, originalKey, originalRevision,
    expiresAt: Math.min(grant.expiresAt, binding.delivery.expiresAt),
  } } as const;
}

export async function issueProcessingPolicyGrant(ctx: MutationCtx, target: LayeredGenerationTarget, accountDigest: string,
  ownerId: Id<"users">, minimumExpiry: number) {
  const current = await layeredProcessingContext(ctx, target, accountDigest);
  if (current.state !== "policy_available" || current.expiresAt <= minimumExpiry) return false;
  const { policy, expiresAt } = current;
  await ctx.db.insert("v2TranslationProcessingGrants", {
    sourceId: policy.sourceId, locale: policy.locale, processorModel: GENERATION_MODEL, permitsPrivateDisplay: true,
    termsReceipt: await translationTextDigest(JSON.stringify([policy._id, policy.termsReceipt, accountDigest])),
    explanationProfile: policy.explanationProfile, explanationRevision: policy.explanationRevision, publisherDigests: policy.publisherDigests,
    expiresAt, layeredAccount: accountDigest, layeredOwnerId: ownerId, processingPolicyId: policy._id, layeredDeliveryGrantId: policy.deliveryGrantId,
  });
  return true;
}

export const processingContext = internalQuery({
  args: artifactArgs,
  handler: (ctx, { target, accountDigest }) => layeredProcessingContext(ctx, target, accountDigest),
});

export const readForProcessing = internalAction({
  args: { ...artifactArgs, grantId: v.id("v2TranslationProcessingGrants") },
  returns: v.object({ arabicText: v.string() }),
  handler: async (ctx, { target, accountDigest, grantId }): Promise<{ arabicText: string }> => {
    const before = await ctx.runQuery(internal.layeredTranslation.processingContext, { target, accountDigest });
    if (before.state !== "ready" || before.grant.grantId !== grantId) throw new Error("AI_PROCESSING_DENIED");
    const source = await verifiedSource(ctx, target, accountDigest);
    const after = await ctx.runQuery(internal.layeredTranslation.processingContext, { target, accountDigest });
    const original = source.explanation ?? source.arabicText;
    if (source.publisher || after.state !== "ready" || after.grant.grantId !== grantId ||
      after.grant.originalRevision !== await translationTextDigest(original)) throw new Error("AI_SOURCE_CHANGED");
    return { arabicText: original };
  },
});

export const openedSource = internalQuery({
  args: { ...artifactArgs, ...publisherSelection, localQaKey: v.optional(v.string()), deliveryGrantId: v.id("contentReleaseGrants"), publisherDigests: v.array(v.string()), originalRevision: v.string(), publisher: v.union(v.string(), v.null()) },
  handler: async (ctx, { target, accountDigest, publisherDigests, originalRevision, publisher, localQaKey, deliveryGrantId,
    expectedTranslationManifestSHA256 }) => {
    const binding = await sourceBinding(ctx, target, accountDigest, expectedTranslationManifestSHA256, localQaKey);
    if (binding.state !== "bound" || binding.deliveryGrantId !== deliveryGrantId || !sameDigests(publisherDigests, binding.publishers.map(row => row.digest))) {
      return { state: "source_changed" } as const;
    }
    if (binding.primaryUnavailable) return { state: "source_missing" } as const;
    if (publisher && publisher === binding.selectedDigest && publisherDigests.includes(publisher)) {
      return { state: "publisher", manifestSHA256: publisher } as const;
    }
    const source = await sourceFor(ctx, binding.release._id, target.canonicalId);
    if (!source) return publisher ? { state: "source_missing" } as const : { state: "missing" } as const;
    if (source.originalRevision !== originalRevision) return { state: "source_changed" } as const;
    if (target.profile === "publisher-explanation-v1") return publisher ? { state: "source_missing" } as const : { state: "missing" } as const;
    const outcome = await outcomeFor(ctx, { offlineAccessUntil: binding.delivery.expiresAt }, source, target.locale, Date.now());
    if (publisher && outcome.state === "missing") return { state: "source_missing" } as const;
    return outcome.state === "publisher" ? { state: "source_changed" } as const : outcome;
  },
});

type OpenedResolution = Extract<Awaited<ReturnType<typeof outcomeFor>>, { state: "shared" }> |
  { state: "source_changed" | "source_missing" | "sign_in_required" | "temporary_failure" } |
  { state: "publisher"; manifestSHA256: string } |
  LayeredInspection;

export const resolveOpened = action({
  args: {
    target: layeredGenerationTarget, expectedSubject: v.optional(v.string()), localQaKey: v.optional(v.string()),
    manual: v.optional(v.literal(true)), ...backgroundRequest, ...publisherSelection,
  },
  handler: async (ctx, { target, expectedSubject, localQaKey, manual, background, expectedTranslationManifestSHA256 }): Promise<OpenedResolution> => {
    if (manual && background || !manual && (target.profile === "publisher-explanation-v1" || expectedTranslationManifestSHA256 !== undefined)) return { state: "source_missing" };
    const identity = await optionalIdentity(ctx);
    if (identity?.clerkId !== expectedSubject) return { state: "sign_in_required" };
    const accountDigest = identity ? await translationTextDigest(identity.tokenIdentifier) : "public";
    try {
      const lookup = process.env.AI_LAYERED_OPENED_R2_CACHE === "true" && target.profile === "arabic-direct-v1" &&
        expectedTranslationManifestSHA256 === undefined && localQaKey === undefined
        ? await ctx.runQuery(internal.v2TranslationJobs.openedFromR2Metadata, {
          target, expectedSubject, background, observedAt: Date.now(),
        })
        : null;
      if (lookup && lookup.state !== "verify") return lookup;
      const source = lookup ? await verifyArtifacts(ctx, target, lookup.receipts)
        : await verifiedSource(ctx, target, accountDigest, expectedTranslationManifestSHA256, localQaKey);
      const current = await ctx.runQuery(internal.layeredTranslation.openedSource, {
        target, accountDigest, localQaKey, expectedTranslationManifestSHA256, publisherDigests: source.publisherDigests, publisher: source.publisher, deliveryGrantId: source.deliveryGrantId,
        originalRevision: await translationTextDigest(source.arabicText),
      });
      if (current.state !== "missing") return current;
      if (!identity) return { state: "sign_in_required" };
      return await ctx.runQuery(api.v2TranslationJobs.inspectLayered, manual ? { target } : background ? { target, background } : { target, automatic: true });
    } catch (error) {
      return { state: error instanceof Error && error.message === "AI_SOURCE_UNAVAILABLE" ? "source_missing" : "temporary_failure" };
    }
  },
});

export const inspectPublisher = action({
  args: { target: layeredGenerationTarget, expectedSubject: v.string(), ...publisherSelection },
  returns: v.union(v.literal("publisher"), v.literal("publisher_missing"), v.literal("source_missing"),
    v.literal("source_changed"), v.literal("sign_in_required"), v.literal("temporary_failure")),
  handler: async (ctx, { target, expectedSubject, expectedTranslationManifestSHA256 }): Promise<
    "publisher" | "publisher_missing" | "source_missing" | "source_changed" | "sign_in_required" | "temporary_failure"
  > => {
    const identity = await optionalIdentity(ctx);
    if (!identity || identity.clerkId !== expectedSubject) return "sign_in_required";
    const accountDigest = await translationTextDigest(identity.tokenIdentifier);
    const before = await ctx.runQuery(internal.layeredTranslation.processingContext, { target, accountDigest });
    if (before.state === "source_changed" || before.state === "source_missing" && !expectedTranslationManifestSHA256) {
      return before.state;
    }
    try {
      const source = await verifiedSource(ctx, target, accountDigest, expectedTranslationManifestSHA256);
      const after = await ctx.runQuery(internal.layeredTranslation.sourceArtifacts, {
        target, accountDigest, expectedTranslationManifestSHA256,
      });
      if (!after || after.deliveryGrantId !== source.deliveryGrantId || !sameDigests(source.publisherDigests, after.publishers.map(layer => layer.digest))) {
        return "source_changed";
      }
      return source.publisher ? "publisher" : "publisher_missing";
    } catch {
      return "temporary_failure";
    }
  },
});

export const eraseProcessingOwner = internalMutation({
  args: { userId: v.id("users") },
  returns: v.null(),
  handler: async (ctx, { userId }) => {
    if (await ctx.db.get("users", userId)) return null;
    const rows = await ctx.db.query("v2TranslationProcessingGrants").withIndex("by_layered_owner", q =>
      q.eq("layeredOwnerId", userId)).take(64);
    for (const row of rows) await ctx.db.delete("v2TranslationProcessingGrants", row._id);
    if (rows.length === 64) await ctx.scheduler.runAfter(0, internal.layeredTranslation.eraseProcessingOwner, { userId });
    return null;
  },
});
