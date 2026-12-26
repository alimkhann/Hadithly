/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";
import { parseRevenueCatEvent, parseRevenueCatSnapshot, revenueCatPolicy, subscriptionAccess } from "./lib/revenueCat";

const modules = import.meta.glob("./**/*.ts");
const monthly = "com.hadithly.app.pro.monthly";
const play = "hadithly_pro_annual:annual";
const now = 1800000000000;
const provider = vi.fn();
function subscription(overrides: Record<string, unknown> = {}) {
  return { store: "app_store", ownership_type: "PURCHASED", is_sandbox: false, refunded_at: null,
    expires_date: new Date(now + 1000).toISOString(), grace_period_expires_date: null,
    billing_issues_detected_at: null, unsubscribe_detected_at: null, ...overrides };
}
function snapshot(rows: Record<string, unknown> = { [monthly]: subscription() }, original = "user_owner") {
  return { request_date_ms: now, subscriber: { original_app_user_id: original, entitlements: { pro: { product_identifier: monthly } }, subscriptions: rows } };
}
function event(type = "INITIAL_PURCHASE", id = "event-one", overrides: Record<string, unknown> = {}) {
  return { event: { id, app_id: "app_fixture", environment: "PRODUCTION", app_user_id: "user_owner", type, ...overrides } };
}
async function fixture() {
  const t = convexTest(schema, modules), owner = t.withIdentity({ subject: "user_owner" });
  const userId = await owner.mutation(api.users.ensureCurrentUser, {});
  return { t, owner, userId };
}
async function drain(t: ReturnType<typeof convexTest>, retries = 0) {
  for (const delay of [0, 60000, 300000, 900000].slice(0, retries + 1)) {
    vi.advanceTimersByTime(delay);
    await t.finishInProgressScheduledFunctions();
  }
}
beforeEach(() => {
  vi.useFakeTimers(); vi.setSystemTime(now);
  vi.stubEnv("REVENUECAT_ENVIRONMENT", "PRODUCTION");
  vi.stubEnv("REVENUECAT_APP_IDS", "app_fixture");
  vi.stubEnv("REVENUECAT_PLAY_PRODUCTS", play);
  vi.stubEnv("REVENUECAT_REST_API_KEY", "fixture-read-key");
  vi.stubEnv("REVENUECAT_WEBHOOK_SECRET", "fixture-webhook");
  provider.mockReset().mockImplementation(async () => Response.json(snapshot()));
  vi.stubGlobal("fetch", provider);
});
afterEach(() => { vi.useRealTimers(); vi.unstubAllEnvs(); vi.unstubAllGlobals(); });

describe("Q2 authoritative access", () => {
  test.each([
    ["paid", subscription(), true, "paid"],
    ["cancelled", subscription({ unsubscribe_detected_at: new Date(now).toISOString() }), true, "cancelled"],
    ["grace", subscription({ expires_date: new Date(now - 1).toISOString(), grace_period_expires_date: new Date(now + 1000).toISOString(), billing_issues_detected_at: new Date(now).toISOString() }), true, "grace"],
    ["account hold", subscription({ expires_date: new Date(now).toISOString(), billing_issues_detected_at: new Date(now).toISOString() }), false, undefined],
    ["expired", subscription({ expires_date: new Date(now).toISOString() }), false, undefined],
    ["refund/revocation", subscription({ refunded_at: new Date(now).toISOString() }), false, undefined],
    ["family", subscription({ ownership_type: "FAMILY_SHARED" }), false, undefined],
    ["sandbox", subscription({ is_sandbox: true }), false, undefined],
    ["missing expiry", subscription({ expires_date: null }), false, undefined],
  ])("%s", (_name, row, active, phase) => {
    const result = parseRevenueCatSnapshot(snapshot({ [monthly]: row }), "user_owner", revenueCatPolicy());
    const access = subscriptionAccess({ subscriptionTier: "free", subscriptionPurchases: result.purchases }, now);
    expect(access !== null).toBe(active);
    expect(access?.phase).toBe(phase);
  });
  test("one active Play purchase survives an Apple expiry, with one shared allowance", async () => {
    const f = await fixture();
    provider.mockResolvedValueOnce(Response.json(snapshot({ [monthly]: subscription({ expires_date: new Date(now - 1).toISOString() }), [play]: subscription({ store: "play_store" }) })));
    expect(await f.owner.action(api.actions.subscriptions.refresh, {})).toBe(true);
    expect(await f.owner.query(api.subscriptions.getStatus, {})).toMatchObject({ subscriptionTier: "pro", store: "play_store" });
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 100 });
    vi.setSystemTime(now + 1000);
    expect(await f.owner.query(api.subscriptions.getStatus, {})).toMatchObject({ subscriptionTier: "free" });
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5 });
  });
  test("exact pro/catalog only; product substring, weekly and another account cannot grant", () => {
    const body = snapshot({ "accidental_pro_weekly": subscription() });
    expect(parseRevenueCatSnapshot(body, "user_owner", revenueCatPolicy()).purchases).toEqual([]);
    const noPro = { ...snapshot(), subscriber: { ...snapshot().subscriber, entitlements: { another_pro: { product_identifier: monthly } } } };
    expect(parseRevenueCatSnapshot(noPro, "user_owner", revenueCatPolicy()).purchases).toEqual([]);
    expect(parseRevenueCatSnapshot(snapshot(undefined, "user_other"), "user_owner", revenueCatPolicy())).toMatchObject({ ownershipConflict: true, purchases: [] });
    expect(subscriptionAccess({ subscriptionTier: "pro" }, now)).toBeNull();
  });
  test("modern Play REST product keys are joined to their exact base plan, never a weekly plan", () => {
    const body = snapshot({ hadithly_pro_annual: subscription({ store: "play_store", product_plan_identifier: "annual" }) });
    body.subscriber.entitlements.pro.product_identifier = "hadithly_pro_annual";
    expect(parseRevenueCatSnapshot(body, "user_owner", revenueCatPolicy()).purchases).toMatchObject([{ productId: play }]);
    const weekly = snapshot({ hadithly_pro_annual: subscription({ store: "play_store", product_plan_identifier: "weekly" }) });
    weekly.subscriber.entitlements.pro.product_identifier = "hadithly_pro_annual";
    expect(parseRevenueCatSnapshot(weekly, "user_owner", revenueCatPolicy()).purchases).toEqual([]);
  });
  test("sandbox cannot be configured on production; distinct store IDs are required", () => {
    vi.stubEnv("REVENUECAT_ENVIRONMENT", "SANDBOX"); vi.stubEnv("CONVEX_CLOUD_URL", "https://giddy-ox-648.eu-west-1.convex.cloud");
    expect(revenueCatPolicy).toThrow("SUBSCRIPTIONS_NOT_CONFIGURED");
    vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud"); expect(revenueCatPolicy().environment).toBe("SANDBOX");
    vi.stubEnv("REVENUECAT_PLAY_PRODUCTS", monthly); expect(revenueCatPolicy).toThrow();
  });
  test("older concurrent snapshot cannot overwrite the latest refresh, or recreate deletion", async () => {
    const f = await fixture();
    const first = await f.t.mutation(internal.subscriptions.beginRefresh, { clerkId: "user_owner", deny: false, ownershipConflict: false });
    const second = await f.t.mutation(internal.subscriptions.beginRefresh, { clerkId: "user_owner", deny: false, ownershipConflict: false });
    if (!first || !second) throw new Error("Missing fixture");
    const data = parseRevenueCatSnapshot(snapshot(), "user_owner", revenueCatPolicy());
    expect(await f.t.mutation(internal.subscriptions.applySnapshot, { ...first, ...data })).toBe(false);
    expect(await f.t.mutation(internal.subscriptions.applySnapshot, { ...second, ...data })).toMatchObject({ pro: true });
    await f.owner.mutation(api.users.deleteCurrentUser, { authorization: (await f.owner.mutation(api.users.prepareAccountDeletion, {})).authorization });
    expect(await f.t.mutation(internal.subscriptions.applySnapshot, { ...second, ...data })).toBe(false);
    provider.mockClear(); expect(await f.owner.action(api.actions.subscriptions.refresh, {})).toBe(false);
    expect(provider).not.toHaveBeenCalled();
  });
});

describe("Q2 HTTP to reconciliation to quota", () => {
  async function post(t: ReturnType<typeof convexTest>, body: unknown, authorization = "fixture-webhook") {
    return t.fetch("/webhooks/revenuecat", { method: "POST", headers: { Authorization: authorization, "Content-Type": "application/json" }, body: JSON.stringify(body) });
  }
  test("purchase, cancellation, grace, expiry/refund, renewal and replay use real webhook/action/mutation/query boundaries", async () => {
    const f = await fixture();
    expect((await post(f.t, event(), "wrong")).status).toBe(401);
    expect((await post(f.t, event("TEST"))).status).toBe(200);
    expect((await post(f.t, event("INITIAL_PURCHASE", "sandbox", { environment: "SANDBOX" }))).status).toBe(200);
    expect((await post(f.t, event("INITIAL_PURCHASE", "wrong-app", { app_id: "other" }))).status).toBe(400);
    expect(provider).not.toHaveBeenCalled();
    for (const [index, type, row, limit] of [
      [0, "INITIAL_PURCHASE", subscription(), 100],
      [1, "CANCELLATION", subscription({ unsubscribe_detected_at: new Date(now).toISOString() }), 100],
      [2, "BILLING_ISSUE", subscription({ expires_date: new Date(now - 1).toISOString(), grace_period_expires_date: new Date(now + 1000).toISOString(), billing_issues_detected_at: new Date(now).toISOString() }), 100],
      [3, "EXPIRATION", subscription({ expires_date: new Date(now).toISOString() }), 5],
      [4, "RENEWAL", subscription(), 100],
      [5, "CANCELLATION", subscription({ refunded_at: new Date(now).toISOString() }), 5],
    ] as const) {
      provider.mockResolvedValueOnce(Response.json(snapshot({ [monthly]: row })));
      const body = event(type, `event-${index}`);
      expect((await post(f.t, body)).status).toBe(200);
      await drain(f.t);
      expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit });
      const calls = provider.mock.calls.length;
      expect((await post(f.t, body)).status).toBe(200); await drain(f.t);
      expect(provider.mock.calls.length).toBe(calls);
    }
    expect(await f.t.run(ctx => ctx.db.query("subscriptionWebhookReceipts").collect())).toHaveLength(6);
  });
  test.each([monthly, "com.hadithly.app.pro.annual"])(
    "Dev TestFlight grants only the original account's sandbox receipt for %s",
    async productId => {
      vi.stubEnv("REVENUECAT_ENVIRONMENT", "SANDBOX");
      vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud");
      vi.stubEnv("REVENUECAT_PLAY_PRODUCTS", "");
      const f = await fixture();
      const other = f.t.withIdentity({ subject: "user_other" });
      await other.mutation(api.users.ensureCurrentUser, {});
      function appleSnapshot(isSandbox: boolean) {
        const result = snapshot({ [productId]: subscription({ is_sandbox: isSandbox }) });
        result.subscriber.entitlements.pro.product_identifier = productId;
        return result;
      }
      provider.mockImplementation(async () => Response.json(appleSnapshot(false)));
      expect(await f.owner.action(api.actions.subscriptions.refresh, { expectedAccountId: "user_owner" })).toBe(false);
      expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5 });

      provider.mockClear();
      expect((await post(f.t, event("INITIAL_PURCHASE", "live-event"))).status).toBe(200);
      await drain(f.t);
      expect(provider).not.toHaveBeenCalled();

      provider.mockImplementation(async () => Response.json(appleSnapshot(true)));
      const purchase = event("INITIAL_PURCHASE", "sandbox-purchase", { environment: "SANDBOX" });
      expect((await post(f.t, purchase)).status).toBe(200);
      await drain(f.t);
      expect(await f.owner.query(api.subscriptions.getStatus, {})).toMatchObject({
        accountId: "user_owner", subscriptionTier: "pro", store: "app_store", phase: "paid",
        entitlementExpiresAt: now + 1000,
      });
      expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 100 });

      // The native purchase/restore confirmation calls this same authenticated refresh.
      expect(await f.owner.action(api.actions.subscriptions.refresh, { expectedAccountId: "user_owner" })).toBe(true);
      expect(await other.action(api.actions.subscriptions.refresh, { expectedAccountId: "user_other" })).toBe(false);
      expect(await other.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5 });
      vi.setSystemTime(now + 1000);
      expect(await f.owner.query(api.subscriptions.getStatus, {})).toMatchObject({ subscriptionTier: "free" });
      expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5 });
    },
  );
  test("an old critical event reconciles current access; transient failure retries; ordinary outage preserves finite paid time", async () => {
    const f = await fixture();
    provider.mockImplementation(async () => Response.json(snapshot({ [monthly]: subscription({ expires_date: new Date(now + 3600000).toISOString() }) })));
    expect(await f.owner.action(api.actions.subscriptions.refresh, {})).toBe(true);
    provider.mockRejectedValueOnce(new Error("fixture outage"));
    expect((await post(f.t, event("EXPIRATION", "old-event"))).status).toBe(200);
    await drain(f.t, 1);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 100 });
    provider.mockRejectedValue(new Error("fixture outage"));
    expect((await post(f.t, event("BILLING_ISSUE", "outage"))).status).toBe(200);
    await drain(f.t, 3);
    expect(await f.t.run(ctx => ctx.db.get(f.userId))).toMatchObject({ subscriptionTier: "pro" });
    expect(await f.t.query(internal.subscriptions.deliveryCompleted, { eventId: "outage" })).toBe(false);
    provider.mockImplementation(async () => Response.json({ ...snapshot(), request_date_ms: Date.now(), subscriber: { ...snapshot().subscriber, subscriptions: { [monthly]: subscription({ expires_date: new Date(Date.now() + 1000).toISOString() }) } } }));
    expect((await post(f.t, event("BILLING_ISSUE", "outage"))).status).toBe(200); await drain(f.t);
    expect(await f.t.query(internal.subscriptions.deliveryCompleted, { eventId: "outage" })).toBe(true);
  });
  test("receipt acceptance fences an in-flight refresh and subscriber reads older than a refund", async () => {
    const f = await fixture();
    expect(await f.owner.action(api.actions.subscriptions.refresh, {})).toBe(true);
    const ticket = await f.t.mutation(internal.subscriptions.beginRefresh, {
      clerkId: "user_owner", deny: false, ownershipConflict: false,
    });
    if (!ticket) throw new Error("Missing fixture");
    vi.setSystemTime(now + 10);
    const refund = event("CANCELLATION", "refund", { cancel_reason: "CUSTOMER_SUPPORT", event_timestamp_ms: now + 10 });
    expect((await post(f.t, refund)).status).toBe(200);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5 });
    const old = parseRevenueCatSnapshot(snapshot(), "user_owner", revenueCatPolicy());
    expect(await f.t.mutation(internal.subscriptions.applySnapshot, { ...ticket, ...old })).toBe(false);
    await expect(f.owner.action(api.actions.subscriptions.refresh, {})).rejects.toThrow("SUBSCRIPTION_REFRESH_SUPERSEDED");
    provider.mockImplementation(async () => Response.json({ ...snapshot({}), request_date_ms: Date.now() }));
    await drain(f.t);
    expect(await f.t.query(internal.subscriptions.deliveryCompleted, { eventId: "refund" })).toBe(true);
    expect(await f.owner.query(api.subscriptions.getStatus, {})).toMatchObject({ subscriptionTier: "free" });
  });
  test("delayed expiry and its retries cannot erase a newer renewal during an outage", async () => {
    const f = await fixture();
    provider.mockResolvedValueOnce(Response.json(snapshot({ [monthly]: subscription({
      expires_date: new Date(now + 86400000).toISOString(),
    }) })));
    await f.owner.action(api.actions.subscriptions.refresh, {});
    provider.mockRejectedValue(new Error("outage"));
    await post(f.t, event("EXPIRATION", "delayed", { event_timestamp_ms: now - 1000 }));
    await drain(f.t, 3);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 100 });
  });
  test("an impossible event time cannot block future renewals", async () => {
    const f = await fixture();
    for (const event_timestamp_ms of [-1, now + 86400000, "invalid"]) {
      expect((await post(f.t, event("EXPIRATION", "bad-clock", { event_timestamp_ms }))).status).toBe(400);
    }
    await drain(f.t);
    expect(provider).not.toHaveBeenCalled();
  });
  test("subscriber refresh refuses invalid configuration before sending credentials", async () => {
    const f = await fixture();
    vi.stubEnv("REVENUECAT_APP_IDS", "");
    await expect(f.owner.action(api.actions.subscriptions.refresh, {})).rejects.toThrow("SUBSCRIPTIONS_NOT_CONFIGURED");
    expect(provider).not.toHaveBeenCalled();
  });
  test("a returning subscriber repairs a missing timer without a provider call", async () => {
    const f = await fixture();
    await f.t.run(ctx => ctx.db.patch(f.userId, { subscriptionTier: "pro", entitlementExpiresAt: now + 5000 }));
    await f.owner.mutation(api.users.ensureCurrentUser, {});
    const repaired = await f.t.run(ctx => ctx.db.get(f.userId));
    expect(repaired?.subscriptionExpiryJob).toBeDefined();
    vi.advanceTimersByTime(5000);
    await f.t.finishInProgressScheduledFunctions();
    expect((await f.t.run(ctx => ctx.db.get(f.userId)))?.subscriptionTier).toBe("free");
    expect(provider).not.toHaveBeenCalled();
  });
  test("a changed deadline expires once and the old deadline cannot revoke a renewal", async () => {
    const f = await fixture();
    await f.owner.action(api.actions.subscriptions.refresh, {});
    const first = await f.t.run(ctx => ctx.db.get(f.userId));
    expect(first?.subscriptionExpiryJob).toBeDefined();
    await f.owner.action(api.actions.subscriptions.refresh, {});
    expect((await f.t.run(ctx => ctx.db.get(f.userId)))?.subscriptionExpiryJob).toBe(first?.subscriptionExpiryJob);
    provider.mockResolvedValueOnce(Response.json(snapshot({ [monthly]: subscription({
      expires_date: new Date(now + 5000).toISOString(),
    }) })));
    await f.owner.action(api.actions.subscriptions.refresh, {});
    vi.advanceTimersByTime(1000);
    await f.t.finishInProgressScheduledFunctions();
    expect(await f.t.run(ctx => ctx.db.get(f.userId))).toMatchObject({ subscriptionTier: "pro" });
    vi.advanceTimersByTime(4000);
    await f.t.finishInProgressScheduledFunctions();
    const expired = await f.t.run(ctx => ctx.db.get(f.userId));
    expect(expired?.subscriptionTier).toBe("free");
    expect(expired?.subscriptionExpiryJob).toBeUndefined();
    expect(expired?.entitlementExpiresAt).toBeUndefined();
    expect(provider).toHaveBeenCalledTimes(3);
  });
  test("account and export stop reporting Pro at expiry without another webhook", async () => {
    const f = await fixture();
    await f.owner.action(api.actions.subscriptions.refresh, {});
    expect(await f.owner.query(api.users.getCurrentUser, {})).toMatchObject({ subscriptionTier: "pro" });
    vi.setSystemTime(now + 1000);
    expect(await f.owner.query(api.users.getCurrentUser, {})).toMatchObject({ subscriptionTier: "free" });
    expect((await f.owner.query(api.users.exportCurrentUserData, {})).account).toMatchObject({ subscriptionTier: "free" });
  });
  test("a captured target cannot refresh a replacement user with the same subject", async () => {
    const f = await fixture();
    await f.t.run(ctx => ctx.db.delete(f.userId));
    await f.owner.mutation(api.users.ensureCurrentUser, {});
    expect(await f.t.mutation(internal.subscriptions.beginRefresh, {
      clerkId: "user_owner", targetUserId: f.userId, deny: true, ownershipConflict: true,
    })).toBeNull();
    expect(await f.owner.query(api.subscriptions.getStatus, {})).toMatchObject({ phase: "free" });
  });
  test("hourly recovery fairly schedules stalled work despite a full batch of failed deliveries", async () => {
    const f = await fixture();
    await f.t.run(async ctx => {
      for (let i = 0; i < 20; i++) {
        await ctx.db.insert("subscriptionWebhookReceipts", {
          eventId: "failed-" + i, state: "failed", createdAt: now - 86400000, queuedAt: now - 1800000,
        });
      }
      const receiptId = await ctx.db.insert("subscriptionWebhookReceipts", {
        eventId: "stalled", state: "queued", createdAt: now - 7200000, queuedAt: now - 7200000,
      });
      await ctx.db.insert("subscriptionWebhookTargets", { receiptId, userId: f.userId, deny: true, ownershipConflict: false });
    });
    provider.mockResolvedValueOnce(Response.json(snapshot({ [monthly]: subscription({
      expires_date: new Date(now + 3600000).toISOString(),
    }) })));
    await f.owner.action(api.actions.subscriptions.refresh, {});
    provider.mockRejectedValue(new Error("outage"));
    await f.t.mutation(internal.subscriptions.recoverDeliveries, {});
    expect(await f.t.run(ctx => ctx.db.query("subscriptionWebhookReceipts").withIndex("by_queue", q => q.eq("state", "queued").eq("queuedAt", now)).take(21))).toHaveLength(20);
    await drain(f.t, 3);
    expect(provider).toHaveBeenCalledTimes(5);
    expect(await f.t.run(ctx => ctx.db.get(f.userId))).toMatchObject({ subscriptionTier: "pro" });
  });
  test("a transfer retries only the unavailable subscriber and reconciles later accounts", async () => {
    const { t, owner } = await fixture();
    const sources = Array.from({ length: 5 }, (_, i) => "user_source_" + i);
    const destination = t.withIdentity({ subject: "user_destination" });
    for (const subject of sources) await t.withIdentity({ subject }).mutation(api.users.ensureCurrentUser, {});
    await destination.mutation(api.users.ensureCurrentUser, {});
    const eventId = "partial-transfer";
    const body = event("TRANSFER", eventId, {
      transferred_from: [...sources, "user_owner"], transferred_to: ["user_destination"],
    });
    let unavailable = true;
    const calls: string[] = [];
    provider.mockImplementation(async (url: string) => {
      const subject = new URL(url).pathname.slice("/v1/subscribers/".length);
      calls.push(subject);
      if (unavailable && subject === sources[0]) return new Response(null, { status: 503 });
      return Response.json(snapshot({ [monthly]: subscription({
        expires_date: new Date(now + 3600000).toISOString(),
      }) }, subject));
    });
    expect((await post(t, body)).status).toBe(200);
    await drain(t);
    expect(await owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 100 });
    expect(await destination.query(api.subscriptions.getStatus, {})).toMatchObject({ phase: "account_conflict" });
    const pending = await t.query(internal.subscriptions.deliveryTargets, { eventId });
    expect(pending).toMatchObject([{ clerkId: sources[0] }]);
    expect(await t.query(internal.subscriptions.deliveryCompleted, { eventId })).toBe(false);
    expect((await post(t, body)).status).toBe(200);
    await drain(t);
    expect(calls).toHaveLength(7);
    unavailable = false;
    vi.advanceTimersByTime(60000);
    await t.finishInProgressScheduledFunctions();
    expect(await t.query(internal.subscriptions.deliveryCompleted, { eventId })).toBe(true);
    expect(await t.query(internal.subscriptions.deliveryTargets, { eventId })).toEqual([]);
    expect(calls.sort()).toEqual([...sources, "user_owner", "user_destination", sources[0]].sort());
    expect(await t.withIdentity({ subject: sources[0] }).query(api.quotas.getTranslationAllowance, {}))
      .toMatchObject({ limit: 100 });
    expect(await destination.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5 });
  });
  test("overlapping deliveries cannot restart a consumed target or replace a newer snapshot", async () => {
    const { t, owner, userId } = await fixture();
    const peers = ["user_failed", "user_two", "user_three", "user_four", "user_last"];
    for (const subject of peers) await t.withIdentity({ subject }).mutation(api.users.ensureCurrentUser, {});
    const eventId = "overlap";
    const body = event("TRANSFER", eventId, { transferred_from: ["user_owner", ...peers], transferred_to: [] });
    const calls: string[] = [];
    let release!: (value: Response) => void;
    let started!: () => void;
    const pending = new Promise<Response>(resolve => { release = resolve; });
    const entered = new Promise<void>(resolve => { started = resolve; });
    provider.mockImplementation(async (url: string) => {
      const subject = new URL(url).pathname.split("/").pop()!;
      calls.push(subject);
      if (subject === "user_owner" && calls.filter(id => id === subject).length === 1) {
        started();
        return pending;
      }
      if (subject === "user_failed") return new Response(null, { status: 503 });
      return Response.json(snapshot({ [monthly]: subscription({ expires_date: new Date(now + 3600000).toISOString() }) }, subject));
    });
    expect((await post(t, body)).status).toBe(200);
    vi.advanceTimersByTime(0);
    await entered;
    await t.action(internal.actions.subscriptions.processDelivery, { eventId, attempt: 0 });
    const applied = await t.run(ctx => ctx.db.get(userId));
    expect(applied?.subscriptionTier).toBe("pro");
    release(Response.json(snapshot({})));
    await t.finishInProgressScheduledFunctions();
    expect(await t.run(ctx => ctx.db.get(userId))).toEqual(applied);
    expect(await owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 100 });
    const failed = t.withIdentity({ subject: "user_failed" });
    expect(await failed.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5 });
    expect(await t.query(internal.subscriptions.deliveryTargets, { eventId })).toMatchObject([{ clerkId: "user_failed" }]);
    expect(calls.filter(id => id === "user_owner")).toHaveLength(2);
    expect(calls.filter(id => id === "user_last")).toHaveLength(1);
    const [remaining] = await t.query(internal.subscriptions.deliveryTargets, { eventId });
    expect(await t.mutation(internal.subscriptions.applySnapshot, {
      userId, revision: applied!.subscriptionRefreshRevision!, targetId: remaining.targetId,
      observedAt: now, purchases: [], ownershipConflict: false,
    })).toBe(false);
    provider.mockReset().mockImplementation(async () => Response.json(snapshot({}, "user_failed")));
    vi.advanceTimersByTime(60000);
    await t.finishInProgressScheduledFunctions();
    expect(provider.mock.calls.length).toBeGreaterThan(0);
    expect(provider.mock.calls.length).toBeLessThanOrEqual(2);
    expect(provider.mock.calls.every(([url]) => url.endsWith("/user_failed"))).toBe(true);
    expect(await t.query(internal.subscriptions.deliveryCompleted, { eventId })).toBe(true);
    expect(await t.run(ctx => ctx.db.get(userId))).toEqual(applied);
  });
  test("a prohibited transfer suspends destination ownership; no arbitrary alias fanout", async () => {
    const f = await fixture();
    expect(parseRevenueCatEvent(event("TRANSFER", "transfer", { transferred_from: ["user_original"], transferred_to: ["user_owner"] }), revenueCatPolicy()).kind).toBe("valid");
    expect((await post(f.t, event("TRANSFER", "transfer", { transferred_from: ["user_original"], transferred_to: ["user_owner"] }))).status).toBe(200);
    await drain(f.t);
    expect(await f.owner.query(api.subscriptions.getStatus, {})).toMatchObject({ subscriptionTier: "free", phase: "account_conflict" });
    expect(await f.owner.action(api.actions.subscriptions.refresh, {})).toBe(false);
  });
  test("hourly recovery resumes a fully failed delivery and deletion removes retry bindings", async () => {
    const f = await fixture();
    provider.mockRejectedValue(new Error("long outage"));
    await post(f.t, event("RENEWAL", "durable")); await drain(f.t, 3);
    expect(provider).toHaveBeenCalledTimes(4);
    expect(await f.t.run(ctx => ctx.db.query("subscriptionWebhookTargets").collect())).toHaveLength(1);
    provider.mockImplementation(async () => Response.json({ ...snapshot({ [monthly]: subscription({ expires_date: new Date(Date.now() + 3600000).toISOString() }) }), request_date_ms: Date.now() }));
    vi.advanceTimersByTime(3600000);
    await f.t.mutation(internal.subscriptions.recoverDeliveries, {}); await drain(f.t);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 100 });
    expect(await f.t.run(ctx => ctx.db.query("subscriptionWebhookTargets").collect())).toHaveLength(0);
    provider.mockRejectedValue(new Error("long outage"));
    await post(f.t, event("RENEWAL", "deleted")); await drain(f.t, 3);
    await f.owner.mutation(api.users.deleteCurrentUser, { authorization: (await f.owner.mutation(api.users.prepareAccountDeletion, {})).authorization });
    expect(await f.t.run(ctx => ctx.db.query("subscriptionWebhookTargets").collect())).toHaveLength(0);
    provider.mockClear(); await f.t.mutation(internal.subscriptions.recoverDeliveries, {}); await drain(f.t);
    expect(provider).not.toHaveBeenCalled();
  });
  test("hourly recovery repairs queued work whose original worker vanished", async () => {
    const f = await fixture();
    await f.t.run(async ctx => {
      const receiptId = await ctx.db.insert("subscriptionWebhookReceipts", { eventId: "lost-worker", state: "queued", createdAt: now - 7200000, queuedAt: now - 3600001 });
      await ctx.db.insert("subscriptionWebhookTargets", { receiptId, userId: f.userId, deny: false, ownershipConflict: false });
    });
    await f.t.mutation(internal.subscriptions.recoverDeliveries, {}); await drain(f.t);
    expect(await f.t.query(internal.subscriptions.deliveryCompleted, { eventId: "lost-worker" })).toBe(true);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 100 });
    expect(provider).toHaveBeenCalledTimes(1);
  });
  test("a stale session cannot confirm a purchase for the switched client", async () => {
    const f = await fixture();
    await expect(f.owner.action(api.actions.subscriptions.refresh, { expectedAccountId: "user_other" }))
      .rejects.toThrow("SUBSCRIPTION_ACCOUNT_CHANGED");
    expect(provider).not.toHaveBeenCalled();
    expect(await f.owner.action(api.actions.subscriptions.refresh, { expectedAccountId: "user_owner" })).toBe(true);
  });
  test("public refresh derives identity and is bounded", async () => {
    const f = await fixture();
    await expect(f.t.action(api.actions.subscriptions.refresh, {})).rejects.toThrow("Unauthenticated");
    for (let i = 0; i < 5; i++) await f.owner.action(api.actions.subscriptions.refresh, {});
    await expect(f.owner.action(api.actions.subscriptions.refresh, {})).rejects.toThrow("SUBSCRIPTION_RATE_LIMITED");
    expect(provider).toHaveBeenCalledTimes(5);
  });
  test("authenticated dashboard TEST from a different project app is acknowledged without reconciling or granting", async () => {
    const f = await fixture();
    const body = event("TEST", "dashboard-test", { app_id: "legacy_test_store", app_user_id: "not-a-clerk-id", environment: "SANDBOX" });
    expect((await post(f.t, body)).status).toBe(200);
    expect((await f.t.fetch("/webhooks/revenuecat", { method: "POST", headers: { Authorization: "incorrect", "Content-Type": "application/json" }, body: JSON.stringify(body) })).status).toBe(401);
    await drain(f.t);
    expect(provider).not.toHaveBeenCalled();
    expect(await f.t.run(ctx => ctx.db.query("subscriptionWebhookReceipts").collect())).toHaveLength(0);
    expect(await f.owner.query(api.quotas.getTranslationAllowance, {})).toMatchObject({ limit: 5 });
  });
  test("90-day retention drains batches and erases retry bindings without removing recent receipts", async () => {
    const f = await fixture();
    const cutoff = now - 90 * 86400000;
    await f.t.run(async ctx => {
      for (let i = 0; i < 101; i++) {
        const receiptId = await ctx.db.insert("subscriptionWebhookReceipts", { eventId: `expired-${i}`, state: "failed", createdAt: cutoff - 1 });
        await ctx.db.insert("subscriptionWebhookTargets", { receiptId, userId: f.userId, deny: false, ownershipConflict: false });
      }
      await ctx.db.insert("subscriptionWebhookReceipts", { eventId: "retained-boundary", state: "completed", createdAt: cutoff });
      await ctx.db.insert("subscriptionWebhookReceipts", { eventId: "recent", state: "completed", createdAt: now });
    });
    await f.t.mutation(internal.subscriptions.pruneReceipts, {}); await drain(f.t);
    expect(await f.t.run(ctx => ctx.db.query("subscriptionWebhookTargets").collect())).toHaveLength(0);
    expect((await f.t.run(ctx => ctx.db.query("subscriptionWebhookReceipts").collect())).map(row => row.eventId).sort()).toEqual(["recent", "retained-boundary"]);
    expect(provider).not.toHaveBeenCalled();
    expect(await f.owner.query(api.users.getCurrentUser, {})).not.toBeNull();
  });
});
