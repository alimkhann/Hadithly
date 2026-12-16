import { expect, test } from "vitest";
import { normalizeHadith, parseSunnahNowHadiths, profileSunnahNowAssessmentFields } from "./sunnahNow";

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
