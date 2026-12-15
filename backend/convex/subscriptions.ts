import { internalMutation, internalQuery, query } from "./_generated/server";
import type { MutationCtx } from "./_generated/server";
import type { Doc } from "./_generated/dataModel";
import { internal } from "./_generated/api";
import { admitRate } from "./quotas";
import { v } from "convex/values";
import { requireIdentity } from "./lib/identity";
import { purchaseAccess, subscriptionAccess } from "./lib/revenueCat";

export const expireAccess = internalMutation({
  args: { userId: v.id("users"), deadline: v.number() },
  handler: async (ctx, { userId, deadline }) => {
    const user = await ctx.db.get(userId);
    const now = Date.now();
    if (!user || user.entitlementExpiresAt !== deadline || now < deadline || subscriptionAccess(user, now)) return;
    await ctx.db.patch(userId, {
      subscriptionTier: "free", subscriptionExpiryJob: undefined, entitlementExpiresAt: undefined,
      entitlementUpdatedAt: now, updatedAt: now,
    });
  },
});

export async function scheduleExpiry(ctx: MutationCtx, user: Doc<"users">, deadline?: number) {
  if (user.subscriptionExpiryJob) {
    const existing = await ctx.db.system.get(user.subscriptionExpiryJob);
    if (existing?.state.kind === "pending") {
      if (deadline !== undefined && deadline === user.entitlementExpiresAt) return user.subscriptionExpiryJob;
      await ctx.scheduler.cancel(user.subscriptionExpiryJob);
    }
  }
  if (deadline === undefined) return undefined;
  return ctx.scheduler.runAt(deadline, internal.subscriptions.expireAccess, { userId: user._id, deadline });
}

export const beginRefresh = internalMutation({
  args: { clerkId: v.string(), targetUserId: v.optional(v.id("users")),
    targetId: v.optional(v.id("subscriptionWebhookTargets")), deny: v.boolean(), ownershipConflict: v.boolean(), userInitiated: v.optional(v.boolean()) },
  handler: async (ctx, args) => {
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", args.clerkId)).unique();
    if (!user || (args.targetUserId && args.targetUserId !== user._id)) return null;
    if (args.targetId && (await ctx.db.get(args.targetId))?.userId !== user._id) return null;
    if (args.userInitiated && await admitRate(ctx, `subscription:${user._id}`, 5, user._id)) throw new Error("SUBSCRIPTION_RATE_LIMITED");
    const revision = (user.subscriptionRefreshRevision ?? 0) + 1;
    await ctx.db.patch(user._id, { subscriptionRefreshRevision: revision,
      ...(args.deny ? { subscriptionExpiryJob: await scheduleExpiry(ctx, user), subscriptionTier: "free" as const, subscriptionPurchases: [], entitlementExpiresAt: undefined } : {}),
      ...(args.ownershipConflict ? { subscriptionOwnershipConflict: true } : {}) });
    return { userId: user._id, revision };
  },
});
export const applySnapshot = internalMutation({
  args: {
    userId: v.id("users"), revision: v.number(), observedAt: v.number(), purchases: v.array(purchaseAccess),
    ownershipConflict: v.boolean(), targetId: v.optional(v.id("subscriptionWebhookTargets")),
  },
  handler: async (ctx, args) => {
    const user = await ctx.db.get(args.userId);
    if (!user || user.subscriptionRefreshRevision !== args.revision || args.observedAt < Math.max(user.subscriptionSnapshotAt ?? 0, user.revenueCatEventTimestamp ?? 0)) return false;
    if (args.targetId) {
      const target = await ctx.db.get(args.targetId);
      if (target?.userId !== user._id) return false;
      await ctx.db.delete(target._id);
    }
    const ownershipConflict = user.subscriptionOwnershipConflict === true || args.ownershipConflict;
    const access = subscriptionAccess({ subscriptionTier: "free", subscriptionPurchases: args.purchases, subscriptionOwnershipConflict: ownershipConflict }, Date.now());
    await ctx.db.patch(user._id, { subscriptionExpiryJob: await scheduleExpiry(ctx, user, access?.until),
      subscriptionPurchases: args.purchases, subscriptionOwnershipConflict: ownershipConflict,
      subscriptionSnapshotAt: args.observedAt, subscriptionTier: access ? "pro" : "free", entitlementExpiresAt: access?.until,
      entitlementUpdatedAt: Date.now(), updatedAt: Date.now() });
    return { applied: true, pro: access !== null };
  },
});
export const deliveryCompleted = internalQuery({
  args: { eventId: v.string() }, handler: async (ctx, args) =>
    (await ctx.db.query("subscriptionWebhookReceipts").withIndex("by_event", q => q.eq("eventId", args.eventId)).unique())?.state === "completed",
});
export const completeDelivery = internalMutation({
  args: { eventId: v.string() }, handler: async (ctx, args) => {
    const prior = await ctx.db.query("subscriptionWebhookReceipts").withIndex("by_event", q => q.eq("eventId", args.eventId)).unique();
    if (prior) {
      await ctx.db.patch(prior._id, { state: "completed" });
      for (const target of await ctx.db.query("subscriptionWebhookTargets").withIndex("by_receipt", q => q.eq("receiptId", prior._id)).collect()) await ctx.db.delete(target._id);
    }
  },
});

export const deliveryArgs = {
  eventId: v.string(), eventAt: v.optional(v.number()), accountIds: v.array(v.string()), deny: v.boolean(), transferDestinations: v.array(v.string()),
};
export const enqueueDelivery = internalMutation({
  args: deliveryArgs, handler: async (ctx, args) => {
    const prior = await ctx.db.query("subscriptionWebhookReceipts").withIndex("by_event", q => q.eq("eventId", args.eventId)).unique();
    if (prior && prior.state !== "failed") return;
    const receiptId = prior?._id ?? await ctx.db.insert("subscriptionWebhookReceipts", { eventId: args.eventId, createdAt: Date.now(), queuedAt: Date.now(), state: "queued" });
    if (prior) await ctx.db.patch(prior._id, { state: "queued", queuedAt: Date.now() });
    else for (const clerkId of args.accountIds) {
      const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", clerkId)).unique();
      if (!user) continue;
      const conflict = args.transferDestinations.includes(clerkId);
      const suspend = conflict || (args.deny && (args.eventAt === undefined || args.eventAt >= (user.subscriptionSnapshotAt ?? 0)));
      if (suspend || (args.eventAt ?? 0) > (user.revenueCatEventTimestamp ?? 0)) {
        await ctx.db.patch(user._id, {
          revenueCatEventTimestamp: Math.max(args.eventAt ?? 0, user.revenueCatEventTimestamp ?? 0),
          ...(suspend ? {
            subscriptionExpiryJob: await scheduleExpiry(ctx, user),
            subscriptionRefreshRevision: (user.subscriptionRefreshRevision ?? 0) + 1,
            subscriptionTier: "free" as const, subscriptionPurchases: [], entitlementExpiresAt: undefined,
          } : {}),
          ...(conflict ? { subscriptionOwnershipConflict: true } : {}),
        });
      }
      await ctx.db.insert("subscriptionWebhookTargets", { receiptId, userId: user._id, deny: false, ownershipConflict: false });
    }
    await ctx.scheduler.runAfter(0, internal.actions.subscriptions.processDelivery, { eventId: args.eventId, attempt: 0 });
  },
});
export const deliveryTargets = internalQuery({
  args: { eventId: v.string() }, handler: async (ctx, args) => {
    const receipt = await ctx.db.query("subscriptionWebhookReceipts").withIndex("by_event", q => q.eq("eventId", args.eventId)).unique();
    if (!receipt || receipt.state === "completed") return [];
    const targets = await ctx.db.query("subscriptionWebhookTargets").withIndex("by_receipt", q => q.eq("receiptId", receipt._id)).collect();
    const result = [];
    for (const target of targets) {
      const user = await ctx.db.get(target.userId);
      if (user) result.push({
        targetId: target._id, targetUserId: user._id, clerkId: user.clerkId,
        deny: target.deny && receipt.createdAt >= (user.subscriptionSnapshotAt ?? 0),
        ownershipConflict: target.ownershipConflict,
      });
    }
    return result;
  },
});
export const recoverDeliveries = internalMutation({
  args: {}, handler: async ctx => {
    const failed = await ctx.db.query("subscriptionWebhookReceipts").withIndex("by_queue", q => q.eq("state", "failed")).take(20);
    const overdue = await ctx.db.query("subscriptionWebhookReceipts").withIndex("by_queue", q =>
      q.eq("state", "queued").lt("queuedAt", Date.now() - 3600000)).take(20);
    const oldest = [...failed, ...overdue].sort((a, b) => (a.queuedAt ?? 0) - (b.queuedAt ?? 0));
    for (const row of oldest.slice(0, 20)) {
      await ctx.db.patch(row._id, { state: "queued", queuedAt: Date.now() });
      await ctx.scheduler.runAfter(0, internal.actions.subscriptions.processDelivery, { eventId: row.eventId, attempt: 0 });
    }
  },
});
export const failDelivery = internalMutation({
  args: { eventId: v.string() }, handler: async (ctx, args) => {
    const row = await ctx.db.query("subscriptionWebhookReceipts").withIndex("by_event", q => q.eq("eventId", args.eventId)).unique();
    if (row && row.state !== "completed") await ctx.db.patch(row._id, { state: "failed" });
  },
});
export const pruneReceipts = internalMutation({
  args: {}, handler: async ctx => {
    const rows = await ctx.db.query("subscriptionWebhookReceipts").withIndex("by_time", q => q.lt("createdAt", Date.now() - 90 * 86400000)).take(100);
    for (const row of rows) {
      for (const target of await ctx.db.query("subscriptionWebhookTargets").withIndex("by_receipt", q => q.eq("receiptId", row._id)).collect()) await ctx.db.delete(target._id);
      await ctx.db.delete(row._id);
    }
    if (rows.length === 100) await ctx.scheduler.runAfter(0, internal.subscriptions.pruneReceipts, {});
  },
});

export const getStatus = query({
  args: {}, handler: async ctx => {
    const { clerkId } = await requireIdentity(ctx);
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", clerkId)).unique();
    if (!user) throw new Error("Unauthenticated");
    const access = subscriptionAccess(user, Date.now());
    return { accountId: clerkId, subscriptionTier: access ? "pro" : "free", entitlementExpiresAt: access?.until ?? null,
      phase: access?.phase ?? (user.subscriptionOwnershipConflict ? "account_conflict" : "free"), store: access?.store ?? null };
  },
});
