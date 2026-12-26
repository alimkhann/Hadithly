import { v, type Infer } from "convex/values";
import { GENERATION_MODEL, GENERATION_PROVIDER_SETTINGS, generationLanguage } from "./generationPolicy";
import { isLocalContentBackend } from "./developmentContent";
import { comparisonProvenance, translationTextDigest } from "./v2Translation";

export const V2_GENERATION_ENABLED = () => process.env.AI_ENABLE_V2_GENERATION === "true";
// Legacy automatic means an isolated, synthetic test fixture only. Never let
// shipping clients interpret that value as a real provider request.
export const automaticRequest = { automatic: v.optional(v.literal(true)) };
export const backgroundRequest = { background: v.optional(v.literal(true)) };
export const backgroundGenerationEnabled = () =>
  V2_GENERATION_ENABLED() && process.env.AI_ENABLE_V2_BACKGROUND_GENERATION === "true" && !!process.env.GEMINI_API_KEY;

export function generationModeAllowed(target: V2GenerationTarget, automatic?: true, background?: true) {
  if (!automatic && !background) return true;
  if (automatic && background || !("schemaVersion" in target) || target.profile !== "arabic-direct-v1") return false;
  return automatic ? localAutomaticFixture() : backgroundGenerationEnabled();
}

export function localAutomaticFixture() {
  return isLocalContentBackend(process.env.CONVEX_CLOUD_URL) &&
    process.env.AI_LAYERED_AUTOMATIC_FIXTURE === "true" && process.env.AI_ALLOW_UNATTESTED_DEV === "true";
}

export function challengeKey(key: string, automatic?: true, background?: true) {
  const mode = automatic ? "local-fixture" : background ? "attested-background-v1" : null;
  return mode ? translationTextDigest(JSON.stringify([mode, key])) : key;
}

export function supportsV2GenerationLocale(locale: string) {
  try {
    return generationLanguage(locale) === locale;
  } catch {
    return false;
  }
}

const V2_PROMPT_VERSION = "v2-exact-witness-3";
const V2_COMPARISON_VERSION = "v2-verified-comparison-2";
export const V2_ATTEMPT_LIMIT = 2;
export const V2_RETRY_DELAY_MS = 30_000;
export const V2_ATTEMPT_WINDOW_MS = 30 * 60_000;
export const V2_PRIVATE_RESULT_MS = 24 * 60 * 60_000;

const legacyGenerationTarget = v.object({
  collectionSlug: v.string(),
  contentVersion: v.string(),
  canonicalId: v.string(),
  locale: v.string(),
});
export const layeredGenerationTarget = v.object({
  schemaVersion: v.literal(3),
  collectionId: v.string(),
  editionId: v.string(),
  arabicManifestSHA256: v.string(),
  canonicalId: v.string(),
  locale: v.string(),
  profile: v.union(v.literal("arabic-direct-v1"), v.literal("publisher-explanation-v1")),
});
export const v2GenerationTarget = v.union(legacyGenerationTarget, layeredGenerationTarget);
export type V2GenerationTarget = Infer<typeof v2GenerationTarget>;
export type LayeredGenerationTarget = Infer<typeof layeredGenerationTarget>;

const generationJobFields = {
  grantId: v.id("v2TranslationProcessingGrants"),
  phase: v.union(v.literal("queued"), v.literal("verifying_source"), v.literal("generating"),
    v.literal("complete"), v.literal("failed"), v.literal("cancelled"), v.literal("superseded")),
  windowStartedAt: v.number(),
  windowAttempts: v.number(),
  sourceVerifiedAt: v.optional(v.number()),
  verifiedComparison: v.optional(comparisonProvenance),
  providerStartedAt: v.optional(v.number()),
  retryAt: v.optional(v.number()),
  held: v.optional(v.literal(true)),
  result: v.optional(v.object({
    content: v.string(), expiresAt: v.number(), comparison: v.optional(comparisonProvenance),
  })),
};
export const v2GenerationJob = v.union(
  v.object({ ...legacyGenerationTarget.fields, ...generationJobFields }),
  v.object({ ...layeredGenerationTarget.fields, ...generationJobFields, ...automaticRequest, ...backgroundRequest, accountDigest: v.optional(v.string()) }),
);

export async function v2GenerationKey(originalKey: string, locale: string, grantId: string, comparisonSHA256?: string, layeredProfile?: LayeredGenerationTarget["profile"]) {
  const explanation = layeredProfile === "publisher-explanation-v1";
  return translationTextDigest(JSON.stringify([
    "hadithly-generation-v2", explanation ? "explanation-translation" : "hadith-translation", originalKey, locale,
    GENERATION_MODEL, explanation ? "publisher-explanation-2" : V2_PROMPT_VERSION, grantId, GENERATION_PROVIDER_SETTINGS,
    ...(layeredProfile ? [layeredProfile] : []),
    ...(comparisonSHA256 ? [V2_COMPARISON_VERSION, comparisonSHA256] : []),
  ]));
}
