/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { readFileSync } from "node:fs";
import schema from "./schema";
import { api, internal } from "./_generated/api";
import { languageRequestCodes, languageRequestCodeStatus } from "./lib/languageRequestCatalog";

const modules = import.meta.glob("./**/*.ts");
const token = (n: number) => `aaaaaaaa-aaaa-4aaa-8aaa-${String(n).padStart(12, "0")}`;
const request = (code: string, n: number) => ({ code, requestId: token(n) });
beforeEach(() => {
  vi.useFakeTimers();
  vi.setSystemTime(Date.parse("2026-12-25T06:00:00Z"));
  vi.stubEnv("LANGUAGE_REQUESTS_ENABLED", "1");
});
afterEach(() => { vi.useRealTimers(); vi.unstubAllEnvs(); });

test("canonical named languages match native dictionary, no arbitrary three-letter codes or offered languages", () => {
  const swift = readFileSync(new URL("../../ios/Hadithly/Core/Preferences/AppLocalization.swift", import.meta.url), "utf8");
  const list = swift.match(/private static let canonicalCodes = """([\s\S]*?)"""/)?.[1];
  expect(list).toBeDefined();
  expect(new Set(list!.trim().split(/\s+/))).toEqual(languageRequestCodes);
  expect(languageRequestCodes.size).toBe(601);
  for (const code of ["tt", "ba", "ce", "sah", "hy", "ug", "ckb", "ceb"]) {
    expect(languageRequestCodeStatus(code)).toBe("available");
  }
  for (const code of ["en", "pt", "es", "tg", "tk", "yue", "zh"]) expect(languageRequestCodeStatus(code)).toBe("offered");
  for (const code of ["xyz", "und", "mul", "xx", "qaa", "TT", "tt-RU", "Tatar", "<script>"]) {
    expect(languageRequestCodeStatus(code)).toBe("invalid");
  }
});

test("guest requests require exact canonical code and UUID, deduplicate and store no raw token or search", async () => {
  const t = convexTest(schema, modules);
  expect(await t.mutation(api.languageRequests.request, request("xyz", 1))).toBe("invalid");
  expect(await t.mutation(api.languageRequests.request, request("en", 1))).toBe("offered");
  expect(await t.mutation(api.languageRequests.request, { code: "tt", requestId: "invalid" })).toBe("invalid");
  vi.stubEnv("LANGUAGE_REQUESTS_ENABLED", "0");
  expect(await t.mutation(api.languageRequests.request, request("tt", 1))).toBe("disabled");
  vi.stubEnv("LANGUAGE_REQUESTS_ENABLED", "1");
  expect(await t.mutation(api.languageRequests.request, request("tt", 1))).toBe("accepted");
  expect(await t.mutation(api.languageRequests.request, request("tt", 1))).toBe("duplicate");
  expect(await t.mutation(api.languageRequests.request, request("tt", 2))).toBe("accepted");
  const stored = await t.run(async ctx => ({
    receipts: await ctx.db.query("languageRequestReceipts").take(10),
    demand: await ctx.db.query("languageRequestDemand").take(10),
  }));
  expect(stored.receipts).toHaveLength(2);
  expect(stored.receipts.every(row => /^[a-f0-9]{64}$/.test(row.digest))).toBe(true);
  expect(JSON.stringify(stored)).not.toContain(token(1));
  expect(stored.demand[0]).toMatchObject({ code: "tt", requests: 2, daily: 2 });
  expect(await t.query(internal.languageRequests.top, {})).toEqual([{ code: "tt", requests: 2 }]);
});

test("verified identities cannot vote repeatedly with different request IDs", async () => {
  const t = convexTest(schema, modules);
  const account = t.withIdentity({ subject: "synthetic-user", tokenIdentifier: "fixture:synthetic-user" });
  expect(await account.mutation(api.languageRequests.request, request("tt", 1))).toBe("accepted");
  expect(await account.mutation(api.languageRequests.request, request("tt", 2))).toBe("duplicate");
  const receipts = await t.run(ctx => ctx.db.query("languageRequestReceipts").take(10));
  expect(receipts).toHaveLength(1);
  expect(JSON.stringify(receipts)).not.toContain("synthetic-user");
});

test("language-specific and global quotas are transactional and duplicate requests do not consume quota", async () => {
  const t = convexTest(schema, modules);
  for (const [idx, code] of ["tt", "ba", "ce", "sah", "hy"].entries()) {
    for (let n = 1; n <= 20; n++) {
      expect(await t.mutation(api.languageRequests.request, request(code, idx * 100 + n))).toBe("accepted");
    }
  }
  expect(await t.mutation(api.languageRequests.request, request("tt", 1))).toBe("duplicate");
  expect(await t.mutation(api.languageRequests.request, request("tt", 21))).toBe("limited");
  expect(await t.mutation(api.languageRequests.request, request("ug", 1))).toBe("limited");
  const budget = await t.run(ctx => ctx.db.query("languageRequestBudget").unique());
  expect(budget).toMatchObject({ daily: 100, monthly: 100 });
  vi.setSystemTime(Date.parse("2026-12-26T06:00:00Z"));
  expect(await t.mutation(api.languageRequests.request, request("tt", 21))).toBe("accepted");
  expect(await t.mutation(api.languageRequests.request, request("ug", 1))).toBe("accepted");
});

test("monthly cap and 90-day receipt cleanup preserve anonymous aggregate demand", async () => {
  const t = convexTest(schema, modules);
  expect(await t.mutation(api.languageRequests.request, request("tt", 1))).toBe("accepted");
  await t.run(async ctx => {
    const row = await ctx.db.query("languageRequestBudget").unique();
    expect(row).not.toBeNull();
    await ctx.db.patch(row!._id, { monthly: 1000 });
  });
  expect(await t.mutation(api.languageRequests.request, request("ba", 1))).toBe("limited");
  vi.setSystemTime(Date.parse("2027-04-01T06:00:00Z"));
  expect(await t.mutation(internal.languageRequests.retain, {})).toBeNull();
  expect(await t.run(ctx => ctx.db.query("languageRequestReceipts").take(10))).toHaveLength(0);
  expect(await t.query(internal.languageRequests.top, {})).toEqual([{ code: "tt", requests: 1 }]);
  expect(await t.mutation(api.languageRequests.request, request("tt", 1))).toBe("accepted");
  expect(await t.query(internal.languageRequests.top, {})).toEqual([{ code: "tt", requests: 2 }]);
});

test("a resumed onboarding session accepts exactly one language while Settings and a fresh session remain available", async () => {
  const t = convexTest(schema, modules);
  const onboardingRequestId = token(1000);
  const onboard = (code: string, n: number, session = onboardingRequestId) =>
    ({ ...request(code, n), onboardingRequestId: session });
  expect(await t.mutation(api.languageRequests.request, onboard("tt", 1, "invalid"))).toBe("invalid");
  expect(await t.mutation(api.languageRequests.request, onboard("tt", 1))).toBe("accepted");
  // Retry after a lost response and re-opened sheet: no extra vote.
  expect(await t.mutation(api.languageRequests.request, onboard("tt", 2))).toBe("duplicate");
  expect(await t.mutation(api.languageRequests.request, onboard("ba", 3))).toBe("onboardingComplete");
  expect(await t.mutation(api.languageRequests.request, request("ba", 3))).toBe("accepted");
  expect(await t.mutation(api.languageRequests.request, onboard("ce", 4, token(1001)))).toBe("accepted");
  const flows = await t.run(ctx => ctx.db.query("languageRequestOnboardingReceipts").take(10));
  expect(flows).toHaveLength(2);
  expect(JSON.stringify(flows)).not.toContain(onboardingRequestId);
  expect(await t.query(internal.languageRequests.top, {})).toEqual(expect.arrayContaining([
    { code: "tt", requests: 1 }, { code: "ba", requests: 1 }, { code: "ce", requests: 1 },
  ]));
  vi.setSystemTime(Date.parse("2027-04-01T06:00:00Z"));
  await t.mutation(internal.languageRequests.retain, {});
  expect(await t.run(ctx => ctx.db.query("languageRequestOnboardingReceipts").take(10))).toHaveLength(0);
});

test("a previous Settings receipt claims onboarding without double-counting demand, and claims are bounded", async () => {
  const t = convexTest(schema, modules);
  expect(await t.mutation(api.languageRequests.request, request("tt", 1))).toBe("accepted");
  const onboard = (code: string, n: number) => ({ ...request(code, 1), onboardingRequestId: token(n) });
  expect(await t.mutation(api.languageRequests.request, onboard("tt", 1000))).toBe("duplicate");
  expect(await t.mutation(api.languageRequests.request, onboard("ba", 1000))).toBe("onboardingComplete");
  expect(await t.query(internal.languageRequests.top, {})).toEqual([{ code: "tt", requests: 1 }]);
  for (let n = 1001; n < 1100; n++) {
    expect(await t.mutation(api.languageRequests.request, onboard("tt", n))).toBe("duplicate");
  }
  expect(await t.mutation(api.languageRequests.request, onboard("tt", 1100))).toBe("limited");
  expect(await t.mutation(api.languageRequests.request, onboard("tt", 1000))).toBe("duplicate");
  expect(await t.mutation(api.languageRequests.request, request("ba", 2))).toBe("accepted");
  const budget = await t.run(ctx => ctx.db.query("languageRequestBudget").unique());
  expect(budget).toMatchObject({ daily: 2, monthly: 2, onboardingDaily: 100, onboardingMonthly: 100 });
  expect(await t.query(internal.languageRequests.top, {})).toEqual(expect.arrayContaining([
    { code: "tt", requests: 1 }, { code: "ba", requests: 1 },
  ]));
});
