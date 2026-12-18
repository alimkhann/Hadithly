/// <reference types="vite/client" />
import { inspect } from "node:util";
import { DIAGNOSTICS_RELEASE } from "./lib/diagnosticsRelease";
import { convexTest } from "convex-test";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import schema from "./schema";
import { internal } from "./_generated/api";
import { safeEvent, parseWebFailure, sentryDestination } from "./lib/diagnosticsPolicy";

const modules = import.meta.glob("./**/*.ts");
const instances: ReturnType<typeof convexTest>[] = [];
function setup() { const t = convexTest(schema, modules); instances.push(t); return t; }
beforeEach(() => { vi.useFakeTimers(); vi.setSystemTime(new Date("2026-10-13T00:00:00Z")); vi.stubEnv("DIAGNOSTICS_ENABLED", "1"); });
afterEach(async () => {
  for (const t of instances.splice(0)) await t.finishAllScheduledFunctions(() => vi.runAllTimers());
  vi.useRealTimers(); vi.unstubAllEnvs(); vi.unstubAllGlobals();
});

test("public input accepts exact fields only; no content or identity can enter a vendor event", () => {
  const safe = { operation: "canonical_resolver", release: "hadithly@123456abcdef", environment: "development" };
  expect(parseWebFailure(safe)).toEqual(safe);
  for (const key of ["token", "user", "message", "notes", "evidence", "query", "arabicText", "translation", "url"])
    expect(parseWebFailure({ ...safe, [key]: "PRIVATE_TEST_CANARY" })).toBeNull();
  expect(parseWebFailure({ ...safe, release: "PRIVATE_TEST_CANARY" })).toBeNull();
  const body = JSON.stringify(safeEvent({ surface: "web", operation: "canonical_resolver", eventId: "0".repeat(32) }));
  expect(body).not.toContain("PRIVATE_TEST_CANARY");
  expect(JSON.parse(body).tags).toEqual({ surface: "web", operation: "canonical_resolver" });
  expect(sentryDestination("https://" + "a".repeat(32) + "@o1.ingest.de.sentry.io/1")?.url).toBe("https://o1.ingest.de.sentry.io/api/1/envelope/");
  for (const dsn of ["http://example.com/1", "https://user@evil.test/1", "https://" + "a".repeat(32) + "@o1.ingest.sentry.io/1?secret=test"])
    expect(sentryDestination(dsn)).toBeNull();
});

test("actual HTTP ingress validates origin, body cap and exact safe fields", async () => {
  const t = setup();
  vi.stubEnv("DIAGNOSTICS_WEB_ORIGIN", "https://hadithly-la1-preview.vercel.app");
  const body = { operation: "synthetic", release: "hadithly@123456abcdef", environment: "development" };
  const headers = { Origin: "https://hadithly-la1-preview.vercel.app", "Content-Type": "application/json" };
  expect((await t.fetch("/diagnostics/web", { method: "POST", headers, body: JSON.stringify(body) })).status).toBe(204);
  expect((await t.fetch("/diagnostics/web", { method: "POST", headers: { ...headers, Origin: "https://untrusted.example" }, body: JSON.stringify(body) })).status).toBe(403);
  expect((await t.fetch("/diagnostics/web", { method: "POST", headers, body: JSON.stringify({ ...body, token: "PRIVATE_TEST_CANARY" }) })).status).toBe(400);
  expect((await t.fetch("/diagnostics/web", { method: "POST", headers, body: "x".repeat(513) })).status).toBe(413);
  const row = await t.run(ctx => ctx.db.query("diagnosticsState").unique());
  expect(row?.webReports).toBe(1);
});

test.each([
  ["hadithly@123456abcdef", "hadithly@123456abcdef"],
  ["invalid-release", DIAGNOSTICS_RELEASE],
])("public health and backend events agree on release when configured as %s", async (configured, expected) => {
  const t = setup();
  vi.stubEnv("DIAGNOSTICS_RELEASE", configured);
  const response = await t.fetch("/health/public");
  expect(response.status).toBe(200);
  const event = safeEvent({ operation: "generation", surface: "backend", eventId: "0".repeat(32) });
  expect(event.release).toBe(expected);
  expect(await response.json()).toMatchObject({ release: event.release });
});

test("concurrent admission stays singleton and rate limited", async () => {
  const t = setup();
  const results = await Promise.all(Array.from({ length: 20 }, () => t.mutation(internal.diagnostics.recordFailure,
    { operation: "generation", surface: "backend" })));
  expect(results.filter(Boolean)).toHaveLength(1);
  expect(await t.run(ctx => ctx.db.query("diagnosticsState").collect())).toHaveLength(1);
  const row = await t.run(ctx => ctx.db.query("diagnosticsState").unique());
  expect(row?.reports).toBe(1);
});

test("web budget cannot consume backend reserve or manufacture API failure health", async () => {
  const t = setup();
  await t.mutation(internal.diagnostics.heartbeat, {});
  await t.run(async ctx => {
    const row = await ctx.db.query("diagnosticsState").unique();
    if (!row) throw new Error("fixture missing");
    await ctx.db.patch(row._id, { webReports: 200 });
  });
  expect(await t.mutation(internal.diagnostics.recordFailure, { operation: "synthetic", surface: "web" })).toBe(false);
  expect(await t.mutation(internal.diagnostics.recordFailure, { operation: "generation", surface: "backend" })).toBe(true);
  expect((await t.query(internal.diagnostics.health, { component: "api" })).status).toBe("ready");
});

test("five real sampled failures degrade health, expiry recovers, scheduler has independent stale health", async () => {
  const t = setup();
  await t.mutation(internal.diagnostics.heartbeat, {});
  for (let i = 0; i < 5; i++) {
    await t.mutation(internal.diagnostics.recordFailure, { operation: "generation", surface: "backend" });
    vi.setSystemTime(Date.now() + 61_000);
  }
  expect((await t.query(internal.diagnostics.health, { component: "api" })).status).toBe("degraded");
  vi.setSystemTime(Date.now() + 10 * 60_000);
  expect((await t.query(internal.diagnostics.health, { component: "api" })).status).toBe("ready");
  vi.setSystemTime(Date.now() + 45 * 60_000);
  expect((await t.query(internal.diagnostics.health, { component: "notifications" })).status).toBe("degraded");
  await t.mutation(internal.diagnostics.heartbeat, {});
  expect((await t.query(internal.diagnostics.health, { component: "notifications" })).status).toBe("ready");
});

test("monthly cap is atomic and rollover erases old aggregate failure state", async () => {
  const t = setup();
  await t.mutation(internal.diagnostics.heartbeat, {});
  await t.run(async ctx => {
    const row = await ctx.db.query("diagnosticsState").unique();
    if (!row) throw new Error("fixture missing");
    await ctx.db.patch(row._id, { reports: 799 });
  });
  const results = await Promise.all(Array.from({ length: 8 }, () => t.mutation(internal.diagnostics.recordFailure, { operation: "synthetic", surface: "backend" })));
  expect(results.filter(Boolean)).toHaveLength(1);
  vi.setSystemTime(new Date("2026-11-01T00:01:00Z"));
  await t.mutation(internal.diagnostics.heartbeat, {});
  const row = await t.run(ctx => ctx.db.query("diagnosticsState").unique());
  expect(row?.reports).toBe(0); expect(row?.lastFailureAt).toBe(0);
});

test("vendor outage performs one safe request and never recurses or retries", async () => {
  const t = setup();
  vi.stubEnv("DIAGNOSTICS_SENTRY_DSN", "https://" + "a".repeat(32) + "@o1.ingest.de.sentry.io/1");
  const fetcher = vi.fn(async () => new Response(null, { status: 429 })); vi.stubGlobal("fetch", fetcher);
  expect(await t.action(internal.actions.diagnostics.send, { surface: "backend", operation: "synthetic" })).toBe("dropped");
  expect(fetcher).toHaveBeenCalledTimes(1);
  const request = fetcher.mock.calls[0]; expect(request).toBeDefined();
  expect(await t.run(ctx => ctx.db.query("diagnosticsState").collect())).toHaveLength(0);
});

test("local sinks retain only operational failures and anonymous daily totals", async () => {
  const t = setup();
  const requests: string[] = [];
  const logs: string[] = [];
  const spies = (["info", "log", "warn", "error", "debug"] as const).map(level =>
    vi.spyOn(console, level).mockImplementation((...values) => {
      logs.push(values.map(value => typeof value === "string" ? value :
        inspect(value, { depth: null, maxArrayLength: null, maxStringLength: null })).join(" "));
    }));
  vi.stubGlobal("fetch", async (_url: string, options: RequestInit) => {
    requests.push(String(options.body));
    return new Response("{}", { status: 200 });
  });
  vi.stubEnv("CONVEX_CLOUD_URL", "https://local.convex.cloud");
  vi.stubEnv("DIAGNOSTICS_RELEASE", undefined);
  vi.stubEnv("DIAGNOSTICS_SENTRY_DSN", "https://" + "a".repeat(32) + "@o1.ingest.de.sentry.io/1");
  vi.stubEnv("ANALYTICS_ENABLED", "1");
  vi.stubEnv("ANALYTICS_POSTHOG_KEY", "test_project_key");
  const submit = (data: unknown) => t.fetch("/analytics/summary", { method: "POST",
    headers: { "Content-Type": "application/json" }, body: JSON.stringify(data) });
  const summary = { platform: "ios", version: 1, hour: Math.floor(Date.now() / 3600000),
    counters: [{ metric: "onboarding_completed.guest", count: 1 }] };
  const batchId = (i: number) => `12345678-1234-4123-8123-${String(i).padStart(12, "0")}`;
  try {
    console.debug({ nested: [{ token: "H38_PRIVATE_control" }] });
    expect(logs.pop()).toContain("H38_PRIVATE_control");
    for (const field of ["hadith", "translation", "notes", "search", "readingHistory", "token", "accountId"]) {
      expect((await submit({ ...summary, batchId: batchId(11), [field]: "H38_PRIVATE_" + field })).status).toBe(400);
    }
    for (let i = 0; i < 10; i++) expect((await submit({ ...summary, batchId: batchId(i) })).status).toBe(204);
    await t.mutation(internal.diagnostics.recordFailure, { surface: "backend", operation: "generation",
      failureReason: "provider_error", webRelease: "H38_PRIVATE_token" });
    await t.finishAllScheduledFunctions(() => vi.runAllTimers());
    expect(requests).toHaveLength(1);
    const event = JSON.parse(requests[0].split("\n")[2]);
    expect(event).toMatchObject({ release: DIAGNOSTICS_RELEASE, environment: "development",
      tags: { operation: "generation", failure_reason: "provider_error" } });
    expect(logs).toContain(JSON.stringify(event));
    vi.setSystemTime(Date.parse("2026-10-15T00:00:00Z"));
    await t.action(internal.actions.analytics.exportDaily, {});
    expect(requests).toHaveLength(2);
    expect(JSON.parse(requests[1]).batch).toMatchObject([{ event: "onboarding_completed",
      properties: { count: 10, distinct_id: "aggregate:2026-10-13:ios:development" } }]);
    expect([...requests, ...logs].join("\n")).not.toMatch(/H38_PRIVATE_|12345678-1234-4123|a{32}/);
    expect(logs.join("\n")).not.toContain("test_project_key");
  } finally {
    spies.forEach(spy => spy.mockRestore());
  }
});
