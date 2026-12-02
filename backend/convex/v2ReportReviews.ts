import { v } from "convex/values";
import type { Doc, Id } from "./_generated/dataModel";
import { internalMutation, type MutationCtx } from "./_generated/server";
import { retryAt } from "./lib/evidenceCasePolicy";
import { REVIEW_LEASE_MS } from "./lib/evidenceReviewPolicy";
import { v2SharedRevisionTarget, type V2SharedRevisionTarget } from "./lib/v2Translation";
import { currentSharedRevision } from "./v2Translations";

const CASE_BATCH = 10;
type Case = Doc<"evidenceCases">;
type Outcome = Extract<Case["state"], { kind: "report_resolved" }>["outcome"];

function closeCase(ctx: MutationCtx, caseId: Id<"evidenceCases">, outcome: Outcome, now: number) {
  return ctx.db.patch("evidenceCases", caseId, {
    state: { kind: "report_resolved", outcome, closedAt: now },
  });
}

function liveReport(ctx: MutationCtx, caseId: Id<"evidenceCases">, now: number) {
  return ctx.db.query("v2TranslationReports").withIndex("by_case_and_expiry", q =>
    q.eq("caseId", caseId).gt("expiresAt", now),
  ).first();
}

export async function deleteV2Report(ctx: MutationCtx, report: Doc<"v2TranslationReports">) {
  await ctx.db.delete("v2TranslationReports", report._id);
  if (!report.caseId || await liveReport(ctx, report.caseId, Date.now())) return;
  const row = await ctx.db.get("evidenceCases", report.caseId);
  if (row?.target.kind === "v2_report") await ctx.db.delete("evidenceCases", row._id);
}

async function eligibleUntil(ctx: MutationCtx, row: Case, target: V2SharedRevisionTarget, now: number) {
  if (row.expiresAt <= now || !await liveReport(ctx, row._id, now)) {
    await ctx.db.delete("evidenceCases", row._id);
    return null;
  }
  const current = await currentSharedRevision(ctx, target);
  if (!current) {
    await closeCase(ctx, row._id, "stale", now);
    return null;
  }
  return Math.min(current.validUntil, row.expiresAt);
}

async function retryCase(ctx: MutationCtx, row: Case, deadline: number, now: number) {
  const dueAt = retryAt(row.attempts, now);
  if (dueAt === null || dueAt >= deadline) await closeCase(ctx, row._id, "held", now);
  else await ctx.db.patch("evidenceCases", row._id, { state: { kind: "report_queued", dueAt } });
}

async function reviewInProgress(ctx: MutationCtx, now: number) {
  const row = await ctx.db.query("evidenceCases").withIndex("by_due", q => q.eq("state.kind", "report_running")).first();
  if (row?.target.kind !== "v2_report" || row.state.kind !== "report_running") return false;
  if (row.state.dueAt > now) return true;
  const deadline = await eligibleUntil(ctx, row, row.target, now);
  if (deadline !== null) await retryCase(ctx, row, deadline, now);
  return false;
}

export async function dispatchV2ReportIntake(ctx: MutationCtx, now: number) {
  const reports = await ctx.db.query("v2TranslationReports").withIndex("by_case_and_expiry", q =>
    q.eq("caseId", undefined).gt("expiresAt", now),
  ).take(CASE_BATCH);
  for (const { _id, collectionSlug, contentVersion, canonicalId, locale, originalRevision, revisionId, expiresAt } of reports) {
    const target = { kind: "v2_report" as const, collectionSlug, contentVersion, canonicalId, locale, originalRevision, revisionId };
    const existing = await ctx.db.query("evidenceCases").withIndex("by_report_binding", q =>
      q.eq("target.revisionId", revisionId).eq("target.contentVersion", contentVersion)
        .eq("target.collectionSlug", collectionSlug).eq("target.canonicalId", canonicalId)
        .eq("target.locale", locale).eq("target.originalRevision", originalRevision),
    ).unique();
    if (existing && existing.expiresAt > now) {
      await ctx.db.patch("v2TranslationReports", _id, { caseId: existing._id });
      continue;
    }
    if (existing) await ctx.db.delete("evidenceCases", existing._id);
    const current = await currentSharedRevision(ctx, target);
    const caseId = await ctx.db.insert("evidenceCases", {
      kind: "report", target, reason: "report", receipt: crypto.randomUUID(), attempts: 0,
      createdAt: now, expiresAt,
      state: current ? { kind: "report_queued", dueAt: now } : { kind: "report_resolved", outcome: "stale", closedAt: now },
    });
    await ctx.db.patch("v2TranslationReports", _id, { caseId });
  }
  await reviewInProgress(ctx, now);
}

export const claimNext = internalMutation({
  args: {},
  returns: v.union(v.null(), v.object({
    caseId: v.id("evidenceCases"), target: v2SharedRevisionTarget, token: v.string(), deadline: v.number(),
  })),
  handler: async ctx => {
    const now = Date.now();
    if (await reviewInProgress(ctx, now)) return null;
    const due = await ctx.db.query("evidenceCases").withIndex("by_due", q =>
      q.eq("state.kind", "report_queued").lte("state.dueAt", now),
    ).take(CASE_BATCH);
    for (const row of due) {
      if (row.target.kind !== "v2_report") continue;
      const { kind, ...target } = row.target;
      const eligible = await eligibleUntil(ctx, row, target, now);
      if (eligible === null) continue;
      const deadline = Math.min(now + REVIEW_LEASE_MS, eligible);
      const token = crypto.randomUUID();
      await ctx.db.patch("evidenceCases", row._id, {
        attempts: row.attempts + 1, state: { kind: "report_running", dueAt: deadline, token },
      });
      return { caseId: row._id, target, token, deadline };
    }
    return null;
  },
});

export const complete = internalMutation({
  args: {
    caseId: v.id("evidenceCases"), token: v.string(),
    result: v.union(v.literal("no_issue"), v.literal("hold"), v.literal("retry")),
  },
  returns: v.boolean(),
  handler: async (ctx, { caseId, token, result }) => {
    const now = Date.now();
    const row = await ctx.db.get("evidenceCases", caseId);
    if (row?.target.kind !== "v2_report" || row.state.kind !== "report_running" ||
      row.state.token !== token || row.state.dueAt <= now) return false;
    const deadline = await eligibleUntil(ctx, row, row.target, now);
    if (deadline === null) return false;
    if (result === "retry") await retryCase(ctx, row, deadline, now);
    else await closeCase(ctx, caseId, result === "no_issue" ? "dismissed" : "held", now);
    return true;
  },
});
