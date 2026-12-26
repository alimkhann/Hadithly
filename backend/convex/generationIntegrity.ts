import { internalMutation, internalQuery, mutation, type MutationCtx } from "./_generated/server";
import { ConvexError, v } from "convex/values";
import { requireIdentity } from "./lib/identity";
import { generationIdentity, generationLanguage, translationLocaleApproved } from "./lib/generationPolicy";
import { parseInternalHadithId } from "./lib/sunnahNow";
import { admitRate } from "./quotas";
import type { Id } from "./_generated/dataModel";
import { LEASE_MS } from "./lib/generationPolicy";
import { translationTextDigest } from "./lib/v2Translation";
import { automaticRequest, backgroundRequest, challengeKey, generationModeAllowed, v2GenerationTarget, V2_GENERATION_ENABLED } from "./lib/v2Generation";
import { generationRequestContext, reusableJob } from "./v2TranslationJobs";
import { issueProcessingPolicyGrant } from "./layeredTranslation";
import { isLocalContentBackend } from "./lib/developmentContent";

export const integrityProof = v.union(
  v.object({ kind: v.literal("app_attest"), keyId: v.string(), attestation: v.optional(v.string()), assertion: v.optional(v.string()) }),
  v.object({ kind: v.literal("play_integrity"), token: v.string() }),
  v.object({ kind: v.literal("unavailable") }),
);

export function isNamedDevelopmentDeployment(): boolean {
  return ["https://festive-cobra-664.eu-west-1.convex.cloud", "https://festive-cobra-664.convex.cloud"]
    .includes(process.env.CONVEX_CLOUD_URL ?? "");
}

/** Genuine Apple sandbox attestations only. The local opt-in never accepts
 * unavailable proofs and never changes a hosted or production verifier. */
export function allowDevelopmentAppAttest(): boolean {
  return isNamedDevelopmentDeployment() || (process.env.AI_ALLOW_LOCAL_DEVELOPMENT_APP_ATTEST === "true" &&
    process.env.HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY !== "true" &&
    isLocalContentBackend(process.env.CONVEX_CLOUD_URL));
}

export function allowUnattestedDevelopment(): boolean {
  return process.env.AI_ALLOW_UNATTESTED_DEV === "true" && isNamedDevelopmentDeployment();
}

export const beginChallenge = mutation({
  args: { hadithInternalId: v.string(), targetLanguage: v.string(), keyId: v.optional(v.string()) },
  handler: async (ctx, args) => {
    if (args.hadithInternalId.length > 100 || (args.keyId?.length ?? 0) > 200) throw new Error("AI_INTEGRITY_REJECTED");
    const identity = await requireIdentity(ctx), ref = parseInternalHadithId(args.hadithInternalId);
    const language = generationLanguage(args.targetLanguage);
    if (!translationLocaleApproved(language, "legacy")) throw new ConvexError({ code: "AI_SERVICE_UNAVAILABLE" });
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", identity.clerkId)).unique();
    if (!user || !ref) throw new Error("Unauthenticated or invalid hadith");
    const hadith = await ctx.db.query("hadiths").withIndex("by_provider_ref", q =>
      q.eq("provider", ref.provider).eq("collectionSlug", ref.collectionSlug).eq("providerHadithId", ref.providerHadithId)).unique();
    if (!hadith) throw new Error("Unknown hadith");
    const { generationKey } = await generationIdentity(hadith, language);
    return writeChallenge(ctx, user._id, language, generationKey, args.keyId, hadith._id);
  },
});

async function writeChallenge(
  ctx: MutationCtx, userId: Id<"users">, language: string, generationKey: string,
  keyId?: string, hadithId?: Id<"hadiths">,
) {
  const now = Date.now();
  const retryAt = await admitRate(ctx, `challenge:${userId}`, 10, userId);
  if (retryAt) throw new ConvexError({ code: "AI_RATE_LIMITED", retryAt });
  // Bound abandoned challenge storage without a new periodic scan.
  for (const row of await ctx.db.query("generationChallenges").withIndex("by_user_time", q => q.eq("userId", userId)).take(20)) {
    if (row.expiresAt <= now) await ctx.db.delete(row._id);
  }
  const pending = await ctx.db.query("generationChallenges").withIndex("by_user_time", q => q.eq("userId", userId)).take(10);
  if (pending.length >= 10) throw new ConvexError({ code: "AI_RATE_LIMITED", retryAt: now + 120_000 });
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  const nonce = Array.from(bytes, byte => byte.toString(16).padStart(2, "0")).join("");
  const challengeId = await ctx.db.insert("generationChallenges", {
    userId, hadithId, language, generationKey, nonce, createdAt: now, expiresAt: now + 120_000,
  });
  const credential = keyId ? await ctx.db.query("generationCredentials").withIndex("by_key", q => q.eq("keyId", keyId)).unique() : null;
  return { challengeId, payload: `${nonce}:${generationKey}`, keyRegistered: credential?.userId === userId,
    allowUnavailable: allowUnattestedDevelopment(), playProjectNumber: process.env.PLAY_INTEGRITY_PROJECT_NUMBER ?? null };
}

export const beginV2Challenge = mutation({
  args: { ...automaticRequest, ...backgroundRequest, target: v2GenerationTarget, expectedSubject: v.optional(v.string()), keyId: v.optional(v.string()) },
  handler: async (ctx, { target, expectedSubject, keyId, automatic, background }) => {
    if ((keyId?.length ?? 0) > 200) throw new Error("AI_INTEGRITY_REJECTED");
    const identity = await requireIdentity(ctx);
    if ("schemaVersion" in target && identity.clerkId !== expectedSubject) throw new Error("AI_ACCOUNT_CHANGED");
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", identity.clerkId)).unique();
    if (!user) throw new Error("Unauthenticated");
    const accountDigest = await translationTextDigest(identity.tokenIdentifier);
    let context = await generationRequestContext(ctx, target, accountDigest);
    if (context.state === "processing_denied" && "schemaVersion" in target && !automatic &&
      generationModeAllowed(target, automatic, background) && V2_GENERATION_ENABLED() &&
      await issueProcessingPolicyGrant(ctx, target, accountDigest, user._id, Date.now() + LEASE_MS)) {
      context = await generationRequestContext(ctx, target, accountDigest);
    }
    if (context.state !== "ready") return { kind: context.state };
    // A disabled mode may not create a grant or a challenge. Existing approved
    // publisher/shared content is still handled by the common resolver.
    if (!generationModeAllowed(target, automatic, background)) return { kind: "unavailable" as const };
    if ("schemaVersion" in target) {
      const jobId = await reusableJob(ctx, target, accountDigest, context.generationKey, background);
      if (jobId) return { kind: "existing" as const, jobId };
      if (context.grant.expiresAt <= Date.now() + LEASE_MS) return { kind: "processing_denied" as const };
    }
    const key = await challengeKey(context.generationKey, automatic, background);
    const challenge = await writeChallenge(ctx, user._id, target.locale, key, keyId);
    return {
      kind: "challenge" as const,
      challenge: automatic ? { ...challenge, allowUnavailable: true, playProjectNumber: null } : challenge,
    };
  },
});

export const verificationV2Context = internalQuery({
  args: { challengeId: v.id("generationChallenges"), clerkId: v.string(), language: v.string(),
    generationKey: v.string(), keyId: v.optional(v.string()) },
  handler: async (ctx, { challengeId, clerkId, language, generationKey, keyId }) => {
    const challenge = await ctx.db.get("generationChallenges", challengeId);
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", clerkId)).unique();
    if (!challenge || !user || challenge.hadithId || challenge.userId !== user._id ||
      challenge.language !== language || challenge.generationKey !== generationKey || challenge.expiresAt <= Date.now()) {
      throw new Error("AI_INTEGRITY_REJECTED");
    }
    const credential = keyId ? await ctx.db.query("generationCredentials").withIndex("by_key", q => q.eq("keyId", keyId)).unique() : null;
    if (credential && credential.userId !== user._id) throw new Error("AI_INTEGRITY_REJECTED");
    return { challenge, credential };
  },
});

export const verificationContext = internalQuery({
  args: { challengeId: v.id("generationChallenges"), clerkId: v.string(), hadithId: v.id("hadiths"), language: v.string(), keyId: v.optional(v.string()) },
  handler: async (ctx, args) => {
    const challenge = await ctx.db.get(args.challengeId), hadith = await ctx.db.get(args.hadithId);
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", args.clerkId)).unique();
    if (!challenge || !user || !hadith || challenge.userId !== user._id || challenge.hadithId !== hadith._id ||
      challenge.language !== args.language || challenge.expiresAt <= Date.now() ||
      challenge.generationKey !== (await generationIdentity(hadith, args.language)).generationKey) throw new Error("AI_INTEGRITY_REJECTED");
    const keyId = args.keyId;
    const credential = keyId ? await ctx.db.query("generationCredentials").withIndex("by_key", q => q.eq("keyId", keyId)).unique() : null;
    if (credential && credential.userId !== user._id) throw new Error("AI_INTEGRITY_REJECTED");
    return { challenge, credential };
  },
});

export const consumeVerified = internalMutation({
  args: { challengeId: v.id("generationChallenges"),
    credential: v.optional(v.object({ keyId: v.string(), publicKey: v.string(), signCount: v.number(), previousCount: v.optional(v.number()),
      environment: v.optional(v.union(v.literal("development"), v.literal("production"))) })) },
  handler: async (ctx, args) => {
    const challenge = await ctx.db.get(args.challengeId);
    if (!challenge || challenge.expiresAt <= Date.now() || !await ctx.db.get(challenge.userId)) throw new Error("AI_INTEGRITY_REJECTED");
    if (args.credential) {
      const input = args.credential;
      const existing = await ctx.db.query("generationCredentials").withIndex("by_key", q => q.eq("keyId", input.keyId)).unique();
      if (input.environment === "development" && !allowDevelopmentAppAttest()) throw new Error("AI_INTEGRITY_REJECTED");
      if (existing) {
        if (existing.environment === "development" && !allowDevelopmentAppAttest() ||
          input.environment !== undefined && input.environment !== existing.environment ||
          existing.userId !== challenge.userId || input.previousCount !== existing.signCount || input.signCount <= existing.signCount || input.publicKey !== existing.publicKey)
          throw new Error("AI_INTEGRITY_REJECTED");
        await ctx.db.patch(existing._id, { signCount: input.signCount });
      } else {
        if (input.previousCount !== undefined || input.signCount !== 0) throw new Error("AI_INTEGRITY_REJECTED");
        await ctx.db.insert("generationCredentials", { userId: challenge.userId, keyId: input.keyId, publicKey: input.publicKey, signCount: 0, environment: input.environment });
      }
    }
    await ctx.db.delete(challenge._id);
  },
});
