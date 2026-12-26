/// <reference types="vite/client" />

import { convexTest } from "convex-test";
import { assert, describe, expect, test } from "vitest";
import { api } from "./_generated/api";
import schema from "./schema";
import {
  canonicalLocaleParam,
  canonicalPositionParam,
  formatCanonicalHadithUrl,
  parseCanonicalHadithPath,
  parseCanonicalLink,
} from "./lib/canonicalLinks";

const modules = import.meta.glob("./**/*.ts");

describe("canonical path parsing", () => {
  test("accepts the canonical two-segment path", () => {
    expect(parseCanonicalHadithPath("/hadith/bukhari/57")).toEqual({
      collectionSlug: "bukhari",
      providerHadithId: "57",
    });
    expect(parseCanonicalHadithPath("/hadith/muslim/4.5")).toEqual({
      collectionSlug: "muslim",
      providerHadithId: "4.5",
    });
    expect(parseCanonicalHadithPath("/hadith/nasai/1000/")).toEqual({
      collectionSlug: "nasai",
      providerHadithId: "1000",
    });
  });

  test("routes Muslim's source introduction identifier", () => {
    expect(parseCanonicalHadithPath("/hadith/muslim/0")).toEqual({
      collectionSlug: "muslim",
      providerHadithId: "0",
    });
    expect(formatCanonicalHadithUrl("muslim", "0")).toBe("https://hadithly.app/hadith/muslim/0");
    expect(parseCanonicalHadithPath("/hadith/muslim/0.1")).toBeNull();
  });

  test("rejects malformed, truncated, and padded paths", () => {
    expect(parseCanonicalHadithPath("/hadith/bukhari")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith/bukhari/57/extra")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith//57")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith//bukhari/57")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith/bukhari/57//")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith/bukhari/")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith/Bukhari/57")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith/bukhari/57abc")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith/bukhari/.5")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith/bukhari/57.")).toBeNull();
    expect(parseCanonicalHadithPath("/hadith/bukhari/0")).toBeNull();
    expect(parseCanonicalHadithPath("/reader/bukhari/57")).toBeNull();
    expect(parseCanonicalHadithPath("")).toBeNull();
  });

  test("validates the full URL including host and scheme", () => {
    expect(parseCanonicalLink("https://hadithly.app/hadith/bukhari/57")).toEqual({
      collectionSlug: "bukhari",
      providerHadithId: "57",
    });
    expect(parseCanonicalLink("https://hadithly.app/hadith/bukhari/57?locale=ur&pos=v3")).toEqual({
      collectionSlug: "bukhari",
      providerHadithId: "57",
    });
    expect(parseCanonicalLink("http://hadithly.app/hadith/bukhari/57")).toBeNull();
    expect(parseCanonicalLink("https://evil.example/hadith/bukhari/57")).toBeNull();
    expect(parseCanonicalLink("https://hadithly.app.evil.example/hadith/bukhari/57")).toBeNull();
    expect(parseCanonicalLink("https://hadithly.app/privacy/")).toBeNull();
    expect(parseCanonicalLink("https://hadithly.app/hadith/bukhari/%35%37")).toBeNull();
    expect(parseCanonicalLink("https://hadithly.app/hadith/bukhari%2F57")).toBeNull();
    expect(parseCanonicalLink("not a url")).toBeNull();
  });

  test("source paths and previously qualified URLs carry the same exact address", () => {
    const url = formatCanonicalHadithUrl("bukhari", "713", { provider: "sunnah_com" });
    expect(url).toBe("https://hadithly.app/hadith/sunnah_com/bukhari/713");
    const route = { collectionSlug: "bukhari", providerHadithId: "713", provider: "sunnah_com" };
    expect(parseCanonicalLink(url)).toEqual(route);
    expect(parseCanonicalLink("https://hadithly.app/hadith/bukhari/713?provider=sunnah_com")).toEqual(route);
    expect(parseCanonicalLink(url + "?provider=sunnah_now")).toBeNull();
    expect(parseCanonicalLink("https://hadithly.app/hadith/bukhari/713?provider=")).toBeNull();
  });

  test("canonicalizes the locale parameter and leaves it null-safe", () => {
    expect(canonicalLocaleParam(undefined)).toEqual({ requested: false, locale: null });
    expect(canonicalLocaleParam("")).toEqual({ requested: false, locale: null });
    expect(canonicalLocaleParam("ur")).toEqual({ requested: true, locale: "ur" });
    expect(canonicalLocaleParam("pt_BR")).toEqual({ requested: true, locale: "pt-BR" });
    expect(canonicalLocaleParam("es-419")).toEqual({ requested: true, locale: "es-419" });
    expect(canonicalLocaleParam("not a locale")).toEqual({ requested: true, locale: null });
  });

  test("validates the versioned position parameter", () => {
    expect(canonicalPositionParam("v3")).toBe(3);
    expect(canonicalPositionParam("v0")).toBe(0);
    expect(canonicalPositionParam(undefined)).toBeNull();
    expect(canonicalPositionParam("v")).toBeNull();
    expect(canonicalPositionParam("3")).toBeNull();
    expect(canonicalPositionParam("vx")).toBeNull();
    expect(canonicalPositionParam("v99999999999999")).toBeNull();
  });
});

describe("resolveCanonicalLink query", () => {
  function setup() {
    return convexTest(schema, modules);
  }

  async function seedLicensedHadith(
    t: ReturnType<typeof setup>,
    provider: "sunnah_now" | "sunnah_com" = "sunnah_now",
    number = "57",
    englishText = "A provider English rendering.",
  ) {
    const verifiedLicense = await t.run(async (ctx) =>
      await ctx.db.insert("licenseRecords", {
        sourceKey: "licensed_source",
        sourceName: "Licensed Source",
        sourceUrl: "https://licensed.example",
        terms: {
          kind: "verified",
          licenseName: "Test Display License",
          licenseUrl: "https://licensed.example/license",
          permitsDisplay: true,
          permitsRedistribution: true,
          permitsOfflineDistribution: false,
          verifiedAt: Date.now(),
        },
        createdAt: 1,
        updatedAt: 1,
      }),
    );
    const hadithId = await t.run(async (ctx) =>
      await ctx.db.insert("hadiths", {
        provider,
        canonicalId: `${provider}:bukhari:${number}`,
        providerHadithId: number,
        collectionSlug: "bukhari",
        volumeId: "1",
        arabicText: "نَحْوُ نَصٍّ عَرَبِيٍّ",
        englishText,
        narrator: "Umar ibn al-Khattab",
        referenceDisplay: `Bukhari · Hadith ${number}`,
        collectionName: "Sahih al-Bukhari",
        bookName: "Book of Faith",
        authenticity: {
          kind: "collection_scope" as const,
          normalizedGrade: "sahih" as const,
          claimScope: "collection" as const,
          sourceLabel: "Documented Sahih collection",
          sourceName: "Sunnah.com",
          sourceUrl: "https://sunnah.com/bukhari/about",
          verificationMethod: "manual_collection_mapping" as const,
        },
        licenseRecordId: verifiedLicense,
        createdAt: 2,
        sourceUpdatedAt: 77,
      }),
    );
    return { hadithId };
  }

  test("an explicit source never falls through to another copy of Bukhari 713", async () => {
    const t = setup();
    await seedLicensedHadith(t, "sunnah_now", "713", "Default passage");
    const shared = await seedLicensedHadith(t, "sunnah_com", "713", "Shared passage");
    const route = { collectionSlug: "bukhari", providerHadithId: "713" };
    const resolve = api.hadiths.resolveCanonicalLink;
    await expect(t.query(resolve, route)).resolves.toMatchObject({
      text: { providerEnglish: "Default passage" },
    });
    const exact = { ...route, provider: "sunnah_com" as const };
    await expect(t.query(resolve, exact)).resolves.toMatchObject({
      canonicalId: "sunnah_com:bukhari:713",
      text: { providerEnglish: "Shared passage" },
    });
    await t.run(ctx => ctx.db.patch(shared.hadithId, { licenseRecordId: undefined }));
    await expect(t.query(resolve, exact)).resolves.toMatchObject({
      canonicalId: "sunnah_com:bukhari:713", text: { visible: false },
    });
    await t.run(ctx => ctx.db.delete(shared.hadithId));
    await expect(t.query(resolve, exact)).resolves.toMatchObject({ status: "not_found" });
  });

  test("resolves a licensed hadith with visible text", async () => {
    const t = setup();
    await seedLicensedHadith(t);
    const result = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari",
      providerHadithId: "57",
    });
    assert(result.status === "resolved", "Expected the exact licensed passage");
    expect(result.canonicalId).toBe("sunnah_now:bukhari:57");
    expect(result.readerTarget).toEqual({
      canonicalId: "sunnah_now:bukhari:57",
      reference: { kind: "provider", provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "57" },
    });
    await expect(t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari", providerHadithId: "57", provider: "sunnah_com",
    })).resolves.toMatchObject({ status: "not_found" });
    expect(result.contentVersion).toBe(77);
    expect(result.sourceName).toBe("Licensed Source");
    expect(result.authenticity.kind).toBe("collection_scope");
    assert(result.text.visible, "The licensed passage must expose its text");
    expect(result.text.arabicText).toBe("نَحْوُ نَصٍّ عَرَبِيٍّ");
    expect(result.text.providerEnglish).toBe("A provider English rendering.");
    expect(result.text.translation).toBeUndefined();
    expect(result.text.translationRequested).toBe(false);
  });

  test("resolves the requested translation and labels RTL", async () => {
    const t = setup();
    const { hadithId } = await seedLicensedHadith(t);
    await t.run(async (ctx) => {
      await ctx.db.insert("translations", {
        hadithId,
        language: "ur",
        content: "اردو ترجمہ",
        source: "official" as const,
        sourceLabel: "Official",
        status: "live" as const,
        isDefault: true,
        groundingUsed: false,
        createdAt: 3,
        updatedAt: 3,
      });
    });
    const result = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari",
      providerHadithId: "57",
      locale: "ur",
    });
    assert(result.status === "resolved" && result.text.visible, "Expected the licensed passage with visible text");
    expect(result.text.translationRequested).toBe(true);
    expect(result.text.translation).toEqual({
      language: "ur",
      content: "اردو ترجمہ",
      sourceKind: "official",
      sourceLabel: "Official",
      isRTL: true,
    });
    expect(result.text.translationFallback).toBe(false);
  });

  test("falls back from a regional locale to its base language, labeled", async () => {
    const t = setup();
    const { hadithId } = await seedLicensedHadith(t);
    await t.run(async (ctx) => {
      await ctx.db.insert("translations", {
        hadithId,
        language: "es",
        content: "Traducción al español",
        source: "official" as const,
        sourceLabel: "Official",
        status: "live" as const,
        isDefault: true,
        groundingUsed: false,
        createdAt: 3,
        updatedAt: 3,
      });
    });
    const result = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari",
      providerHadithId: "57",
      locale: "es-419",
    });
    assert(result.status === "resolved" && result.text.visible, "Expected the licensed passage with visible text");
    expect(result.text.translation).toEqual({
      language: "es",
      content: "Traducción al español",
      sourceKind: "official",
      sourceLabel: "Official",
      isRTL: false,
    });
    expect(result.text.translationRequested).toBe(true);
    expect(result.text.translationFallback).toBe(true);
  });

  test("an unsupported requested locale degrades to labeled provider English", async () => {
    const t = setup();
    await seedLicensedHadith(t);
    const result = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari",
      providerHadithId: "57",
      locale: "zz",
    });
    assert(result.status === "resolved" && result.text.visible, "Expected the licensed passage with visible text");
    expect(result.text.translation).toBeUndefined();
    expect(result.text.translationRequested).toBe(true);
    expect(result.text.translationFallback).toBe(true);
    expect(result.text.providerEnglish).toBe("A provider English rendering.");
  });

  test("an unverified license hides the text entirely", async () => {
    const t = setup();
    const license = await t.run(async (ctx) =>
      await ctx.db.insert("licenseRecords", {
        sourceKey: "sunnah_now",
        sourceName: "Sunnah.now",
        sourceUrl: "https://sunnah.now",
        terms: { kind: "unverified" as const },
        createdAt: 1,
        updatedAt: 1,
      }),
    );
    await t.run(async (ctx) => {
      const hadithId = await ctx.db.insert("hadiths", {
        provider: "sunnah_now" as const,
        providerHadithId: "57",
        collectionSlug: "bukhari",
        arabicText: "نَحْوُ نَصٍّ عَرَبِيٍّ",
        englishText: "Unverified provider fixture",
        referenceDisplay: "Bukhari · Hadith 57",
        collectionName: "Sahih al-Bukhari",
        licenseRecordId: license,
        createdAt: 2,
      });
      await ctx.db.insert("translations", {
        hadithId,
        language: "ur",
        content: "Unverified translation fixture",
        source: "official",
        sourceLabel: "Official",
        status: "live",
        isDefault: true,
        groundingUsed: false,
        createdAt: 3,
        updatedAt: 3,
      });
    });
    const result = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari",
      providerHadithId: "57",
      locale: "ur",
    });
    assert(result.status === "resolved", "Expected the unverified passage reference");
    expect(result.text).toEqual({ visible: false, translationRequested: true });
    expect(result.authenticity.kind).toBe("unverified");
  });

  test("a stale or removed hadith reports not_found with its route", async () => {
    const t = setup();
    const result = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari",
      providerHadithId: "9999",
    });
    expect(result).toEqual({
      status: "not_found",
      route: { collectionSlug: "bukhari", providerHadithId: "9999" },
    });
  });

  test("a malformed reference reports not_found without a route", async () => {
    const t = setup();
    await seedLicensedHadith(t);
    const result = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "Bukhari",
      providerHadithId: "57",
    });
    expect(result).toEqual({ status: "not_found", route: null });
  });

  test("a malformed position parameter degrades to the hadith start", async () => {
    const t = setup();
    await seedLicensedHadith(t);
    const malformed = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari",
      providerHadithId: "57",
      pos: "anchor:mid",
    });
    assert(malformed.status === "resolved", "Malformed position must not hide an existing passage");
    expect(malformed.canonicalId).toBe("sunnah_now:bukhari:57");
    expect(malformed.positionVersion).toBeUndefined();
    const wellFormed = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari",
      providerHadithId: "57",
      pos: "v12",
    });
    assert(wellFormed.status === "resolved", "Expected the valid position on the same passage");
    expect(wellFormed.canonicalId).toBe(malformed.canonicalId);
    expect(wellFormed.positionVersion).toBe(12);
  });

  test("resolved links carry volume and chapter canonical targets", async () => {
    const t = setup();
    await t.run(async (ctx) =>
      ctx.db.insert("hadiths", {
        provider: "sunnah_now" as const,
        canonicalId: "sunnah_now:muslim:100",
        providerHadithId: "100",
        collectionSlug: "muslim",
        volumeId: "3",
        chapterId: "12",
        chapterName: "The Book of Faith",
        arabicText: "نص",
        referenceDisplay: "Muslim · Hadith 100",
        collectionName: "Sahih Muslim",
        createdAt: 2,
      }),
    );
    const result = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "muslim",
      providerHadithId: "100",
    });
    assert(result.status === "resolved", "Expected the exact seeded volume and chapter");
    expect(result.canonicalId).toBe("sunnah_now:muslim:100");
    expect(result.volumeId).toBe("3");
    expect(result.chapterId).toBe("12");
    expect(result.chapterName).toBe("The Book of Faith");
  });

  test("pending translations are not shown", async () => {
    const t = setup();
    const { hadithId } = await seedLicensedHadith(t);
    await t.run(async (ctx) => {
      await ctx.db.insert("translations", {
        hadithId,
        language: "ur",
        content: "pending draft",
        source: "gemini_ai" as const,
        sourceLabel: "AI",
        status: "pending" as const,
        isDefault: true,
        groundingUsed: false,
        createdAt: 3,
        updatedAt: 3,
      });
    });
    const result = await t.query(api.hadiths.resolveCanonicalLink, {
      collectionSlug: "bukhari",
      providerHadithId: "57",
      locale: "ur",
    });
    assert(result.status === "resolved" && result.text.visible, "Expected the licensed passage with visible text");
    expect(result.text.translation).toBeUndefined();
    expect(result.text.translationRequested).toBe(true);
    expect(result.text.translationFallback).toBe(true);
    expect(result.text.providerEnglish).toBe("A provider English rendering.");
  });
});

describe("formatCanonicalHadithUrl", () => {
  test("builds the clean canonical URL used by share sheets", () => {
    expect(formatCanonicalHadithUrl("bukhari", "57")).toBe(
      "https://hadithly.app/hadith/bukhari/57",
    );
    expect(formatCanonicalHadithUrl("muslim", "4.5")).toBe(
      "https://hadithly.app/hadith/muslim/4.5",
    );
  });

  test("attaches validated locale and position parameters", () => {
    expect(
      formatCanonicalHadithUrl("bukhari", "57", {
        locale: "ur",
        positionVersion: 3,
      }),
    ).toBe("https://hadithly.app/hadith/bukhari/57?locale=ur&pos=v3");
    expect(formatCanonicalHadithUrl("bukhari", "57", { locale: "pt_BR" })).toBe(
      "https://hadithly.app/hadith/bukhari/57?locale=pt-BR",
    );
    expect(
      formatCanonicalHadithUrl("bukhari", "57", { locale: "not a locale" }),
    ).toBe("https://hadithly.app/hadith/bukhari/57");
  });

  test("rejects malformed slugs and ids instead of sharing them", () => {
    expect(() => formatCanonicalHadithUrl("Bukhari", "57")).toThrow();
    expect(() => formatCanonicalHadithUrl("bukhari", "0")).toThrow();
    expect(() => formatCanonicalHadithUrl("bukhari", "57/extra")).toThrow();
  });

  test("built URLs pass the F3 inbound routing contract", () => {
    const url = formatCanonicalHadithUrl("bukhari", "57");
    expect(parseCanonicalLink(url)).toEqual({
      collectionSlug: "bukhari",
      providerHadithId: "57",
    });
  });
});
