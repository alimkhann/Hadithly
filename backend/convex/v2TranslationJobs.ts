import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc } from "./_generated/dataModel";
import { internalMutation, internalQuery, mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { optionalIdentity } from "./lib/identity";
import { layeredProcessingContext } from "./layeredTranslation";
import { GENERATION_MODEL, LEASE_MS, PRICING_VERSION, PROVIDER_TIMEOUT_MS, generationLimit, monthlyGenerationSpendPolicy, telemetryValidator } from "./lib/generationPolicy";
import {
  layeredGenerationTarget, V2_ATTEMPT_LIMIT, V2_ATTEMPT_WINDOW_MS, V2_GENERATION_ENABLED, V2_PRIVATE_RESULT_MS,
  V2_RETRY_DELAY_MS, supportsV2GenerationLocale, v2GenerationKey, v2GenerationTarget, type V2GenerationTarget,
} from "./lib/v2Generation";
import { comparisonProvenance, translationTextDigest } from "./lib/v2Translation";
import {
  allowanceFor, canStartGenerationProvider, clearGenerationProbe, recordGenerationReservation, recordProviderOutcome,
  reserveGenerationAttempt, settleGenerationAttempt,
} from "./quotas";
import { generationLookup, processingContextFor } from "./v2Translations";

const attemptArgs = { jobId: v.id("aiGenerationJobs"), attempt: v.number() };
const signalValidator = v.union(v.literal("app_attest"), v.literal("play_integrity"), v.literal("unavailable_dev"));
const admission = v.union(
  v.object({ kind: v.literal("job"), jobId: v.id("aiGenerationJobs") }),
  v.object({ kind: v.literal("cached") }),
  v.object({ kind: v.literal("rejected"), code: v.string(), retryAt: v.union(v.number(), v.null()) }),
);
const terminal = v.union(v.literal("cancelled"), v.literal("superseded"), v.literal("failed"));
const noProviderUsage = { inputTokens: 0, outputTokens: 0, thinkingTokens: 0, tokenUsageKnown: true, durationMs: 0 };
type Telemetry = Infer<typeof telemetryValidator>;
type Job = Doc<"aiGenerationJobs"> & { v2: NonNullable<Doc<"aiGenerationJobs">["v2"]> };

function targetOf(job: Job["v2"]): V2GenerationTarget {
  if ("schemaVersion" in job) {
    const { schemaVersion, collectionId, editionId, arabicManifestSHA256, canonicalId, locale, profile } = job;
    return { schemaVersion, collectionId, editionId, arabicManifestSHA256, canonicalId, locale, profile };
  }
  const { collectionSlug, contentVersion, canonicalId, locale } = job;
  return { collectionSlug, contentVersion, canonicalId, locale };
}

type ProcessingGrant = NonNullable<Awaited<ReturnType<typeof processingContextFor>>>;

async function findProcessingGrant(ctx: QueryCtx, target: V2GenerationTarget, account?: string): Promise<
  { state: "ready"; grant: ProcessingGrant }
  | { state: "source_missing" | "source_changed" | "processing_denied" | "cached" | "unavailable" }
> {
  if ("schemaVersion" in target) return layeredProcessingContext(ctx, target, account ?? "");
  const lookup = await generationLookup(ctx, target);
  if (lookup.state === "publisher" || lookup.state === "shared") return { state: "cached" };
  const grant = lookup.state === "missing" && await processingContextFor(ctx, target);
  return grant ? { state: "ready", grant } : { state: "unavailable" };
}

async function ownerJobForKey(ctx: QueryCtx, flightKey: string, userId: string) {
  const generationKey = await translationTextDigest(JSON.stringify([flightKey, userId]));
  const job = await ctx.db.query("aiGenerationJobs").withIndex("by_key", q => q.eq("generationKey", generationKey)).unique();
  return { generationKey, job };
}

function reject(code: string, retryAt: number | null = null) {
  return { kind: "rejected" as const, code, retryAt };
}

function activeAttempt(job: Doc<"aiGenerationJobs"> | null, attempt: number, now: number): job is Job {
  return !!job?.v2 && job.attempt === attempt && job.status === "pending" && job.expiresAt > now;
}

async function currentGrant(ctx: QueryCtx, job: Job) {
  const target = targetOf(job.v2);
  const binding = await findProcessingGrant(ctx, target, "account" in job.v2 ? job.v2.account : undefined);
  if (binding.state !== "ready" || binding.grant.grantId !== job.v2.grantId ||
    binding.grant.originalRevision !== job.sourceDigest) return null;
  if ("schemaVersion" in target && await v2GenerationKey(
    binding.grant.originalKey, target.locale, binding.grant.grantId, undefined, target.profile,
  ) !== job.v2FlightKey) return null;
  return binding.grant;
}

async function callerJob(ctx: QueryCtx, job: Doc<"aiGenerationJobs"> | null): Promise<Job | null> {
  if (!job?.v2 || !job.userId) return null;
  const identity = await optionalIdentity(ctx);
  const user = identity && await ctx.db.get("users", job.userId);
  return user && user.clerkId === identity.clerkId &&
    (!("account" in job.v2) || job.v2.account === identity.tokenIdentifier) ? job as Job : null;
}

export async function generationRequestContext(ctx: QueryCtx, target: V2GenerationTarget, account?: string) {
  if (!V2_GENERATION_ENABLED() || !supportsV2GenerationLocale(target.locale)) return { state: "unavailable" as const };
  const binding = await findProcessingGrant(ctx, target, account);
  if (binding.state !== "ready") return binding;
  const grant = binding.grant;
  if (grant.expiresAt <= Date.now() + LEASE_MS) {
    return { state: "schemaVersion" in target ? "processing_denied" as const : "unavailable" as const };
  }
  return { state: "ready" as const, grant, generationKey: await v2GenerationKey(
    grant.originalKey, target.locale, grant.grantId, grant.comparison?.textSHA256,
    "schemaVersion" in target ? target.profile : undefined,
  ) };
}

export const inspectLayered = query({
  args: { target: layeredGenerationTarget },
  handler: async (ctx, { target }) => {
    const identity = await optionalIdentity(ctx);
    if (!identity) return { state: "sign_in_required" } as const;
    const context = await generationRequestContext(ctx, target, identity.tokenIdentifier);
    if (context.state !== "ready") return { state: context.state } as const;
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", identity.clerkId)).unique();
    if (!user) return { state: "sign_in_required" } as const;
    const { job } = await ownerJobForKey(ctx, context.generationKey, user._id);
    const now = Date.now();
    if (job?.v2 && "account" in job.v2 && job.v2.account === identity.tokenIdentifier) {
      if (job.status === "completed" && job.v2.result && job.v2.result.expiresAt > now) {
        return { state: "private_cached", jobId: job._id } as const;
      }
      if (activeAttempt(job, job.attempt, now)) return { state: "job", jobId: job._id } as const;
      if (job.v2.retryAt && job.v2.retryAt > now) {
        return { state: job.v2.held ? "held" : "temporary_failure", retryAt: job.v2.retryAt } as const;
      }
    }
    const allowance = await allowanceFor(ctx, user, now);
    if (!allowance.remaining) return { state: "quota_exhausted", retryAt: allowance.retryAt } as const;
    return { state: "eligible" } as const;
  },
});

export const requestContext = internalQuery({
  args: { target: v2GenerationTarget, account: v.optional(v.string()) },
  handler: (ctx, { target, account }) => generationRequestContext(ctx, target, account),
});

export const enqueue = internalMutation({
  args: { target: v2GenerationTarget, clerkId: v.string(), account: v.optional(v.string()), verifiedGenerationKey: v.string(), signal: signalValidator },
  returns: admission,
  handler: async (ctx, { target, clerkId, account, verifiedGenerationKey, signal }): Promise<Infer<typeof admission>> => {
    const now = Date.now();
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", clerkId)).unique();
    if (!user) return reject("Unauthenticated");
    const context = await generationRequestContext(ctx, target, account);
    if (context.state === "cached") return { kind: "cached" };
    if (context.state !== "ready") return reject("AI_SOURCE_UNAVAILABLE");
    const { grant, generationKey: flightKey } = context;
    if (verifiedGenerationKey !== flightKey) return reject("AI_INTEGRITY_REJECTED");
    const { generationKey, job: prior } = await ownerJobForKey(ctx, flightKey, user._id);
    if ("schemaVersion" in target && (!account || prior?.v2 && "account" in prior.v2 && prior.v2.account !== account)) {
      return reject("AI_SOURCE_UNAVAILABLE");
    }
    if (prior?.v2 && (activeAttempt(prior, prior.attempt, now) ||
      (prior.status === "completed" && (prior.v2.result?.expiresAt ?? 0) > now))) {
      return { kind: "job", jobId: prior._id };
    }
    // A timed-out job must settle before an explicit retry creates a new attempt.
    if (prior?.status === "pending") return reject("AI_GENERATION_BUSY", now + V2_RETRY_DELAY_MS);
    const [busy] = await ctx.db.query("aiGenerationJobs").withIndex("by_v2_flight", q =>
      q.eq("v2FlightKey", flightKey).eq("status", "pending").gt("expiresAt", now)).take(1);
    if (busy) return reject("AI_GENERATION_BUSY", busy.expiresAt);
    const retryAt = prior?.v2?.retryAt;
    if (retryAt && retryAt > now) return reject("AI_GENERATION_RETRY", retryAt);
    const windowStartedAt = prior?.v2 && prior.v2.windowStartedAt + V2_ATTEMPT_WINDOW_MS > now
      ? prior.v2.windowStartedAt : now;
    const windowAttempts = prior?.v2?.windowStartedAt === windowStartedAt ? prior.v2.windowAttempts : 0;
    if (windowAttempts >= V2_ATTEMPT_LIMIT) return reject("AI_RATE_LIMITED", windowStartedAt + V2_ATTEMPT_WINDOW_MS);
    const reservation = await reserveGenerationAttempt(ctx, user, signal, now);
    if (reservation.kind === "rejected") return reservation;
    const attempt = (prior?.attempt ?? 0) + 1;
    const expiresAt = now + LEASE_MS;
    const attemptFields = { grantId: grant.grantId, phase: "queued" as const,
      windowStartedAt, windowAttempts: windowAttempts + 1 };
    const v2 = "schemaVersion" in target
      ? { ...target, ...attemptFields, account: account! }
      : { ...target, ...attemptFields };
    const row = {
      generationKey, v2FlightKey: flightKey, sourceDigest: grant.originalRevision, language: target.locale,
      userId: user._id, origin: "user", status: "pending", attempt, expiresAt, createdAt: now,
      v2,
    } satisfies Omit<Doc<"aiGenerationJobs">, "_id" | "_creationTime">;
    const jobId = prior ? prior._id : await ctx.db.insert("aiGenerationJobs", row);
    if (prior) await ctx.db.patch("aiGenerationJobs", jobId, row);
    await recordGenerationReservation(ctx, jobId, attempt, expiresAt, reservation);
    await ctx.scheduler.runAfter(0, internal.actions.v2TranslationGeneration.run, { jobId, attempt });
    await ctx.scheduler.runAt(expiresAt, internal.v2TranslationJobs.expire, { jobId, attempt });
    return { kind: "job", jobId };
  },
});

export const claim = internalMutation({
  args: attemptArgs,
  returns: v.union(v.null(), v.object({ target: v2GenerationTarget, grantId: v.id("v2TranslationProcessingGrants"), account: v.optional(v.string()) })),
  handler: async (ctx, { jobId, attempt }) => {
    const job = await ctx.db.get("aiGenerationJobs", jobId);
    if (!activeAttempt(job, attempt, Date.now()) || job.v2.phase !== "queued") return null;
    if (!V2_GENERATION_ENABLED() || !job.userId || !await ctx.db.get("users", job.userId) || !await currentGrant(ctx, job)) {
      await closeWithoutProvider(ctx, job, "superseded");
      return null;
    }
    await ctx.db.patch("aiGenerationJobs", jobId, { v2: { ...job.v2, phase: "verifying_source" } });
    return { target: targetOf(job.v2), grantId: job.v2.grantId, ...("account" in job.v2 ? { account: job.v2.account } : {}) };
  },
});

export const startProvider = internalMutation({
  args: { ...attemptArgs, sourceDigest: v.string(), comparison: v.optional(comparisonProvenance) },
  returns: v.boolean(),
  handler: async (ctx, { jobId, attempt, sourceDigest, comparison }) => {
    const now = Date.now();
    const job = await ctx.db.get("aiGenerationJobs", jobId);
    if (!activeAttempt(job, attempt, now) || job.v2.phase !== "verifying_source") return false;
    const grant = await currentGrant(ctx, job);
    const expected = grant?.comparison;
    const comparisonMatches = expected
      ? !!comparison && comparison.locale === expected.locale && comparison.edition === expected.edition &&
        comparison.version === expected.version && comparison.textSHA256 === expected.textSHA256
      : !comparison;
    if (!V2_GENERATION_ENABLED() || !job.userId || !await ctx.db.get("users", job.userId) ||
      sourceDigest !== job.sourceDigest || !grant || !comparisonMatches) {
      await closeWithoutProvider(ctx, job, "superseded");
      return false;
    }
    if (job.expiresAt < now + PROVIDER_TIMEOUT_MS + 5_000 || !await canStartGenerationProvider(ctx, job, now) ||
      ("account" in job.v2 && !await layeredReservationIsCurrent(ctx, job, now))) {
      await closeWithoutProvider(ctx, job, "failed");
      return false;
    }
    await ctx.db.patch("aiGenerationJobs", jobId, {
      v2: { ...job.v2, phase: "generating", sourceVerifiedAt: now, providerStartedAt: now,
        ...(comparison ? { verifiedComparison: comparison } : {}) },
    });
    return true;
  },
});

async function layeredReservationIsCurrent(ctx: MutationCtx, job: Job, now: number) {
  const user = job.userId && await ctx.db.get("users", job.userId);
  if (!user) return false;
  const allowance = await allowanceFor(ctx, user, now);
  if (allowance.used + allowance.reserved > allowance.limit) return false;
  const reservation = await ctx.db.query("aiSpendReservations").withIndex("by_job_attempt", q =>
    q.eq("jobId", job._id).eq("attempt", job.attempt)).unique();
  const policy = monthlyGenerationSpendPolicy(now);
  if (!reservation || reservation.settled || reservation.monthKey !== policy.monthKey ||
    (generationLimit(user, now) === 5 && !reservation.freePool)) return false;
  const budget = await ctx.db.query("aiSpendBudgets").withIndex("by_month", q => q.eq("monthKey", policy.monthKey)).unique();
  return !!budget && budget.committedMicroUsd <= policy.budgetMicroUsd &&
    (!reservation.freePool || (budget.freeCommittedMicroUsd ?? budget.committedMicroUsd) <= policy.freeLimit);
}

async function recordAttempt(
  ctx: MutationCtx, job: Job, telemetry: Telemetry,
  outcome: "private" | "failed" | "stale", groundingUsed = false,
) {
  const estimatedMicroUsd = await settleGenerationAttempt(ctx, job._id, job.attempt, telemetry);
  const { failureReason, ...numericTelemetry } = telemetry;
  await ctx.db.insert("aiCostEvents", {
    ...numericTelemetry, jobId: job._id, attempt: job.attempt, model: GENERATION_MODEL,
    pricingVersion: PRICING_VERSION, estimatedMicroUsd, groundingUsed, outcome,
    ...(outcome === "failed" && failureReason ? { failureReason } : {}), createdAt: Date.now(),
  });
}

async function closeWithoutProvider(ctx: MutationCtx, job: Job, phase: Infer<typeof terminal>) {
  await recordAttempt(ctx, job, noProviderUsage, phase === "failed" ? "failed" : "stale");
  await clearGenerationProbe(ctx, job._id, job.attempt);
  const now = Date.now();
  await ctx.db.patch("aiGenerationJobs", job._id, {
    status: "failed", expiresAt: now,
    v2: { ...job.v2, phase, retryAt: now + V2_RETRY_DELAY_MS },
  });
}

export const finish = internalMutation({
  args: { ...attemptArgs, telemetry: telemetryValidator, result: v.optional(v.string()), usedComparison: v.optional(v.boolean()) },
  returns: v.null(),
  handler: async (ctx, { jobId, attempt, telemetry, result, usedComparison }) => {
    const job = await ctx.db.get("aiGenerationJobs", jobId);
    if (!job?.v2 || job.status !== "pending" || job.attempt !== attempt) return null;
    const current = job as Job;
    if (job.v2.phase === "verifying_source") {
      await closeWithoutProvider(ctx, current, "failed");
      return null;
    }
    if (!job.v2.providerStartedAt) return null;
    const now = Date.now();
    const grant = V2_GENERATION_ENABLED() && job.v2.phase === "generating" && job.expiresAt > now &&
      job.userId && await ctx.db.get("users", job.userId) && await currentGrant(ctx, current);
    const text = result?.trim();
    const comparison = usedComparison ? job.v2.verifiedComparison : undefined;
    const accepted = !!grant && !!text && (!usedComparison || !!comparison) &&
      new TextEncoder().encode(text).byteLength <= 24_000;
    await recordAttempt(ctx, current, telemetry, accepted ? "private" : grant ? "failed" : "stale", !!comparison);
    await recordProviderOutcome(ctx, job, attempt, telemetry, result !== undefined, now);
    await clearGenerationProbe(ctx, jobId, attempt);
    if (accepted) {
      const expiresAt = Math.min(grant.expiresAt, now + V2_PRIVATE_RESULT_MS);
      const eventId = await ctx.db.insert("aiUsageEvents", { generationKey: job.generationKey, v2JobId: jobId, createdAt: now });
      await ctx.db.insert("aiUsageCharges", { userId: job.userId!, eventId, createdAt: now });
      await ctx.db.patch("aiGenerationJobs", jobId, {
        status: "completed", expiresAt: now, v2: { ...job.v2, phase: "complete", result: { content: text, expiresAt, ...(comparison ? { comparison } : {}) } },
      });
      await ctx.scheduler.runAt(expiresAt, internal.v2TranslationJobs.purgeResult, { jobId, attempt });
    } else {
      const phase = job.v2.phase === "cancelled" ? "cancelled" : grant ? "failed" : "superseded";
      await ctx.db.patch("aiGenerationJobs", jobId, {
        status: "failed", expiresAt: now, v2: { ...job.v2, phase, retryAt: now + V2_RETRY_DELAY_MS,
          ...("account" in job.v2 && grant && telemetry.failureReason === "invalid_response" ? { held: true as const } : {}) },
      });
    }
    return null;
  },
});

export const expire = internalMutation({
  args: attemptArgs,
  returns: v.null(),
  handler: async (ctx, { jobId, attempt }) => {
    const job = await ctx.db.get("aiGenerationJobs", jobId);
    const now = Date.now();
    if (!job?.v2 || job.attempt !== attempt || job.status !== "pending" || job.expiresAt > now) return null;
    if (!job.v2.providerStartedAt) {
      await closeWithoutProvider(ctx, job as Job, "failed");
    } else {
      // A lost provider receipt retains the reserved amount and cannot expose a late result.
      await recordAttempt(ctx, job as Job, { ...noProviderUsage, tokenUsageKnown: false, durationMs: LEASE_MS }, "stale");
      await clearGenerationProbe(ctx, jobId, attempt);
      await ctx.db.patch("aiGenerationJobs", jobId, {
        status: "failed", v2: { ...job.v2, phase: job.v2.phase === "cancelled" ? "cancelled" : "failed", retryAt: now + V2_RETRY_DELAY_MS },
      });
    }
    return null;
  },
});

export const purgeResult = internalMutation({
  args: attemptArgs,
  returns: v.null(),
  handler: async (ctx, { jobId, attempt }) => {
    const job = await ctx.db.get("aiGenerationJobs", jobId);
    if (job?.v2?.result && job.attempt === attempt && job.v2.result.expiresAt <= Date.now()) {
      await ctx.db.patch("aiGenerationJobs", jobId, { v2: { ...job.v2, result: undefined } });
    }
    return null;
  },
});

export const cancel = mutation({
  args: { jobId: v.id("aiGenerationJobs") },
  returns: v.boolean(),
  handler: async (ctx, { jobId }) => {
    const job = await callerJob(ctx, await ctx.db.get("aiGenerationJobs", jobId));
    if (!job || job.status !== "pending") return false;
    if (job.v2.phase === "cancelled") return true;
    if (!job.v2.providerStartedAt) await closeWithoutProvider(ctx, job, "cancelled");
    else await ctx.db.patch("aiGenerationJobs", jobId, { v2: { ...job.v2, phase: "cancelled" } });
    return true;
  },
});

export const status = query({
  args: { jobId: v.id("aiGenerationJobs") },
  handler: async (ctx, { jobId }) => {
    const job = await callerJob(ctx, await ctx.db.get("aiGenerationJobs", jobId));
    if (!job) return null;
    const grant = V2_GENERATION_ENABLED() && await currentGrant(ctx, job);
    const now = Date.now();
    const result = grant && job.v2.result && job.v2.result.expiresAt > now
      ? { ...job.v2.result, model: GENERATION_MODEL } : null;
    return {
      target: targetOf(job.v2),
      originalRevision: job.sourceDigest,
      phase: !grant ? "superseded" : job.v2.phase === "complete" && !result ? "superseded" : job.v2.phase,
      sourceVerifiedAt: job.v2.sourceVerifiedAt ?? null,
      comparisonVerified: !!job.v2.verifiedComparison,
      providerStartedAt: job.v2.providerStartedAt ?? null,
      retryAt: job.v2.retryAt ?? null,
      result,
    };
  },
});
