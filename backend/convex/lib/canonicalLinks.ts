
import { canonicalizeLocaleTag } from "./preferences";

export const CANONICAL_LINK_HOST = "hadithly.app";
export const CANONICAL_LINK_PATH_PREFIX = "/hadith/";

export const COLLECTION_SLUG_PATTERN = /^[a-z][a-z0-9-]{1,31}$/;

export const PROVIDER_HADITH_ID_PATTERN = /^[1-9][0-9]{0,11}(\.[0-9]{1,12})*$/;

function validReference(collectionSlug: string, providerHadithId: string): boolean {
  return (collectionSlug === "muslim" && providerHadithId === "0") ||
    PROVIDER_HADITH_ID_PATTERN.test(providerHadithId);
}

export const POSITION_VERSION_PATTERN = /^v[0-9]{1,12}$/;

export type ParsedCanonicalHadithPath = {
  collectionSlug: string;
  providerHadithId: string;
} | null;

export function parseCanonicalHadithPath(
  path: string,
): ParsedCanonicalHadithPath {
  const trimmed = path.endsWith("/") ? path.slice(0, -1) : path;
  if (!trimmed.startsWith(CANONICAL_LINK_PATH_PREFIX)) return null;
  const segments = trimmed
    .slice(CANONICAL_LINK_PATH_PREFIX.length)
    .split("/");
  if (segments.length !== 2) return null;
  const [collectionSlug, providerHadithId] = segments;
  if (!COLLECTION_SLUG_PATTERN.test(collectionSlug)) return null;
  if (!validReference(collectionSlug, providerHadithId)) return null;
  return { collectionSlug, providerHadithId };
}

export function parseCanonicalLink(
  url: string,
): ParsedCanonicalHadithPath {
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:") return null;
  if (parsed.hostname !== CANONICAL_LINK_HOST) return null;
  if (parsed.pathname.includes("%")) return null;
  return parseCanonicalHadithPath(parsed.pathname);
}

export function formatCanonicalHadithUrl(
  collectionSlug: string,
  providerHadithId: string,
  params?: { locale?: string; positionVersion?: number },
): string {
  if (!COLLECTION_SLUG_PATTERN.test(collectionSlug)) {
    throw new Error(`Invalid collection slug for canonical URL: ${collectionSlug}`);
  }
  if (!validReference(collectionSlug, providerHadithId)) {
    throw new Error(`Invalid provider hadith id for canonical URL: ${providerHadithId}`);
  }
  const base =
    `https://${CANONICAL_LINK_HOST}${CANONICAL_LINK_PATH_PREFIX}` +
    `${collectionSlug}/${providerHadithId}`;
  const search = new URLSearchParams();
  if (params?.locale !== undefined) {
    const locale = canonicalLocaleParam(params.locale);
    if (locale.locale !== null) search.set("locale", locale.locale);
  }
  if (
    params?.positionVersion !== undefined &&
    Number.isSafeInteger(params.positionVersion) &&
    params.positionVersion >= 0
  ) {
    search.set("pos", `v${params.positionVersion}`);
  }
  const query = search.toString();
  return query.length > 0 ? `${base}?${query}` : base;
}

export function canonicalLocaleParam(raw: string | undefined | null): {
  requested: boolean;
  locale: string | null;
} {
  if (raw === undefined || raw === null || raw.length === 0) {
    return { requested: false, locale: null };
  }
  return { requested: true, locale: canonicalizeLocaleTag(raw) };
}

export function canonicalPositionParam(
  raw: string | undefined | null,
): number | null {
  if (raw === undefined || raw === null) return null;
  if (!POSITION_VERSION_PATTERN.test(raw)) return null;
  const version = Number(raw.slice(1));
  return Number.isSafeInteger(version) ? version : null;
}
