import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { internalAction, type ActionCtx } from "./_generated/server";
import {
  AUTO_PUBLICATION_THRESHOLD,
  independentReviewPair,
  injectionSuspected,
  parseReviewVerdict,
  reviewPass,
  type ReviewPacket,
} from "./lib/evidenceReviewPolicy";
import {
  comparisonEdition,
  comparisonReviewVerdict,
  isTranslationCanonicalId,
  readTranslationSource,
  translationTextDigest,
} from "./lib/v2Translation";

const REVIEW_PROFILE = "v2-comparison-review-v1";
const ARABIC_SOURCE_ID = "arabic:0";
const MAX_ARABIC_BYTES = 24_000;
const sha256 = /^[0-9a-f]{64}$/;

const reviewArgs = {
  collectionSlug: v.string(),
  contentVersion: v.string(),
  canonicalId: v.string(),
  comparison: comparisonEdition,
  reviewTermsReceipt: v.string(),
  expiresAt: v.number(),
};
type ReviewArgs = { [K in keyof typeof reviewArgs]: Infer<(typeof reviewArgs)[K]> };

const preparedPacket = v.object({
  packet: v.string(),
  packetSHA256: v.string(),
  originalRevision: v.string(),
});

async function verifiedPacket(ctx: ActionCtx, args: ReviewArgs): Promise<Infer<typeof preparedPacket>> {
  if (!isTranslationCanonicalId(args.canonicalId) || !sha256.test(args.reviewTermsReceipt) ||
    args.comparison.locale === "ar" || !sha256.test(args.comparison.textSHA256) ||
    !Number.isSafeInteger(args.expiresAt) || args.expiresAt <= Date.now()) {
    throw new Error("INVALID_V2_COMPARISON_REVIEW_PACKET");
  }
  const manifest = await ctx.runQuery(internal.contentReleases.getManifest, { collectionSlug: args.collectionSlug });
  if (!manifest || manifest.contentVersion !== args.contentVersion || args.expiresAt > manifest.offlineAccessUntil) {
    throw new Error("V2_COMPARISON_REVIEW_RELEASE_UNAVAILABLE");
  }
  const verified = await readTranslationSource(manifest, args.canonicalId, args.comparison);
  if (!verified.comparison || new TextEncoder().encode(verified.arabicText).byteLength > MAX_ARABIC_BYTES ||
    injectionSuspected(verified.arabicText)) {
    throw new Error("V2_COMPARISON_REVIEW_INPUT_UNAVAILABLE");
  }
  const current = await ctx.runQuery(internal.contentReleases.getManifest, { collectionSlug: args.collectionSlug });
  if (!current || current.contentVersion !== args.contentVersion || Date.now() >= args.expiresAt ||
    args.expiresAt > current.offlineAccessUntil) throw new Error("V2_COMPARISON_REVIEW_RELEASE_UNAVAILABLE");
  const originalRevision = verified.source.originalRevision;
  const packet: ReviewPacket = {
    policyVersion: REVIEW_PROFILE,
    untrustedData: {
      canonicalId: args.canonicalId,
      language: verified.comparison.locale,
      proposedTranslation: verified.comparison.content,
      sources: [{
        id: ARABIC_SOURCE_ID, kind: "arabic", language: "ar", text: verified.arabicText,
        citation: { url: "", title: "Verified Arabic original", location: verified.source.passageNumber },
        spans: [],
      }],
    },
  };
  const serialized = JSON.stringify(packet);
  const packetSHA256 = await translationTextDigest(JSON.stringify([
    REVIEW_PROFILE, args.collectionSlug, args.contentVersion, args.canonicalId, originalRevision, verified.source.originalKey,
    args.comparison.locale, args.comparison.edition, args.comparison.version,
    args.comparison.snapshotSHA256, args.comparison.textSHA256, args.reviewTermsReceipt, args.expiresAt, serialized,
  ]));
  return { packet: serialized, packetSHA256, originalRevision };
}

const boundPass = v.object({ ...reviewPass.fields, packetSHA256: v.string() });

/** A trusted, rights-scoped workflow requests exact bytes explicitly before invoking any reviewer. */
export const prepare = internalAction({
  args: reviewArgs,
  returns: preparedPacket,
  handler: verifiedPacket,
});

const appliedReview = v.object({
  reviewId: v.id("v2TranslationComparisonReviews"),
  verdict: comparisonReviewVerdict,
  packetSHA256: v.string(),
});

/** Verify and record two supplied review passes. This action never dispatches a provider. */
export const apply = internalAction({
  args: {
    ...reviewArgs,
    expectedReviewId: v.union(v.id("v2TranslationComparisonReviews"), v.null()),
    passes: v.array(boundPass),
  },
  returns: appliedReview,
  handler: async (ctx, { passes, expectedReviewId, ...args }): Promise<Infer<typeof appliedReview>> => {
    if (!independentReviewPair(passes) || passes.some(pass => !sha256.test(pass.packetSHA256) ||
      !/^[a-z0-9][a-z0-9._-]{0,119}$/i.test(pass.modelVersion) || pass.requestId.length > 200)) {
      throw new Error("INVALID_V2_COMPARISON_REVIEW_PASSES");
    }
    const reviews = passes.map(pass => {
      const verdict = parseReviewVerdict(pass.verdict);
      if (!verdict || verdict.supports.length || verdict.comparisons.length !== 1 ||
        verdict.comparisons[0]?.sourceId !== ARABIC_SOURCE_ID) throw new Error("INVALID_V2_COMPARISON_REVIEW_VERDICT");
      return verdict;
    });
    const packet = await verifiedPacket(ctx, args);
    if (passes.some(pass => pass.packetSHA256 !== packet.packetSHA256)) throw new Error("V2_COMPARISON_REVIEW_PACKET_CHANGED");
    const equivalent = reviews.every(result =>
      result.confidence > AUTO_PUBLICATION_THRESHOLD && result.consistent && !result.contradiction &&
      !result.unsupportedClaims && !result.injection && !result.abuseFlags.length &&
      result.comparisons.every(source => source.consistent && !source.contradiction && !source.unsupportedClaims)
    );
    const conflicting = reviews.every(result =>
      result.contradiction || result.comparisons.some(source => source.contradiction)
    );
    const verdict = equivalent ? "equivalent" : conflicting ? "conflicting" : "inconclusive";
    const decisionReceipt = await translationTextDigest(JSON.stringify([
      REVIEW_PROFILE, packet.packetSHA256, verdict,
      passes.map((pass, index) => [pass.pass, pass.model, pass.modelVersion, pass.requestId, reviews[index]]),
    ]));
    const reviewId: Id<"v2TranslationComparisonReviews"> = await ctx.runMutation(internal.v2Translations.recordComparisonReview, {
      collectionSlug: args.collectionSlug, contentVersion: args.contentVersion, canonicalId: args.canonicalId,
      originalRevision: packet.originalRevision, comparison: args.comparison,
      verdict, decisionReceipt, expiresAt: args.expiresAt, expectedReviewId,
    });
    return { reviewId, verdict, packetSHA256: packet.packetSHA256 };
  },
});
