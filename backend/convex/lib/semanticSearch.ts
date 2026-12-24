import { SHA256 } from "./layeredRelease";

export const nawawiManifest = "0e74c1d617a6ebeeb5b03dc33346b5ccdca620e33417cb8f64198a685cc37ef7";

export const malikManifest = "653769abcf01d4717904256a1c1c19ee291a427b44df10dde89e807cb66100a9";
const nawawi = { name: "nawawi", locales: ["en", "ru", "es", "tr", "id", "hi", "bn"] } as const;
const malik = {
  name: "malik", locales: ["en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es", "pt", "sw", "hi", "bn"],
} as const;

export function meaningIndex(digest: string) {
  if (digest === nawawiManifest) return nawawi;
  if (digest === malikManifest) return malik;
  return null;
}

const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/;

export const dailyMaximum = 250;

export function meaningWorker() {
  const host = process.env.HADITHLY_MEANING_HOST;
  const token = process.env.HADITHLY_MEANING_TOKEN;
  if (!host || !/^had70-private-[a-z0-9-]+\.[a-z0-9-]+\.workers\.dev$/.test(host) || !token) return null;
  return { host, token };
}

export function selectMatch(matches: unknown, index: NonNullable<ReturnType<typeof meaningIndex>>["name"]): string | null {
  if (!Array.isArray(matches) || matches.length < 2 || matches.length > 5) return null;
  const format = index === "nawawi" ? SHA256 : uuid;
  const ids = new Set<string>();
  let previous = 1;
  for (const match of matches) {
    if (typeof match?.id !== "string" || !format.test(match.id) || ids.has(match.id) ||
      !Number.isFinite(match.score) || match.score > previous || match.score < -1) return null;
    ids.add(match.id);
    previous = match.score;
  }
  const [first, second] = matches;
  const gap = first.score - second.score;
  if (first.score < 0.505 || gap < 0.035) return null;
  return index === "nawawi" ? "fawaz-" + first.id : first.id;
}
