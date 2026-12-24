import { SHA256 } from "./layeredRelease";

export const semanticManifest = "0e74c1d617a6ebeeb5b03dc33346b5ccdca620e33417cb8f64198a685cc37ef7";

export const meaningLocales = ["en", "ru", "es"];
export const dailyMaximum = 250;

export function meaningWorker() {
  const host = process.env.HADITHLY_MEANING_HOST;
  const token = process.env.HADITHLY_MEANING_TOKEN;
  if (!host || !/^had70-private-[a-z0-9-]+\.[a-z0-9-]+\.workers\.dev$/.test(host) || !token) return null;
  return { host, token };
}

export function selectMatch(matches: unknown): string | null {
  if (!Array.isArray(matches) || matches.length < 2 || matches.length > 5) return null;
  const ids = new Set<string>();
  let previous = 1;
  for (const match of matches) {
    if (typeof match?.id !== "string" || !SHA256.test(match.id) || ids.has(match.id) ||
      !Number.isFinite(match.score) || match.score > previous || match.score < -1) return null;
    ids.add(match.id);
    previous = match.score;
  }
  const [first, second] = matches;
  const gap = first.score - second.score;
  if (first.score < 0.505 || gap < 0.035) return null;
  return "fawaz-" + first.id;
}
