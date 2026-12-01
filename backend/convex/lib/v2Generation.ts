import { v, type Infer } from "convex/values";
import { GENERATION_MODEL, generationLanguage } from "./generationPolicy";
import { comparisonProvenance, translationTextDigest } from "./v2Translation";

export const V2_GENERATION_ENABLED = () => process.env.AI_ENABLE_V2_GENERATION === "true";
export function supportsV2GenerationLocale(locale: string) {
  try {
    return generationLanguage(locale) === locale;
  } catch {
    return false;
  }
}

const V2_PROMPT_VERSION = "v2-arabic-direct-1";
const V2_COMPARISON_VERSION = "v2-verified-comparison-1";
export const V2_ATTEMPT_LIMIT = 2;
export const V2_RETRY_DELAY_MS = 30_000;
export const V2_ATTEMPT_WINDOW_MS = 30 * 60_000;
export const V2_PRIVATE_RESULT_MS = 24 * 60 * 60_000;

export const v2GenerationTarget = v.object({
  collectionSlug: v.string(),
  contentVersion: v.string(),
  canonicalId: v.string(),
  locale: v.string(),
});
export type V2GenerationTarget = Infer<typeof v2GenerationTarget>;

export const v2GenerationJob = v.object({
  ...v2GenerationTarget.fields,
  grantId: v.id("v2TranslationProcessingGrants"),
  phase: v.union(v.literal("queued"), v.literal("verifying_source"), v.literal("generating"),
    v.literal("complete"), v.literal("failed"), v.literal("cancelled"), v.literal("superseded")),
  windowStartedAt: v.number(),
  windowAttempts: v.number(),
  sourceVerifiedAt: v.optional(v.number()),
  verifiedComparison: v.optional(comparisonProvenance),
  providerStartedAt: v.optional(v.number()),
  retryAt: v.optional(v.number()),
  result: v.optional(v.object({
    content: v.string(), expiresAt: v.number(), comparison: v.optional(comparisonProvenance),
  })),
});

export async function v2GenerationKey(originalKey: string, locale: string, grantId: string, comparisonSHA256?: string) {
  return translationTextDigest(JSON.stringify([
    "hadithly-generation-v2", "hadith-translation", originalKey, locale,
    GENERATION_MODEL, V2_PROMPT_VERSION, grantId,
    ...(comparisonSHA256 ? [V2_COMPARISON_VERSION, comparisonSHA256] : []),
  ]));
}
