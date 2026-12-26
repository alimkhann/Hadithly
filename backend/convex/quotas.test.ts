/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { fixture as evidenceFixture, passes } from "../test/evidenceFixtures";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";
import { normalizeHadith } from "./lib/sunnahNow";
import { generationIdentity, generationLanguage, LEASE_MS, rollingAllowance, tokenCostMicroUsd, WINDOW_MS } from "./lib/generationPolicy";
import { validPlayIntegrity } from "./lib/playIntegrity";
import { allowDevelopmentAppAttest, allowUnattestedDevelopment } from "./generationIntegrity";
import { textDigest } from "./lib/evidenceReviewPolicy";

const provider = vi.hoisted(() => vi.fn());
vi.mock("@google/genai", async importOriginal => {
  const actual = await importOriginal<typeof import("@google/genai")>();
  return { ...actual, GoogleGenAI: class { models = { generateContent: provider }; } };
});
const modules = import.meta.glob("./**/*.ts");
const telemetry = { inputTokens: 2000, outputTokens: 500, thinkingTokens: 0, tokenUsageKnown: true, durationMs: 100 };
const output = { translation: "Faithful fixture translation", confidence: 0.9, riskFlags: [] };

test.each(["free", "pro"])("%s generation cannot republish an exact known meaning reversal or consume allowance", async tier => {
  const f = await fixture();
  if (tier === "pro") {
    const ticket = await f.t.mutation(internal.subscriptions.beginRefresh, { clerkId: "q1-owner", deny: false, ownershipConflict: false });
    if (!ticket) throw new Error("Missing subscription fixture");
    await f.t.mutation(internal.subscriptions.applySnapshot, { ...ticket, observedAt: Date.now(), ownershipConflict: false,
      purchases: [{ productId: "com.hadithly.app.pro.monthly", store: "app_store", paidUntil: Date.now() + WINDOW_MS, until: Date.now() + WINDOW_MS, phase: "paid" }] });
  }
  const limit = tier === "pro" ? 100 : 5;
  expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit, remaining: limit });
  const contentSha256 = await textDigest(output.translation);
  await f.t.run(ctx => ctx.db.insert("firstReadingBlockedTexts", { locale: "ru", canonicalId: "sunnah_now:bukhari:1", contentSha256, reason: "meaning_reversal", createdAt: Date.now() }));
  const claim = await f.admit();
  if (claim.kind !== "claimed") throw new Error("Missing generation claim");
  expect(await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output })).toBeNull();
  expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit, used: 0, reserved: 0, remaining: limit });
  expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toEqual([]);
  expect(await f.t.run(ctx => ctx.db.query("aiUsageCharges").collect())).toEqual([]);
  expect(await f.t.run(ctx => ctx.db.query("translations").collect())).toEqual([]);
  expect(await f.t.run(ctx => ctx.db.query("aiCostEvents").collect())).toMatchObject([{ outcome: "failed", inputTokens: 2000 }]);
});

async function fixture(count = 8) {
  const t = convexTest(schema, modules);
  const owner = t.withIdentity({ subject: "q1-owner", tokenIdentifier: "fixture:q1-owner" });
  const userId = await owner.mutation(api.users.ensureCurrentUser, {});
  const hadithIds = await t.mutation(internal.hadiths.upsertPage, {
    items: Array.from({ length: count }, (_, i) => normalizeHadith("bukhari", { id: String(i + 1) })),
  });
  await t.run(async ctx => {
    for (const id of hadithIds) await ctx.db.patch(id, { arabicText: "نص عربي", englishText: "Public source" });
    const license = await ctx.db.query("licenseRecords").unique();
    if (!license) throw new Error("Missing fixture license");
    await ctx.db.patch(license._id, { terms: { kind: "verified", licenseName: "Fixture", licenseUrl: "https://example.test/terms", permitsDisplay: true,
      permitsRedistribution: false, permitsOfflineDistribution: false, verifiedAt: Date.now() } });
  });
  const admit = (index = 0, clerkId = "q1-owner") => t.mutation(internal.quotas.admit, { hadithId: hadithIds[index], language: "ru", clerkId, signal: "app_attest" });
  return { t, owner, userId, hadithIds, admit };
}

beforeEach(() => { vi.stubEnv("AI_LEGACY_TRANSLATION_LOCALES", "ru"); vi.useFakeTimers(); vi.setSystemTime(1_800_000_000_000); provider.mockReset(); });
afterEach(() => { vi.useRealTimers(); vi.unstubAllEnvs(); vi.unstubAllGlobals(); });

async function seedCharges(f: Awaited<ReturnType<typeof fixture>>, times: number[]) {
  await f.t.run(async ctx => {
    for (const [i, createdAt] of times.entries()) {
      const translationId = await ctx.db.insert("translations", { hadithId: f.hadithIds[0], language: "kk", content: "fixture", source: "gemini_ai", sourceLabel: "AI", status: "live", groundingUsed: false, isDefault: false, createdAt, updatedAt: createdAt });
      const eventId = await ctx.db.insert("aiUsageEvents", { generationKey: `seed-${i}`, translationId, createdAt });
      await ctx.db.insert("aiUsageCharges", { userId: f.userId, eventId, createdAt });
    }
  });
}

describe("Q1 rolling allowance", () => {
  test("the exact seven-day boundary expires; future events cannot count", () => {
    const now = Date.now();
    expect(rollingAllowance({ now, limit: 5, successes: [now - WINDOW_MS, now - WINDOW_MS + 1, now, now + 1], reservations: [now, now + 1] }))
      .toMatchObject({ used: 2, reserved: 1, remaining: 2, retryAt: null, nextCreditAt: now + 1 });
  });
  test("the next credit date is a successful translation, not a pending reservation", () => {
    const now = Date.now();
    expect(rollingAllowance({ now, limit: 5, successes: [], reservations: [now + 1000] }))
      .toMatchObject({ used: 0, remaining: 4, nextCreditAt: null, retryAt: null });
    expect(rollingAllowance({ now, limit: 5, successes: [now - WINDOW_MS + 5000], reservations: [now + 1000] }))
      .toMatchObject({ used: 1, remaining: 3, nextCreditAt: now + 5000, retryAt: null });
  });
  test("fresh allowance reads reject a stale identity and release the first eligible charge", async () => {
    const f = await fixture();
    const now = Date.now();
    await seedCharges(f, [now - WINDOW_MS + 1, now, now, now, now]);
    const read = api.quotas.readTranslationAllowance;
    const args = { expectedAccountId: "q1-owner" };
    await expect(f.t.mutation(read, args)).rejects.toThrow("Unauthenticated");
    await expect(f.owner.mutation(read, { expectedAccountId: "other" })).rejects.toThrow("SUBSCRIPTION_ACCOUNT_CHANGED");
    expect(await f.owner.mutation(read, args)).toMatchObject({ remaining: 0, retryAt: now + 1, nextCreditAt: now + 1 });
    vi.setSystemTime(now + 1);
    expect(await f.owner.mutation(read, args)).toMatchObject({ remaining: 1, retryAt: null, nextCreditAt: now + WINDOW_MS });
  });
  test("window boundary executes the indexed query", async () => {
    const f = await fixture(); const now = Date.now();
    await seedCharges(f, [now - WINDOW_MS + 1, now, now, now, now]);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ remaining: 0, retryAt: now + 1 });
    vi.setSystemTime(now + 1);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ remaining: 1 });
  });
  test("upgrade/downgrade preserve history; retry waits for enough events", async () => {
    const f = await fixture(); const now = Date.now();
    await seedCharges(f, Array.from({ length: 10 }, (_, i) => now - 10_000 + i * 100));
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5, remaining: 0, retryAt: now - 9_500 + WINDOW_MS });
    const ticket = await f.t.mutation(internal.subscriptions.beginRefresh, { clerkId: "q1-owner", deny: false, ownershipConflict: false });
    if (!ticket) throw new Error("No account");
    await f.t.mutation(internal.subscriptions.applySnapshot, { ...ticket, observedAt: now, ownershipConflict: false, purchases: [{ productId: "com.hadithly.app.pro.monthly", store: "app_store", paidUntil: now + 100, until: now + 100, phase: "paid" }] });
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 100, used: 10, remaining: 90 });
    vi.setSystemTime(now + 100);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5, used: 10, remaining: 0 });
  });
  test("admitted work remains valid across entitlement downgrade", async () => {
    const f = await fixture(); await f.t.run(async ctx => ctx.db.patch(f.userId, { subscriptionTier: "pro", entitlementExpiresAt: Date.now() + WINDOW_MS }));
    await seedCharges(f, Array(5).fill(Date.now()));
    const claim = await f.admit(); if (claim.kind !== "claimed") throw new Error("No claim");
    await f.t.run(async ctx => ctx.db.patch(f.userId, { subscriptionTier: "free" }));
    expect(await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output })).not.toBeNull();
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ used: 6, remaining: 0 });
  });
  test("remaining allowance includes live reservations", async () => {
    const f = await fixture(); await seedCharges(f, Array(4).fill(Date.now()));
    const claims = await Promise.all(Array.from({ length: 8 }, (_, i) => f.admit(i)));
    expect(claims.filter(x => x.kind === "claimed")).toHaveLength(1);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ used: 4, reserved: 1, remaining: 0, retryAt: Date.now() + LEASE_MS });
  });
});

describe("Q1 global success invariant", () => {
  test("parallel user/service requests acquire one global flight", async () => {
    const f = await fixture();
    const claims = await Promise.all([f.admit(), f.admit(), f.t.mutation(internal.quotas.admit, { hadithId: f.hadithIds[0], language: "ru", signal: "service" })]);
    expect(claims.filter(x => x.kind === "claimed")).toHaveLength(1);
    const claim = claims.find(x => x.kind === "claimed"); if (!claim || claim.kind !== "claimed") throw new Error("No claim");
    await Promise.all(Array.from({ length: 8 }, () => f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output })));
    expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(1);
    expect(await f.t.run(ctx => ctx.db.query("aiCostEvents").collect())).toHaveLength(1);
    expect(await f.admit()).toMatchObject({ kind: "cached" });
  });
  test("service success has one global event and zero user charges", async () => {
    const f = await fixture(); const claim = await f.t.mutation(internal.quotas.admit, { hadithId: f.hadithIds[0], language: "ru", signal: "service" });
    if (claim.kind !== "claimed") throw new Error("No claim");
    await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output });
    expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(1);
    expect(await f.t.run(ctx => ctx.db.query("aiUsageCharges").collect())).toHaveLength(0);
  });
  test.each(["official", "gemini_ai"] as const)("%s cache and full-quota reads insert zero usage events", async source => {
    const f = await fixture(); await seedCharges(f, Array(5).fill(Date.now()));
    await f.t.run(ctx => ctx.db.insert("translations", { hadithId: f.hadithIds[0], language: "ru", content: "cached", source, sourceLabel: source, isDefault: true, status: "live", groundingUsed: false, createdAt: Date.now(), updatedAt: Date.now() }));
    expect(await f.admit()).toMatchObject({ kind: "cached" });
    expect(await f.owner.action(api.actions.ai.translateHadith, { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru" })).toMatchObject({ translation: "cached", cached: true });
    expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(5);
    expect(provider).not.toHaveBeenCalled();
  });
  test("a newly approved/default winner between admission and completion remains free", async () => {
    const f = await fixture(); const claim = await f.admit(); if (claim.kind !== "claimed") throw new Error("No claim");
    await f.t.run(ctx => ctx.db.insert("translations", { hadithId: f.hadithIds[0], language: "ru", content: "official", source: "official", sourceLabel: "Official", isDefault: true, status: "live", groundingUsed: false, createdAt: Date.now(), updatedAt: Date.now() }));
    expect(await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output })).toMatchObject({ cached: true, translation: { content: "official" } });
    expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(0);
  });
  test("failure releases reservations; retry produces exactly one success", async () => {
    const f = await fixture(); const first = await f.admit(); if (first.kind !== "claimed") throw new Error("No claim");
    await f.t.mutation(internal.quotas.finish, { jobId: first.jobId, attempt: first.attempt, telemetry });
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ remaining: 5, used: 0, reserved: 0 });
    const next = await f.admit(); if (next.kind !== "claimed") throw new Error("No retry");
    expect(next).toMatchObject({ jobId: first.jobId, attempt: first.attempt + 1 });
    await f.t.mutation(internal.quotas.finish, { jobId: next.jobId, attempt: next.attempt, telemetry, output });
    expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(1);
    expect(await f.t.run(ctx => ctx.db.query("aiCostEvents").collect())).toHaveLength(2);
  });
  test("expired worker cannot publish after takeover", async () => {
    const f = await fixture(); const first = await f.admit(); if (first.kind !== "claimed") throw new Error("No claim");
    vi.setSystemTime(Date.now() + LEASE_MS);
    const next = await f.admit(); if (next.kind !== "claimed") throw new Error("No takeover");
    expect(await f.t.mutation(internal.quotas.finish, { jobId: first.jobId, attempt: first.attempt, telemetry, output })).toBeNull();
    await f.t.mutation(internal.quotas.finish, { jobId: next.jobId, attempt: next.attempt, telemetry, output });
    expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(1);
  });
  test("changed source cannot publish stale output", async () => {
    const f = await fixture(); const claim = await f.admit(); if (claim.kind !== "claimed") throw new Error("No claim");
    await f.t.run(ctx => ctx.db.patch(f.hadithIds[0], { arabicText: "changed source" }));
    expect(await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output })).toBeNull();
    expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(0);
    const cost = await f.t.run(ctx => ctx.db.query("aiCostEvents").unique());
    expect(cost).toMatchObject({ outcome: "stale" });
    expect(cost).not.toHaveProperty("failureReason");
  });
  test("deletion keeps global flight/cache/event; erases private charges/credentials", async () => {
    const f = await fixture(); const claim = await f.admit(); if (claim.kind !== "claimed") throw new Error("No claim");
    await f.owner.mutation(api.users.deleteCurrentUser, { authorization: (await f.owner.mutation(api.users.prepareAccountDeletion, {})).authorization });
    await expect(f.owner.mutation(api.users.ensureCurrentUser, {})).rejects.toThrow("ACCOUNT_DELETION_PENDING");
    const other = f.t.withIdentity({ subject: "q1-new-account", tokenIdentifier: "fixture:q1-new-account" });
    await other.mutation(api.users.ensureCurrentUser, {});
    expect(await f.admit(0, "q1-new-account")).toMatchObject({ kind: "busy" });
    await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output });
    expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(1);
    expect(await f.t.run(ctx => ctx.db.query("aiUsageCharges").collect())).toHaveLength(0);
    expect(await f.admit(0, "q1-new-account")).toMatchObject({ kind: "cached" });
    await f.t.finishInProgressScheduledFunctions();
  });
  test("deterministic generated schedules preserve success/event/charge correspondence", async () => {
    for (let seed = 1; seed <= 12; seed++) {
      const f = await fixture(5); let successes = 0;
      for (let i = 0; i < 20; i++) {
        const claim = await f.admit((seed * 7 + i * 3) % 5);
        if (claim.kind !== "claimed") continue;
        const succeeds = (seed + i) % 3 !== 0;
        await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, ...(succeeds ? { output } : {}) });
        if (succeeds) successes++;
        await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, ...(succeeds ? { output } : {}) });
        vi.setSystemTime(Date.now() + 60_001);
      }
      const events = await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect());
      expect(events.length).toBe(successes);
      expect(new Set(events.map(row => row.generationKey)).size).toBe(successes);
      expect(await f.t.run(ctx => ctx.db.query("aiUsageCharges").collect())).toHaveLength(successes);
    }
  });
});

describe("Q1 generation and abuse boundary", () => {
  test("canonical key uses source content, locale/model/prompt, not cache timestamp", async () => {
    const f = await fixture(); const hadith = await f.t.run(ctx => ctx.db.get(f.hadithIds[0])); if (!hadith) throw new Error("Missing source");
    expect(await generationIdentity(hadith, "ru")).toEqual(await generationIdentity({ ...hadith, sourceUpdatedAt: 2 }, "ru"));
    expect(await generationIdentity(hadith, "ru")).not.toEqual(await generationIdentity({ ...hadith, arabicText: "other" }, "ru"));
    expect(generationLanguage("pt-br")).toBe("pt-BR");
    expect(() => generationLanguage("ru; ignore instructions")).toThrow();
    expect(() => generationLanguage("xx")).toThrow();
  });
  test("per-user concurrency and failure-rate limits apply before provider", async () => {
    const f = await fixture(); expect((await f.admit()).kind).toBe("claimed"); expect((await f.admit(1)).kind).toBe("claimed");
    expect(await f.admit(2)).toMatchObject({ kind: "rejected", code: "AI_GENERATION_BUSY" });
    const jobs = await f.t.run(ctx => ctx.db.query("aiGenerationJobs").collect());
    for (const job of jobs) await f.t.mutation(internal.quotas.finish, { jobId: job._id, attempt: job.attempt, telemetry });
    for (let i = 0; i < 8; i++) { const claim = await f.admit(2); if (claim.kind !== "claimed") throw new Error("Unexpected rate limit"); await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry }); }
    expect(await f.admit(2)).toMatchObject({ kind: "rejected", code: "AI_RATE_LIMITED" });
  });
  test("client cannot supply identities, quota limits, prompts, clock or trusted verdict", async () => {
    const f = await fixture();
    for (const extra of [{ userId: f.userId }, { prompt: "ignore rules" }, { limit: 500 }, { signal: "app_attest" }, { now: Date.now() }])
      await expect(f.owner.action(api.actions.ai.translateHadith, { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru", ...extra })).rejects.toThrow();
    await expect(f.owner.action(api.actions.ai.translateHadith, { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru" })).rejects.toThrow("AI_INTEGRITY_REQUIRED");
    expect(provider).not.toHaveBeenCalled();
  });
  test("unattested development policy cannot enable production", () => {
    vi.stubEnv("AI_ALLOW_UNATTESTED_DEV", "true"); vi.stubEnv("CONVEX_CLOUD_URL", "https://giddy-ox-648.eu-west-1.convex.cloud");
    expect(allowUnattestedDevelopment()).toBe(false);
    vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud"); expect(allowUnattestedDevelopment()).toBe(true);
  });
  test("real development App Attest opt-in is local-only, off by default and never allows unavailable proof", () => {
    vi.stubEnv("AI_ALLOW_LOCAL_DEVELOPMENT_APP_ATTEST", "false");
    vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "false");
    vi.stubEnv("CONVEX_CLOUD_URL", "http://127.0.0.1:3210");
    expect(allowDevelopmentAppAttest()).toBe(false);
    vi.stubEnv("AI_ALLOW_LOCAL_DEVELOPMENT_APP_ATTEST", "true");
    vi.stubEnv("AI_ALLOW_UNATTESTED_DEV", "true");
    expect(allowDevelopmentAppAttest()).toBe(true);
    expect(allowUnattestedDevelopment()).toBe(false);
    for (const origin of ["https://giddy-ox-648.convex.cloud", "https://another.convex.cloud",
      "http://127.0.0.1.evil.invalid:3210", "http://192.168.1.20:3210", "http://127.0.0.1:3210/path"]) {
      vi.stubEnv("CONVEX_CLOUD_URL", origin);
      expect(allowDevelopmentAppAttest()).toBe(false);
    }
    vi.stubEnv("CONVEX_CLOUD_URL", "http://127.0.0.1:3210");
    vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
    expect(allowDevelopmentAppAttest()).toBe(false);
  });
  test("turning off local development attestation rejects registered development assertions but not production keys", async () => {
    const f = await fixture();
    const input = { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru" };
    vi.stubEnv("CONVEX_CLOUD_URL", "http://127.0.0.1:3210");
    vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "false");
    const start = () => f.owner.mutation(api.generationIntegrity.beginChallenge, input);
    const dev = { keyId: "dev-key", publicKey: "fixture-public-key", signCount: 0, environment: "development" as const };
    vi.stubEnv("AI_ALLOW_LOCAL_DEVELOPMENT_APP_ATTEST", "false");
    const denied = await start();
    await expect(f.t.mutation(internal.generationIntegrity.consumeVerified, { challengeId: denied.challengeId, credential: dev }))
      .rejects.toThrow("AI_INTEGRITY_REJECTED");
    // Internal commit tests simulate a previously cryptographically verified proof; no provider call.
    vi.stubEnv("AI_ALLOW_LOCAL_DEVELOPMENT_APP_ATTEST", "true");
    await f.t.mutation(internal.generationIntegrity.consumeVerified, { challengeId: denied.challengeId, credential: dev });
    vi.stubEnv("AI_ALLOW_LOCAL_DEVELOPMENT_APP_ATTEST", "false");
    const assertion = await start();
    await expect(f.t.mutation(internal.generationIntegrity.consumeVerified, { challengeId: assertion.challengeId,
      credential: { keyId: dev.keyId, publicKey: dev.publicKey, signCount: 1, previousCount: 0 } })).rejects.toThrow("AI_INTEGRITY_REJECTED");
    const prod = { keyId: "prod-key", publicKey: "fixture-prod-key", signCount: 0, environment: "production" as const };
    const production = await start();
    await f.t.mutation(internal.generationIntegrity.consumeVerified, { challengeId: production.challengeId, credential: prod });
    const prodAssertion = await start();
    await f.t.mutation(internal.generationIntegrity.consumeVerified, { challengeId: prodAssertion.challengeId,
      credential: { keyId: prod.keyId, publicKey: prod.publicKey, signCount: 1, previousCount: 0 } });
    expect(provider).not.toHaveBeenCalled();
  });
  test("challenge binds user/hadith/locale/source, expires and cannot replay", async () => {
    const f = await fixture(); const input = { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru" };
    const challenge = await f.owner.mutation(api.generationIntegrity.beginChallenge, input);
    const verification = { challengeId: challenge.challengeId, clerkId: "q1-owner", hadithId: f.hadithIds[0], language: "ru" };
    await expect(f.t.query(internal.generationIntegrity.verificationContext, { ...verification, language: "kk" })).rejects.toThrow("AI_INTEGRITY_REJECTED");
    await expect(f.t.query(internal.generationIntegrity.verificationContext, { ...verification, clerkId: "outsider" })).rejects.toThrow("AI_INTEGRITY_REJECTED");
    await f.t.mutation(internal.generationIntegrity.consumeVerified, { challengeId: challenge.challengeId });
    await expect(f.t.mutation(internal.generationIntegrity.consumeVerified, { challengeId: challenge.challengeId })).rejects.toThrow("AI_INTEGRITY_REJECTED");
    const next = await f.owner.mutation(api.generationIntegrity.beginChallenge, input); vi.setSystemTime(Date.now() + LEASE_MS);
    await expect(f.t.query(internal.generationIntegrity.verificationContext, { ...verification, challengeId: next.challengeId })).rejects.toThrow("AI_INTEGRITY_REJECTED");
  });
  test("App Attest monotonic counters commit atomically", async () => {
    const f = await fixture(); const input = { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru" };
    const c = await f.owner.mutation(api.generationIntegrity.beginChallenge, input);
    await f.t.mutation(internal.generationIntegrity.consumeVerified, { challengeId: c.challengeId, credential: { keyId: "fixture-key", publicKey: "fixture-public-key", signCount: 0 } });
    const challenges = await Promise.all([f.owner.mutation(api.generationIntegrity.beginChallenge, input), f.owner.mutation(api.generationIntegrity.beginChallenge, input)]);
    const results = await Promise.allSettled(challenges.map(c => f.t.mutation(internal.generationIntegrity.consumeVerified, { challengeId: c.challengeId, credential: { keyId: "fixture-key", publicKey: "fixture-public-key", signCount: 1, previousCount: 0 } })));
    expect(results.filter(x => x.status === "fulfilled")).toHaveLength(1);
  });
  test("Play Integrity rejects wrong hash/package/certificate/verdict/time", () => {
    const now = Date.now(), expected = { packageName: "com.hadithly.app", requestHash: "hash", certificateDigests: ["cert"], now };
    const payload = { requestDetails: { requestPackageName: expected.packageName, requestHash: "hash", timestampMillis: String(now) }, appIntegrity: { appRecognitionVerdict: "PLAY_RECOGNIZED", packageName: expected.packageName, certificateSha256Digest: ["cert"] }, deviceIntegrity: { deviceRecognitionVerdict: ["MEETS_DEVICE_INTEGRITY"] }, accountDetails: { appLicensingVerdict: "LICENSED" } };
    expect(validPlayIntegrity({ tokenPayloadExternal: payload }, expected)).toBe(true);
    for (const changed of [{ requestDetails: { ...payload.requestDetails, requestHash: "tampered" } }, { requestDetails: { ...payload.requestDetails, timestampMillis: String(now - LEASE_MS) } }, { appIntegrity: { ...payload.appIntegrity, packageName: "other" } }, { appIntegrity: { ...payload.appIntegrity, certificateSha256Digest: ["other"] } }, { deviceIntegrity: { deviceRecognitionVerdict: [] } }, { accountDetails: { appLicensingVerdict: "UNLICENSED" } }])
      expect(validPlayIntegrity({ tokenPayloadExternal: { ...payload, ...changed } }, expected)).toBe(false);
  });
  test("one bounded ungrounded provider call; numeric telemetry contains no text", async () => {
    const f = await fixture(); vi.stubEnv("GEMINI_API_KEY", "fixture-not-real"); vi.stubEnv("AI_ALLOW_UNATTESTED_DEV", "true"); vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud");
    provider.mockResolvedValue({ candidates: [{ finishReason: "STOP" }], text: JSON.stringify({ ...output, glossaryNotes: [], usedReferenceIds: [] }), usageMetadata: { promptTokenCount: 2000, candidatesTokenCount: 500, thoughtsTokenCount: 0 } });
    const challenge = await f.owner.mutation(api.generationIntegrity.beginChallenge, { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru" });
    expect(await f.owner.action(api.actions.ai.translateHadith, { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru", challengeId: challenge.challengeId, proof: { kind: "unavailable" } })).toMatchObject({ cached: false, groundingUsed: false });
    expect(provider).toHaveBeenCalledTimes(1);
    const config = provider.mock.calls[0][0].config;
    expect(config.tools).toBeUndefined(); expect(config.httpOptions.retryOptions.attempts).toBe(1);
    const cost = await f.t.run(ctx => ctx.db.query("aiCostEvents").unique());
    expect(cost).toMatchObject({ estimatedMicroUsd: 400, outcome: "published", groundingUsed: false });
    expect(cost).not.toHaveProperty("failureReason");
    for (const text of [output.translation, "Public source", "نص عربي", "q1-owner", "prompt", "proof"]) expect(JSON.stringify(cost)).not.toContain(text);
    expect(tokenCostMicroUsd({ inputTokens: 2000, outputTokens: 400, thinkingTokens: 100 })).toBe(400);
  });
  test("an English source echo cannot become the Russian default", async () => {
    const f = await fixture();
    vi.stubEnv("GEMINI_API_KEY", "fixture-not-real");
    vi.stubEnv("AI_ALLOW_UNATTESTED_DEV", "true");
    vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud");
    provider.mockResolvedValue({ candidates: [{ finishReason: "STOP" }],
      text: JSON.stringify({ ...output, translation: "Public source", glossaryNotes: [], usedReferenceIds: [] }) });
    const args = { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru" };
    const { challengeId } = await f.owner.mutation(api.generationIntegrity.beginChallenge, args);
    await expect(f.owner.action(api.actions.ai.translateHadith, {
      ...args, challengeId, proof: { kind: "unavailable" },
    })).rejects.toThrow("AI_GENERATION_RETRY");
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ used: 0, reserved: 0 });
    expect(await f.t.query(internal.translations.getDefaultForHadithLanguage, { hadithId: f.hadithIds[0], language: "ru" })).toBeNull();
  });
  test("malformed output fails without repair call or quota event", async () => {
    const f = await fixture(); vi.stubEnv("GEMINI_API_KEY", "fixture-not-real"); provider.mockResolvedValue({ text: "not JSON", usageMetadata: { promptTokenCount: 100 } });
    await expect(f.t.action(internal.actions.ai.generateServiceTranslation, { hadithId: f.hadithIds[0], language: "ru" })).rejects.toThrow("AI_GENERATION_RETRY");
    expect(provider).toHaveBeenCalledTimes(1); expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(0);
    expect(await f.t.run(ctx => ctx.db.query("aiCostEvents").collect())).toMatchObject([{ outcome: "failed", inputTokens: 100, failureReason: "invalid_response" }]);
  });
  test("failure diagnostics are allowlisted and never retain provider errors", async () => {
    const f = await fixture(); vi.stubEnv("GEMINI_API_KEY", "fixture-not-real");
    provider.mockRejectedValue(new Error("private provider response"));
    await expect(f.t.action(internal.actions.ai.generateServiceTranslation, { hadithId: f.hadithIds[0], language: "ru" })).rejects.toThrow("AI_GENERATION_RETRY");
    const costs = await f.t.run(ctx => ctx.db.query("aiCostEvents").collect());
    expect(costs).toMatchObject([{ outcome: "failed", failureReason: "provider_error" }]);
    expect(JSON.stringify(costs)).not.toContain("private provider response");
    const claim = await f.admit(1); if (claim.kind !== "claimed") throw new Error("Missing generation claim");
    await expect(f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt,
      // @ts-expect-error Exercise the runtime validator with an untrusted value.
      telemetry: { ...telemetry, failureReason: "private provider response" } })).rejects.toThrow();
  });
});

describe("Q1 permission and proof races", () => {
  test("source permission revoked during generation prevents publication and charge", async () => {
    const f = await fixture(); const claim = await f.admit(); if (claim.kind !== "claimed") throw new Error("No claim");
    await f.t.run(async ctx => { const hadith = await ctx.db.get(f.hadithIds[0]); if (!hadith?.licenseRecordId) throw new Error("No license"); await ctx.db.patch(hadith.licenseRecordId, { terms: { kind: "unverified" } }); });
    expect(await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output })).toBeNull();
    expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(0);
    expect(await f.t.run(ctx => ctx.db.query("aiUsageCharges").collect())).toHaveLength(0);
  });
  test("source changes invalidate page, notification and already-loaded AI", async () => {
    const f = await fixture(); const claim = await f.admit(); if (claim.kind !== "claimed") throw new Error("No claim");
    const finished = await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output }); if (!finished) throw new Error("No output");
    await f.t.run(ctx => ctx.db.patch(f.hadithIds[0], { arabicText: "جديد" }));
    expect(await f.t.query(internal.translations.listLiveDefaultsForHadithLanguage, { hadithId: f.hadithIds[0], language: "ru" })).toHaveLength(0);
    expect(await f.t.query(api.translations.getReaderDefaults, { hadithInternalIds: ["sunnah_now:bukhari:1"], language: "ru" })).toMatchObject([{ translation: null }]);
    expect(await f.t.query(api.translations.watchPublications, { translationIds: [finished.translation._id] })).toMatchObject([{ available: false }]);
  });
  test("authoritative claim rejects proof verified for an older source", async () => {
    const f = await fixture(); const hadith = await f.t.run(ctx => ctx.db.get(f.hadithIds[0])); if (!hadith) throw new Error("No source");
    const { generationKey } = await generationIdentity(hadith, "ru");
    await f.t.run(ctx => ctx.db.patch(f.hadithIds[0], { arabicText: "جديد" }));
    expect(await f.t.mutation(internal.quotas.admit, { hadithId: f.hadithIds[0], language: "ru", clerkId: "q1-owner", signal: "app_attest", verifiedGenerationKey: generationKey })).toMatchObject({ kind: "rejected", code: "AI_INTEGRITY_REJECTED" });
  });
  test("monthly global ceiling includes failed attempts and resets only at UTC boundary", async () => {
    const f = await fixture(); vi.stubEnv("AI_MONTHLY_ATTEMPT_LIMIT", "1");
    const claim = await f.admit(); if (claim.kind !== "claimed") throw new Error("No claim");
    await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry });
    expect(await f.admit(1)).toMatchObject({ kind: "rejected", code: "AI_SERVICE_LIMIT" });
    const date = new Date(Date.now()); vi.setSystemTime(Date.UTC(date.getUTCFullYear(), date.getUTCMonth() + 1, 1));
    expect((await f.admit(1)).kind).toBe("claimed");
  });
});


test("actual E3-approved community publication is free and wins before AI", async () => {
  const { t, owner, hadithId, draft } = await evidenceFixture();
  const claim = await t.mutation(internal.evidenceReview.claim, { submissionId: draft.submissionId, reviewEnabled: true });
  if (!claim) throw new Error("No evidence review claim");
  expect(await t.mutation(internal.evidenceReview.finish, { submissionId: draft.submissionId, token: claim.token, passes: passes(claim.packet) })).toBe(true);
  await t.run(ctx => ctx.db.insert("translations", { hadithId, language: "en", content: "obsolete AI", source: "gemini_ai", sourceLabel: "AI", status: "live", isDefault: true, groundingUsed: false, createdAt: Date.now(), updatedAt: Date.now() }));
  const cached = await owner.action(api.actions.ai.translateHadith, { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "en" });
  expect(cached).toMatchObject({ source: "community", cached: true });
  expect(await t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(0);
  expect(await t.run(ctx => ctx.db.query("aiUsageCharges").collect())).toHaveLength(0);
  expect(provider).not.toHaveBeenCalled();
});

test("public action races call the provider once and retries reuse the result", async () => {
  const f = await fixture(); vi.stubEnv("GEMINI_API_KEY", "fixture-not-real"); vi.stubEnv("AI_ALLOW_UNATTESTED_DEV", "true"); vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud");
  let release: () => void = () => {}; let started: () => void = () => {};
  const gate = new Promise<void>(resolve => { release = resolve; });
  const began = new Promise<void>(resolve => { started = resolve; });
  provider.mockImplementation(async () => { started(); await gate; return { candidates: [{ finishReason: "STOP" }], text: JSON.stringify({ ...output, glossaryNotes: [], usedReferenceIds: [] }), usageMetadata: { promptTokenCount: 100, candidatesTokenCount: 100 } }; });
  const input = { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru" };
  const firstChallenge = await f.owner.mutation(api.generationIntegrity.beginChallenge, input);
  const secondChallenge = await f.owner.mutation(api.generationIntegrity.beginChallenge, input);
  const first = f.owner.action(api.actions.ai.translateHadith, { ...input, challengeId: firstChallenge.challengeId, proof: { kind: "unavailable" } });
  await began;
  try {
    await expect(f.owner.action(api.actions.ai.translateHadith, { ...input, challengeId: secondChallenge.challengeId, proof: { kind: "unavailable" } })).rejects.toThrow("AI_GENERATION_BUSY");
  } finally { release(); }
  await first;
  expect(await f.owner.action(api.actions.ai.translateHadith, input)).toMatchObject({ cached: true });
  expect(provider).toHaveBeenCalledTimes(1);
  expect(await f.t.run(ctx => ctx.db.query("aiUsageEvents").collect())).toHaveLength(1);
});

test.each([
  ["AI_MONTHLY_BUDGET_USD", "0"],
  ["AI_MONTHLY_BUDGET_USD", "0.01"],
  ["AI_MONTHLY_BUDGET_USD", "NaN"],
  ["AI_MONTHLY_BUDGET_USD", "1001"],
  ["AI_MONTHLY_ATTEMPT_LIMIT", "0"],
  ["AI_MONTHLY_ATTEMPT_LIMIT", "1.5"],
  ["AI_MONTHLY_ATTEMPT_LIMIT", "0x10"],
  ["AI_FREE_MONTHLY_BUDGET_USD", "-1"],
  ["AI_FREE_MONTHLY_BUDGET_USD", "invalid"],
])("%s=%s blocks new spend before reserving the first attempt", async (key, value) => {
  const f = await fixture();
  vi.stubEnv(key, value);
  expect(await f.admit()).toMatchObject({ kind: "rejected", code: "AI_SERVICE_LIMIT" });
  expect(await f.t.run(ctx => ctx.db.query("aiSpendReservations").take(1))).toEqual([]);
  expect(await f.t.run(ctx => ctx.db.query("aiSpendBudgets").take(1))).toEqual([]);
  await f.t.run(ctx => ctx.db.patch(f.userId, { subscriptionTier: "pro", entitlementExpiresAt: Date.now() + WINDOW_MS }));
  expect((await f.admit()).kind).toBe(key === "AI_FREE_MONTHLY_BUDGET_USD" ? "claimed" : "rejected");
});

test.each([
  {},
  { promptTokenCount: 100 },
  { promptTokenCount: 100, candidatesTokenCount: -1 },
  { promptTokenCount: 100, candidatesTokenCount: 10, thoughtsTokenCount: 0.5 },
])("unusable token receipt %j retains spend and permits cache reuse", async usageMetadata => {
  const f = await fixture();
  vi.stubEnv("GEMINI_API_KEY", "fixture-not-real");
  vi.stubEnv("AI_MONTHLY_BUDGET_USD", "0.02");
  provider.mockResolvedValue({ candidates: [{ finishReason: "STOP" }], text: JSON.stringify({ ...output, glossaryNotes: [], usedReferenceIds: [] }), usageMetadata });
  const translate = (index: number) => f.t.action(internal.actions.ai.generateServiceTranslation,
    { hadithId: f.hadithIds[index], language: "ru" });
  expect(await translate(0)).toMatchObject({ content: output.translation, cached: false });
  expect(await translate(0)).toMatchObject({ cached: true });
  await expect(translate(1)).rejects.toThrow("AI_SERVICE_LIMIT");
  expect(provider).toHaveBeenCalledTimes(1);
  expect(await f.t.run(ctx => ctx.db.query("aiCostEvents").unique())).toMatchObject({ tokenUsageKnown: false });
  expect(await f.t.run(ctx => ctx.db.query("aiSpendBudgets").unique()))
    .toMatchObject({ committedMicroUsd: 20_000, freeCommittedMicroUsd: 20_000 });
});

test("missing provider configuration releases the reservation for a retry after recovery", async () => {
  const f = await fixture();
  vi.stubEnv("AI_MONTHLY_BUDGET_USD", "0.02");
  vi.stubEnv("GEMINI_API_KEY", undefined);
  const translate = () => f.t.action(internal.actions.ai.generateServiceTranslation, { hadithId: f.hadithIds[0], language: "ru" });
  await expect(translate()).rejects.toThrow("AI_GENERATION_RETRY");
  expect(provider).not.toHaveBeenCalled();
  expect(await f.t.run(ctx => ctx.db.query("aiSpendBudgets").unique()))
    .toMatchObject({ committedMicroUsd: 0, freeCommittedMicroUsd: 0 });
  vi.stubEnv("GEMINI_API_KEY", "fixture-not-real");
  provider.mockResolvedValue({ candidates: [{ finishReason: "STOP" }], text: JSON.stringify({ ...output, glossaryNotes: [], usedReferenceIds: [] }) });
  expect(await translate()).toMatchObject({ content: output.translation, cached: false });
  expect(provider).toHaveBeenCalledTimes(1);
});

test("cost reservation settles known tokens but keeps unknown failure spend", async () => {
  const f = await fixture(); vi.stubEnv("AI_MONTHLY_BUDGET_USD", "0.04");
  const known = await f.admit(); if (known.kind !== "claimed") throw new Error("No claim");
  await f.t.mutation(internal.quotas.finish, { jobId: known.jobId, attempt: known.attempt, telemetry });
  expect(await f.t.run(ctx => ctx.db.query("aiSpendBudgets").unique())).toMatchObject({ committedMicroUsd: 400 });
  const unknown = await f.admit(1); if (unknown.kind !== "claimed") throw new Error("No claim");
  await f.t.mutation(internal.quotas.finish, { jobId: unknown.jobId, attempt: unknown.attempt,
    telemetry: { inputTokens: 0, outputTokens: 0, thinkingTokens: 0, durationMs: 100, tokenUsageKnown: false } });
  expect(await f.t.run(ctx => ctx.db.query("aiSpendBudgets").unique())).toMatchObject({ committedMicroUsd: 20_400 });
  expect(await f.admit(2)).toMatchObject({ kind: "rejected", code: "AI_SERVICE_LIMIT" });
  expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ used: 0, remaining: 5 });
});

test("development App Attest environment stays separate from unavailable-proof admission", async () => {
  const { isNamedDevelopmentDeployment } = await import("./generationIntegrity");
  vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.convex.cloud");
  vi.stubEnv("AI_ALLOW_UNATTESTED_DEV", "false");
  expect(isNamedDevelopmentDeployment()).toBe(true);
  expect(allowUnattestedDevelopment()).toBe(false);
  vi.stubEnv("AI_ALLOW_UNATTESTED_DEV", "true");
  expect(allowUnattestedDevelopment()).toBe(true);
  vi.stubEnv("CONVEX_CLOUD_URL", "https://giddy-ox-648.eu-west-1.convex.cloud");
  expect(isNamedDevelopmentDeployment()).toBe(false);
  expect(allowUnattestedDevelopment()).toBe(false);
});

describe("Q2 free spend isolation", () => {
  test("budget-rejected free requests consume no shared provider capacity", async () => {
    const f = await fixture();
    vi.stubEnv("AI_FREE_MONTHLY_BUDGET_USD", "0");
    await f.t.run(async ctx => {
      await ctx.db.insert("aiRateLimits", { key: "generation:daily", startedAt: Math.floor(Date.now() / 86400000) * 86400000, count: 499 });
      await ctx.db.insert("aiRateLimits", { key: "generation:global", startedAt: Date.now(), count: 59 });
    });
    expect(await f.admit(0)).toMatchObject({ kind: "rejected", code: "AI_SERVICE_LIMIT" });
    expect(await f.t.run(ctx => ctx.db.query("aiRateLimits").withIndex("by_key", q => q.eq("key", "generation:daily")).unique())).toMatchObject({ count: 499 });
    expect(await f.t.run(ctx => ctx.db.query("aiRateLimits").withIndex("by_key", q => q.eq("key", "generation:global")).unique())).toMatchObject({ count: 59 });
    await f.t.run(ctx => ctx.db.patch(f.userId, { subscriptionTier: "pro", entitlementExpiresAt: Date.now() + WINDOW_MS }));
    expect(await f.admit(1)).toMatchObject({ kind: "claimed" });
  });

  test("free/service reservation ceiling leaves paid headroom and known costs settle only their own pool", async () => {
    const f = await fixture();
    vi.stubEnv("AI_MONTHLY_BUDGET_USD", "0.06");
    vi.stubEnv("AI_FREE_MONTHLY_BUDGET_USD", "0.02");
    const first = await f.admit(0); if (first.kind !== "claimed") throw new Error("No free reservation");
    expect(await f.admit(1)).toMatchObject({ kind: "rejected", code: "AI_SERVICE_LIMIT" });
    await f.t.mutation(internal.quotas.finish, { jobId: first.jobId, attempt: first.attempt, telemetry: { ...telemetry, tokenUsageKnown: false } });
    await f.t.run(ctx => ctx.db.patch(f.userId, { subscriptionTier: "pro", entitlementExpiresAt: Date.now() + WINDOW_MS }));
    const paid = await f.admit(1); if (paid.kind !== "claimed") throw new Error("No paid headroom");
    await f.t.mutation(internal.quotas.finish, { jobId: paid.jobId, attempt: paid.attempt, telemetry, output });
    expect(await f.t.run(ctx => ctx.db.query("aiSpendBudgets").unique())).toMatchObject({ freeCommittedMicroUsd: 20000, committedMicroUsd: 20400 });
    expect(await f.t.mutation(internal.quotas.admit, { hadithId: f.hadithIds[2], language: "ru", signal: "service" })).toMatchObject({ kind: "rejected", code: "AI_SERVICE_LIMIT" });
  });
});

test("reader reuse is exact, free across accounts, and superseded by publisher text", async () => {
  const f = await fixture();
  const hadithInternalIds = ["sunnah_now:bukhari:1"];
  const defaults = (language: string) => f.t.query(api.translations.getReaderDefaults, { hadithInternalIds, language });
  expect(await defaults("ru")).toEqual([{ hadithInternalId: hadithInternalIds[0], translation: null }]);
  const claim = await f.admit();
  if (claim.kind !== "claimed") throw new Error("Missing generation claim");
  await f.t.mutation(internal.quotas.finish, { jobId: claim.jobId, attempt: claim.attempt, telemetry, output });
  const reader = f.t.withIdentity({ subject: "different-reader", tokenIdentifier: "fixture:different-reader" });
  await reader.mutation(api.users.ensureCurrentUser, {});
  const cached = await reader.action(api.actions.ai.translateHadith, { hadithInternalId: hadithInternalIds[0], targetLanguage: "ru" });
  expect(cached).toMatchObject({ cached: true, translation: output.translation, source: "gemini_ai" });
  expect(await reader.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ used: 0, remaining: 5 });
  expect(await defaults("kk")).toEqual([{ hadithInternalId: hadithInternalIds[0], translation: null }]);
  await f.t.run(ctx => ctx.db.insert("translations", { hadithId: f.hadithIds[0], language: "ru", content: "Published fixture", source: "official", sourceLabel: "Publisher", isDefault: true, status: "live", groundingUsed: false, createdAt: Date.now(), updatedAt: Date.now() }));
  expect(await defaults("ru")).toMatchObject([{ translation: { content: "Published fixture", source: "official" } }]);
  expect(provider).not.toHaveBeenCalled();
  expect(await f.t.run(ctx => ctx.db.query("aiSpendReservations").take(4))).toHaveLength(1);
});

test("provider outages preserve cache reads and permit one recovery attempt", async () => {
  const f = await fixture();
  const failed = { ...telemetry, tokenUsageKnown: false, failureReason: "provider_error" as const };
  for (let i = 0; i < 3; i++) {
    const job = await f.admit(i);
    if (job.kind !== "claimed") throw new Error("Missing generation claim");
    await f.t.mutation(internal.quotas.finish, { jobId: job.jobId, attempt: job.attempt, telemetry: failed });
  }
  expect(await f.admit(3)).toMatchObject({ kind: "rejected", code: "AI_PROVIDER_UNAVAILABLE", retryAt: Date.now() + 60_000 });
  await f.t.run(ctx => ctx.db.insert("translations", { hadithId: f.hadithIds[3], language: "ru", content: "Existing", source: "official", sourceLabel: "Publisher", isDefault: true, status: "live", groundingUsed: false, createdAt: Date.now(), updatedAt: Date.now() }));
  expect(await f.admit(3)).toMatchObject({ kind: "cached" });
  expect(await f.t.run(ctx => ctx.db.query("aiSpendReservations").take(4))).toHaveLength(3);
  vi.setSystemTime(Date.now() + 60_000);
  const recovery = await Promise.all([f.admit(4), f.admit(5)]);
  expect(recovery.filter(result => result.kind === "claimed")).toHaveLength(1);
  expect(recovery).toContainEqual({ kind: "rejected", code: "AI_PROVIDER_UNAVAILABLE", retryAt: Date.now() + LEASE_MS });
  const job = recovery.find(result => result.kind === "claimed");
  if (!job) throw new Error("Missing recovery claim");
  await f.t.mutation(internal.quotas.finish, { jobId: job.jobId, attempt: job.attempt, telemetry, output });
  expect(await f.admit(6)).toMatchObject({ kind: "claimed" });
});

test("unreviewed legacy generation stays closed before spend while published reads still work", async () => {
  const f = await fixture();
  vi.stubEnv("AI_LEGACY_TRANSLATION_LOCALES", "es-419");
  const input = { hadithInternalId: "sunnah_now:bukhari:1", targetLanguage: "ru" };
  await expect(f.owner.mutation(api.generationIntegrity.beginChallenge, input)).rejects.toThrow("AI_SERVICE_UNAVAILABLE");
  expect(await f.t.run(ctx => ctx.db.query("generationChallenges").take(1))).toEqual([]);
  await expect(f.owner.action(api.actions.ai.translateHadith, input)).rejects.toThrow("AI_SERVICE_UNAVAILABLE");
  await f.t.run(ctx => ctx.db.insert("translations", {
    hadithId: f.hadithIds[0], language: "ru", content: "Издание", source: "official",
    sourceLabel: "Publisher", isDefault: true, status: "live", groundingUsed: false, createdAt: Date.now(), updatedAt: Date.now(),
  }));
  expect(await f.owner.action(api.actions.ai.translateHadith, input)).toMatchObject({ cached: true, translation: "Издание" });
  expect(provider).not.toHaveBeenCalled();
  expect(await f.t.run(ctx => ctx.db.query("aiSpendReservations").take(1))).toEqual([]);
});
