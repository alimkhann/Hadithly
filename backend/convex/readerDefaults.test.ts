/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { expect, test, vi } from "vitest";
import { api } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import schema from "./schema";
import { textDigest } from "./lib/evidenceReviewPolicy";
import { generationIdentity } from "./lib/generationPolicy";

test("reader defaults keep exact source and per-license decisions across fresh reads", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const terms = { kind: "verified", licenseName: "Fixture display", licenseUrl: "https://example.test/terms",
    permitsDisplay: true, permitsRedistribution: false, permitsOfflineDistribution: false, verifiedAt: 1 } as const;
  const fixture = await t.run(async ctx => {
    const insertLicense = (sourceKey: string) => ctx.db.insert("licenseRecords", {
      sourceKey, sourceName: "Fixture publisher", sourceUrl: "https://example.test/reference",
      terms, createdAt: 1, updatedAt: 1,
    });
    const licenseA = await insertLicense("fixture-a");
    const licenseB = await insertLicense("fixture-b");
    async function insert(number: string, licenseRecordId: Id<"licenseRecords">, legacy = false) {
      const canonicalId = `sunnah_now:bukhari:${number}`;
      const hadithId = await ctx.db.insert("hadiths", { provider: "sunnah_now", collectionSlug: "bukhari",
        providerHadithId: number, ...(legacy ? {} : { canonicalId }), licenseRecordId, arabicText: `Original ${number}`,
        collectionName: "Synthetic", referenceDisplay: `Synthetic ${number}`, createdAt: 1 });
      const hadith = await ctx.db.get(hadithId);
      if (!hadith) throw new Error("Missing fixture passage");
      const translationId = await ctx.db.insert("translations", {
        hadithId, language: "ru", content: `Exact translation ${number}`, source: "gemini_ai", sourceLabel: "AI",
        generationKey: (await generationIdentity(hadith, "ru")).generationKey,
        status: "live", isDefault: true, groundingUsed: false, createdAt: 1, updatedAt: 1,
      });
      return { canonicalId, hadithId, translationId };
    }
    const a = await insert("1", licenseA);
    const b = await insert("2", licenseB);
    const legacy = await insert("3", licenseA, true);
    const blocked = "Known meaning reversal";
    await ctx.db.insert("translations", { hadithId: a.hadithId, language: "ru", content: blocked,
      source: "official", sourceLabel: "Fixture", status: "live", isDefault: true, groundingUsed: false,
      createdAt: 1, updatedAt: 1 });
    await ctx.db.insert("firstReadingBlockedTexts", { locale: "ru", canonicalId: a.canonicalId,
      contentSha256: await textDigest(blocked), reason: "meaning_reversal", createdAt: 1 });
    return { licenseA, licenseB, a, b, legacy };
  });
  const { a, b, legacy, licenseB } = fixture;
  const absent = "sunnah_now:bukhari:4";
  const args = { hadithInternalIds: [legacy.canonicalId, b.canonicalId, a.canonicalId, absent, a.canonicalId], language: "ru" };
  const call = () => t.query(api.translations.getReaderDefaults, args);
  const summarize = (rows: Awaited<ReturnType<typeof call>>) => rows.map(row =>
    [row.hadithInternalId, row.translation?._id ?? null]);
  const expected = [
    [legacy.canonicalId, legacy.translationId], [b.canonicalId, b.translationId],
    [a.canonicalId, a.translationId], [absent, null],
  ];
  const network = vi.spyOn(globalThis, "fetch");
  try {
    const first = await call();
    expect(summarize(first)).toEqual(expected);
    expect(await t.withIdentity({ subject: "other-reader", tokenIdentifier: "fixture|other-reader" })
      .query(api.translations.getReaderDefaults, args)).toEqual(first);

    await t.run(ctx => ctx.db.patch(licenseB, { terms: { ...terms, permitsDisplay: false } }));
    expected[1][1] = null;
    expect(summarize(await call())).toEqual(expected);
    await t.run(ctx => ctx.db.patch(licenseB, { terms }));
    expected[1][1] = b.translationId;
    expect(summarize(await call())).toEqual(expected);
    await t.run(ctx => ctx.db.delete(licenseB));
    expected[1][1] = null;
    expect(summarize(await call())).toEqual(expected);

    await t.run(ctx => ctx.db.patch(a.hadithId, { arabicText: "Changed source content" }));
    expected[2][1] = null;
    expect(summarize(await call())).toEqual(expected);
    await t.run(ctx => ctx.db.delete(legacy.hadithId));
    expected[0][1] = null;
    expect(summarize(await call())).toEqual(expected);
    expect(network).not.toHaveBeenCalled();
  } finally {
    network.mockRestore();
  }
});
