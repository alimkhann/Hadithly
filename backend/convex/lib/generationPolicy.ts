import { subscriptionAccess, type SubscriptionFields } from "./revenueCat";
import { v } from "convex/values";
import type { Infer } from "convex/values";
import type { Doc } from "../_generated/dataModel";
import { canonicalizeLocaleTag } from "./preferences";
import { textDigest } from "./evidenceReviewPolicy";
import { untrustedProviderDataBlock } from "./grounding";

export const GENERATION_MODEL = "gemini-2.5-flash-lite";
export const GENERATION_PROVIDER_SETTINGS = { temperature: 0.2, maxOutputTokens: 8192, thinkingBudget: 0 } as const;
export const GENERATION_PROMPT_VERSION = "q1-v3";
export const GENERATION_COMPARISON_VERSION = "comparisons-v1";
export const WINDOW_MS = 7 * 24 * 60 * 60 * 1000;
export const LEASE_MS = 120_000;
export const PROVIDER_TIMEOUT_MS = 40_000;
export const PRICING_VERSION = "gemini-2026-10-12";

export const generationReferenceBinding = v.object({
  translationId: v.id("translations"), publicationId: v.id("evidencePublicationRevisions"), contextSha256: v.string(),
});
export type GenerationReferenceBinding = Infer<typeof generationReferenceBinding>;

export const RELATED_TRANSLATION_LANGUAGES: Readonly<Record<string, readonly string[]>> = {
  kk: ["ky", "uz", "tr"], ky: ["kk", "uz", "tr"], uz: ["kk", "ky", "tr"], tr: ["kk", "ky", "uz"],
  ur: ["fa", "hi"], fa: ["ur"], hi: ["ur", "bn"], bn: ["hi"], id: ["ms"], ms: ["id"], ru: ["uk"], uk: ["ru"], "es-419": ["pt-BR"], "pt-BR": ["es-419"],
};

function monthlyMicroUsd(value: string) {
  if (!/^(?:\d+|\d*\.\d{1,6})$/.test(value)) return 0;
  const amount = Number(value);
  return amount <= 1000 ? Math.round(amount * 1_000_000) : 0;
}

export function monthlyGenerationSpendPolicy(now: number) {
  const date = new Date(now), start = Date.UTC(date.getUTCFullYear(), date.getUTCMonth(), 1);
  const next = Date.UTC(date.getUTCFullYear(), date.getUTCMonth() + 1, 1);
  const configured = process.env.AI_MONTHLY_ATTEMPT_LIMIT ?? "25000";
  const limit = /^\d+$/.test(configured) && Number(configured) <= 100_000 ? Number(configured) : 0;
  const budgetMicroUsd = monthlyMicroUsd(process.env.AI_MONTHLY_BUDGET_USD ?? "10");
  const freeLimit = Math.min(budgetMicroUsd, monthlyMicroUsd(process.env.AI_FREE_MONTHLY_BUDGET_USD ?? "2"));
  return { start, next, monthKey: String(start), limit, budgetMicroUsd, freeLimit };
}

/** These publishers' current permissions exclude AI processing, including references.
 * Metadata is not an authorization: every other source still needs its existing exact grant. */
export function aiProcessingProhibited(...metadata: (string | undefined)[]): boolean {
  return metadata.some(value => {
    if (!value) return false;
    const normalized = value.trim().toLowerCase();
    if (/(^|[.\-_/\s])(hadeethenc|islamhouse|islamcontent|rowad|nauan)([.\-_/\s]|$)/.test(normalized)) return true;
    return false;
  });
}

export function generationSourceAllowed(hadith: Doc<"hadiths">): boolean {
  return !aiProcessingProhibited(hadith.collectionSlug, hadith.collectionName) && !!hadith.arabicText.trim() && new TextEncoder().encode(untrustedProviderDataBlock(hadith)).byteLength <= 64_000;
}
const locales = new Set(["en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es-419", "pt-BR", "sw", "hi", "bn", "de", "it", "pl", "uk", "fa", "ms", "ha", "so", "zh-Hans", "ja", "ko"]);

export function translationLocaleApproved(locale: string, task: "legacy" | "hadith" | "explanation") {
  const approved = task === "legacy" ? process.env.AI_LEGACY_TRANSLATION_LOCALES
    : task === "explanation" ? process.env.AI_EXPLANATION_TRANSLATION_LOCALES : process.env.AI_V2_TRANSLATION_LOCALES;
  return approved?.split(",").includes(locale) === true;
}

export function generationLanguage(value: string): string {
  if (value.length > 35) throw new Error("INVALID_TRANSLATION_LANGUAGE");
  const language = canonicalizeLocaleTag(value);
  if (!language || !locales.has(language)) throw new Error("INVALID_TRANSLATION_LANGUAGE");
  return language;
}

export async function generationIdentity(hadith: Doc<"hadiths">, language: string, references: GenerationReferenceBinding[] = [],
  prompt: "q1-v2" | typeof GENERATION_PROMPT_VERSION = GENERATION_PROMPT_VERSION) {
  const sourceDigest = await textDigest(JSON.stringify([hadith.arabicText, hadith.englishText ?? null,
    hadith.narrator ?? null, hadith.referenceDisplay]));
  const canonicalId = `${hadith.provider}:${hadith.collectionSlug}:${hadith.providerHadithId}`;
  const baseKey = await textDigest(JSON.stringify([canonicalId, language, sourceDigest, GENERATION_MODEL, prompt]));
  const generationKey = references.length ? await textDigest(JSON.stringify([baseKey, GENERATION_COMPARISON_VERSION,
    references.map(reference => [reference.translationId, reference.publicationId, reference.contextSha256])])) : baseKey;
  return { generationKey, sourceDigest };
}

export function generationLimit(user: SubscriptionFields, now: number): 5 | 100 {
  return subscriptionAccess(user, now) !== null ? 100 : 5;
}

export function rollingAllowance(input: { now: number; limit: number; successes: number[]; reservations: number[] }) {
  const successes = input.successes.filter(time => time > input.now - WINDOW_MS && time <= input.now);
  const reservations = input.reservations.filter(time => time > input.now);
  const creditReleases = successes.map(time => time + WINDOW_MS).sort((a, b) => a - b);
  const releases = [...creditReleases, ...reservations].sort((a, b) => a - b);
  const count = releases.length;
  return { limit: input.limit, used: successes.length, reserved: reservations.length,
    remaining: Math.max(0, input.limit - count),
    retryAt: count >= input.limit ? releases[count - input.limit] ?? null : null,
    nextCreditAt: creditReleases[0] ?? null, windowMs: WINDOW_MS };
}

export const generationFailureReason = v.union(v.literal("service_unavailable"), v.literal("provider_error"),
  v.literal("invalid_response"), v.literal("completion_rejected"), v.literal("completion_error"));
export const telemetryValidator = v.object({ inputTokens: v.number(), outputTokens: v.number(), thinkingTokens: v.number(),
  tokenUsageKnown: v.boolean(), durationMs: v.number(), failureReason: v.optional(generationFailureReason) });

function validTokenCount(count: unknown): count is number {
  return typeof count === "number" && Number.isSafeInteger(count) && count >= 0 && count <= 2_000_000;
}

export function generationUsage(metadata?: {
  promptTokenCount?: number; candidatesTokenCount?: number; thoughtsTokenCount?: number;
}) {
  const input = metadata?.promptTokenCount;
  const output = metadata?.candidatesTokenCount;
  const thinking = metadata?.thoughtsTokenCount === undefined ? 0 : metadata.thoughtsTokenCount;
  return {
    inputTokens: validTokenCount(input) ? input : 0,
    outputTokens: validTokenCount(output) ? output : 0,
    thinkingTokens: validTokenCount(thinking) ? thinking : 0,
    tokenUsageKnown: validTokenCount(input) && input > 0 && validTokenCount(output) && output > 0 && validTokenCount(thinking),
  };
}

export function tokenCostMicroUsd(input: { inputTokens: number; outputTokens: number; thinkingTokens: number }) {
  for (const count of [input.inputTokens, input.outputTokens, input.thinkingTokens]) {
    if (!validTokenCount(count)) throw new Error("INVALID_COST_TELEMETRY");
  }
  return Math.ceil(input.inputTokens * 0.1 + (input.outputTokens + input.thinkingTokens) * 0.4);
}
