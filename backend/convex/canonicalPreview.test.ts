import { convexTest } from "convex-test";
import { expect, test } from "vitest";
import { api, internal } from "./_generated/api";
import { normalizeHadith } from "./lib/sunnahNow";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");

test("a cached canonical link returns a source reference with no unverified text", async () => {
  const t = convexTest(schema, modules);
  const hadith = normalizeHadith("bukhari", {
    id: 57,
    metadata: { volume: { id: 1 }, chapter: { id: 2 } },
    language: { ar: { text: "Unlicensed fixture Arabic" }, en: { text: "Unlicensed fixture English", narrator: "Unlicensed fixture narrator" } },
  });
  await t.mutation(internal.hadiths.upsertPage, { items: [hadith] });
  const result = await t.query(api.hadiths.resolveCanonicalLink, {
    collectionSlug: "bukhari", providerHadithId: "57", locale: "kk", pos: "v12",
  });
  expect(result).toMatchObject({
    status: "resolved",
    canonicalId: "sunnah_now:bukhari:57",
    collectionSlug: "bukhari",
    collectionName: hadith.collectionName,
    referenceDisplay: hadith.referenceDisplay,
    volumeId: "1",
    chapterId: "2",
    positionVersion: 12,
    sourceName: "Sunnah.now",
    authenticity: { kind: "collection_scope", claimScope: "collection", normalizedGrade: "sahih" },
    license: { kind: "unverified" },
    text: { visible: false, translationRequested: true },
  });
  expect(JSON.stringify(result)).not.toContain("Unlicensed fixture");
});

test("malformed links and absent IDs remain distinct", async () => {
  const t = convexTest(schema, modules);
  const invalid = { collectionSlug: "bukhari", providerHadithId: "57/6" };
  const missing = { collectionSlug: "bukhari", providerHadithId: "57.6" };
  await expect(t.query(api.hadiths.resolveCanonicalLink, invalid)).resolves.toEqual({
    status: "not_found", route: null,
  });
  await expect(t.query(api.hadiths.resolveCanonicalLink, missing)).resolves.toEqual({
    status: "not_found", route: missing,
  });
});
