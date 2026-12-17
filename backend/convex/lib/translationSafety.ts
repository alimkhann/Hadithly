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
