/// <reference types="vite/client" />

import { convexTest } from "convex-test";
import { describe, expect, test } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";
import { normalizeHadith } from "./lib/sunnahNow";

const modules = import.meta.glob("./**/*.ts");

describe("canonical content cache", () => {
  test("shares one license record and never downgrades verified terms", async () => {
    const t = convexTest(schema, modules);
    const items = [
      normalizeHadith("bukhari", { id: "1" }),
      normalizeHadith("bukhari", { id: "2" }),
    ];

    await t.mutation(internal.hadiths.upsertPage, { items });
    const license = await t.run(async (ctx) =>
      await ctx.db.query("licenseRecords").unique(),
    );
    expect(license?.terms).toEqual({ kind: "unverified" });
    await t.run(async (ctx) => {
      if (!license) throw new Error("Missing license fixture");
      await ctx.db.patch(license._id, {
        terms: {
          kind: "verified",
          licenseName: "Fixture license",
          licenseUrl: "https://example.test/license",
          permitsDisplay: true,
          permitsRedistribution: false,
          permitsOfflineDistribution: false,
          verifiedAt: 2_000,
        },
      });
    });

    await t.mutation(internal.hadiths.upsertPage, { items: [items[0]] });
    const licenses = await t.run(async (ctx) =>
      await ctx.db.query("licenseRecords").collect(),
    );
    expect(licenses).toHaveLength(1);
    expect(licenses[0]?.terms).toMatchObject({
      kind: "verified",
      licenseName: "Fixture license",
    });
  });

  test("a refreshed provider snapshot cannot inherit omitted text, narrators or headings", async () => {
    const t = convexTest(schema, modules);
    const original = normalizeHadith("bukhari", {
      id: 6857,
      language: {
        ar: { text: "original", narrator: "old Arabic narrator" },
        en: { text: "old English", narrator: "old English narrator" },
      },
      metadata: {
        volume: { id: 5 },
        chapter: { id: 6, language: { en: { text: "old chapter" }, ar: { text: "old book" } } },
      },
    });
    const [hadithId] = await t.mutation(internal.hadiths.upsertPage, { items: [original] });
    const resolve = (locale: string) =>
      t.query(api.hadiths.resolveCanonicalLink, {
        collectionSlug: original.collectionSlug,
        providerHadithId: original.providerHadithId,
        locale,
      });
    const stored = () => t.run((ctx) => ctx.db.get(hadithId));
    const prior = await stored();
    const licenseId = prior?.licenseRecordId;
    if (!licenseId) throw new Error("Missing license fixture");
    const terms = {
      kind: "verified" as const,
      licenseName: "Fixture",
      licenseUrl: "https://example.test/license",
      permitsDisplay: true,
      permitsRedistribution: false,
      permitsOfflineDistribution: false,
      verifiedAt: 2_000,
    };
    await t.run(async (ctx) => {
      await ctx.db.insert("translations", {
        hadithId, language: "ru", content: "RU fixture", source: "official", sourceLabel: "Publisher",
        status: "live", isDefault: true, groundingUsed: false, createdAt: 1, updatedAt: 1,
      });
    });
    expect(await resolve("ru")).toMatchObject({ text: { visible: false } });
    await t.run((ctx) => ctx.db.patch(licenseId, { terms }));
    expect(await resolve("en")).toMatchObject({ text: { providerEnglish: "old English" } });

    await t.run((ctx) => ctx.db.patch(hadithId, { bookId: "legacy-5" }));
    const withoutLocator = normalizeHadith("bukhari", {
      id: 6857,
      language: { ar: { text: "revised" } },
    });
    await t.mutation(internal.hadiths.upsertPage, { items: [withoutLocator] });
    const refreshed = await stored();
    expect(refreshed).toMatchObject({
      _id: hadithId, createdAt: prior.createdAt, licenseRecordId: licenseId,
      bookId: "legacy-5", arabicText: "revised",
    });
    for (const stale of ["volumeId", "chapterId", "englishText", "narrator", "narratorAr", "bookName", "chapterName"]) {
      expect(refreshed).not.toHaveProperty(stale);
    }

    expect(await resolve("ru")).toMatchObject({
      canonicalId: "sunnah_now:bukhari:6857", license: terms,
      text: { arabicText: "revised", translation: { content: "RU fixture" }, translationFallback: false },
    });
    const revised = normalizeHadith("bukhari", {
      id: 6857,
      language: { ar: { text: "revised" } },
      metadata: { volume: { id: 5 }, chapter: { id: 7 } },
    });
    expect(await t.mutation(internal.hadiths.upsertPage, {
      items: [{ ...revised, bookId: "updated-5" }],
    })).toEqual([hadithId]);
    expect(await stored()).toMatchObject({
      createdAt: prior.createdAt, licenseRecordId: licenseId, arabicText: "revised",
      bookId: "updated-5", chapterId: "7",
    });
    expect((await t.run((ctx) => ctx.db.get(licenseId)))?.terms).toEqual(terms);
    expect(await resolve("ru")).toMatchObject({
      text: { translation: { content: "RU fixture" }, translationFallback: false },
    });
    const en = await resolve("en");
    if (en.status !== "resolved" || !en.text.visible) throw new Error("Expected visible source");
    expect(en.text.providerEnglish).toBeUndefined();
    expect(en.text.translation).toBeUndefined();
    const [row] = await t.query(internal.hadiths.listByVolume, {
      provider: "sunnah_now", collectionSlug: "bukhari", volumeId: "5",
    });
    expect([row.englishText, row.narrator, row.narratorAr, row.bookName, row.chapterName])
      .toEqual([undefined, undefined, undefined, undefined, undefined]);
  });
});
