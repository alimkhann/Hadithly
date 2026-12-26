import { v } from "convex/values";
import { internalMutation } from "./_generated/server";
import type { MutationCtx } from "./_generated/server";
import { feedbackAttachment, generalFeedbackFields, limits, mediaBytes, reservationResult } from "./lib/feedbackPolicy";
import { LOCAL_MEDIA_STORAGE_TYPE, objectKey, uuid, sha256, normalizeGeneralFeedback } from "./lib/feedbackProtocol";
import { storageHashMatches } from "./evidence";

const reportFields = { reportId: v.string(), attemptId: v.string(), fingerprint: v.string() };
const report = (ctx: MutationCtx, id: string) => ctx.db.query("feedbackReports").withIndex("by_report", q => q.eq("reportId", id)).unique();
const accountDeleting = async (ctx: MutationCtx, digest: string | undefined) => digest !== undefined &&
  await ctx.db.query("accountDeletionMarkers").withIndex("by_subject", q => q.eq("subjectDigest", digest)).unique() !== null;
const sameAttempt = (o: Awaited<ReturnType<typeof report>>, args: { attemptId: string; fingerprint: string }) =>
  o !== null && o.attemptId === args.attemptId && o.fingerprint === args.fingerprint;

async function clearLocalAttempt(ctx: MutationCtx, reportId: string, attemptId: string) {
  const media = await ctx.db.query("feedbackLocalMedia").withIndex("by_report_attempt", q => q.eq("reportId", reportId).eq("attemptId", attemptId)).take(5);
  for (const item of media) { await ctx.storage.delete(item.storageId); await ctx.db.delete(item._id); }
}

export const reserve = internalMutation({
  args: { ...generalFeedbackFields, ownerDigest: v.string(), accountSubjectDigest: v.optional(v.string()), guest: v.boolean(), requestId: v.string(), reportId: v.string(), attemptId: v.string(), fingerprint: v.string(),
    platform: v.union(v.literal("ios"), v.literal("android")), appVersion: v.string(), text: v.string(), attachments: v.array(feedbackAttachment),
    transport: v.union(v.literal("local"), v.literal("r2")) },
  returns: reservationResult,
  handler: async (ctx, a) => {
    if (!sha256.test(a.ownerDigest) || !sha256.test(a.fingerprint) || !uuid.test(a.requestId) ||
      !uuid.test(a.reportId) || !uuid.test(a.attemptId)) return { status: "conflict" as const };
    if (a.guest !== (a.accountSubjectDigest === undefined) ||
      a.accountSubjectDigest !== undefined && !sha256.test(a.accountSubjectDigest) ||
      await accountDeleting(ctx, a.accountSubjectDigest)) return { status: "denied" as const };
    if (a.kind === "general") {
      try {
        const normalized = normalizeGeneralFeedback(a.subject, a.text);
        if (a.attachments.length || normalized.subject !== a.subject || normalized.text !== a.text) return { status: "conflict" as const };
      } catch { return { status: "conflict" as const }; }
    } else if (a.subject !== undefined) return { status: "conflict" as const };
    const now = Date.now(), day = new Date(now).toISOString().slice(0, 10);
    const old = await ctx.db.query("feedbackReports").withIndex("by_owner_request", q => q.eq("ownerDigest", a.ownerDigest).eq("requestId", a.requestId)).unique();
    if (old) {
      if (old.fingerprint !== a.fingerprint || old.transport !== a.transport) return { status: "conflict" as const };
      if (old.state === "accepted") return { status: "accepted" as const, reportId: old.reportId };
      if (old.expiresAt <= now || old.state === "pending" && old.leaseUntil > now || old.attempts >= limits.attempts)
        return { status: "conflict" as const };
    }
    const rate = await ctx.db.query("feedbackRates").withIndex("by_owner_day", q => q.eq("ownerDigest", a.ownerDigest).eq("day", day)).unique();
    const budget = await ctx.db.query("feedbackBudgets").withIndex("by_day", q => q.eq("day", day)).unique();
    const reportCount = old ? 0 : 1, bytes = mediaBytes(a.attachments);
    if ((rate?.count ?? 0) + reportCount > (a.guest ? limits.guestReports : limits.accountReports) ||
      (budget?.total ?? 0) + reportCount > limits.totalReports ||
      (budget?.guests ?? 0) + (a.guest ? reportCount : 0) > limits.guestTotal ||
      (budget?.totalBytes ?? 0) + bytes > limits.globalBytes ||
      (budget?.guestBytes ?? 0) + (a.guest ? bytes : 0) > limits.guestBytes) return { status: "limited" as const };
    const dailyExpiry = now + 2 * 24 * 60 * 60_000;
    if (rate) await ctx.db.patch(rate._id, { count: rate.count + reportCount });
    else await ctx.db.insert("feedbackRates", { ownerDigest: a.ownerDigest, day, count: reportCount, expiresAt: dailyExpiry });
    const updates = { total: (budget?.total ?? 0) + reportCount, guests: (budget?.guests ?? 0) + (a.guest ? reportCount : 0),
      totalBytes: (budget?.totalBytes ?? 0) + bytes, guestBytes: (budget?.guestBytes ?? 0) + (a.guest ? bytes : 0) };
    if (budget) await ctx.db.patch(budget._id, updates);
    else await ctx.db.insert("feedbackBudgets", { day, ...updates, expiresAt: dailyExpiry });
    if (old) {
      if (old.transport === "local") await clearLocalAttempt(ctx, old.reportId, old.attemptId);
      await ctx.db.patch(old._id, { state: "pending", attemptId: a.attemptId, attempts: old.attempts + 1, leaseUntil: now + limits.lease });
      return { status: "reserved" as const, reportId: old.reportId, attemptId: a.attemptId };
    }
    const { guest: _guest, ...fields } = a;
    await ctx.db.insert("feedbackReports", { ...fields, consent: true, state: "pending", attempts: 1,
      leaseUntil: now + limits.lease, expiresAt: now + limits.pendingLifetime });
    return { status: "reserved" as const, reportId: a.reportId, attemptId: a.attemptId };
  },
});

export const recordLocalMedia = internalMutation({
  args: { ...reportFields, index: v.number(), storageId: v.id("_storage") }, returns: v.boolean(),
  handler: async (ctx, a) => {
    const r = await report(ctx, a.reportId);
    if (!r || !sameAttempt(r, a) || r.state !== "pending" || r.transport !== "local" || r.leaseUntil <= Date.now() || await accountDeleting(ctx, r.accountSubjectDigest) ||
      !Number.isInteger(a.index) || a.index < 0 || a.index >= r.attachments.length) return false;
    const expected = r.attachments[a.index];
    const file = await ctx.db.system.get("_storage", a.storageId);
    if (!file || file.contentType !== undefined && file.contentType !== LOCAL_MEDIA_STORAGE_TYPE || file.size !== expected.byteSize ||
      !storageHashMatches(file.sha256, expected.sha256)) return false;
    const existing = await ctx.db.query("feedbackLocalMedia").withIndex("by_report_attempt", q => q.eq("reportId", a.reportId).eq("attemptId", a.attemptId)).take(5);
    if (existing.some(x => x.index === a.index || x.storageId === a.storageId)) return false;
    await ctx.db.insert("feedbackLocalMedia", { reportId: a.reportId, attemptId: a.attemptId, index: a.index, storageId: a.storageId });
    return true;
  },
});

export const commit = internalMutation({
  args: { ...reportFields, objects: v.array(v.object({ key: v.string(), sha256: v.string(), byteSize: v.number() })) },
  returns: v.boolean(),
  handler: async (ctx, a) => {
    const r = await report(ctx, a.reportId);
    if (!r || !sameAttempt(r, a)) return false;
    if (r.state === "accepted") return true;
    if (r.state !== "pending" || r.leaseUntil <= Date.now() || await accountDeleting(ctx, r.accountSubjectDigest)) return false;
    if (r.transport === "r2") {
      if (a.objects.length !== r.attachments.length || a.objects.some((x, i) => x.key !== objectKey(r.reportId, r.attemptId, i) ||
        x.sha256 !== r.attachments[i].sha256 || x.byteSize !== r.attachments[i].byteSize)) return false;
    } else {
      if (a.objects.length) return false;
      const refs = await ctx.db.query("feedbackLocalMedia").withIndex("by_report_attempt", q => q.eq("reportId", a.reportId).eq("attemptId", a.attemptId)).take(5);
      if (refs.length !== r.attachments.length || refs.some(x => x.index < 0 || x.index >= r.attachments.length)) return false;
    }
    await ctx.db.patch(r._id, { state: "accepted", expiresAt: Date.now() + limits.retention, leaseUntil: 0 });
    return true;
  },
});

export const abandon = internalMutation({
  args: reportFields, returns: v.boolean(),
  handler: async (ctx, a) => {
    const r = await report(ctx, a.reportId);
    if (!r || !sameAttempt(r, a) || r.state !== "pending") return false;
    if (r.transport === "local") await clearLocalAttempt(ctx, r.reportId, r.attemptId);
    await ctx.db.patch(r._id, { state: "failed", leaseUntil: 0 });
    return true;
  },
});

export const retain = internalMutation({
  args: {}, returns: v.null(),
  handler: async ctx => {
    const now = Date.now();
    const reports = await ctx.db.query("feedbackReports").withIndex("by_expiry", q => q.lte("expiresAt", now)).take(30);
    for (const r of reports) {
      if (r.transport === "local") await clearLocalAttempt(ctx, r.reportId, r.attemptId);
      await ctx.db.delete(r._id);
    }
    for (const row of await ctx.db.query("feedbackRates").withIndex("by_expiry", q => q.lte("expiresAt", now)).take(50)) await ctx.db.delete(row._id);
    for (const row of await ctx.db.query("feedbackBudgets").withIndex("by_expiry", q => q.lte("expiresAt", now)).take(10)) await ctx.db.delete(row._id);
    return null;
  },
});
