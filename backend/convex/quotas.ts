import { internalMutation, mutation, query } from "./_generated/server";
import type { MutationCtx, QueryCtx } from "./_generated/server";
import type { Doc, Id } from "./_generated/dataModel";
import { v, type Infer } from "convex/values";
import { requireIdentity } from "./lib/identity";
import { availableDefault } from "./translations";
import { knownMeaningReversal, publicTranslationAvailable } from "./lib/evidencePublication";
import { GENERATION_MODEL, GENERATION_PROMPT_VERSION, GENERATION_COMPARISON_VERSION, LEASE_MS, PRICING_VERSION, WINDOW_MS,
  aiProcessingProhibited, generationIdentity, generationLanguage, generationLimit, generationSourceAllowed, monthlyGenerationSpendPolicy, rollingAllowance, telemetryValidator, tokenCostMicroUsd } from "./lib/generationPolicy";
import { currentGenerationReferences, referencesForGeneration, type GenerationReference } from "./lib/generationReferences";

export async function allowanceFor(ctx: QueryCtx | MutationCtx, user: Doc<"users">, now: number) {
  const charges = await ctx.db.query("aiUsageCharges").withIndex("by_user_time", q =>
    q.eq("userId", user._id).gt("createdAt", now - WINDOW_MS).lte("createdAt", now)).collect();
  const pending = await ctx.db.query("aiGenerationJobs").withIndex("by_user_status_expiry", q =>
    q.eq("userId", user._id).eq("status", "pending").gt("expiresAt", now)).take(3);
  return rollingAllowance({ now, limit: generationLimit(user, now), successes: charges.map(row => row.createdAt),
    reservations: pending.map(row => row.expiresAt) });
}

async function currentAllowance(ctx: QueryCtx, expectedAccountId?: string) {
  const { clerkId } = await requireIdentity(ctx);
  if (expectedAccountId !== undefined && expectedAccountId !== clerkId) throw new Error("SUBSCRIPTION_ACCOUNT_CHANGED");
  const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", clerkId)).unique();
  if (!user) throw new Error("Unauthenticated: account no longer exists");
  return allowanceFor(ctx, user, Date.now());
}

const allowanceResult = v.object({
  limit: v.number(), used: v.number(), reserved: v.number(), remaining: v.number(),
  retryAt: v.union(v.number(), v.null()), nextCreditAt: v.union(v.number(), v.null()), windowMs: v.number(),
});

export const getTranslationAllowance = query({
  args: {}, returns: allowanceResult,
  handler: ctx => currentAllowance(ctx),
});

export const readTranslationAllowance = mutation({
  args: { expectedAccountId: v.string() }, returns: allowanceResult,
  handler: (ctx, { expectedAccountId }) => currentAllowance(ctx, expectedAccountId),
});

/** Fixed one-minute abuse buckets; they are not usage or entitlement counters. */
export async function admitRate(ctx: MutationCtx, key: string, limit: number, userId?: Id<"users">): Promise<number | null> {
  const now = Date.now();
  const bucket = await ctx.db.query("aiRateLimits").withIndex("by_key", q => q.eq("key", key)).unique();
  if (bucket && now < bucket.startedAt + 60_000 && bucket.count >= limit) return bucket.startedAt + 60_000;
  if (bucket) await ctx.db.patch(bucket._id, now >= bucket.startedAt + 60_000
    ? { startedAt: now, count: 1 } : { count: bucket.count + 1 });
  else await ctx.db.insert("aiRateLimits", { key, userId, startedAt: now, count: 1 });
  return null;
}

const PROVIDER_FAILURE_THRESHOLD = 3;
const PROVIDER_COOLDOWN_MS = 60_000;

function translationProviderHealth(ctx: MutationCtx) {
  return ctx.db.query("aiTranslationProviderHealth").withIndex("by_model", q => q.eq("model", GENERATION_MODEL)).unique();
}

export async function canStartGenerationProvider(ctx: MutationCtx, job: Doc<"aiGenerationJobs">, now: number) {
  const health = await translationProviderHealth(ctx);
  if (!health?.openUntil) return true;
  return health.openUntil <= now && health.probe?.jobId === job._id && health.probe.attempt === job.attempt;
}

export async function generationReservationIsCurrent(
  ctx: MutationCtx, job: Doc<"aiGenerationJobs">, user: Doc<"users">, now: number,
) {
  const allowance = await allowanceFor(ctx, user, now);
  if (allowance.used + allowance.reserved > allowance.limit) return false;
  const reservation = await ctx.db.query("aiSpendReservations").withIndex("by_job_attempt", q =>
    q.eq("jobId", job._id).eq("attempt", job.attempt)).unique();
  const policy = monthlyGenerationSpendPolicy(now);
  if (!reservation || reservation.settled || reservation.monthKey !== policy.monthKey || policy.limit === 0 ||
    (allowance.limit === 5 && !reservation.freePool)) return false;
  const attempts = await ctx.db.query("aiRateLimits").withIndex("by_key", q => q.eq("key", "generation:monthly")).unique();
  if (attempts?.startedAt !== policy.start || attempts.count > policy.limit) return false;
  const budget = await ctx.db.query("aiSpendBudgets").withIndex("by_month", q => q.eq("monthKey", policy.monthKey)).unique();
  return !!budget && budget.committedMicroUsd <= policy.budgetMicroUsd &&
    (!reservation.freePool || (budget.freeCommittedMicroUsd ?? budget.committedMicroUsd) <= policy.freeLimit);
}

type Admission =
  | { kind: "cached"; translation: Doc<"translations"> }
  | { kind: "busy"; retryAt: number }
  | { kind: "rejected"; code: string; retryAt: number | null }
  | { kind: "claimed"; jobId: Id<"aiGenerationJobs">; attempt: number; hadith: Doc<"hadiths">; references: GenerationReference[] };

export const admit = internalMutation({
  args: { hadithId: v.id("hadiths"), language: v.string(), clerkId: v.optional(v.string()),
    verifiedGenerationKey: v.optional(v.string()),
    signal: v.union(v.literal("app_attest"), v.literal("play_integrity"), v.literal("unavailable_dev"), v.literal("service")) },
  handler: async (ctx, args): Promise<Admission> => {
    const now = Date.now(), language = generationLanguage(args.language);
    const hadith = await ctx.db.get(args.hadithId);
    if (!hadith) return { kind: "rejected", code: "UNKNOWN_HADITH", retryAt: null };
    const cached = await availableDefault(ctx, hadith, language);
    if (cached) return { kind: "cached", translation: cached };
    const sourceIdentity = await generationIdentity(hadith, language);
    if (args.verifiedGenerationKey && args.verifiedGenerationKey !== sourceIdentity.generationKey)
      return { kind: "rejected", code: "AI_INTEGRITY_REJECTED", retryAt: null };
    const references = await referencesForGeneration(ctx, hadith, language);
    const identity = await generationIdentity(hadith, language, references.map(reference => reference.binding));
    const job = await ctx.db.query("aiGenerationJobs").withIndex("by_key", q => q.eq("generationKey", identity.generationKey)).unique();
    if (job?.status === "pending" && job.expiresAt > now) return { kind: "busy", retryAt: job.expiresAt };
    // A withdrawn result must not be recreated under an already-successful key.
    const success = await ctx.db.query("aiUsageEvents").withIndex("by_key", q => q.eq("generationKey", identity.generationKey)).unique();
    if (success) return { kind: "rejected", code: "AI_TRANSLATION_UNAVAILABLE", retryAt: null };
    const license = hadith.licenseRecordId ? await ctx.db.get(hadith.licenseRecordId) : null;
    if (license?.terms.kind !== "verified" || !license.terms.permitsDisplay || !generationSourceAllowed(hadith) ||
      aiProcessingProhibited(license.sourceKey, license.sourceName, license.sourceUrl, license.terms.licenseUrl))
      return { kind: "rejected", code: "AI_SOURCE_UNAVAILABLE", retryAt: null };
    const clerkId = args.clerkId;
    const user = clerkId ? await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", clerkId)).unique() : null;
    if (args.signal !== "service" && !user) return { kind: "rejected", code: "Unauthenticated", retryAt: null };
    if (args.signal === "service" && args.clerkId) return { kind: "rejected", code: "INVALID_GENERATION_ORIGIN", retryAt: null };
    const reservation = await reserveGenerationAttempt(ctx, user, args.signal, now);
    if (reservation.kind === "rejected") return reservation;
    const attempt = (job?.attempt ?? 0) + 1;
    const fields = { ...identity, referenceBindings: references.map(reference => reference.binding), hadithId: hadith._id, language, userId: user?._id,
      origin: user ? "user" : "service", status: "pending", attempt, expiresAt: now + LEASE_MS, createdAt: now, translationId: undefined } satisfies Omit<Doc<"aiGenerationJobs">, "_id" | "_creationTime">;
    const jobId = job ? job._id : await ctx.db.insert("aiGenerationJobs", fields);
    if (job) await ctx.db.patch(job._id, fields);
    await recordGenerationReservation(ctx, jobId, attempt, fields.expiresAt, reservation);
    return { kind: "claimed", jobId, attempt, hadith, references };
  },
});

export async function reserveGenerationAttempt(
  ctx: MutationCtx, user: Doc<"users"> | null, signal: "app_attest" | "play_integrity" | "unavailable_dev" | "service", now: number,
) {
  const health = await translationProviderHealth(ctx);
  const providerRetryAt = Math.max(health?.openUntil ?? 0, health?.probe?.expiresAt ?? 0);
  if (providerRetryAt > now) return { kind: "rejected" as const, code: "AI_PROVIDER_UNAVAILABLE", retryAt: providerRetryAt };
  if (user) {
    const allowance = await allowanceFor(ctx, user, now);
    if (!allowance.remaining) return { kind: "rejected" as const, code: "AI_GENERATION_QUOTA_EXCEEDED", retryAt: allowance.retryAt };
    if (allowance.reserved >= 2) return { kind: "rejected" as const, code: "AI_GENERATION_BUSY", retryAt: now + 5_000 };
    const retryAt = await admitRate(ctx, `generation:${user._id}`, signal === "unavailable_dev" ? 5 : 10, user._id);
    if (retryAt) return { kind: "rejected" as const, code: "AI_RATE_LIMITED", retryAt };
  }
  const active = await ctx.db.query("aiGenerationJobs").withIndex("by_status_expiry", q => q.eq("status", "pending").gt("expiresAt", now)).take(10);
  if (active.length >= 10) return { kind: "rejected" as const, code: "AI_GENERATION_BUSY", retryAt: active[0].expiresAt };
  const globalBucket = await ctx.db.query("aiRateLimits").withIndex("by_key", q => q.eq("key", "generation:global")).unique();
  if (globalBucket && now < globalBucket.startedAt + 60000 && globalBucket.count >= 60)
    return { kind: "rejected" as const, code: "AI_RATE_LIMITED", retryAt: globalBucket.startedAt + 60000 };
  // The global daily bound includes failed provider attempts, unlike allowance.
  const dailyRetry = await admitDailySpend(ctx, now, false);
  if (dailyRetry) return { kind: "rejected" as const, code: "AI_SERVICE_LIMIT", retryAt: dailyRetry };
  const freePool = !user || generationLimit(user, now) === 5;
  const spend = await reserveMonthlySpend(ctx, now, freePool);
  if (spend.kind === "rejected") return { kind: "rejected" as const, code: "AI_SERVICE_LIMIT", retryAt: spend.retryAt };
  await admitDailySpend(ctx, now, true);
  await admitRate(ctx, "generation:global", 60);
  return { ...spend, freePool, recoveryProbe: health?.openUntil ? health._id : undefined };
}

export async function recordGenerationReservation(
  ctx: MutationCtx, jobId: Id<"aiGenerationJobs">, attempt: number, expiresAt: number,
  reservation: Extract<Awaited<ReturnType<typeof reserveGenerationAttempt>>, { kind: "reserved" }>,
) {
  const { monthKey, reservedMicroUsd, freePool, recoveryProbe } = reservation;
  if (recoveryProbe) {
    await ctx.db.patch(recoveryProbe, { probe: { jobId, attempt, expiresAt } });
  }
  await ctx.db.insert("aiSpendReservations", { jobId, attempt, monthKey, reservedMicroUsd, freePool, settled: false });
}

export async function clearGenerationProbe(ctx: MutationCtx, jobId: Id<"aiGenerationJobs">, attempt: number) {
  const health = await translationProviderHealth(ctx);
  if (health?.probe?.jobId === jobId && health.probe.attempt === attempt) {
    await ctx.db.patch(health._id, { probe: undefined });
  }
}

async function admitDailySpend(ctx: MutationCtx, now: number, consume: boolean) {
  const key = "generation:daily", start = Math.floor(now / 86_400_000) * 86_400_000;
  const row = await ctx.db.query("aiRateLimits").withIndex("by_key", q => q.eq("key", key)).unique();
  if (row?.startedAt === start && row.count >= 500) return start + 86_400_000;
  if (!consume) return null;
  if (row) await ctx.db.patch(row._id, { startedAt: start, count: row.startedAt === start ? row.count + 1 : 1 });
  else await ctx.db.insert("aiRateLimits", { key, startedAt: start, count: 1 });
  return null;
}

async function reserveMonthlySpend(ctx: MutationCtx, now: number, freePool: boolean): Promise<
  { kind: "reserved"; monthKey: string; reservedMicroUsd: number } | { kind: "rejected"; retryAt: number }
> {
  const { start, next, monthKey, limit, budgetMicroUsd, freeLimit } = monthlyGenerationSpendPolicy(now);
  if (limit === 0) return { kind: "rejected", retryAt: next };
  const reservedMicroUsd = 20_000;
  const budget = await ctx.db.query("aiSpendBudgets").withIndex("by_month", q => q.eq("monthKey", monthKey)).unique();
  if ((budget?.committedMicroUsd ?? 0) + reservedMicroUsd > budgetMicroUsd) return { kind: "rejected", retryAt: next };
  const freeCommitted = budget?.freeCommittedMicroUsd ?? budget?.committedMicroUsd ?? 0;
  if (freePool && freeCommitted + reservedMicroUsd > freeLimit) return { kind: "rejected", retryAt: next };
  const key = "generation:monthly";
  const row = await ctx.db.query("aiRateLimits").withIndex("by_key", q => q.eq("key", key)).unique();
  if (row?.startedAt === start && row.count >= limit) return { kind: "rejected", retryAt: next };
  if (row) await ctx.db.patch(row._id, { startedAt: start, count: row.startedAt === start ? row.count + 1 : 1 });
  else await ctx.db.insert("aiRateLimits", { key, startedAt: start, count: 1 });
  if (budget) await ctx.db.patch(budget._id, { committedMicroUsd: budget.committedMicroUsd + reservedMicroUsd, freeCommittedMicroUsd: freeCommitted + (freePool ? reservedMicroUsd : 0) });
  else await ctx.db.insert("aiSpendBudgets", { monthKey, committedMicroUsd: reservedMicroUsd, freeCommittedMicroUsd: freePool ? reservedMicroUsd : 0 });
  return { kind: "reserved", monthKey, reservedMicroUsd };
}

export async function recordProviderOutcome(ctx: MutationCtx, job: Doc<"aiGenerationJobs">, attempt: number,
  telemetry: { tokenUsageKnown: boolean; failureReason?: string }, hasOutput: boolean, now: number) {
  const failed = telemetry.failureReason === "provider_error" || telemetry.failureReason === "service_unavailable";
  if (!failed && !telemetry.tokenUsageKnown && !hasOutput) return;
  const health = await translationProviderHealth(ctx);
  const probe = health?.probe?.jobId === job._id && health.probe.attempt === attempt;
  if (health?.openUntil && !probe) return;
  if (!failed) {
    if (health) await ctx.db.delete(health._id);
    return;
  }
  const consecutiveFailures = Math.min(PROVIDER_FAILURE_THRESHOLD, (health?.consecutiveFailures ?? 0) + 1);
  const openUntil = consecutiveFailures === PROVIDER_FAILURE_THRESHOLD ? now + PROVIDER_COOLDOWN_MS : 0;
  if (health) await ctx.db.patch(health._id, { consecutiveFailures, openUntil, probe: undefined });
  else await ctx.db.insert("aiTranslationProviderHealth", { model: GENERATION_MODEL, consecutiveFailures, openUntil });
}

export async function settleGenerationAttempt(
  ctx: MutationCtx, jobId: Id<"aiGenerationJobs">, attempt: number, telemetry: Infer<typeof telemetryValidator>,
) {
  if (!Number.isSafeInteger(telemetry.durationMs) || telemetry.durationMs < 0 || telemetry.durationMs > LEASE_MS) throw new Error("INVALID_COST_TELEMETRY");
  const estimatedMicroUsd = tokenCostMicroUsd(telemetry);
  const reservation = await ctx.db.query("aiSpendReservations").withIndex("by_job_attempt", q => q.eq("jobId", jobId).eq("attempt", attempt)).unique();
  if (reservation && !reservation.settled) {
    const budget = await ctx.db.query("aiSpendBudgets").withIndex("by_month", q => q.eq("monthKey", reservation.monthKey)).unique();
    if (!budget) throw new Error("MISSING_SPEND_RESERVATION");
    const charged = telemetry.tokenUsageKnown ? estimatedMicroUsd : reservation.reservedMicroUsd;
    await ctx.db.patch(budget._id, { committedMicroUsd: budget.committedMicroUsd - reservation.reservedMicroUsd + charged,
      freeCommittedMicroUsd: (budget.freeCommittedMicroUsd ?? budget.committedMicroUsd) - (reservation.freePool !== false ? reservation.reservedMicroUsd - charged : 0) });
    await ctx.db.patch(reservation._id, { settled: true });
  }
  return estimatedMicroUsd;
}

export const finish = internalMutation({
  args: { jobId: v.id("aiGenerationJobs"), attempt: v.number(), telemetry: telemetryValidator,
    output: v.optional(v.object({ translation: v.string(), confidence: v.number(), riskFlags: v.array(v.string()), sourceReferenceUrl: v.optional(v.string()), usedReferenceIds: v.optional(v.array(v.string())) })) },
  handler: async (ctx, args) => {
    const now = Date.now(), job = await ctx.db.get(args.jobId);
    if (!job?.hadithId || job.v2) throw new Error("UNKNOWN_GENERATION");
    if (job.status === "completed" && job.attempt === args.attempt) {
      const row = job.translationId ? await ctx.db.get(job.translationId) : null;
      return row && await publicTranslationAvailable(ctx, row) ? { translation: row, cached: true } : null;
    }
    const priorCost = await ctx.db.query("aiCostEvents").withIndex("by_job_attempt", q => q.eq("jobId", job._id).eq("attempt", args.attempt)).unique();
    if (priorCost) return null;
    const estimatedMicroUsd = await settleGenerationAttempt(ctx, job._id, args.attempt, args.telemetry);
    const stale = job.status !== "pending" || job.attempt !== args.attempt || job.expiresAt <= now;
    const hadith = await ctx.db.get(job.hadithId);
    const license = hadith?.licenseRecordId ? await ctx.db.get(hadith.licenseRecordId) : null;
    const sourceChanged = !hadith || (await generationIdentity(hadith, job.language, job.referenceBindings ?? [])).generationKey !== job.generationKey ||
      license?.terms.kind !== "verified" || !license.terms.permitsDisplay;
    let outcome: "published" | "cached" | "failed" | "stale" = stale || sourceChanged ? "stale" : "failed";
    let translation: Doc<"translations"> | null = null;
    let groundingUsed = false;
    if (!stale && !sourceChanged && hadith) {
      translation = await availableDefault(ctx, hadith, job.language);
      if (translation) outcome = "cached";
      else if (args.output) {
        const text = args.output.translation.trim();
        if (!text || text.length > 24_000 || !Number.isFinite(args.output.confidence) || args.output.confidence < 0 || args.output.confidence > 1 || args.output.riskFlags.length > 30)
          throw new Error("INVALID_GENERATION_OUTPUT");
        const references = await currentGenerationReferences(ctx, hadith, job.referenceBindings ?? []);
        const reportedIds = args.output.usedReferenceIds ?? [];
        const usedIds = references ? reportedIds.filter(id => references.some((_, index) => id === `reference:${index}`)) : [];
        const validIds = !args.output.riskFlags.length && usedIds.length === reportedIds.length && usedIds.length <= 3 && new Set(usedIds).size === usedIds.length;
        if (references && validIds && !await knownMeaningReversal(ctx, hadith, job.language, text)) {
          const used = references.filter((_, index) => usedIds.includes(`reference:${index}`));
          groundingUsed = used.length > 0;
          for (const row of await ctx.db.query("translations").withIndex("by_hadith_language_default", q => q.eq("hadithId", hadith._id).eq("language", job.language).eq("isDefault", true)).collect())
            await ctx.db.patch(row._id, { isDefault: false });
          const user = job.userId ? await ctx.db.get(job.userId) : null;
          const translationId = await ctx.db.insert("translations", { hadithId: job.hadithId, language: job.language,
            content: text, source: "gemini_ai", sourceLabel: "AI", aiModel: GENERATION_MODEL, aiPromptVersion: references.length ? `${GENERATION_PROMPT_VERSION}+${GENERATION_COMPARISON_VERSION}` : GENERATION_PROMPT_VERSION,
            generationKey: job.generationKey, sourceDigest: job.sourceDigest, generatedByUserId: user?._id, status: "live", isDefault: true,
            confidence: args.output.confidence, riskFlags: args.output.riskFlags, groundingUsed, groundingSourceCount: used.length,
            generationReferences: references.map(reference => reference.binding), citations: used.map(reference => reference.citation),
            createdAt: now, updatedAt: now });
          const eventId = await ctx.db.insert("aiUsageEvents", { generationKey: job.generationKey, translationId, createdAt: now });
          if (user) await ctx.db.insert("aiUsageCharges", { userId: user._id, eventId, createdAt: now });
          translation = await ctx.db.get(translationId);
          outcome = "published";
        }
      }
    }
    const { failureReason, ...numericTelemetry } = args.telemetry;
    await ctx.db.insert("aiCostEvents", { ...numericTelemetry, jobId: job._id, attempt: args.attempt, model: GENERATION_MODEL,
      ...(outcome === "failed" ? { failureReason: args.output ? "completion_rejected" as const : failureReason } : {}),
      pricingVersion: PRICING_VERSION, estimatedMicroUsd, groundingUsed, outcome, createdAt: now });
    if (!stale) await recordProviderOutcome(ctx, job, args.attempt, args.telemetry, !!args.output, now);
    if (!stale) await ctx.db.patch(job._id, { status: translation ? "completed" : "failed", translationId: translation?._id, expiresAt: now });
    return translation ? { translation, cached: outcome === "cached" } : null;
  },
});
