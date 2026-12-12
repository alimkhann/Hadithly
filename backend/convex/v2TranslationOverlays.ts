import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, query, type QueryCtx } from "./_generated/server";
import { activeAuthorizedRelease } from "./contentReleases";
import { contentDeliveryOrigin } from "./lib/contentRelease";
import { exactTranslationLocale, isTranslationCanonicalId, translationTextDigest } from "./lib/v2Translation";
import { outcomeFor, ownsTranslationApproval, sourceFor, translationApproval } from "./v2Translations";

const MAX_MEMBERS = 48;
const MAX_BYTES = 512 * 1024;
const MAX_OFFLINE_MS = 86_400_000;
const sha256 = /^[0-9a-f]{64}$/;

const target = { collectionSlug: v.string(), contentVersion: v.string(), locale: v.string() };
const member = v.object({ canonicalId: v.string(), revisionId: v.id("v2TranslationRevisions") });

function latestFor(ctx: QueryCtx, releaseId: Id<"contentReleases">, locale: string) {
  return ctx.db.query("v2TranslationOfflineOverlays").withIndex("by_release_locale", q =>
    q.eq("releaseId", releaseId).eq("locale", locale),
  ).order("desc").first();
}

async function payloadFor(
  ctx: QueryCtx, release: Doc<"contentReleases">, locale: string,
  members: Infer<typeof member>[], offlineAccessUntil: number, now: number,
) {
  const translations = await Promise.all(members.map(async ({ canonicalId, revisionId }) => {
    const source = await sourceFor(ctx, release._id, canonicalId);
    const resolved = await outcomeFor(ctx, release, source, locale, now, "offline");
    if (resolved.state !== "shared" || resolved.translation.revisionId !== revisionId ||
      resolved.translation.validUntil < offlineAccessUntil) return null;
    const { originalRevision, kind, content } = resolved.translation;
    return { canonicalId, revisionId, originalRevision, kind, content };
  }));
  if (translations.some(translation => translation === null)) return null;
  const payload = JSON.stringify({
    schemaVersion: 1, collectionSlug: release.collectionSlug, contentVersion: release.contentVersion,
    locale, offlineAccessUntil, translations,
  });
  return new TextEncoder().encode(payload).byteLength <= MAX_BYTES ? payload : null;
}

/** A separately recorded offline approval covers one exact release, locale, and set of public heads. */
export const authorize = internalMutation({
  args: {
    ...target, members: v.array(member), offlineAccessUntil: v.number(), approvalReceipt: v.string(),
    expectedOverlayId: v.union(v.id("v2TranslationOfflineOverlays"), v.null()),
  },
  returns: v.object({ overlayId: v.id("v2TranslationOfflineOverlays"), version: v.string() }),
  handler: async (ctx, { collectionSlug, contentVersion, locale, members, offlineAccessUntil, approvalReceipt, expectedOverlayId }) => {
    const now = Date.now();
    if (!exactTranslationLocale(locale) || locale === "ar" || !sha256.test(approvalReceipt) ||
      !Number.isSafeInteger(offlineAccessUntil) || offlineAccessUntil <= now || offlineAccessUntil > now + MAX_OFFLINE_MS ||
      members.length < 1 || members.length > MAX_MEMBERS ||
      !members.every(({ canonicalId }) => isTranslationCanonicalId(canonicalId)) ||
      new Set(members.map(({ canonicalId }) => canonicalId)).size !== members.length) {
      throw new Error("INVALID_V2_TRANSLATION_OFFLINE_SCOPE");
    }
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    if (!release || offlineAccessUntil > release.offlineAccessUntil) throw new Error("V2_TRANSLATION_RELEASE_UNAVAILABLE");
    const ordered = [...members].sort((a, b) => a.canonicalId.localeCompare(b.canonicalId, "en"));
    const payload = await payloadFor(ctx, release, locale, ordered, offlineAccessUntil, now);
    if (!payload) throw new Error("V2_TRANSLATION_OFFLINE_MEMBERS_UNAVAILABLE");
    const version = await translationTextDigest(payload);
    const previous = await latestFor(ctx, release._id, locale);
    if (previous?.version === version && previous.approvalReceipt === approvalReceipt && previous.revokedAt === undefined &&
      await ownsTranslationApproval(ctx, previous)) {
      return { overlayId: previous._id, version };
    }
    if ((previous?._id ?? null) !== expectedOverlayId) throw new Error("V2_TRANSLATION_OFFLINE_OVERLAY_CHANGED");
    if (await translationApproval(ctx, approvalReceipt)) throw new Error("V2_TRANSLATION_OFFLINE_APPROVAL_ALREADY_USED");
    const overlayId = await ctx.db.insert("v2TranslationOfflineOverlays", {
      releaseId: release._id, locale, members: ordered, offlineAccessUntil, approvalReceipt, version,
    });
    await ctx.scheduler.runAt(offlineAccessUntil, internal.v2TranslationOverlays.expire, { overlayId });
    return { overlayId, version };
  },
});

export const revoke = internalMutation({
  args: { overlayId: v.id("v2TranslationOfflineOverlays") },
  returns: v.null(),
  handler: async (ctx, { overlayId }) => {
    const current = await ctx.db.get("v2TranslationOfflineOverlays", overlayId);
    if (current && current.revokedAt === undefined) {
      await ctx.db.patch("v2TranslationOfflineOverlays", overlayId, { revokedAt: Date.now() });
    }
    return null;
  },
});

export const expire = internalMutation({
  args: { overlayId: v.id("v2TranslationOfflineOverlays") },
  returns: v.null(),
  handler: async (ctx, { overlayId }) => {
    const current = await ctx.db.get("v2TranslationOfflineOverlays", overlayId);
    const now = Date.now();
    if (current && current.expiredAt === undefined && current.offlineAccessUntil <= now) {
      await ctx.db.patch("v2TranslationOfflineOverlays", overlayId, { expiredAt: now });
    }
    return null;
  },
});

export const download = query({
  args: { ...target, knownVersion: v.optional(v.string()) },
  returns: v.union(
    v.object({ state: v.literal("unavailable") }),
    v.object({ state: v.literal("absent") }),
    v.object({ state: v.literal("unchanged") }),
    v.object({ state: v.literal("changed") }),
    v.object({ state: v.literal("ready"), version: v.string(), payload: v.string() }),
  ),
  handler: async (ctx, { collectionSlug, contentVersion, locale, knownVersion }) => {
    if (!exactTranslationLocale(locale) || (knownVersion !== undefined && !sha256.test(knownVersion))) {
      throw new Error("INVALID_V2_TRANSLATION_OFFLINE_LOOKUP");
    }
    if (!contentDeliveryOrigin()) return { state: "unavailable" as const };
    const release = await activeAuthorizedRelease(ctx, collectionSlug, contentVersion);
    if (!release) return { state: "absent" as const };
    const overlay = await latestFor(ctx, release._id, locale);
    const now = Date.now();
    if (!overlay || overlay.revokedAt !== undefined || overlay.expiredAt !== undefined || overlay.offlineAccessUntil <= now ||
      !await ownsTranslationApproval(ctx, overlay)) {
      return { state: "absent" as const };
    }
    // A random cache validator cannot force a fresh read of all the shared texts.
    if (knownVersion !== undefined && knownVersion !== overlay.version) return { state: "changed" as const };
    const payload = await payloadFor(ctx, release, locale, overlay.members, overlay.offlineAccessUntil, now);
    if (!payload || await translationTextDigest(payload) !== overlay.version) return { state: "absent" as const };
    if (overlay.version === knownVersion) return { state: "unchanged" as const };
    return { state: "ready" as const, version: overlay.version, payload };
  },
});
