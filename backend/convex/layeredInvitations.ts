import { v } from "convex/values";
import { internalMutation } from "./_generated/server";
import { translationTextDigest } from "./lib/v2Translation";
import { findLayer } from "./layeredContent";
import {
  activeInvitationBase, currentInvitationApproval, findLayeredInvitationApproval, findLayeredReaderAccess, findLayeredReaderCatalog,
  layeredContentEnabled, layeredHostedAccountOnly, SHA256,
} from "./lib/layeredRelease";

export const approveInvitations = internalMutation({
  args: { manifestSHA256: v.string(), permissionRef: v.string(), approvalRevision: v.string(), expiresAt: v.number() },
  returns: v.number(),
  handler: async (ctx, { manifestSHA256, permissionRef, approvalRevision, expiresAt }) => {
    const now = Date.now();
    if (!layeredContentEnabled() || !layeredHostedAccountOnly() || !SHA256.test(manifestSHA256) ||
      !SHA256.test(approvalRevision) || !Number.isSafeInteger(expiresAt) || expiresAt <= now ||
      permissionRef.length > 1024 || permissionRef !== permissionRef.trim()) throw new Error("INVALID_LAYER_INVITATION_APPROVAL");
    const url = new URL(permissionRef);
    if (url.protocol !== "https:" || url.username || url.password || url.search) throw new Error("INVALID_LAYER_INVITATION_APPROVAL");
    const release = await findLayer(ctx, manifestSHA256);
    if (!release || !await activeInvitationBase(ctx, release, now)) throw new Error("LAYER_INVITATION_UNAVAILABLE");
    const anchor = await ctx.db.get("contentReleaseGrants", release.grantId);
    if (!anchor || !("kind" in anchor.scope) || anchor.scope.audience.kind !== "account" ||
      expiresAt > anchor.scope.expiresAt) throw new Error("INVALID_LAYER_INVITATION_APPROVAL");
    const prior = await findLayeredInvitationApproval(ctx, manifestSHA256);
    if (prior?.approvalRevision === approvalRevision) {
      if (prior.anchorGrantId !== release.grantId || prior.permissionRef !== permissionRef ||
        prior.expiresAt !== expiresAt || prior.revokedAt !== undefined) throw new Error("IMMUTABLE_LAYER_INVITATION_APPROVAL");
      return prior.generation;
    }
    const generation = (prior?.generation ?? 0) + 1;
    if (!Number.isSafeInteger(generation)) throw new Error("INVALID_LAYER_INVITATION_APPROVAL");
    const scope = { anchorGrantId: release.grantId, approvalRevision, permissionRef, generation, expiresAt, revokedAt: undefined };
    if (prior) await ctx.db.patch("layeredInvitationApprovals", prior._id, scope);
    else await ctx.db.insert("layeredInvitationApprovals", { manifestSHA256, ...scope });
    return generation;
  },
});

export const revokeInvitations = internalMutation({
  args: { manifestSHA256: v.string(), expectedGeneration: v.number() },
  returns: v.boolean(),
  handler: async (ctx, { manifestSHA256, expectedGeneration }) => {
    if (!layeredHostedAccountOnly() || !SHA256.test(manifestSHA256)) return false;
    const approval = await findLayeredInvitationApproval(ctx, manifestSHA256);
    if (approval?.generation !== expectedGeneration) return false;
    if (approval.revokedAt === undefined) await ctx.db.patch("layeredInvitationApprovals", approval._id, { revokedAt: Date.now() });
    return true;
  },
});

export const inviteReader = internalMutation({
  args: { manifestSHA256: v.string(), tokenIdentifier: v.string(), expiresAt: v.number() },
  returns: v.id("contentReleaseGrants"),
  handler: async (ctx, { manifestSHA256, tokenIdentifier, expiresAt }) => {
    const now = Date.now();
    if (!layeredContentEnabled() || !layeredHostedAccountOnly() || !SHA256.test(manifestSHA256) ||
      tokenIdentifier !== tokenIdentifier.trim() || !tokenIdentifier || tokenIdentifier.length > 512 ||
      !Number.isSafeInteger(expiresAt) || expiresAt <= now) throw new Error("INVALID_LAYER_INVITATION");
    const release = await findLayer(ctx, manifestSHA256);
    const base = release && await activeInvitationBase(ctx, release, now);
    if (!release || !base) throw new Error("LAYER_INVITATION_UNAVAILABLE");
    const approval = await currentInvitationApproval(ctx, release, now);
    if (!approval || expiresAt > approval.expiresAt) throw new Error("LAYER_INVITATION_APPROVAL_REQUIRED");
    const anchor = await ctx.db.get("contentReleaseGrants", release.grantId);
    if (!anchor || !("kind" in anchor.scope) || anchor.scope.audience.kind !== "account" ||
      anchor.scope.audience.tokenIdentifier === tokenIdentifier || expiresAt > anchor.scope.expiresAt) {
      throw new Error("INVALID_LAYER_INVITATION");
    }
    const accountDigest = await translationTextDigest(tokenIdentifier);
    const prior = await findLayeredReaderAccess(ctx, manifestSHA256, tokenIdentifier);
    if (prior) {
      const grant = await ctx.db.get("contentReleaseGrants", prior.grantId);
      if (!grant || prior.grantId === prior.anchorGrantId || !("kind" in grant.scope) ||
        grant.scope.manifestSHA256 !== manifestSHA256 || grant.scope.audience.kind !== "account" ||
        grant.scope.audience.tokenIdentifier !== tokenIdentifier) throw new Error("INVALID_LAYER_INVITATION");
      if (prior.anchorGrantId === release.grantId && prior.approvalGeneration === approval.generation && grant.revokedAt === undefined &&
        grant.scope.expiresAt === expiresAt && grant.licenseId === anchor.licenseId) {
        if (prior.accountDigest !== accountDigest) await ctx.db.patch("layeredReaderAccess", prior._id, { accountDigest });
        return prior.grantId;
      }
      if (grant.revokedAt === undefined) await ctx.db.patch("contentReleaseGrants", grant._id, { revokedAt: now });
    }
    const grantId = await ctx.db.insert("contentReleaseGrants", {
      licenseId: anchor.licenseId, scope: { kind: "layer", manifestSHA256, expiresAt, audience: { kind: "account", tokenIdentifier } },
    });
    if (prior) await ctx.db.patch("layeredReaderAccess", prior._id, { grantId, accountDigest, anchorGrantId: release.grantId, approvalGeneration: approval.generation });
    else await ctx.db.insert("layeredReaderAccess", { manifestSHA256, tokenIdentifier, accountDigest, grantId, anchorGrantId: release.grantId, approvalGeneration: approval.generation });
    if (release.manifest.kind === "base") {
      const catalog = await findLayeredReaderCatalog(ctx, tokenIdentifier, release.manifest.collectionId);
      if (catalog) await ctx.db.patch("layeredReaderCatalog", catalog._id, { releaseId: release._id });
      else await ctx.db.insert("layeredReaderCatalog", { tokenIdentifier, collectionId: release.manifest.collectionId, releaseId: release._id });
    }
    return grantId;
  },
});

export const revokeReader = internalMutation({
  args: { manifestSHA256: v.string(), tokenIdentifier: v.string(), expectedGrantId: v.id("contentReleaseGrants") },
  returns: v.boolean(),
  handler: async (ctx, { manifestSHA256, tokenIdentifier, expectedGrantId }) => {
    if (!layeredHostedAccountOnly() || !SHA256.test(manifestSHA256)) return false;
    const prior = await findLayeredReaderAccess(ctx, manifestSHA256, tokenIdentifier);
    if (prior?.grantId !== expectedGrantId || prior.grantId === prior.anchorGrantId) return false;
    const grant = await ctx.db.get("contentReleaseGrants", expectedGrantId);
    if (!grant || !("kind" in grant.scope) || grant.scope.manifestSHA256 !== manifestSHA256 ||
      grant.scope.audience.kind !== "account" || grant.scope.audience.tokenIdentifier !== tokenIdentifier) return false;
    if (grant.revokedAt === undefined) await ctx.db.patch("contentReleaseGrants", grant._id, { revokedAt: Date.now() });
    const release = await findLayer(ctx, manifestSHA256);
    if (release?.manifest.kind === "base") {
      const catalog = await findLayeredReaderCatalog(ctx, tokenIdentifier, release.manifest.collectionId);
      if (catalog?.releaseId === release._id) await ctx.db.delete("layeredReaderCatalog", catalog._id);
    }
    return true;
  },
});
