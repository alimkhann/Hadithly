import type { HadithProviderName } from "./contentPolicy";
import { canonicalizeLocaleTag } from "./preferences";

export const CANONICAL_LINK_HOST = "hadithly.app";
export const CANONICAL_LINK_PATH_PREFIX = "/hadith/";

/**
 * Collection slugs are lowercase kebab-case, at least two characters. The
 * seven supported collections (bukhari, muslim, …) all satisfy this.
 */
export const COLLECTION_SLUG_PATTERN = /^[a-z][a-z0-9-]{1,31}$/;

/**
 * Provider hadith ids are provider-assigned numbers ("57") or dotted
 * sub-references ("4.5"). Muslim also has a source introduction at ID 0.
 */
export const PROVIDER_HADITH_ID_PATTERN = /^[1-9][0-9]{0,11}(\.[0-9]{1,12})*$/;

function validReference(collectionSlug: string, providerHadithId: string): boolean {
  return (collectionSlug === "muslim" && providerHadithId === "0") ||
    PROVIDER_HADITH_ID_PATTERN.test(providerHadithId);
}

/**
 * The optional versioned-position parameter. F3 accepts a content-version
 * tag (`pos=v3`); a missing, malformed, or unknown version degrades to the
 * hadith start, never an error. R2 extends this with semantic anchors.
 */
export const POSITION_VERSION_PATTERN = /^v[0-9]{1,12}$/;

/** A resolved canonical path, or null when the link is malformed. */
export type ParsedCanonicalHadithPath = {
  collectionSlug: string;
  providerHadithId: string;
} | null;

/**
 * Parses the canonical path `/hadith/{collectionSlug}/{providerHadithId}`.
 * Rejects extra segments, a bare collection, empty ids, and unknown shapes.
 * A trailing slash is tolerated; everything else is malformed.
 */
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

function isProvider(value: string): value is HadithProviderName {
  return value === "sunnah_now" || value === "sunnah_com" || value === "local_dump";
}

export function parseCanonicalLink(
  url: string,
): (NonNullable<ParsedCanonicalHadithPath> & { provider?: HadithProviderName }) | null {
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    return null;
  }
  if (parsed.protocol !== "https:" || parsed.hostname !== CANONICAL_LINK_HOST) return null;
  const providers = parsed.searchParams.getAll("provider");
  let path = parsed.pathname;
  if (!path.startsWith(CANONICAL_LINK_PATH_PREFIX)) return null;
  const first = path.slice(CANONICAL_LINK_PATH_PREFIX.length).split("/")[0];
  if (isProvider(first)) {
    providers.push(first);
    path = CANONICAL_LINK_PATH_PREFIX + path.slice(CANONICAL_LINK_PATH_PREFIX.length + first.length + 1);
  }
  const route = parseCanonicalHadithPath(path);
  if (!route || providers.length === 0) return route;
  if (providers.length !== 1 || !isProvider(providers[0])) return null;
  return { ...route, provider: providers[0] };
}

export function formatCanonicalHadithUrl(
  collectionSlug: string,
  providerHadithId: string,
  params?: { provider: HadithProviderName } | { provider?: never; locale?: string; positionVersion?: number },
): string {
  if (!COLLECTION_SLUG_PATTERN.test(collectionSlug)) {
    throw new Error(`Invalid collection slug for canonical URL: ${collectionSlug}`);
  }
  if (!validReference(collectionSlug, providerHadithId)) {
    throw new Error(`Invalid provider hadith id for canonical URL: ${providerHadithId}`);
  }
  if (params?.provider !== undefined) {
    if (!isProvider(params.provider)) throw new Error("Invalid canonical provider");
    return `https://${CANONICAL_LINK_HOST}${CANONICAL_LINK_PATH_PREFIX}${params.provider}/${collectionSlug}/${providerHadithId}`;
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

/**
 * Normalizes the optional translation-locale parameter. Returns the
 * canonical BCP 47 tag, or null when absent/malformed — a hadith
 * translation never changes language silently, so an unsupported locale
 * degrades to the provider English text with a fallback label. Delegates
 * to the shared F2 tag canonicalizer so the contract has one owner.
 */
export function canonicalLocaleParam(raw: string | undefined | null): {
  requested: boolean;
  locale: string | null;
} {
  if (raw === undefined || raw === null || raw.length === 0) {
    return { requested: false, locale: null };
  }
  return { requested: true, locale: canonicalizeLocaleTag(raw) };
}

/**
 * Normalizes the optional versioned-position parameter. Returns the
 * content-version number when the tag is well-formed, null otherwise.
 * F3 always resolves the link to the hadith start; the validated version
 * tag exists so stale or future-positioned links degrade predictably.
 */
export function canonicalPositionParam(
  raw: string | undefined | null,
): number | null {
  if (raw === undefined || raw === null) return null;
  if (!POSITION_VERSION_PATTERN.test(raw)) return null;
  const version = Number(raw.slice(1));
  return Number.isSafeInteger(version) ? version : null;
}
