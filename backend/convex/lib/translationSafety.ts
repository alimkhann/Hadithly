import { parseTranslationPayload } from "./grounding";
import { injectionSuspected } from "./evidenceReviewPolicy";

function comparableText(text: string) {
  return text.normalize("NFKC").toLowerCase().replace(/[^\p{L}\p{N}]/gu, "");
}

export function usableTranslation(text: string, ...sources: (string | undefined)[]) {
  if (new TextEncoder().encode(text).byteLength > 24_000 || injectionSuspected(text) ||
    /[\u202a-\u202e\ud800-\udfff]|\p{Cc}/u.test(text.replace(/[\n\r\t]/g, ""))) return false;
  const visible = text.normalize("NFKC").replace(/\p{Cf}/gu, "");
  if (!/\p{L}/u.test(visible) || /https?:|www\.|reference\s*:\s*\d|(?:END_)?UNTRUSTED_\w+_DATA/i.test(visible)) return false;
  const normalized = comparableText(visible);
  return sources.every(source => {
    if (!source) return true;
    const witness = comparableText(source);
    return normalized !== witness && (witness.length < 20 || !normalized.includes(witness));
  });
}

const targetScripts: Record<string, RegExp> = {
  ru: /\p{Script=Cyrillic}/gu, kk: /\p{Script=Cyrillic}/gu, ky: /\p{Script=Cyrillic}/gu,
  hi: /\p{Script=Devanagari}/gu, bn: /\p{Script=Bengali}/gu, ur: /\p{Script=Arabic}/gu,
};

function matchesTargetScript(text: string, locale: string) {
  const script = targetScripts[locale];
  if (!script) return true;
  const letters = text.match(/\p{L}/gu)?.length ?? 0;
  return letters > 0 && (text.match(script)?.length ?? 0) * 2 > letters;
}

export function readerTranslation(
  response: { candidates?: { finishReason?: string }[]; text?: string }, locale: string,
  original: string, comparison?: string, fixture = false,
) {
  if (response.candidates?.length !== 1 || response.candidates[0].finishReason !== "STOP") return null;
  const payload = parseTranslationPayload(response.text ?? "", { requireComplete: true });
  if (!payload || payload.riskFlags.length || !usableTranslation(payload.translation, original, comparison) ||
    (!fixture && !matchesTargetScript(payload.translation, locale))) return null;
  const used = payload.usedReferenceIds;
  if (used.length && (!comparison || used.length !== 1 || used[0] !== "reference:0")) return null;
  return { translation: payload.translation, usedComparison: used.length === 1 };
}
