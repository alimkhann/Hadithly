/// <reference types="vite/client" />
import { convexTest } from "convex-test";
import { afterEach, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";
import { normalizeHadith } from "./lib/sunnahNow";

const generateContent = vi.hoisted(() => vi.fn());
vi.mock("@google/genai", async importOriginal => {
  const actual = await importOriginal<typeof import("@google/genai")>();
  return { ...actual, GoogleGenAI: class { models = { generateContent }; } };
});

afterEach(() => {
  generateContent.mockReset();
  vi.unstubAllEnvs();
});
async function fixture() {
  vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud");
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const [hadithId] = await t.mutation(internal.hadiths.upsertPage, { items: [normalizeHadith("bukhari", { id: "7" })] });
  await t.run(ctx => ctx.db.patch(hadithId, { arabicText: "نص عربي" }));
  await t.mutation(internal.migrations.confirmSunnahNowDevelopmentLicense, {});
  return { t, hadithId };
}

test.each(["missing", "dangling"])("repairs a %s link and admits generation once", async kind => {
  const { t, hadithId } = await fixture();
  await t.run(async ctx => {
    if (kind === "missing") await ctx.db.patch(hadithId, { licenseRecordId: undefined });
    else {
      const id = await ctx.db.insert("licenseRecords", { sourceKey: "obsolete", sourceName: "Obsolete", sourceUrl: "", terms: { kind: "unverified" }, createdAt: 0, updatedAt: 0 });
      await ctx.db.patch(hadithId, { licenseRecordId: id });
      await ctx.db.delete(id);
    }
  });
  expect(await t.query(internal.migrations.inspectBukhariSevenLicense, {})).toMatchObject({ pointer: kind, linkedSourceKey: null, linkedTermsKind: null, matchesCanonicalSourceLicense: false });
  expect(await t.mutation(internal.quotas.admit, { hadithId, language: "ru", signal: "service" })).toMatchObject({ kind: "rejected", code: "AI_SOURCE_UNAVAILABLE" });
  expect(await t.mutation(internal.migrations.repairBukhariSevenLicense, {})).toBe("repaired");
  expect(await t.mutation(internal.migrations.repairBukhariSevenLicense, {})).toBe("already_linked");
  expect(await t.query(internal.migrations.inspectBukhariSevenLicense, {})).toMatchObject({ pointer: "linked", linkedSourceKey: "sunnah_now", linkedTermsKind: "verified", matchesCanonicalSourceLicense: true });
  expect(await t.mutation(internal.quotas.admit, { hadithId, language: "ru", signal: "service" })).toMatchObject({ kind: "claimed", references: [] });
});

test("Russian Bukhari 7 generation preserves Free allowance until the source link is repaired", async () => {
  vi.stubEnv("AI_ALLOW_UNATTESTED_DEV", "true");
  vi.stubEnv("AI_LEGACY_TRANSLATION_LOCALES", "ru");
  vi.stubEnv("GEMINI_API_KEY", "fixture-not-real");
  const { t, hadithId } = await fixture();
  const free = t.withIdentity({ subject: "bukhari-license-free", tokenIdentifier: "fixture:bukhari-license-free" });
  await free.mutation(api.users.ensureCurrentUser, {});
  await t.run(ctx => ctx.db.patch(hadithId, { licenseRecordId: undefined }));

  const input = { hadithInternalId: "sunnah_now:bukhari:7", targetLanguage: "ru" };
  const read = (language: string) =>
    t.query(api.translations.getReaderDefaults, { hadithInternalIds: [input.hadithInternalId], language });
  const allowance = () => free.query(api.quotas.getTranslationAllowance, {});
  const generate = async () => {
    const { challengeId } = await free.mutation(api.generationIntegrity.beginChallenge, input);
    return free.action(api.actions.ai.translateHadith, { ...input, challengeId, proof: { kind: "unavailable" } });
  };

  expect(await read("ru")).toEqual([{ hadithInternalId: input.hadithInternalId, translation: null }]);
  await expect(t.action(api.actions.ai.translateHadith, input)).rejects.toThrow("Unauthenticated");
  await expect(free.action(api.actions.ai.translateHadith, input)).rejects.toThrow("AI_INTEGRITY_REQUIRED");
  await expect(generate()).rejects.toThrow("AI_SOURCE_UNAVAILABLE");
  expect(generateContent).not.toHaveBeenCalled();
  expect(await allowance()).toMatchObject({ limit: 5, used: 0, reserved: 0, remaining: 5 });

  expect(await t.mutation(internal.migrations.repairBukhariSevenLicense, {})).toBe("repaired");
  generateContent.mockResolvedValue({
    candidates: [{ finishReason: "STOP" }],
    text: JSON.stringify({
      translation: "Тестовый перевод.", confidence: 0.9, riskFlags: [], glossaryNotes: [], usedReferenceIds: [],
    }),
    usageMetadata: { promptTokenCount: 100, candidatesTokenCount: 50 },
  });
  const generated = await generate();
  expect(generated).toMatchObject({ cached: false, translation: "Тестовый перевод." });
  expect(await read("ru")).toMatchObject([{ translation: { _id: generated.translationId, language: "ru" } }]);
  expect(await read("ur")).toEqual([{ hadithInternalId: input.hadithInternalId, translation: null }]);
  expect(await free.action(api.actions.ai.translateHadith, input)).toMatchObject({
    cached: true, translationId: generated.translationId,
  });
  expect(generateContent).toHaveBeenCalledTimes(1);
  expect(await allowance()).toMatchObject({ limit: 5, used: 1, reserved: 0, remaining: 4 });
});

test("refuses to replace a valid different binding", async () => {
  const { t, hadithId } = await fixture();
  const otherId = await t.run(async ctx => {
    const id = await ctx.db.insert("licenseRecords", { sourceKey: "other", sourceName: "Other", sourceUrl: "", terms: { kind: "unverified" }, createdAt: 0, updatedAt: 0 });
    await ctx.db.patch(hadithId, { licenseRecordId: id });
    return id;
  });
  await expect(t.mutation(internal.migrations.repairBukhariSevenLicense, {})).rejects.toThrow("EXISTING_LICENSE_BINDING");
  expect((await t.run(ctx => ctx.db.get(hadithId)))?.licenseRecordId).toBe(otherId);
});

test("rejects unknown deployments and an unverified canonical source", async () => {
  const { t } = await fixture();
  vi.stubEnv("CONVEX_CLOUD_URL", "https://unknown.convex.cloud");
  await expect(t.query(internal.migrations.inspectBukhariSevenLicense, {})).rejects.toThrow("DEVELOPMENT_ONLY");
  await expect(t.mutation(internal.migrations.repairBukhariSevenLicense, {})).rejects.toThrow("DEVELOPMENT_ONLY");
  vi.stubEnv("CONVEX_CLOUD_URL", "https://festive-cobra-664.eu-west-1.convex.cloud");
  const license = await t.query(internal.offlineDumps.getLicenseBySourceKey, { sourceKey: "sunnah_now" });
  if (!license) throw new Error("Missing source");
  await t.run(ctx => ctx.db.patch(license._id, { terms: { kind: "unverified" } }));
  await expect(t.mutation(internal.migrations.repairBukhariSevenLicense, {})).rejects.toThrow("SOURCE_LICENSE_UNAVAILABLE");
});
