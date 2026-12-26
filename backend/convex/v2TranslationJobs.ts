import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc } from "./_generated/dataModel";
import { internalMutation, internalQuery, mutation, query, type MutationCtx, type QueryCtx } from "./_generated/server";
import { optionalIdentity } from "./lib/identity";
import { layeredOriginalKey, layeredProcessingContext, processingForBoundSource, sourceArtifactReceipts,
  sourceBinding, translationSourceArtifacts } from "./layeredTranslation";
import { layeredR2Available } from "./lib/layeredR2";
import { SHA256 } from "./lib/layeredRelease";
import { GENERATION_MODEL, LEASE_MS, PRICING_VERSION, PROVIDER_TIMEOUT_MS, telemetryValidator, translationLocaleApproved } from "./lib/generationPolicy";
import {
  automaticRequest, backgroundRequest, challengeKey, generationModeAllowed, localAutomaticFixture, layeredGenerationTarget, V2_ATTEMPT_LIMIT, V2_ATTEMPT_WINDOW_MS, V2_GENERATION_ENABLED, V2_PRIVATE_RESULT_MS,
  V2_RETRY_DELAY_MS, supportsV2GenerationLocale, v2GenerationKey, v2GenerationTarget, type V2GenerationTarget,
} from "./lib/v2Generation";
import { comparisonProvenance, translationTextDigest } from "./lib/v2Translation";
import {
  allowanceFor, canStartGenerationProvider, clearGenerationProbe, generationReservationIsCurrent, recordGenerationReservation, recordProviderOutcome,
  reserveGenerationAttempt, settleGenerationAttempt,
} from "./quotas";
import { generationLookup, outcomeFor, processingContextFor, sharedTranslation, sourceFor } from "./v2Translations";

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

function jobModel(job: Job) {
  return "schemaVersion" in job.v2 && job.v2.automatic ? "local-fixture" : GENERATION_MODEL;
}

function targetOf(job: Job["v2"]): V2GenerationTarget {
  if ("schemaVersion" in job) {
    const { schemaVersion, collectionId, editionId, arabicManifestSHA256, canonicalId, locale, profile } = job;
    return { schemaVersion, collectionId, editionId, arabicManifestSHA256, canonicalId, locale, profile };
  }
  const { collectionSlug, contentVersion, canonicalId, locale } = job;
  return { collectionSlug, contentVersion, canonicalId, locale };
}

type ProcessingGrant = NonNullable<Awaited<ReturnType<typeof processingContextFor>>>;

async function findProcessingGrant(ctx: QueryCtx, target: V2GenerationTarget, accountDigest?: string): Promise<
  { state: "ready"; grant: ProcessingGrant }
  | { state: "source_missing" | "source_changed" | "processing_denied" | "cached" | "unavailable" }
> {
  if ("schemaVersion" in target) {
    const context = await layeredProcessingContext(ctx, target, accountDigest ?? "");
    return context.state === "shared" ? { state: "cached" } : context.state === "policy_available" ? { state: "processing_denied" } : context;
  }
  const lookup = await generationLookup(ctx, target);
  if (lookup.state === "publisher" || lookup.state === "shared") return { state: "cached" };
  const grant = lookup.state === "missing" && translationLocaleApproved(target.locale, "hadith") && await processingContextFor(ctx, target);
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

function retryBlock(job: Doc<"aiGenerationJobs"> | null, now: number) {
  if (job?.status === "pending") return { code: "AI_GENERATION_BUSY", retryAt: now + V2_RETRY_DELAY_MS };
  const state = job?.v2;
  if (state?.retryAt && state.retryAt > now) return { code: "AI_GENERATION_RETRY", retryAt: state.retryAt };
  if (state && state.windowStartedAt + V2_ATTEMPT_WINDOW_MS > now && state.windowAttempts >= V2_ATTEMPT_LIMIT) {
    return { code: "AI_RATE_LIMITED", retryAt: state.windowStartedAt + V2_ATTEMPT_WINDOW_MS };
  }
  return null;
}

function activeAttempt(job: Doc<"aiGenerationJobs"> | null, attempt: number, now: number): job is Job {
  return !!job?.v2 && job.attempt === attempt && job.status === "pending" && job.expiresAt > now;
}

function canReuseResult(v2: Job["v2"]) {
  return !("schemaVersion" in v2) || !v2.automatic || localAutomaticFixture();
}

function canReuseForRequest(v2: Job["v2"], background?: true) {
  return canReuseResult(v2) && !(background && "schemaVersion" in v2 && v2.automatic);
}

function canContinueJob(v2: Job["v2"]) {
  return canReuseResult(v2) && (!("schemaVersion" in v2) ||
    generationModeAllowed(targetOf(v2), v2.automatic, v2.background));
}

async function currentGrant(ctx: QueryCtx, job: Job) {
  if (!canReuseResult(job.v2) || job.status === "pending" && !canContinueJob(job.v2)) return null;
  const target = targetOf(job.v2);
  const binding = await findProcessingGrant(ctx, target, "schemaVersion" in job.v2 ? job.v2.accountDigest : undefined);
  if (binding.state !== "ready" || binding.grant.grantId !== job.v2.grantId ||
    binding.grant.originalRevision !== job.sourceDigest) return null;
  if (await v2GenerationKey(
    binding.grant.originalKey, target.locale, binding.grant.grantId, binding.grant.comparison?.textSHA256,
    "schemaVersion" in target ? target.profile : undefined,
  ) !== job.v2FlightKey) return null;
  return binding.grant;
}

async function callerJob(ctx: QueryCtx, job: Doc<"aiGenerationJobs"> | null): Promise<Job | null> {
  if (!job?.v2 || !job.userId) return null;
  const identity = await optionalIdentity(ctx);
  const user = identity && await ctx.db.get("users", job.userId);
  return user && user.clerkId === identity.clerkId &&
    (!("schemaVersion" in job.v2) || job.v2.accountDigest === await translationTextDigest(identity.tokenIdentifier)) ? job as Job : null;
}

export async function generationRequestContext(ctx: QueryCtx, target: V2GenerationTarget, accountDigest?: string) {
  if (!V2_GENERATION_ENABLED() || !supportsV2GenerationLocale(target.locale)) {
    if (!("schemaVersion" in target)) {
      const lookup = await generationLookup(ctx, target);
      if (lookup.state === "publisher" || lookup.state === "shared") return { state: "cached" as const };
    }
    return { state: "unavailable" as const };
  }
  const binding = await findProcessingGrant(ctx, target, accountDigest);
  if (binding.state !== "ready") return binding;
  const grant = binding.grant;
  if (!("schemaVersion" in target) && grant.expiresAt <= Date.now() + LEASE_MS) {
    return { state: "unavailable" as const };
  }
  return { state: "ready" as const, grant, generationKey: await requestKey(target, grant) };
}

function requestKey(target: V2GenerationTarget, grant: ProcessingGrant) {
  return v2GenerationKey(grant.originalKey, target.locale, grant.grantId, grant.comparison?.textSHA256,
    "schemaVersion" in target ? target.profile : undefined);
}

const inspectionArgs = v.object({ ...automaticRequest, ...backgroundRequest, target: layeredGenerationTarget });

async function inspectLayeredFor(ctx: QueryCtx, { target, automatic, background }: Infer<typeof inspectionArgs>) {
  const identity = await optionalIdentity(ctx);
  if (!identity) return { state: "sign_in_required" } as const;
  const accountDigest = await translationTextDigest(identity.tokenIdentifier);
  const enabled = V2_GENERATION_ENABLED() && supportsV2GenerationLocale(target.locale);
  if (!enabled && (automatic || background)) return { state: "unavailable" } as const;
  const context = await layeredProcessingContext(ctx, target, accountDigest);
  if (context.state === "shared") return context;
  if (!enabled) return { state: "unavailable" } as const;
  if (context.state !== "ready" && context.state !== "policy_available") return { state: context.state } as const;
  const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", identity.clerkId)).unique();
  if (!user) return { state: "sign_in_required" } as const;
  if (context.state === "policy_available") {
    if (automatic || !generationModeAllowed(target, automatic, background)) return { state: "unavailable" } as const;
    if (context.expiresAt <= Date.now() + LEASE_MS) return { state: "processing_denied" } as const;
    const allowance = await allowanceFor(ctx, user, Date.now());
    return allowance.remaining ? { state: "eligible" } as const : { state: "quota_exhausted", retryAt: allowance.retryAt } as const;
  }
  const { job } = await ownerJobForKey(ctx, await requestKey(target, context.grant), user._id);
  const now = Date.now();
  if (job?.v2 && "schemaVersion" in job.v2 && job.v2.accountDigest === accountDigest) {
    if (canReuseForRequest(job.v2, background) && job.status === "completed" && job.v2.result && job.v2.result.expiresAt > now) {
      return { state: "private_cached", jobId: job._id } as const;
    }
    if (canReuseForRequest(job.v2, background) && canContinueJob(job.v2) && activeAttempt(job, job.attempt, now)) return { state: "job", jobId: job._id } as const;
    const blocked = retryBlock(job, now);
    if (blocked) return { state: job.v2.held ? "held" : "temporary_failure", ...blocked } as const;
  }
  if (context.grant.expiresAt <= now + LEASE_MS) return { state: "processing_denied" } as const;
  if (!generationModeAllowed(target, automatic, background)) return { state: "unavailable" } as const;
  const allowance = await allowanceFor(ctx, user, now);
  if (!allowance.remaining) return { state: "quota_exhausted", retryAt: allowance.retryAt } as const;
  return { state: "eligible" } as const;
}

export type LayeredInspection = Awaited<ReturnType<typeof inspectLayeredFor>>;

export const inspectLayered = query({ args: inspectionArgs, handler: inspectLayeredFor });

const openedMetadataResult = v.union(
  v.object({ state: v.literal("source_missing") }),
  v.object({ state: v.literal("sign_in_required") }),
  v.object({ state: v.literal("shared"), translation: sharedTranslation }),
  v.object({ state: v.literal("private_cached"), jobId: v.id("aiGenerationJobs") }),
  v.object({ state: v.literal("verify"), receipts: translationSourceArtifacts }),
);

/** Observe finished translations only. The action still fetches exact bytes on a miss. */
export const openedFromR2Metadata = internalQuery({
  args: { target: layeredGenerationTarget, expectedSubject: v.optional(v.string()), observedAt: v.number(), ...backgroundRequest },
  returns: openedMetadataResult,
  handler: async (ctx, { target, expectedSubject, observedAt, background }): Promise<Infer<typeof openedMetadataResult>> => {
    const identity = await optionalIdentity(ctx);
    if (identity?.clerkId !== expectedSubject) return { state: "sign_in_required" };
    const accountDigest = identity ? await translationTextDigest(identity.tokenIdentifier) : "public";
    // The action's fresh timestamp prevents a previous expiry decision from
    // being reused when Convex can satisfy an identical query from cache.
    const now = Math.max(Date.now(), observedAt);
    const binding = await sourceBinding(ctx, target, accountDigest, undefined, undefined, now);
    if (binding.state !== "bound") return { state: "source_missing" };
    const receipts = await sourceArtifactReceipts(ctx, binding);
    const fallback = { state: "verify", receipts } as const;
    if (process.env.AI_LAYERED_OPENED_R2_CACHE !== "true" || target.profile !== "arabic-direct-v1" ||
      binding.primaryUnavailable || !("storage" in receipts.index) || !("storage" in receipts.pack) || !layeredR2Available()) return fallback;
    // Server approvals record the original digest after verifying the exact immutable Arabic
    // release/locator bytes, never from a reader-provided digest. The active binding and
    // registered object receipts are still checked on every cache observation.
    const source = await sourceFor(ctx, binding.release._id, target.canonicalId);
    if (!source || !SHA256.test(source.originalRevision) ||
      source.originalKey !== await layeredOriginalKey(binding.release, target.canonicalId, source.originalRevision)) return fallback;
    // A current processing grant is also proof of the exact publisher gap: approval
    // checked every candidate and loses authority when the digest set changes.
    const context = identity && V2_GENERATION_ENABLED() && supportsV2GenerationLocale(target.locale)
      ? await processingForBoundSource(ctx, target, accountDigest, binding, source, now)
      : binding.publishers.length === 0
        ? await outcomeFor(ctx, { offlineAccessUntil: binding.delivery.expiresAt }, source, target.locale, now)
        : null;
    if (context?.state === "shared" && binding.publishers.length === 0) return context;
    if (context?.state !== "ready" || !identity) return fallback;
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", identity.clerkId)).unique();
    if (!user) return fallback;
    const key = await requestKey(target, context.grant);
    const { job } = await ownerJobForKey(ctx, key, user._id);
    const v2 = job?.v2;
    if (!job || job.userId !== user._id || job.v2FlightKey !== key || job.sourceDigest !== context.grant.originalRevision ||
      !v2 || !("schemaVersion" in v2) || v2.accountDigest !== accountDigest || v2.grantId !== context.grant.grantId ||
      v2.collectionId !== target.collectionId || v2.editionId !== target.editionId ||
      v2.arabicManifestSHA256 !== target.arabicManifestSHA256 || v2.canonicalId !== target.canonicalId ||
      v2.locale !== target.locale || v2.profile !== target.profile ||
      !canReuseForRequest(v2, background) || job.status !== "completed" || v2.phase !== "complete" ||
      v2.sourceVerifiedAt === undefined || (v2.result?.expiresAt ?? 0) <= now) return fallback;
    return { state: "private_cached", jobId: job._id };
  },
});

export async function reusableJob(ctx: QueryCtx, target: V2GenerationTarget, accountDigest: string, flightKey: string, background?: true) {
  if (!("schemaVersion" in target)) return null;
  const identity = await optionalIdentity(ctx);
  if (!identity || await translationTextDigest(identity.tokenIdentifier) !== accountDigest) return null;
  const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", identity.clerkId)).unique();
  if (!user) return null;
  const { job } = await ownerJobForKey(ctx, flightKey, user._id);
  const now = Date.now();
  return job?.v2 && canReuseForRequest(job.v2, background) && "schemaVersion" in job.v2 && job.v2.accountDigest === accountDigest &&
    (canContinueJob(job.v2) && activeAttempt(job, job.attempt, now) || job.status === "completed" && (job.v2.result?.expiresAt ?? 0) > now)
    ? job._id : null;
}

export const requestContext = internalQuery({
  args: { target: v2GenerationTarget, accountDigest: v.optional(v.string()), ...backgroundRequest },
  handler: async (ctx, { target, accountDigest, background }) => {
    const context = await generationRequestContext(ctx, target, accountDigest);
    if (context.state !== "ready" || !accountDigest) return context;
    const jobId = await reusableJob(ctx, target, accountDigest, context.generationKey, background);
    return jobId ? { state: "existing" as const, jobId, generationKey: context.generationKey } : context;
  },
});

export const enqueue = internalMutation({
  args: { ...automaticRequest, ...backgroundRequest, target: v2GenerationTarget, clerkId: v.string(), accountDigest: v.optional(v.string()), verifiedGenerationKey: v.string(), signal: signalValidator },
  returns: admission,
  handler: async (ctx, { target, clerkId, accountDigest, verifiedGenerationKey, signal, automatic, background }): Promise<Infer<typeof admission>> => {
    const now = Date.now();
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", clerkId)).unique();
    if (!user) return reject("Unauthenticated");
    const context = await generationRequestContext(ctx, target, accountDigest);
    if (context.state === "cached") return { kind: "cached" };
    if (context.state !== "ready") return reject("AI_SOURCE_UNAVAILABLE");
    const { grant, generationKey: flightKey } = context;
    if (!generationModeAllowed(target, automatic, background)) return reject("AI_SERVICE_UNAVAILABLE");
    if (verifiedGenerationKey !== await challengeKey(flightKey, automatic, background)) return reject("AI_INTEGRITY_REJECTED");
    const { generationKey, job: prior } = await ownerJobForKey(ctx, flightKey, user._id);
    if ("schemaVersion" in target && (!accountDigest || prior?.v2 && "schemaVersion" in prior.v2 && prior.v2.accountDigest !== accountDigest)) {
      return reject("AI_SOURCE_UNAVAILABLE");
    }
    if (prior?.v2 && canReuseForRequest(prior.v2, background) && (canContinueJob(prior.v2) && activeAttempt(prior, prior.attempt, now) ||
      (prior.status === "completed" && (prior.v2.result?.expiresAt ?? 0) > now))) {
      return { kind: "job", jobId: prior._id };
    }
    if (grant.expiresAt <= now + LEASE_MS) return reject("AI_SOURCE_UNAVAILABLE");
    const blocked = retryBlock(prior, now);
    if (blocked) return reject(blocked.code, blocked.retryAt);
    const [busy] = await ctx.db.query("aiGenerationJobs").withIndex("by_v2_flight", q =>
      q.eq("v2FlightKey", flightKey).eq("status", "pending").gt("expiresAt", now)).take(1);
    if (busy) return reject("AI_GENERATION_BUSY", busy.expiresAt);
    const windowStartedAt = prior?.v2 && prior.v2.windowStartedAt + V2_ATTEMPT_WINDOW_MS > now
      ? prior.v2.windowStartedAt : now;
    const windowAttempts = prior?.v2?.windowStartedAt === windowStartedAt ? prior.v2.windowAttempts : 0;
    const reservation = await reserveGenerationAttempt(ctx, user, signal, now);
    if (reservation.kind === "rejected") return reservation;
    const attempt = (prior?.attempt ?? 0) + 1;
    const expiresAt = now + LEASE_MS;
    const attemptFields = { grantId: grant.grantId, phase: "queued" as const,
      windowStartedAt, windowAttempts: windowAttempts + 1 };
    const v2 = "schemaVersion" in target
      ? { ...target, ...attemptFields, accountDigest, automatic, background }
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
  returns: v.union(v.null(), v.object({ ...automaticRequest, ...backgroundRequest, target: v2GenerationTarget, grantId: v.id("v2TranslationProcessingGrants"), accountDigest: v.optional(v.string()) })),
  handler: async (ctx, { jobId, attempt }) => {
    const job = await ctx.db.get("aiGenerationJobs", jobId);
    if (!activeAttempt(job, attempt, Date.now()) || job.v2.phase !== "queued") return null;
    if (!V2_GENERATION_ENABLED() || !job.userId || !await ctx.db.get("users", job.userId) || !await currentGrant(ctx, job)) {
      await closeWithoutProvider(ctx, job, "superseded");
      return null;
    }
    await ctx.db.patch("aiGenerationJobs", jobId, { v2: { ...job.v2, phase: "verifying_source" } });
    return { target: targetOf(job.v2), grantId: job.v2.grantId, ...("schemaVersion" in job.v2 ? { accountDigest: job.v2.accountDigest, automatic: job.v2.automatic, background: job.v2.background } : {}) };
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
    const user = job.userId && await ctx.db.get("users", job.userId);
    if (!V2_GENERATION_ENABLED() || !user || sourceDigest !== job.sourceDigest || !grant || !comparisonMatches) {
      await closeWithoutProvider(ctx, job, "superseded");
      return false;
    }
    if (job.expiresAt < now + PROVIDER_TIMEOUT_MS + 5_000 || !await canStartGenerationProvider(ctx, job, now) ||
      !await generationReservationIsCurrent(ctx, job, user, now)) {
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

async function recordAttempt(
  ctx: MutationCtx, job: Job, telemetry: Telemetry,
  outcome: "private" | "failed" | "stale", groundingUsed = false,
) {
  const estimatedMicroUsd = await settleGenerationAttempt(ctx, job._id, job.attempt, telemetry);
  const { failureReason, ...numericTelemetry } = telemetry;
  await ctx.db.insert("aiCostEvents", {
    ...numericTelemetry, jobId: job._id, attempt: job.attempt, model: jobModel(job),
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
          ...("schemaVersion" in job.v2 && grant && telemetry.failureReason === "invalid_response" ? { held: true as const } : {}) },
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
      ? { ...job.v2.result, model: jobModel(job) } : null;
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
