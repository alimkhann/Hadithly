import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import type { QueryCtx } from "./_generated/server";
import { internalAction, internalMutation, internalQuery, query } from "./_generated/server";
import { internal } from "./_generated/api";
import { activeAuthorizedRelease } from "./contentReleases";
import { contentDeliveryOrigin } from "./lib/contentRelease";
import { GENERATION_MODEL } from "./lib/generationPolicy";
import {
  approvedTranslationScope,
  derivedTranslationKind,
  exactTranslationLocale,
  isTranslationCanonicalId,
  readTranslationSource,
  translationSource,
  translationTextDigest,
} from "./lib/v2Translation";

const releaseArgs = { collectionSlug: v.string(), contentVersion: v.string() };
const passageArgs = { ...releaseArgs, canonicalId: v.string() };
const processingArgs = { ...passageArgs, locale: v.string() };
const sharedTranslation = v.object({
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
  v.object({ state: v.literal("missing") }),
  v.object({ state: v.literal("unavailable") }),
);

function sourceFor(ctx: QueryCtx, releaseId: Id<"contentReleases">, canonicalId: string) {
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

/** Processing permission is independent of release display and translation sharing. */
export const recordProcessingGrant = internalMutation({
  args: { ...processingArgs, termsReceipt: v.string(), expiresAt: v.number() },
  returns: v.id("v2TranslationProcessingGrants"),
  handler: async (ctx, { collectionSlug, contentVersion, canonicalId, locale, termsReceipt, expiresAt }) => {
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    const source = release && await sourceFor(ctx, release._id, canonicalId);
    if (!release || !source || !exactTranslationLocale(locale) || source.publishedLocales.includes(locale) ||
      !/^[0-9a-f]{64}$/.test(termsReceipt) || !Number.isSafeInteger(expiresAt) ||
      expiresAt <= Date.now() || expiresAt > release.offlineAccessUntil) {
      throw new Error("INVALID_V2_TRANSLATION_PROCESSING_GRANT");
    }
    return ctx.db.insert("v2TranslationProcessingGrants", {
      sourceId: source._id, locale, processorModel: GENERATION_MODEL, termsReceipt, expiresAt,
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
  grantId: v.id("v2TranslationProcessingGrants"),
  originalKey: v.string(),
  originalRevision: v.string(),
});

export const getProcessingContext = internalQuery({
  args: processingArgs,
  returns: v.union(processingContext, v.null()),
  handler: async (ctx, { collectionSlug, contentVersion, canonicalId, locale }) => {
    if (!contentDeliveryOrigin() || !isTranslationCanonicalId(canonicalId) || !exactTranslationLocale(locale)) return null;
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    const source = release && await sourceFor(ctx, release._id, canonicalId);
    if (!source || source.publishedLocales.includes(locale)) return null;
    const [grant] = await ctx.db.query("v2TranslationProcessingGrants")
      .withIndex("by_source_locale_model", q =>
        q.eq("sourceId", source._id).eq("locale", locale).eq("processorModel", GENERATION_MODEL))
      .order("desc").take(1);
    if (!grant || grant.revokedAt !== undefined || grant.expiresAt <= Date.now()) return null;
    return { grantId: grant._id, originalKey: source.originalKey, originalRevision: source.originalRevision };
  },
});

export const readSourceForProcessing = internalAction({
  args: { ...processingArgs, grantId: v.id("v2TranslationProcessingGrants") },
  returns: v.string(),
  handler: async (ctx, { grantId, ...target }): Promise<string> => {
    const binding = await ctx.runQuery(internal.v2Translations.getProcessingContext, target);
    if (binding?.grantId !== grantId) throw new Error("V2_TRANSLATION_PROCESSING_UNAVAILABLE");
    const manifest = await ctx.runQuery(internal.contentReleases.getManifest, { collectionSlug: target.collectionSlug });
    if (!manifest || manifest.contentVersion !== target.contentVersion) {
      throw new Error("V2_TRANSLATION_PROCESSING_UNAVAILABLE");
    }
    const { source, arabicText } = await readTranslationSource(manifest, target.canonicalId);
    const current = await ctx.runQuery(internal.v2Translations.getProcessingContext, target);
    if (current?.grantId !== grantId || current.originalKey !== source.originalKey ||
      current.originalRevision !== source.originalRevision) {
      throw new Error("V2_TRANSLATION_PROCESSING_UNAVAILABLE");
    }
    return arabicText;
  },
});

/** This operator entry point records an independently approved sharing decision. */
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
    const grantId = await ctx.db.insert("v2TranslationSharingGrants", { ...scope, approvalReceipt, expiresAt });
    await ctx.scheduler.runAt(expiresAt, internal.v2Translations.expireSharing, { grantId });
    return grantId;
  },
});

export const publishApproved = internalMutation({
  args: {
    ...passageArgs,
    grantId: v.id("v2TranslationSharingGrants"),
    expectedRevision: v.union(v.id("v2TranslationRevisions"), v.null()),
    content: v.string(),
  },
  returns: v.id("v2TranslationRevisions"),
  handler: async (ctx, { collectionSlug, contentVersion, canonicalId, grantId, expectedRevision, content }) => {
    const now = Date.now();
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    const source = release && await sourceFor(ctx, release._id, canonicalId);
    const grant = await ctx.db.get("v2TranslationSharingGrants", grantId);
    if (!source || !grantIsCurrent(grant, now) || grant.originalKey !== source.originalKey ||
      source.publishedLocales.includes(grant.locale) || !content.trim() ||
      new TextEncoder().encode(content).byteLength > 24_000 ||
      await translationTextDigest(content) !== grant.contentSHA256) {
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
  },
});

export const expireSharing = internalMutation({
  args: { grantId: v.id("v2TranslationSharingGrants") },
  returns: v.null(),
  handler: async (ctx, { grantId }) => {
    const grant = await ctx.db.get("v2TranslationSharingGrants", grantId);
    const now = Date.now();
    if (grant && grant.expiredAt === undefined && grant.expiresAt <= now) {
      await ctx.db.patch("v2TranslationSharingGrants", grantId, { expiredAt: now });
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
    }
    return null;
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
    const release = contentDeliveryOrigin() && await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    const now = Date.now();
    return Promise.all([...new Set(canonicalIds)].map(async canonicalId => {
      const source = release && await sourceFor(ctx, release._id, canonicalId);
      if (!source || !release) return { canonicalId, outcome: { state: "unavailable" as const } };
      if (source.publishedLocales.includes(locale)) return { canonicalId, outcome: { state: "publisher" as const } };
      const head = await headFor(ctx, source.originalKey, locale);
      const revision = head && await ctx.db.get("v2TranslationRevisions", head.revisionId);
      const grant = revision && await ctx.db.get("v2TranslationSharingGrants", revision.grantId);
      if (!revision || !grantIsCurrent(grant, now)) return { canonicalId, outcome: { state: "missing" as const } };
      if (revision.originalKey !== source.originalKey || revision.locale !== locale ||
        grant.originalKey !== revision.originalKey || grant.locale !== revision.locale || grant.kind !== revision.kind) {
        return { canonicalId, outcome: { state: "unavailable" as const } };
      }
      return {
        canonicalId,
        outcome: {
          state: "shared" as const,
          translation: {
            revisionId: revision._id, originalRevision: source.originalRevision, locale, kind: revision.kind,
            content: revision.content, validUntil: Math.min(grant.expiresAt, release.offlineAccessUntil),
          },
        },
      };
    }));
  },
});
