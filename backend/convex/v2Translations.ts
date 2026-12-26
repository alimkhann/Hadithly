import { paginationOptsValidator } from "convex/server";
import { v, type Infer } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import type { MutationCtx, QueryCtx } from "./_generated/server";
import { internalAction, internalMutation, internalQuery, mutation, query } from "./_generated/server";
import { internal } from "./_generated/api";
import { activeAuthorizedRelease } from "./contentReleases";
import { evidenceUser, privateExplanation, revokeEvidencePublication } from "./evidenceCases";
import { contentDeliveryOrigin } from "./lib/contentRelease";
import { admitEvidenceRequest } from "./lib/evidenceAdmission";
import { APPEAL_WINDOW_MS } from "./lib/evidenceCasePolicy";
import { v2ReviewBudget } from "./lib/evidenceReviewPolicy";
import { retainedEvidenceAvailable, PublicationReadBudget } from "./lib/evidencePublication";
import { aiProcessingProhibited, GENERATION_MODEL, LEASE_MS, translationLocaleApproved } from "./lib/generationPolicy";
import { V2_GENERATION_ENABLED, supportsV2GenerationLocale } from "./lib/v2Generation";
import {
  approvedTranslationScope,
  comparisonEdition,
  comparisonProcessingAuthorization,
  comparisonReviewVerdict,
  type ComparisonEdition,
  derivedTranslationKind,
  exactTranslationLocale,
  isTranslationCanonicalId,
  MAX_SHARED_TRANSLATION_BYTES,
  readTranslationSource,
  translationComparison,
  translationSource,
  translationTextDigest,
  v2SharedRevisionTarget,
  type V2SharedRevisionTarget,
} from "./lib/v2Translation";

const releaseArgs = { collectionSlug: v.string(), contentVersion: v.string() };
const passageArgs = { ...releaseArgs, canonicalId: v.string() };
const processingArgs = { ...passageArgs, locale: v.string() };
const processingTarget = v.object(processingArgs);
export const sharedTranslation = v.object({
  revisionId: v.id("v2TranslationRevisions"),
  originalRevision: v.string(),
  locale: v.string(),
  kind: derivedTranslationKind,
  content: v.string(),
  validUntil: v.number(),
});
const outcome = v.union(
  v.object({ state: v.literal("publisher") }),
  v.object({ state: v.literal("shared"), translation: sharedTranslation }),
  v.object({ state: v.literal("missing"), generationAvailable: v.optional(v.literal(true)) }),
  v.object({ state: v.literal("unavailable") }),
);

export function sourceFor(ctx: QueryCtx, releaseId: Id<"contentReleases"> | Id<"layeredContentReleases">, canonicalId: string) {
  return ctx.db.query("v2TranslationSources").withIndex("by_release_and_canonical", q =>
    q.eq("releaseId", releaseId).eq("canonicalId", canonicalId),
  ).unique();
}

function headFor(ctx: QueryCtx, originalKey: string, locale: string) {
  return ctx.db.query("v2TranslationHeads").withIndex("by_original_and_locale", q =>
    q.eq("originalKey", originalKey).eq("locale", locale),
  ).unique();
}

function grantIsCurrent(grant: Doc<"v2TranslationSharingGrants"> | null, now: number):
  grant is Doc<"v2TranslationSharingGrants"> {
  return grant !== null && grant.revokedAt === undefined && grant.expiredAt === undefined && grant.expiresAt > now;
}

export const registerPassage = internalAction({
  args: passageArgs,
  returns: v.id("v2TranslationSources"),
  handler: async (ctx, { collectionSlug, contentVersion, canonicalId }): Promise<Id<"v2TranslationSources">> => {
    if (!isTranslationCanonicalId(canonicalId)) throw new Error("INVALID_V2_TRANSLATION_PASSAGE");
    const manifest = await ctx.runQuery(internal.contentReleases.getManifest, { collectionSlug });
    if (!manifest || manifest.contentVersion !== contentVersion || manifest.offlineAccessUntil <= Date.now()) {
      throw new Error("V2_TRANSLATION_RELEASE_UNAVAILABLE");
    }
    const { source } = await readTranslationSource(manifest, canonicalId);
    return ctx.runMutation(internal.v2Translations.recordVerifiedSource, { collectionSlug, contentVersion, source });
  },
});

export const recordVerifiedSource = internalMutation({
  args: { ...releaseArgs, source: translationSource },
  returns: v.id("v2TranslationSources"),
  handler: async (ctx, { collectionSlug, contentVersion, source }) => {
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    if (!release) throw new Error("V2_TRANSLATION_RELEASE_UNAVAILABLE");
    const existing = await sourceFor(ctx, release._id, source.canonicalId);
    if (existing) {
      if (existing.originalKey !== source.originalKey || existing.originalRevision !== source.originalRevision ||
        existing.passageNumber !== source.passageNumber ||
        JSON.stringify(existing.publishedLocales) !== JSON.stringify(source.publishedLocales)) {
        throw new Error("IMMUTABLE_V2_TRANSLATION_SOURCE");
      }
      return existing._id;
    }
    return ctx.db.insert("v2TranslationSources", { releaseId: release._id, ...source });
  },
});

const sha256 = /^[0-9a-f]{64}$/;

function releaseHasComparison(release: Doc<"contentReleases">, source: Doc<"v2TranslationSources">, comparison: ComparisonEdition) {
  return comparison.locale !== "ar" && source.publishedLocales.includes(comparison.locale) &&
    sha256.test(comparison.textSHA256) && release.editions.some(edition =>
      edition.locale === comparison.locale && edition.edition === comparison.edition &&
      edition.version === comparison.version && edition.snapshotSHA256 === comparison.snapshotSHA256);
}

async function latestComparisonReview(ctx: QueryCtx, sourceId: Id<"v2TranslationSources">, comparison: ComparisonEdition) {
  return ctx.db.query("v2TranslationComparisonReviews").withIndex("by_exact_pair", q =>
    q.eq("sourceId", sourceId).eq("locale", comparison.locale)
      .eq("snapshotSHA256", comparison.snapshotSHA256).eq("textSHA256", comparison.textSHA256),
  ).order("desc").first();
}

/** An independent review attests to meaning for an exact pair. Processing terms are recorded separately. */
export const recordComparisonReview = internalMutation({
  args: {
    ...passageArgs, originalRevision: v.string(), comparison: comparisonEdition,
    verdict: comparisonReviewVerdict, decisionReceipt: v.string(), expiresAt: v.number(),
    expectedReviewId: v.union(v.id("v2TranslationComparisonReviews"), v.null()),
  },
  returns: v.id("v2TranslationComparisonReviews"),
  handler: async (ctx, { collectionSlug, contentVersion, canonicalId, originalRevision, comparison, verdict, decisionReceipt, expiresAt, expectedReviewId }) => {
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    const source = release && await sourceFor(ctx, release._id, canonicalId);
    if (!release || !source || originalRevision !== source.originalRevision ||
      !releaseHasComparison(release, source, comparison) || !sha256.test(decisionReceipt) ||
      !Number.isSafeInteger(expiresAt) || expiresAt <= Date.now() || expiresAt > release.offlineAccessUntil) {
      throw new Error("INVALID_V2_TRANSLATION_COMPARISON_REVIEW");
    }
    const current = await latestComparisonReview(ctx, source._id, comparison);
    if (current?.decisionReceipt === decisionReceipt && current.verdict === verdict &&
      current.originalRevision === originalRevision && current.edition === comparison.edition &&
      current.version === comparison.version && current.expiresAt === expiresAt) return current._id;
    if ((current?._id ?? null) !== expectedReviewId) throw new Error("V2_TRANSLATION_COMPARISON_REVIEW_CHANGED");
    const previous = await ctx.db.query("v2TranslationComparisonReviews").withIndex("by_decision_receipt", q =>
      q.eq("decisionReceipt", decisionReceipt),
    ).first();
    if (previous) throw new Error("V2_TRANSLATION_COMPARISON_REVIEW_REPLAY");
    return ctx.db.insert("v2TranslationComparisonReviews", {
      sourceId: source._id, originalRevision, ...comparison, verdict, decisionReceipt, expiresAt,
    });
  },
});

async function approvedComparisonReview(
  ctx: QueryCtx, source: Doc<"v2TranslationSources">,
  comparison: Infer<typeof comparisonProcessingAuthorization>, expiresAt: number,
) {
  const review = await latestComparisonReview(ctx, source._id, comparison);
  return review?._id === comparison.reviewId && review.verdict === "equivalent" &&
    review.originalRevision === source.originalRevision && review.edition === comparison.edition &&
    review.version === comparison.version && review.expiresAt >= expiresAt && review.decisionReceipt !== comparison.termsReceipt
    ? review : null;
}

function sourceProcessingProhibited(release: Doc<"contentReleases">): boolean {
  return aiProcessingProhibited(release.collectionSlug, release.collectionName, release.licenseSourceKey,
    ...release.editions.filter(edition => edition.locale === "ar").map(edition => edition.edition));
}

function processingReceipts(ctx: QueryCtx, sourceId: Id<"v2TranslationSources">, locale: string, receipt: string) {
  return ctx.db.query("v2TranslationProcessingGrants").withIndex("by_source_account_locale_receipt", q =>
    q.eq("sourceId", sourceId).eq("layeredAccount", undefined).eq("locale", locale).eq("termsReceipt", receipt),
  ).take(2);
}

export const recordProcessingGrant = internalMutation({
  args: {
    ...processingArgs, termsReceipt: v.string(), permitsPrivateDisplay: v.literal(true),
    comparison: v.optional(comparisonProcessingAuthorization), expiresAt: v.number(),
  },
  returns: v.id("v2TranslationProcessingGrants"),
  handler: async (ctx, { collectionSlug, contentVersion, canonicalId, locale, termsReceipt, permitsPrivateDisplay, comparison, expiresAt }) => {
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    const source = release && await sourceFor(ctx, release._id, canonicalId);
    if (!release || sourceProcessingProhibited(release) || !source || !supportsV2GenerationLocale(locale) || source.publishedLocales.includes(locale) ||
      !/^[0-9a-f]{64}$/.test(termsReceipt) || !Number.isSafeInteger(expiresAt) ||
      expiresAt <= Date.now() || expiresAt > release.offlineAccessUntil) {
      throw new Error("INVALID_V2_TRANSLATION_PROCESSING_GRANT");
    }
    if (comparison) {
      const review = await approvedComparisonReview(ctx, source, comparison, expiresAt);
      if (comparison.locale === locale || aiProcessingProhibited(comparison.edition) || !releaseHasComparison(release, source, comparison) ||
        !sha256.test(comparison.termsReceipt) || !review || review.decisionReceipt === termsReceipt) {
        throw new Error("INVALID_V2_TRANSLATION_COMPARISON_GRANT");
      }
    }
    if ((await processingReceipts(ctx, source._id, locale, termsReceipt)).length) {
      throw new Error("V2_TRANSLATION_PROCESSING_APPROVAL_REPLAY");
    }
    return ctx.db.insert("v2TranslationProcessingGrants", {
      sourceId: source._id, locale, processorModel: GENERATION_MODEL, termsReceipt, permitsPrivateDisplay, comparison, expiresAt,
    });
  },
});

export const revokeProcessingGrant = internalMutation({
  args: { grantId: v.id("v2TranslationProcessingGrants") },
  returns: v.null(),
  handler: async (ctx, { grantId }) => {
    const grant = await ctx.db.get("v2TranslationProcessingGrants", grantId);
    if (grant && grant.revokedAt === undefined) {
      await ctx.db.patch("v2TranslationProcessingGrants", grantId, { revokedAt: Date.now() });
    }
    return null;
  },
});

const processingContext = v.object({
  comparison: v.optional(comparisonProcessingAuthorization),
  expiresAt: v.number(),
  grantId: v.id("v2TranslationProcessingGrants"),
  originalKey: v.string(),
  originalRevision: v.string(),
});

export async function processingContextFor(
  ctx: QueryCtx, { collectionSlug, contentVersion, canonicalId, locale }: Infer<typeof processingTarget>,
) {
  if (!contentDeliveryOrigin() || !isTranslationCanonicalId(canonicalId) || !exactTranslationLocale(locale)) return null;
  const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
  const source = release && await sourceFor(ctx, release._id, canonicalId);
  if (!release || sourceProcessingProhibited(release) || !source || source.publishedLocales.includes(locale)) return null;
  return processingGrantForSource(ctx, source, locale);
}

async function processingGrantForSource(ctx: QueryCtx, source: Doc<"v2TranslationSources">, locale: string) {
  const [grant] = await ctx.db.query("v2TranslationProcessingGrants")
    .withIndex("by_source_locale_model", q =>
      q.eq("sourceId", source._id).eq("locale", locale).eq("processorModel", GENERATION_MODEL))
    .order("desc").take(1);
  if (!grant || grant.permitsPrivateDisplay !== true || grant.revokedAt !== undefined || grant.expiresAt <= Date.now()) return null;
  if ((await processingReceipts(ctx, source._id, locale, grant.termsReceipt)).length !== 1) return null;
  const stored = grant.comparison;
  const comparison = stored?.reviewId && { ...stored, reviewId: stored.reviewId };
  if (stored && (aiProcessingProhibited(stored.edition) || !comparison || !await approvedComparisonReview(ctx, source, comparison, grant.expiresAt))) return null;
  return {
    grantId: grant._id, originalKey: source.originalKey, originalRevision: source.originalRevision, expiresAt: grant.expiresAt,
    ...(comparison ? { comparison } : {}),
  };
}

export const getProcessingContext = internalQuery({
  args: processingArgs,
  returns: v.union(processingContext, v.null()),
  handler: processingContextFor,
});

const processingInputs = v.object({ arabicText: v.string(), comparison: v.optional(translationComparison) });

export const readSourceForProcessing = internalAction({
  args: { ...processingArgs, grantId: v.id("v2TranslationProcessingGrants") },
  returns: processingInputs,
  handler: async (ctx, { grantId, ...target }): Promise<Infer<typeof processingInputs>> => {
    const binding = await ctx.runQuery(internal.v2Translations.getProcessingContext, target);
    if (binding?.grantId !== grantId) throw new Error("V2_TRANSLATION_PROCESSING_UNAVAILABLE");
    const manifest = await ctx.runQuery(internal.contentReleases.getManifest, { collectionSlug: target.collectionSlug });
    if (!manifest || manifest.contentVersion !== target.contentVersion) {
      throw new Error("V2_TRANSLATION_PROCESSING_UNAVAILABLE");
    }
    const { source, arabicText, comparison } = await readTranslationSource(manifest, target.canonicalId, binding.comparison);
    const current = await ctx.runQuery(internal.v2Translations.getProcessingContext, target);
    if (current?.grantId !== grantId || current.originalKey !== source.originalKey ||
      current.originalRevision !== source.originalRevision) {
      throw new Error("V2_TRANSLATION_PROCESSING_UNAVAILABLE");
    }
    return comparison ? { arabicText, comparison } : { arabicText };
  },
});

export async function translationApproval(ctx: QueryCtx, approvalReceipt: string) {
  const [grants, offline, retired] = await Promise.all([
    ctx.db.query("v2TranslationSharingGrants").withIndex("by_approval_receipt", q =>
      q.eq("approvalReceipt", approvalReceipt),
    ).take(2),
    ctx.db.query("v2TranslationOfflineOverlays").withIndex("by_approval_receipt", q =>
      q.eq("approvalReceipt", approvalReceipt),
    ).take(2),
    ctx.db.query("retiredTranslationApprovals").withIndex("by_approval_receipt", q =>
      q.eq("approvalReceipt", approvalReceipt),
    ).first(),
  ]);
  if (retired || offline.length + grants.length > 1) return "consumed";
  return grants[0] ?? offline[0] ?? null;
}

export async function ownsTranslationApproval(
  ctx: QueryCtx, row: Doc<"v2TranslationSharingGrants"> | Doc<"v2TranslationOfflineOverlays">,
) {
  const owner = await translationApproval(ctx, row.approvalReceipt);
  return owner !== "consumed" && owner?._id === row._id;
}

export const recordSharingGrant = internalMutation({
  args: {
    ...passageArgs,
    scope: approvedTranslationScope,
    approvalReceipt: v.string(),
    expiresAt: v.number(),
  },
  returns: v.id("v2TranslationSharingGrants"),
  handler: async (ctx, { collectionSlug, contentVersion, canonicalId, scope, approvalReceipt, expiresAt }) => {
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    const source = release && await sourceFor(ctx, release._id, canonicalId);
    if (!source || source.originalKey !== scope.originalKey || !exactTranslationLocale(scope.locale) ||
      source.publishedLocales.includes(scope.locale) || !/^[0-9a-f]{64}$/.test(scope.contentSHA256) ||
      !/^[0-9a-f]{64}$/.test(approvalReceipt) || !Number.isSafeInteger(expiresAt) || expiresAt <= Date.now()) {
      throw new Error("INVALID_V2_TRANSLATION_SHARING_GRANT");
    }
    const existing = await translationApproval(ctx, approvalReceipt);
    if (existing) {
      if (existing === "consumed" || !("originalKey" in existing) || existing.correction || !grantIsCurrent(existing, Date.now()) ||
        existing.originalKey !== scope.originalKey || existing.locale !== scope.locale ||
        existing.kind !== scope.kind || existing.contentSHA256 !== scope.contentSHA256 ||
        existing.expiresAt !== expiresAt) throw new Error("INVALID_V2_TRANSLATION_SHARING_GRANT");
      return existing._id;
    }
    const grantId = await ctx.db.insert("v2TranslationSharingGrants", { ...scope, approvalReceipt, expiresAt });
    await ctx.scheduler.runAt(expiresAt, internal.v2Translations.expireSharing, { grantId });
    return grantId;
  },
});

export const recordCorrectionApproval = internalMutation({
  args: { submissionId: v.id("communitySubmissions"), packetSHA256: v.string(), approvalReceipt: v.string(), expiresAt: v.number() },
  returns: v.id("v2TranslationSharingGrants"),
  handler: async (ctx, { submissionId, packetSHA256, approvalReceipt, expiresAt }) => {
    const submission = await ctx.db.get("communitySubmissions", submissionId);
    const target = submission?.v2Target;
    if (!target || submission.status !== "v2_evidence_ready" || !sha256.test(packetSHA256) ||
      !sha256.test(approvalReceipt) || approvalReceipt === packetSHA256 || !Number.isSafeInteger(expiresAt) ||
      expiresAt <= Date.now() || (submission.expiresAt ?? 0) <= Date.now()) {
      throw new Error("INVALID_V2_CORRECTION_APPROVAL");
    }
    const release = await activeAuthorizedRelease(ctx, target.collectionSlug, target.contentVersion);
    const source = release && await sourceFor(ctx, release._id, target.canonicalId);
    const current = await outcomeFor(ctx, release, source, target.locale, Date.now());
    if (!release || !source || expiresAt > release.offlineAccessUntil || current.state !== "shared" ||
      current.translation.revisionId !== target.revisionId || source.originalRevision !== target.originalRevision) {
      throw new Error("V2_TRANSLATION_REVISION_CHANGED");
    }
    const existing = await translationApproval(ctx, approvalReceipt);
    if (existing) {
      if (existing === "consumed" || !("originalKey" in existing) || !grantIsCurrent(existing, Date.now()) ||
        existing.correction?.submissionId !== submissionId || existing.correction.packetSHA256 !== packetSHA256 ||
        existing.expiresAt !== expiresAt) throw new Error("INVALID_V2_CORRECTION_APPROVAL");
      return existing._id;
    }
    const grantId = await ctx.db.insert("v2TranslationSharingGrants", {
      originalKey: source.originalKey, locale: target.locale, kind: "community",
      contentSHA256: await translationTextDigest(submission.proposedContent), approvalReceipt, expiresAt,
      correction: { submissionId, packetSHA256, reviewDueAt: Date.now() },
    });
    await ctx.scheduler.runAt(expiresAt, internal.v2Translations.expireSharing, { grantId });
    if (v2ReviewBudget()) await ctx.scheduler.runAfter(0, internal.actions.evidenceReview.reviewV2Correction, { grantId });
    return grantId;
  },
});

const publishArgs = v.object({
  ...passageArgs,
  grantId: v.id("v2TranslationSharingGrants"),
  expectedRevision: v.union(v.id("v2TranslationRevisions"), v.null()),
  content: v.string(),
});

export const publishApproved = internalMutation({
  args: publishArgs,
  returns: v.id("v2TranslationRevisions"),
  handler: publishWithGrant,
});

export async function publishWithGrant(
  ctx: MutationCtx, { collectionSlug, contentVersion, canonicalId, grantId, expectedRevision, content }: Infer<typeof publishArgs>,
): Promise<Id<"v2TranslationRevisions">> {
    const now = Date.now();
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    const source = release && await sourceFor(ctx, release._id, canonicalId);
    const grant = await ctx.db.get("v2TranslationSharingGrants", grantId);
    if (!source || !grantIsCurrent(grant, now) || grant.originalKey !== source.originalKey ||
      source.publishedLocales.includes(grant.locale) || !content.trim() ||
      new TextEncoder().encode(content).byteLength > MAX_SHARED_TRANSLATION_BYTES ||
      await translationTextDigest(content) !== grant.contentSHA256 || !await ownsTranslationApproval(ctx, grant) ||
      grant.correction && !await correctionGrantAvailable(ctx, grant)) {
      throw new Error("V2_TRANSLATION_SHARING_GRANT_MISMATCH");
    }
    const head = await headFor(ctx, grant.originalKey, grant.locale);
    const previous = await ctx.db.query("v2TranslationRevisions").withIndex("by_grant", q =>
      q.eq("grantId", grantId),
    ).unique();
    if (previous) {
      if (head?.revisionId === previous._id) return previous._id;
      throw new Error("V2_TRANSLATION_ALREADY_SUPERSEDED");
    }
    if ((head?.revisionId ?? null) !== expectedRevision) throw new Error("V2_TRANSLATION_REVISION_CHANGED");
    const revisionId = await ctx.db.insert("v2TranslationRevisions", {
      originalKey: grant.originalKey, locale: grant.locale, kind: grant.kind, content, grantId, approvedAt: now,
    });
    if (head) await ctx.db.patch("v2TranslationHeads", head._id, { revisionId });
    else await ctx.db.insert("v2TranslationHeads", { originalKey: grant.originalKey, locale: grant.locale, revisionId });
    return revisionId;
}

export async function correctionGrantAvailable(
  ctx: QueryCtx, grant: Doc<"v2TranslationSharingGrants">, use: "display" | "offline" = "display",
): Promise<boolean> {
  const correction = grant.correction;
  if (!correction?.publicationId || !grantIsCurrent(grant, Date.now())) return false;
  const revision = await ctx.db.get("evidencePublicationRevisions", correction.publicationId);
  if (!revision || revision.sharingGrantId !== grant._id || revision.submissionId !== correction.submissionId ||
    revision.snapshotSha256 !== correction.packetSHA256 || revision.outputSha256 !== grant.contentSHA256) return false;
  return retainedEvidenceAvailable(ctx, revision, use, new PublicationReadBudget(40));
}

export const expireSharing = internalMutation({
  args: { grantId: v.id("v2TranslationSharingGrants") },
  returns: v.null(),
  handler: async (ctx, { grantId }) => {
    const grant = await ctx.db.get("v2TranslationSharingGrants", grantId);
    const now = Date.now();
    if (grant && grant.expiredAt === undefined && grant.expiresAt <= now) {
      await ctx.db.patch("v2TranslationSharingGrants", grantId, { expiredAt: now });
      if (grant.correction?.publicationId) await revokeEvidencePublication(ctx, grant.correction.submissionId, "expired");
    }
    return null;
  },
});

export const revokeSharing = internalMutation({
  args: { grantId: v.id("v2TranslationSharingGrants") },
  returns: v.null(),
  handler: async (ctx, { grantId }) => {
    const grant = await ctx.db.get("v2TranslationSharingGrants", grantId);
    if (grant && grant.revokedAt === undefined) {
      await ctx.db.patch("v2TranslationSharingGrants", grantId, { revokedAt: Date.now() });
      if (grant.correction?.publicationId) await revokeEvidencePublication(ctx, grant.correction.submissionId, "rights");
    }
    return null;
  },
});

export async function outcomeFor(
  ctx: QueryCtx, release: Pick<Doc<"contentReleases">, "offlineAccessUntil"> | null, source: Doc<"v2TranslationSources"> | null,
  locale: string, now: number, use: "display" | "offline" = "display",
): Promise<Infer<typeof outcome>> {
  if (!source || !release) return { state: "unavailable" };
  if (source.publishedLocales.includes(locale)) return { state: "publisher" };
  const head = await headFor(ctx, source.originalKey, locale);
  const revision = head && await ctx.db.get("v2TranslationRevisions", head.revisionId);
  const grant = revision && await ctx.db.get("v2TranslationSharingGrants", revision.grantId);
  if (!revision || !grantIsCurrent(grant, now) || grant.correction && !await correctionGrantAvailable(ctx, grant, use)) {
    return { state: "missing" };
  }
  if (revision.originalKey !== source.originalKey || revision.locale !== locale ||
    grant.originalKey !== revision.originalKey || grant.locale !== revision.locale || grant.kind !== revision.kind ||
    grant.contentSHA256 !== await translationTextDigest(revision.content) || !await ownsTranslationApproval(ctx, grant)) {
    return { state: "unavailable" };
  }
  return {
    state: "shared",
    translation: {
      revisionId: revision._id, originalRevision: source.originalRevision, locale, kind: revision.kind,
      content: revision.content, validUntil: Math.min(grant.expiresAt, release.offlineAccessUntil),
    },
  };
}

export async function generationLookup(ctx: QueryCtx, target: Infer<typeof processingTarget>) {
  if (!contentDeliveryOrigin() || !isTranslationCanonicalId(target.canonicalId) || !exactTranslationLocale(target.locale)) {
    return { state: "unavailable" as const };
  }
  const release = await activeAuthorizedRelease(ctx, target.collectionSlug, target.contentVersion);
  const source = release && await sourceFor(ctx, release._id, target.canonicalId);
  return outcomeFor(ctx, release, source, target.locale, Date.now());
}

export async function currentSharedRevision(ctx: QueryCtx, target: V2SharedRevisionTarget) {
  const current = await generationLookup(ctx, target);
  if (current.state !== "shared" || current.translation.revisionId !== target.revisionId ||
    current.translation.originalRevision !== target.originalRevision) return null;
  return current.translation;
}

export const reportShared = mutation({
  args: {
    ...v2SharedRevisionTarget.fields,
    expectedSubject: v.string(),
    reason: v.string(),
  },
  returns: v.object({ ok: v.boolean() }),
  handler: async (ctx, { expectedSubject, reason, ...target }) => {
    const user = await evidenceUser(ctx);
    // A request prepared under a previous native session can be replayed after reconnect.
    if (user.clerkId !== expectedSubject) throw new Error("V2_TRANSLATION_REPORT_SIGN_IN");
    const now = Date.now();
    const existing = await ctx.db.query("v2TranslationReports").withIndex("by_reporter_revision", q =>
      q.eq("reporterUserId", user._id).eq("revisionId", target.revisionId)
        .eq("contentVersion", target.contentVersion).eq("collectionSlug", target.collectionSlug)
        .eq("canonicalId", target.canonicalId).eq("locale", target.locale).eq("originalRevision", target.originalRevision),
    ).unique();
    if (existing && existing.expiresAt > now) return { ok: true };
    if (!await currentSharedRevision(ctx, target)) throw new Error("V2_TRANSLATION_REVISION_CHANGED");
    const explanation = privateExplanation(reason);
    await admitEvidenceRequest(ctx, user._id, "report");
    if (existing) await ctx.db.delete("v2TranslationReports", existing._id);
    await ctx.db.insert("v2TranslationReports", {
      ...target, reporterUserId: user._id, reason: explanation,
      createdAt: now, expiresAt: now + APPEAL_WINDOW_MS,
    });
    return { ok: true };
  },
});

/** Trusted review intake. Reader reports are allegations and do not grant publication authority. */
export const reviewReports = internalQuery({
  args: { paginationOpts: paginationOptsValidator },
  handler: async (ctx, { paginationOpts }) => {
    const result = await ctx.db.query("v2TranslationReports").withIndex("by_expiry", q =>
      q.gt("expiresAt", Date.now()),
    ).paginate({ ...paginationOpts, numItems: Math.min(25, paginationOpts.numItems) });
    return {
      ...result,
      page: result.page.map(({ collectionSlug, contentVersion, canonicalId, originalRevision, locale, revisionId, reason, createdAt }) => ({
        collectionSlug, contentVersion, canonicalId, originalRevision, locale, revisionId, reason, createdAt,
      })),
    };
  },
});

/** Cache-only. A registered original is required before this query can confirm absence. */
export const resolve = query({
  args: { ...releaseArgs, canonicalIds: v.array(v.string()), locale: v.string() },
  returns: v.array(v.object({ canonicalId: v.string(), outcome })),
  handler: async (ctx, { collectionSlug, contentVersion, canonicalIds, locale }) => {
    if (canonicalIds.length > 10 || !canonicalIds.every(isTranslationCanonicalId) || !exactTranslationLocale(locale)) {
      throw new Error("INVALID_V2_TRANSLATION_LOOKUP");
    }
    const release = contentDeliveryOrigin() ? await activeAuthorizedRelease(ctx, collectionSlug, contentVersion) : null;
    const now = Date.now();
    const canOfferGeneration = V2_GENERATION_ENABLED() && supportsV2GenerationLocale(locale) && translationLocaleApproved(locale, "hadith");
    return Promise.all([...new Set(canonicalIds)].map(async canonicalId => {
      const source = release && await sourceFor(ctx, release._id, canonicalId);
      const resolved = await outcomeFor(ctx, release, source, locale, now);
      if (resolved.state === "missing" && canOfferGeneration && source) {
        const grant = await processingGrantForSource(ctx, source, locale);
        if (grant && grant.expiresAt > now + LEASE_MS) resolved.generationAvailable = true;
      }
      return { canonicalId, outcome: resolved };
    }));
  },
});
