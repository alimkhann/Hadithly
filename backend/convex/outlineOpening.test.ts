import { convexTest } from "convex-test";
import { expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import * as provider from "./lib/sunnahNow";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");

test("Reader opens concurrently from cache before one slow provider refresh completes", async () => {
  const t = convexTest(schema, modules);
  const args = { collectionSlug: "bukhari" };
  const cachedVolumes = [{ volumeId: "1", title: "Volume 1", hadithCount: 1 }];
  const refreshedVolumes = [{ ...cachedVolumes[0], firstChapterTitle: "Refreshed" }];
  await t.run((ctx) =>
    ctx.db.insert("collectionOutlines", { ...args, volumes: cachedVolumes, indexedAt: 123 }),
  );
  const cached = await t.query(api.collections.getOutline, args);
  let releaseProvider = () => {};
  const providerResponse = new Promise<typeof refreshedVolumes>((resolve) => {
    releaseProvider = () => resolve(refreshedVolumes);
  });
  let providerStarted = () => {};
  const providerStart = new Promise<"provider">((resolve) => {
    providerStarted = () => resolve("provider");
  });

  vi.useFakeTimers();
  vi.setSystemTime(new Date("2026-11-28T10:03:08Z"));
  const refresh = vi.spyOn(provider, "buildCollectionOutline").mockImplementation(() => {
    providerStarted();
    return providerResponse;
  });
  const open = () => t.action(api.actions.hadithData.getCollectionOutline, args);
  const openings = Promise.all([open(), open()]);
  try {
    expect(await Promise.race([openings, providerStart])).toEqual([cached, cached]);
    await vi.advanceTimersByTimeAsync(0);
    expect(await providerStart).toBe("provider");
    expect(await open()).toEqual(cached);
    releaseProvider();
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    expect(refresh).toHaveBeenCalledExactlyOnceWith("bukhari");
    expect((await open())?.volumes).toEqual(refreshedVolumes);
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    expect(refresh).toHaveBeenCalledTimes(1);
  } finally {
    releaseProvider();
    await openings;
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    vi.useRealTimers();
    refresh.mockRestore();
  }
});

test("Reader pages keep the old record and supply identity and authenticity for current clients", async () => {
  const t = convexTest(schema, modules);
  const collectionSlug = "bukhari";
  const volumeId = "1";
  const known = provider.normalizeHadith(collectionSlug, {
    id: 1,
    metadata: {
      volume: { id: volumeId },
      chapter: { id: "1", language: { ar: { text: "باب اختبار" }, en: { text: "Fixture chapter" } } },
    },
    language: { ar: { text: "نص اختبار" }, en: { text: "Fixture text", narrator: "Fixture narrator" } },
  });
  const unknown = {
    ...known, providerHadithId: "2", authenticityAppliesTo: "hadith",
    authenticityConfidence: "source_provided", authenticitySource: "Legacy label",
  } as const;
  const ids = await t.mutation(internal.hadiths.upsertPage, { items: [known, unknown] });
  await t.mutation(internal.collections.upsertOutline, {
    collectionSlug,
    volumes: [{ volumeId, title: "Volume 1", hadithCount: 2 }],
  });
  const page = await t.action(api.actions.hadithData.getReaderPage, { collectionSlug, volumeId });
  expect(page.items).toMatchObject([
    {
      ...known, _id: ids[0], canonicalId: "sunnah_now:bukhari:1",
      authenticity: {
        kind: "collection_scope", claimScope: "collection", normalizedGrade: "sahih",
        sourceName: "Sunnah.now", sourceUrl: "https://sunnah.now",
        verificationMethod: "manual_collection_mapping",
      },
    },
    {
      ...unknown, _id: ids[1], canonicalId: "sunnah_now:bukhari:2",
      authenticity: {
        kind: "unverified", claimScope: "none", verificationMethod: "unavailable",
      },
    },
  ]);
  expect(page.items[1].authenticity).not.toHaveProperty("normalizedGrade");
});
