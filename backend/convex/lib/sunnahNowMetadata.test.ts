import { afterEach, expect, test, vi } from "vitest";
import { fetchReaderPage, fetchVolumeSample, normalizeHadith, parseSunnahNowHadiths, profileSunnahNowAssessmentFields } from "./sunnahNow";

const passage = {
  id: 7,
  metadata: {
    volume: { id: 1, language: { ar: { text: "المجلد الأول" } } },
    chapter: { id: 2, language: { ar: { text: "باب" }, al: { text: "Kapitulli" } } },
  },
  language: { ar: { text: "النص" }, en: { text: "The text" }, al: { text: "Teksti" } },
};

test("keeps optional sourced heading text and documented additional languages in the parsed payload", () => {
  const [row] = parseSunnahNowHadiths([passage]);
  expect(row.metadata?.volume?.language?.ar?.text).toBe("المجلد الأول");
  expect(row.metadata?.chapter?.language?.al?.text).toBe("Kapitulli");
  expect(row.language?.al?.text).toBe("Teksti");
  expect(normalizeHadith("abu-dawood", row)).toMatchObject({
    provider: "sunnah_now", providerHadithId: "7", volumeId: "1", chapterId: "2",
    arabicText: "النص", englishText: "The text",
  });
});

test("profiles assessment field shapes without retaining unverified values or promoting them", () => {
  const unverified = {
    ...passage, grades: [{ authority: "private-assertion", label: "sahih" }],
    metadata: { ...passage.metadata, grade: "ambiguous" },
    language: { ...passage.language, ar: { ...passage.language.ar, authenticity: {} } },
  };
  const profile = profileSunnahNowAssessmentFields([passage, unverified]);
  expect(profile).toEqual({
    rows: 2,
    fields: [
      { path: "grades", shape: "array", rows: 1 },
      { path: "language.*.authenticity", shape: "object", rows: 1 },
      { path: "metadata.grade", shape: "string", rows: 1 },
    ],
  });
  expect(normalizeHadith("abu-dawood", parseSunnahNowHadiths([unverified])[0]).authenticity)
    .toEqual(normalizeHadith("abu-dawood", parseSunnahNowHadiths([passage])[0]).authenticity);
});

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
});

test("reads Muslim zero only from the collection-scoped list, never from the global-ID detail route", async () => {
  vi.stubEnv("SUNNAH_NOW_API_KEY", "test-key");
  vi.stubEnv("SUNNAH_NOW_BASE_URL", "https://provider.invalid");
  const request = vi.fn(async (url: string, _init: RequestInit) => {
    const path = new URL(url).pathname;
    if (path === "/api/early-access/book/muslim/hadith") {
      return Response.json([{ ...passage, id: 0 }]);
    }
    return Response.json({ ...passage, id: 1 });
  });
  vi.stubGlobal("fetch", request);

  const result = await fetchReaderPage({ collectionSlug: "muslim", pageSize: 1 });
  expect(result.items).toMatchObject([{ collectionSlug: "muslim", providerHadithId: "0" }]);
  expect(request.mock.calls).toEqual([["https://provider.invalid/api/early-access/book/muslim/hadith?page=1&pageSize=1", expect.any(Object)]]);
});

test("does not publish a Daily sample that disagrees with the requested volume", async () => {
  vi.stubEnv("SUNNAH_NOW_API_KEY", "test-key");
  vi.stubEnv("SUNNAH_NOW_BASE_URL", "https://provider.invalid");
  const request = vi.fn(async (_url: string, _init: RequestInit) => Response.json([{
    ...passage, metadata: { ...passage.metadata, volume: { id: 2 } },
  }]));
  vi.stubGlobal("fetch", request);

  await expect(fetchVolumeSample({ collectionSlug: "bukhari", volumeId: "1" }))
    .rejects.toThrow("outside the requested volume");
  expect(request.mock.calls).toEqual([["https://provider.invalid/api/early-access/book/bukhari/volume/1", expect.any(Object)]]);
});

test("keeps the requested Daily volume sample on the existing scoped route", async () => {
  vi.stubEnv("SUNNAH_NOW_API_KEY", "test-key");
  vi.stubEnv("SUNNAH_NOW_BASE_URL", "https://provider.invalid");
  const request = vi.fn(async (_url: string, _init: RequestInit) => Response.json([passage]));
  vi.stubGlobal("fetch", request);

  await expect(fetchVolumeSample({ collectionSlug: "bukhari", volumeId: "1" }))
    .resolves.toMatchObject([{ collectionSlug: "bukhari", volumeId: "1", providerHadithId: "7" }]);
  expect(request.mock.calls).toEqual([["https://provider.invalid/api/early-access/book/bukhari/volume/1", expect.any(Object)]]);
});
