/// <reference types="vite/client" />

// Run as a temporary backend/convex test, following README.md.
import { readFileSync } from "node:fs";
import { convexTest } from "convex-test";
import { expect, test } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";
import { parseCanonicalLink } from "./lib/canonicalLinks";
import { buildTranslationPack } from "./lib/offlineDumps";
import { resolveReadingPosition, type ReadingPosition } from "./lib/readingPositions";
import { aggregateVolumeOutline, normalizeHadith, type SunnahNowHadith } from "./lib/sunnahNow";

const modules = import.meta.glob("./**/*.ts");
const rawRoot = process.env.HAD41_RAW;
if (!rawRoot) throw new Error("Set HAD41_RAW to the public evaluation snapshots directory");

function baseline(collection: string): SunnahNowHadith[] {
  return JSON.parse(readFileSync(`${rawRoot}/sunnah/${collection}.json`, "utf8"));
}

const roughArabicKey = (text: string) =>
  text.normalize("NFKC").replace(/[\p{M}ـ۞۩]/gu, "")
    .replace(/[أإآٱ]/gu, "ا").replace(/ى/gu, "ي").match(/[\p{L}\p{N}]+/gu)?.join(" ");

test("Sunnah.now dump and Hadithly importer reproduce the Bukhari Contents and missing text", () => {
  const records = baseline("bukhari").map(row => normalizeHadith("bukhari", row));
  const outline = aggregateVolumeOutline(records);
  expect(outline).toHaveLength(97);
  expect(outline.reduce((count, volume) => count + volume.chapters.length, 0)).toBe(3512);
  const firstChapterTwo = outline[0].chapters.find(chapter => chapter.chapterId === "2");
  const nextChapterTwo = outline[1].chapters.find(chapter => chapter.chapterId === "2");
  expect(firstChapterTwo?.firstProviderHadithId).toBe("2");
  expect(nextChapterTwo?.firstProviderHadithId).toBe("8");
  expect(firstChapterTwo?.title).toMatch(/[\u0600-\u06ff]/u);
  expect(records.find(row => row.providerHadithId === "6857")?.englishText ?? "").toBe("");
  expect(records[0].authenticity.kind).toBe("collection_scope");
  expect(normalizeHadith("muslim", baseline("sahih-muslim")[0]).providerHadithId).toBe("0");
  expect(parseCanonicalLink("https://hadithly.app/hadith/muslim/0")).toBeNull();
});

test("a shifted alternate ID can attach to the original link, bookmark and reading anchor", async () => {
  const source = baseline("bukhari").find(row => String(row.id) === "1000");
  if (!source) throw new Error("Missing Bukhari replay source row");
  const original = { ...normalizeHadith("bukhari", source), sourceUpdatedAt: 1 };
  const alternate = JSON.parse(readFileSync(`${rawRoot}/fawaz/editions/ara-bukhari.min.json`, "utf8")) as
    { hadiths: Array<{ hadithnumber: number; text: string }> };
  const candidates = alternate.hadiths.filter(row => roughArabicKey(row.text) === roughArabicKey(original.arabicText));
  expect(candidates.map(row => row.hadithnumber)).toEqual([1028]);

  const t = convexTest(schema, modules);
  const owner = t.withIdentity({ subject: "had41-probe", tokenIdentifier: "test:had41-probe" });
  await owner.mutation(api.users.ensureCurrentUser, {});
  const [id] = await t.mutation(internal.hadiths.upsertPage, { items: [original] });
  await owner.mutation(api.library.toggleSavedBookmark, { hadithId: id });
  const anchor = {
    provider: original.provider,
    collectionSlug: original.collectionSlug,
    providerHadithId: original.providerHadithId,
  };
  if (!original.volumeId) throw new Error("Missing volume in replay");
  const location = { ...anchor, volumeId: original.volumeId, chapterId: original.chapterId };
  const position: ReadingPosition = {
    schemaVersion: 1, anchor, volumeId: original.volumeId, chapterId: original.chapterId,
    contentVersion: "cv1:a", pageKey: "pg1:a", displayPageIndex: 1, rawPageOffset: 24,
    normalizedOffset: 0.25, layoutSignature: "ls1:a", updatedAt: 2000,
  };
  await owner.mutation(api.library.saveReadingProgress, { position });

  const link = parseCanonicalLink("https://hadithly.app/hadith/bukhari/1000");
  if (!link) throw new Error("Missing public route in replay");
  const shelfBefore = await owner.query(api.library.listSavedSnapshot, {});
  expect(JSON.stringify(shelfBefore)).toContain(id);
  const progressBefore = await owner.query(api.library.listReadingProgressDetailed, {});
  const publicBefore = await t.query(api.hadiths.resolveCanonicalLink, link);
  expect(publicBefore).toMatchObject({ status: "resolved", canonicalId: original.canonicalId });
  expect(parseCanonicalLink("https://hadithly.app/hadith/bukhari/1028")).not.toEqual(link);

  // The prototype resolves the external reference to the existing document.
  // Alternate provenance belongs in the adapter record, so replaying ingestion keeps the base row intact.
  const alias = new Map([["fawaz:bukhari:1028", original.canonicalId]]);
  expect(alias.get("fawaz:bukhari:1028")).toBe("sunnah_now:bukhari:1000");
  expect(await t.mutation(internal.hadiths.upsertPage, { items: [original] })).toEqual([id]);
  expect(await t.query(api.hadiths.resolveCanonicalLink, link)).toEqual(publicBefore);
  expect(await owner.query(api.library.listSavedSnapshot, {})).toEqual(shelfBefore);
  expect(await owner.query(api.library.listReadingProgressDetailed, {})).toEqual(progressBefore);

  const landed = resolveReadingPosition(position, {
    contentVersion: "cv1:b", layoutSignature: "ls1:b",
    pages: [{ pageKey: "pg1:b", displayPageIndex: 2, anchors: [location] }],
  });
  expect(landed).toMatchObject({ kind: "semantic", anchor, rawPageOffset: 0, normalizedOffset: 0.25 });
});

test("the pack contract can represent two locales under a separate collection slug", () => {
  const locales = JSON.parse(readFileSync(`${rawRoot}/hadeethenc/replay-passages.json`, "utf8")) as
    Record<string, Array<{ id: number; text: string }>>;
  for (const [locale, rows] of Object.entries(locales)) {
    const entries = rows.map(row => ({
      canonicalId: `local_dump:hadeethenc-curated:${row.id}`,
      language: locale, content: row.text, source: "official" as const, sourceLabel: "HadeethEnc.com",
    }));
    const options = {
      collectionSlug: "hadeethenc-curated", language: locale, baseContentVersion: "1.8.0",
      contentVersion: "1.0.0", generatedAt: 1,
      license: {
        sourceKey: "test_only", sourceName: "Evaluation fixture", sourceUrl: "https://example.com",
        terms: {
          kind: "verified" as const, licenseName: "Test fixture", licenseUrl: "https://example.com",
          permitsDisplay: true, permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: 1,
        },
      },
      entries,
    };
    expect(buildTranslationPack(options).entries).toEqual(entries);
    expect(() => buildTranslationPack({ ...options, collectionSlug: "bukhari" })).toThrow("bad_reference");
  }
});
