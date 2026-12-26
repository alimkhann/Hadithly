/// <reference types="vite/client" />

import { convexTest } from "convex-test";
import type { WithoutSystemFields } from "convex/server";
import { describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Doc } from "./_generated/dataModel";
import schema from "./schema";
import { authenticityForProviderHadith, type AuthenticityClaim } from "./lib/contentPolicy";
import * as dailyEligibility from "./lib/dailyEligibility";

const modules = import.meta.glob("./**/*.ts");

describe("persisted daily selection", () => {
  test("keeps the first eligible selection for one local date and timezone", async () => {
    const t = convexTest(schema, modules);
    const [firstId, secondId] = await t.run(async (ctx) => {
      const base = {
        provider: "sunnah_now",
        collectionSlug: "bukhari",
        volumeId: "1",
        arabicText: "text",
        collectionName: "Sahih al-Bukhari",
        authenticity: {
          kind: "collection_scope",
          normalizedGrade: "sahih",
          claimScope: "collection",
          sourceLabel: "Documented Sahih collection",
          sourceName: "Sunnah.com",
          sourceUrl: "https://sunnah.com/bukhari/about",
          verificationMethod: "manual_collection_mapping",
        } satisfies AuthenticityClaim,
        createdAt: 1_000,
      } satisfies Omit<
        WithoutSystemFields<Doc<"hadiths">>,
        "canonicalId" | "providerHadithId" | "referenceDisplay"
      >;
      const firstId = await ctx.db.insert("hadiths", {
        ...base,
        canonicalId: "sunnah_now:bukhari:1",
        providerHadithId: "1",
        referenceDisplay: "Sahih al-Bukhari · Hadith 1",
      });
      const secondId = await ctx.db.insert("hadiths", {
        ...base,
        canonicalId: "sunnah_now:bukhari:2",
        providerHadithId: "2",
        referenceDisplay: "Sahih al-Bukhari · Hadith 2",
      });
      return [firstId, secondId];
    });

    await expect(
      t.mutation(internal.dailySelections.persist, {
        localDate: "2026-09-07",
        timezone: "Asia/Almaty",
        hadithId: firstId,
      }),
    ).resolves.toBe(firstId);
    await expect(
      t.mutation(internal.dailySelections.persist, {
        localDate: "2026-09-07",
        timezone: "Asia/Almaty",
        hadithId: secondId,
      }),
    ).resolves.toBe(firstId);
    await expect(
      t.mutation(internal.dailySelections.persist, {
        localDate: "2026-09-07",
        timezone: "America/Los_Angeles",
        hadithId: secondId,
      }),
    ).resolves.toBe(secondId);
  });

  test("rejects an ineligible hadith", async () => {
    const t = convexTest(schema, modules);
    const hadithId = await t.run(async (ctx) =>
      await ctx.db.insert("hadiths", {
        provider: "sunnah_now",
        canonicalId: "sunnah_now:tirmidhi:1",
        providerHadithId: "1",
        collectionSlug: "tirmidhi",
        arabicText: "text",
        referenceDisplay: "Jami` at-Tirmidhi · Hadith 1",
        collectionName: "Jami` at-Tirmidhi",
        authenticity: {
          kind: "unverified",
          claimScope: "none",
          sourceLabel: "Authenticity not verified",
          sourceName: "Sunnah.now",
          sourceUrl: "https://sunnah.now",
          verificationMethod: "unavailable",
        },
        createdAt: 1_000,
      }),
    );

    await expect(
      t.mutation(internal.dailySelections.persist, {
        localDate: "2026-09-07",
        timezone: "Asia/Almaty",
        hadithId,
      }),
    ).rejects.toThrow("not eligible for Daily Hadith");
  });

  test.each([
    ["3", "Sahih al-Bukhari · 3"],
    ["3/3/1", "Sahih al-Bukhari"],
    ["57a", "Sahih al-Bukhari"],
    ["057", "Sahih al-Bukhari"],
    ["1234567890123", "Sahih al-Bukhari"],
  ] as const)("serves an eligible daily hadith %s without authentication", async (number, readingReference) => {
    const t = convexTest(schema, modules);
    await t.run(async (ctx) =>
      await ctx.db.insert("hadiths", {
        provider: "sunnah_now",
        canonicalId: `sunnah_now:bukhari:${number}`,
        providerHadithId: number,
        collectionSlug: "bukhari",
        arabicText: "text",
        referenceDisplay: "Sahih al-Bukhari · Hadith 3",
        collectionName: "Sahih al-Bukhari",
        authenticity: {
          kind: "collection_scope",
          normalizedGrade: "sahih",
          claimScope: "collection",
          sourceLabel: "Documented Sahih collection",
          sourceName: "Sunnah.com",
          sourceUrl: "https://sunnah.com/bukhari/about",
          verificationMethod: "manual_collection_mapping",
        },
        createdAt: 1_000,
      }),
    );

    await expect(
      t.action(api.actions.daily.getDailyHadith, {
        timezone: "Asia/Almaty",
        translationLocale: "en",
      }),
    ).resolves.toMatchObject({
      readingReference,
      canonicalId: `sunnah_now:bukhari:${number}`,
      authenticity: {
        kind: "collection_scope",
        claimScope: "collection",
      },
    });
  });

  test("finds an eligible passage past a full page of ineligible cached records", async () => {
    const t = convexTest(schema, modules);
    const eligibleId = await t.run(async (ctx) => {
      const row = {
        provider: "sunnah_now",
        collectionSlug: "bukhari",
        collectionName: "Sahih al-Bukhari",
        arabicText: "نص",
        englishText: "Provider English",
        referenceDisplay: "Sahih al-Bukhari",
        authenticity: authenticityForProviderHadith("tirmidhi"),
        createdAt: 1_000,
      } as const;
      for (let number = 1; number <= dailyEligibility.DAILY_CANDIDATE_PAGE_SIZE; number++) {
        await ctx.db.insert("hadiths", {
          ...row,
          canonicalId: `sunnah_now:bukhari:${number}`,
          providerHadithId: String(number),
        });
      }
      return await ctx.db.insert("hadiths", {
        ...row,
        canonicalId: "sunnah_now:bukhari:2000",
        providerHadithId: "2000",
        authenticity: authenticityForProviderHadith("bukhari"),
      });
    });

    const first = await t.query(internal.hadiths.listDailyCandidates, {
      collectionSlug: "bukhari", cursor: null, pageSize: dailyEligibility.DAILY_CANDIDATE_PAGE_SIZE,
    });
    expect(first).toEqual({ kind: "page", cursor: expect.any(String), candidates: [] });
    if (first.kind !== "page") throw new Error("First page unavailable");
    await expect(t.query(internal.hadiths.listDailyCandidates, {
      collectionSlug: "bukhari", cursor: first.cursor, pageSize: dailyEligibility.DAILY_CANDIDATE_PAGE_SIZE,
    })).resolves.toMatchObject({
      kind: "page",
      candidates: [{ _id: eligibleId, canonicalId: "sunnah_now:bukhari:2000", providerHadithId: "2000" }],
    });

    await expect(t.action(api.actions.daily.getDailyHadith, {
      timezone: "UTC", translationLocale: "en",
    })).resolves.toMatchObject({ _id: eligibleId, canonicalId: "sunnah_now:bukhari:2000" });
  });

  test("uses only an exact cached selected-language translation", async () => {
    const t = convexTest(schema, modules);
    const hadithId = await t.run(async (ctx) => await ctx.db.insert("hadiths", {
      provider: "sunnah_now",
      canonicalId: "sunnah_now:bukhari:57",
      providerHadithId: "57",
      collectionSlug: "bukhari",
      collectionName: "Sahih al-Bukhari",
      arabicText: "نص",
      englishText: "Provider English",
      referenceDisplay: "Sahih al-Bukhari · Hadith 57",
      authenticity: {
        kind: "collection_scope",
        normalizedGrade: "sahih",
        claimScope: "collection",
        sourceLabel: "Documented Sahih collection",
        sourceName: "Sunnah.com",
        sourceUrl: "https://sunnah.com/bukhari/about",
        verificationMethod: "manual_collection_mapping",
      },
      createdAt: 1_000,
    }));
    await t.run(async (ctx) => await ctx.db.insert("translations", {
      hadithId,
      language: "ur",
      content: "اردو ترجمہ",
      source: "gemini_ai",
      sourceLabel: "AI",
      aiModel: "fixture",
      status: "live",
      isDefault: true,
      groundingUsed: false,
      createdAt: 1_000,
      updatedAt: 1_000,
    }));

    await expect(t.action(api.actions.daily.getDailyHadith, {
      timezone: "Asia/Almaty",
      translationLocale: "ur",
    })).resolves.toMatchObject({
      translation: {
        text: "اردو ترجمہ",
        language: "ur",
        sourceLabel: "AI translation",
        isAI: true,
      },
    });
    await expect(t.action(api.actions.daily.getDailyHadith, {
      timezone: "Asia/Almaty",
      translationLocale: "ur-PK",
    })).resolves.toMatchObject({ translation: null });
  });

  test("explicit Arabic-only widget retains the eligible Daily reference without translated text", async () => {
    const t = convexTest(schema, modules);
    const hadithId = await t.run(ctx => ctx.db.insert("hadiths", {
      provider: "sunnah_now", canonicalId: "sunnah_now:bukhari:81", providerHadithId: "81",
      collectionSlug: "bukhari", collectionName: "Sahih al-Bukhari", arabicText: "نص",
      referenceDisplay: "Sahih al-Bukhari · 81 / 81 / 1", volumeId: "2",
      authenticity: authenticityForProviderHadith("bukhari"), createdAt: 1_000,
    }));
    const args = { timezone: "Asia/Almaty", translationLocale: "ur-PK" };
    const reference = "Sahih al-Bukhari · 81";
    const today = await t.action(api.actions.daily.getDailyHadith, args);
    expect(today).toMatchObject({
      canonicalId: "sunnah_now:bukhari:81", readingReference: reference, translation: null,
    });
    const widget = api.actions.daily.getDailyWidgetPayload;
    await expect(t.action(widget, args)).resolves.toBeNull();
    await expect(t.action(widget, { ...args, arabicVisible: false, translationVisible: false })).resolves.toBeNull();
    const arabicOnly = { ...args, arabicVisible: true, translationVisible: false };
    const payload = await t.action(widget, arabicOnly);
    expect(payload).toMatchObject({
      reference, text: "", arabicText: "نص", locale: "ur-PK", arabicVisible: true, translationVisible: false,
      isAI: false, authenticityMark: "sahih", timezone: "Asia/Almaty", sourceScope: `Sahih collection scope · ${today?.authenticity.sourceName}`,
      readerTarget: { canonicalId: "sunnah_now:bukhari:81", reference: {
        kind: "provider", provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "81",
      } },
    });
    expect(payload?.readerTarget).toEqual(today?.readerTarget);
    await t.run(ctx => ctx.db.patch(hadithId, { arabicText: "  " }));
    await expect(t.action(widget, arabicOnly)).resolves.toBeNull();
  });

  test("widget keeps the selected local day when a lookup crosses midnight", async () => {
    const t = convexTest(schema, modules);
    const timezone = "Asia/Almaty";
    await t.run(async ctx => {
      const hadithId = await ctx.db.insert("hadiths", {
        provider: "sunnah_now", canonicalId: "sunnah_now:bukhari:81", providerHadithId: "81",
        collectionSlug: "bukhari", collectionName: "Sahih al-Bukhari", arabicText: "نص",
        englishText: "Previous day's passage", referenceDisplay: "Bukhari · 81", volumeId: "2",
        authenticity: authenticityForProviderHadith("bukhari"), createdAt: 1_000,
      });
      await ctx.db.insert("dailySelections", { localDate: "2026-09-17", timezone, hadithId, createdAt: 1 });
    });
    const pickedAt = Date.parse("2026-09-17T18:59:59.999Z");
    const completedAt = Date.parse("2026-09-17T19:00:00.001Z");
    vi.useFakeTimers();
    vi.setSystemTime(pickedAt);
    const actualDate = dailyEligibility.localDateInTimezone;
    const clockBoundary = vi.spyOn(dailyEligibility, "localDateInTimezone").mockImplementationOnce((instant, zone) => {
      const date = actualDate(instant, zone);
      vi.setSystemTime(completedAt);
      return date;
    });
    try {
      const result = await t.action(api.actions.daily.getDailyWidgetPayload, { timezone, translationLocale: "en" });
      expect(clockBoundary).toHaveBeenCalledWith(pickedAt, timezone);
      expect(Date.now()).toBe(completedAt);
      expect(result).toMatchObject({ providerHadithId: "81", text: "Previous day's passage", localDate: "2026-09-17", updatedAt: pickedAt });
    } finally {
      clockBoundary.mockRestore();
      vi.useRealTimers();
    }
  });

  test("widget payload uses exact N1 materialized text without generation or fallback", async () => {
    const t = convexTest(schema, modules);
    const hadithId = await t.run(async (ctx) => await ctx.db.insert("hadiths", {
      provider: "sunnah_now", canonicalId: "sunnah_now:bukhari:81", providerHadithId: "81",
      collectionSlug: "bukhari", collectionName: "Sahih al-Bukhari", arabicText: "نص",
      englishText: "Provider English", referenceDisplay: "Sahih al-Bukhari · 81 / 81 / 1",
      authenticity: {
        kind: "collection_scope", normalizedGrade: "sahih", claimScope: "collection",
        sourceLabel: "Documented Sahih collection", sourceName: "Sunnah.now",
        sourceUrl: "https://sunnah.now/bukhari/about", verificationMethod: "manual_collection_mapping",
      }, createdAt: 1_000,
    }));
    await t.run(async (ctx) => await ctx.db.insert("translations", {
      hadithId, language: "ur", content: "پرانا کمیونٹی متن", source: "community",
      sourceLabel: "Community", status: "live", isDefault: true, groundingUsed: false,
      createdAt: 1_000, updatedAt: 1_000,
    }));
    await expect(t.action(api.actions.daily.getDailyWidgetPayload, {
      timezone: "Asia/Almaty", translationLocale: "ur",
    })).resolves.toBeNull();
    await t.run(async (ctx) => await ctx.db.insert("translations", {
      hadithId, language: "ur", content: "N1 محفوظ متن", source: "gemini_ai",
      sourceLabel: "AI", aiModel: "fixture", status: "live", isDefault: true,
      groundingUsed: false, createdAt: 1_001, updatedAt: 1_001,
    }));
    await expect(t.action(api.actions.daily.getDailyWidgetPayload, {
      timezone: "Asia/Almaty", translationLocale: "ur",
    })).resolves.toMatchObject({
      collectionSlug: "bukhari", providerHadithId: "81", reference: "Sahih al-Bukhari · 81",
      text: "N1 محفوظ متن", readerTarget: { canonicalId: "sunnah_now:bukhari:81", reference: {
        kind: "provider", provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "81",
      } },
      locale: "ur", isAI: true, authenticityMark: "sahih", sourceScope: "Sahih collection scope · Sunnah.now",
    });
    await expect(t.action(api.actions.daily.getDailyHadith, {
      timezone: "Asia/Almaty", translationLocale: "ur",
    })).resolves.toMatchObject({
      canonicalId: "sunnah_now:bukhari:81", referenceDisplay: "Sahih al-Bukhari · 81 / 81 / 1",
      readingReference: "Sahih al-Bukhari · 81",
    });
    await expect(t.action(api.actions.daily.getDailyWidgetPayload, {
      timezone: "Asia/Almaty", translationLocale: "ur-PK",
    })).resolves.toBeNull();
  });
});
