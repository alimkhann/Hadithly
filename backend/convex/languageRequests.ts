import { internalMutation, internalQuery, mutation } from "./_generated/server";
import { internal } from "./_generated/api";
import { v } from "convex/values";
import { optionalIdentity } from "./lib/identity";
import { languageRequestCodeStatus } from "./lib/languageRequestCatalog";

const DAY = 86_400_000;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const limits = { daily: 100, monthly: 1000, perLanguageDaily: 20, duplicateDays: 90 };

async function digest(value: string): Promise<string> {
  const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return Array.from(new Uint8Array(bytes), byte => byte.toString(16).padStart(2, "0")).join("");
}

export const request = mutation({
  args: { code: v.string(), requestId: v.string(), onboardingRequestId: v.optional(v.string()) },
  returns: v.union(v.literal("accepted"), v.literal("duplicate"), v.literal("limited"),
    v.literal("disabled"), v.literal("invalid"), v.literal("offered"), v.literal("onboardingComplete")),
  handler: async (ctx, { code, requestId, onboardingRequestId }) => {
    if (process.env.LANGUAGE_REQUESTS_ENABLED !== "1") return "disabled" as const;
    const status = languageRequestCodeStatus(code);
    if (status !== "available") return status;
    if (!UUID.test(requestId) || (onboardingRequestId !== undefined && !UUID.test(onboardingRequestId))) return "invalid" as const;
    const identity = await optionalIdentity(ctx);
    const receipt = await digest(`language-request-v1:${code}:${identity ? `account:${identity.tokenIdentifier}` : `guest:${requestId}`}`);
    const now = Date.now();
    const flowDigest = onboardingRequestId === undefined ? null : await digest(`language-request-onboarding-v1:${onboardingRequestId}`);
    const flow = flowDigest === null ? null : await ctx.db.query("languageRequestOnboardingReceipts")
      .withIndex("by_digest", q => q.eq("digest", flowDigest)).unique();
    if (flow && flow.expiresAt > now) return flow.code === code ? "duplicate" as const : "onboardingComplete" as const;
    const prior = await ctx.db.query("languageRequestReceipts").withIndex("by_code_digest", q => q.eq("code", code).eq("digest", receipt)).unique();
    const alreadyRequested = prior !== null && prior.expiresAt > now;
    if (alreadyRequested && flowDigest === null) return "duplicate" as const;
    const budget = await ctx.db.query("languageRequestBudget").withIndex("by_key", q => q.eq("key", "global")).unique();
    const day = new Date(now).toISOString().slice(0, 10), month = day.slice(0, 7);
    const daily = budget?.day === day ? budget.daily : 0, monthly = budget?.month === month ? budget.monthly : 0;
    const onboardingDaily = budget?.day === day ? budget.onboardingDaily ?? 0 : 0;
    const onboardingMonthly = budget?.month === month ? budget.onboardingMonthly ?? 0 : 0;
    const claimsFlow = flowDigest !== null;
    // A new nonce can claim a previous Settings vote without increasing demand, but
    // it still consumes a bounded claim allowance so duplicates cannot create unlimited receipts.
    if (claimsFlow && (onboardingDaily >= limits.daily || onboardingMonthly >= limits.monthly)) return "limited" as const;
    const demand = alreadyRequested ? null : await ctx.db.query("languageRequestDemand")
      .withIndex("by_code", q => q.eq("code", code)).unique();
    const languageDaily = demand?.day === day ? demand.daily : 0;
    if (!alreadyRequested && (daily >= limits.daily || monthly >= limits.monthly || languageDaily >= limits.perLanguageDaily)) return "limited" as const;
    const vote = alreadyRequested ? 0 : 1;
    const claim = claimsFlow ? 1 : 0;
    const nextBudget = { key: "global" as const, day, month, daily: daily + vote, monthly: monthly + vote,
      onboardingDaily: onboardingDaily + claim, onboardingMonthly: onboardingMonthly + claim };
    if (budget) await ctx.db.patch(budget._id, nextBudget);
    else await ctx.db.insert("languageRequestBudget", nextBudget);
    const expiresAt = now + limits.duplicateDays * DAY;
    if (flowDigest !== null) {
      if (flow) await ctx.db.patch(flow._id, { code, expiresAt });
      else await ctx.db.insert("languageRequestOnboardingReceipts", { code, digest: flowDigest, expiresAt });
    }
    if (alreadyRequested) return "duplicate" as const;
    const nextDemand = { code, day, daily: languageDaily + 1, requests: (demand?.requests ?? 0) + 1, lastRequestedAt: now };
    if (demand) await ctx.db.patch(demand._id, nextDemand);
    else await ctx.db.insert("languageRequestDemand", nextDemand);
    if (prior) await ctx.db.patch(prior._id, { expiresAt });
    else await ctx.db.insert("languageRequestReceipts", { code, digest: receipt, expiresAt });
    return "accepted" as const;
  },
});

export const top = internalQuery({
  args: { limit: v.optional(v.number()) },
  returns: v.array(v.object({ code: v.string(), requests: v.number() })),
  handler: async (ctx, args) => {
    const limit = Math.min(100, Math.max(1, Math.floor(Number.isFinite(args.limit) ? args.limit! : 50)));
    const rows = await ctx.db.query("languageRequestDemand").withIndex("by_requests").order("desc").take(limit);
    return rows.map(({ code, requests }) => ({ code, requests }));
  },
});

export const retain = internalMutation({
  args: {},
  returns: v.null(),
  handler: async (ctx) => {
    const rows = await ctx.db.query("languageRequestReceipts").withIndex("by_expiry", q => q.lte("expiresAt", Date.now())).take(100);
    for (const row of rows) await ctx.db.delete(row._id);
    const flows = await ctx.db.query("languageRequestOnboardingReceipts").withIndex("by_expiry", q => q.lte("expiresAt", Date.now())).take(100);
    for (const flow of flows) await ctx.db.delete(flow._id);
    if (rows.length === 100 || flows.length === 100) await ctx.scheduler.runAfter(0, internal.languageRequests.retain, {});
    return null;
  },
});
