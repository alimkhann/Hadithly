/**
 * Sunnah.now provider logic, adapted from legacy packages/hadith-provider.
 * Pure TypeScript (no Node APIs) so Node actions can import it directly.
 *
 * Only Convex actions make provider requests.
 * The API key lives in Convex env vars (SUNNAH_NOW_API_KEY) and never
 * reaches a client.
 */

import {
  READER_COLLECTIONS,
  SUNNAH_NOW_LICENSE_RECORD,
  authenticityForProviderHadith,
  canonicalHadithIdentity,
  passageAuthenticity,
} from "./contentPolicy";
import { compareProviderHadithIds } from "./offlineDumps";
import type {
  AuthenticityClaim,
  HadithProviderName,
  LicenseRecordDescriptor,
} from "./contentPolicy";

export type { HadithProviderName } from "./contentPolicy";

export type HadithRecord = {
  provider: HadithProviderName;
  canonicalId: string;
  providerHadithId: string;
  collectionSlug: string;
  volumeId?: string;
  chapterId?: string;
  arabicText: string;
  englishText?: string;
  narrator?: string;
  narratorAr?: string;
  referenceDisplay: string;
  collectionName: string;
  bookName?: string;
  chapterName?: string;
  authenticity: AuthenticityClaim;
  licenseRecord: LicenseRecordDescriptor;
};

export type SunnahNowBook = {
  collection: string;
  slug: string;
};

type SunnahNowLanguageText = {
  text?: string;
  narrator?: string;
};

type SunnahNowHeading = {
  id?: number | string;
  language?: Record<string, SunnahNowLanguageText>;
};

export type SunnahNowHadith = {
  id: number | string;
  metadata?: {
    volume?: SunnahNowHeading;
    chapter?: SunnahNowHeading;
  };
  language?: Record<string, SunnahNowLanguageText>;
};

const COLLECTION_NAMES: Record<string, string> = {
  "abu-dawood": "Abu Dawood",
  bukhari: "Sahih al-Bukhari",
  "ibn-majah": "Ibn Majah",
  "mishkat-al-masabih": "Mishkat al-Masabih",
  muslim: "Sahih Muslim",
  "sunan-nasai": "Sunan an-Nasa'i",
  tirmidhi: "Jami` at-Tirmidhi",
};

export const DEFAULT_COLLECTION_ORDER = READER_COLLECTIONS;

export function createInternalHadithId(
  provider: HadithProviderName,
  collectionSlug: string,
  providerHadithId: string,
) {
  return canonicalHadithIdentity({
    provider,
    collectionSlug,
    providerHadithId,
  }).canonicalId;
}

export function parseInternalHadithId(internalId: string): {
  provider: HadithProviderName;
  collectionSlug: string;
  providerHadithId: string;
} | null {
  const parts = internalId.split(":");
  if (parts.length !== 3) return null;
  const [provider, collectionSlug, providerHadithId] = parts;
  if (
    provider !== "sunnah_now" &&
    provider !== "sunnah_com" &&
    provider !== "local_dump"
  ) {
    return null;
  }
  return { provider, collectionSlug, providerHadithId };
}

export function collectionName(slug: string) {
  return COLLECTION_NAMES[slug] ?? slug;
}

type SunnahNowEndpoint =
  | { kind: "books" }
  | { kind: "collection"; collectionSlug: string }
  | { kind: "volume"; collectionSlug: string; volumeId: string };

async function request(
  endpoint: SunnahNowEndpoint,
  pagination?: { page: number; pageSize: number },
): Promise<unknown> {
  const path = endpointPath(endpoint);
  const query = pagination
    ? "?" + new URLSearchParams({ page: String(pagination.page), pageSize: String(pagination.pageSize) })
    : "";
  const apiKey = process.env.SUNNAH_NOW_API_KEY;
  if (!apiKey) {
    throw new Error("SUNNAH_NOW_API_KEY is not configured");
  }
  const baseUrl = process.env.SUNNAH_NOW_BASE_URL ?? "https://api.sunnah.now";
  const response = await fetch(`${baseUrl}${path}${query}`, {
    headers: {
      "X-API-Key": apiKey,
      accept: "application/json",
    },
  });

  if (!response.ok) {
    throw new Error(`Sunnah.now request failed with HTTP ${response.status}`);
  }

  const body: unknown = await response.json();
  return body;
}

export async function fetchBooks(): Promise<SunnahNowBook[]> {
  return parseBooks(await request({ kind: "books" }));
}

export function normalizeHadith(
  collectionSlug: string,
  hadith: SunnahNowHadith,
): HadithRecord {
  const providerHadithId = String(hadith.id);
  const identity = canonicalHadithIdentity({
    provider: "sunnah_now",
    collectionSlug,
    providerHadithId,
  });
  const language = hadith.language ?? {};
  const chapterLanguage = hadith.metadata?.chapter?.language ?? {};
  const arabicText = language.ar?.text ?? "";
  const englishText = language.en?.text;
  const narrator = language.en?.narrator;
  const narratorAr = language.ar?.narrator;
  const chapterName = chapterLanguage.en?.text || chapterLanguage.ar?.text;
  const chapterArabicName = chapterLanguage.ar?.text;
  const collection = collectionName(collectionSlug);

  const volumeId = optionalString(hadith.metadata?.volume?.id);
  const chapterId = optionalString(hadith.metadata?.chapter?.id);
  return {
    ...identity,
    volumeId,
    chapterId,
    arabicText,
    englishText,
    narrator,
    narratorAr,
    referenceDisplay: `${collection} · Hadith ${providerHadithId}`,
    collectionName: collection,
    bookName: chapterArabicName,
    chapterName,
    authenticity: passageAuthenticity(
      { ...identity, volumeId, chapterId },
      authenticityForProviderHadith(collectionSlug),
    ),
    licenseRecord: SUNNAH_NOW_LICENSE_RECORD,
  };
}

function optionalString(value: number | string | undefined) {
  return value === undefined || value === null ? undefined : String(value);
}

function endpointPath(endpoint: SunnahNowEndpoint): string {
  if (endpoint.kind === "books") return "/api/early-access/books";
  const slug = encodeURIComponent(endpoint.collectionSlug);
  return endpoint.kind === "volume"
    ? `/api/early-access/book/${slug}/volume/${encodeURIComponent(endpoint.volumeId)}`
    : `/api/early-access/book/${slug}/hadith`;
}

export type ReaderPage = {
  items: HadithRecord[];
  page: number;
  pageSize: number;
  totalPages: number;
  hasMore: boolean;
};

type ChunkableHadith = {
  arabicText: string;
  englishText?: string;
  narrator?: string;
  narratorAr?: string;
};

export function readerHadithCharacters(item: ChunkableHadith): number {
  return item.arabicText.length + (item.englishText?.length ?? 0) +
    (item.narrator?.length ?? 0) + (item.narratorAr?.length ?? 0);
}

export function chunkReaderHadiths<T extends ChunkableHadith>(items: T[], pageSize: number): T[][] {
  return chunkReaderItems(items, pageSize, readerHadithCharacters);
}

export function chunkReaderItems<T>(
  items: T[],
  requestedPageSize: number,
  characters: (item: T) => number,
): T[][] {
  const maxItems = Math.max(1, Math.min(10, requestedPageSize));
  const pages: T[][] = [];
  let current: T[] = [];
  let currentChars = 0;

  for (const item of items) {
    const itemChars = characters(item);
    if (current.length > 0 && (current.length >= maxItems || currentChars + itemChars > 5200)) {
      pages.push(current);
      current = [];
      currentChars = 0;
    }
    current.push(item);
    currentChars += itemChars;
  }

  if (current.length > 0) pages.push(current);
  return pages;
}

export async function fetchReaderPage(params: {
  collectionSlug: string;
  page?: number;
  pageSize?: number;
}): Promise<ReaderPage> {
  const page = params.page ?? 1;
  const pageSize = params.pageSize ?? 10;
  const response = await fetchProviderPage({ kind: "collection", collectionSlug: params.collectionSlug }, page, pageSize);

  return {
    items: response.map((hadith) =>
      normalizeHadith(params.collectionSlug, hadith),
    ),
    page,
    pageSize,
    totalPages: 1,
    hasMore: response.length >= pageSize,
  };
}

export async function fetchVolumeSample(params: {
  collectionSlug: string;
  volumeId: string;
}): Promise<HadithRecord[]> {
  const response = parseSunnahNowHadiths(await request({ kind: "volume", ...params }));
  if (response.some((hadith) => optionalString(hadith.metadata?.volume?.id) !== params.volumeId)) {
    throw new Error("Sunnah.now returned a Daily sample outside the requested volume");
  }
  return response.map((hadith) => normalizeHadith(params.collectionSlug, hadith));
}

const MAX_PROVIDER_PAGES = 500;
const VOLUME_PAGE_SIZE = 100;

type VolumeRequest = {
  collectionSlug: string;
  volumeId: string;
  expectedHadithCount?: number;
};

export async function fetchVolumeHadiths(params: VolumeRequest): Promise<HadithRecord[]> {
  const volume = await readVolumePages(params, { kind: "volume", collectionSlug: params.collectionSlug, volumeId: params.volumeId });
  if (!params.expectedHadithCount || volume.length >= params.expectedHadithCount) {
    return volume;
  }

  const fallback = await readVolumePages(params, { kind: "collection", collectionSlug: params.collectionSlug });
  if (fallback.length < params.expectedHadithCount) {
    throw new Error("Incomplete provider volume");
  }
  return fallback;
}

async function readVolumePages(params: VolumeRequest, endpoint: SunnahNowEndpoint): Promise<HadithRecord[]> {
  const records = new Map<string, HadithRecord>();
  let previousPageIds: string | undefined;

  for (let page = 1; page <= MAX_PROVIDER_PAGES; page++) {
    const response = await fetchProviderPage(endpoint, page, VOLUME_PAGE_SIZE);
    const pageIds = JSON.stringify(response.map((hadith) => hadith.id));
    if (pageIds === previousPageIds) break;
    previousPageIds = pageIds;

    for (const hadith of response) {
      if (optionalString(hadith.metadata?.volume?.id) !== params.volumeId) continue;
      const record = normalizeHadith(params.collectionSlug, hadith);
      records.set(record.providerHadithId, record);
    }
    if (
      response.length < VOLUME_PAGE_SIZE ||
      (params.expectedHadithCount && records.size >= params.expectedHadithCount)
    ) {
      return orderSunnahNowVolume([...records.values()]);
    }
  }

  if (!params.expectedHadithCount) throw new Error("Incomplete provider volume");
  return [];
}

/**
 * The seven legacy editions order their volume rows by source chapter,
 * then provider label. Bukhari and Ibn Majah labels alone change that order.
 */
export function orderSunnahNowVolume<T extends { chapterId?: string; providerHadithId: string }>(rows: T[]): T[] {
  const hasChapterOrder = rows.every(row => row.chapterId !== undefined && /^\d+$/.test(row.chapterId));
  return rows.sort((left, right) => {
    const chapterOrder = hasChapterOrder ? Number(left.chapterId) - Number(right.chapterId) : 0;
    return chapterOrder || compareProviderHadithIds(left.providerHadithId, right.providerHadithId);
  });
}

async function fetchProviderPage(
  endpoint: SunnahNowEndpoint, page: number, pageSize: number,
): Promise<SunnahNowHadith[]> {
  return parseSunnahNowHadiths(await request(endpoint, { page, pageSize }));
}

function parseBooks(value: unknown): SunnahNowBook[] {
  if (!Array.isArray(value)) throw new Error("Sunnah.now returned invalid books");
  return value.map((entry) => {
    if (!isRecord(entry) || typeof entry.slug !== "string") {
      throw new Error("Sunnah.now returned an invalid book");
    }
    const slug = entry.slug.trim();
    if (!DEFAULT_COLLECTION_ORDER.some((candidate) => candidate === slug)) {
      throw new Error(`Sunnah.now returned an unsupported collection: ${slug}`);
    }
    return { collection: collectionName(slug), slug };
  });
}

export function parseSunnahNowHadiths(value: unknown): SunnahNowHadith[] {
  if (!Array.isArray(value)) {
    throw new Error("Sunnah.now returned invalid hadith data");
  }
  return value.map(parseHadith);
}

function parseHadith(value: unknown): SunnahNowHadith {
  if (!isRecord(value)) throw new Error("Sunnah.now returned an invalid hadith");
  const id = parseProviderId(value.id);
  const language = parseLanguageMap(value.language);
  const metadata = isRecord(value.metadata) ? value.metadata : undefined;
  const volume = parseHeading(metadata?.volume);
  const chapter = parseHeading(metadata?.chapter);

  return {
    id,
    ...(language ? { language } : {}),
    ...(volume || chapter ? { metadata: { volume, chapter } } : {}),
  };
}

function parseHeading(value: unknown): SunnahNowHeading | undefined {
  if (!isRecord(value)) return undefined;
  const language = parseLanguageMap(value.language);
  return {
    id: parseOptionalProviderId(value.id),
    ...(language ? { language } : {}),
  };
}

type AssessmentFieldShape = "array" | "object" | "string" | "number" | "boolean" | "null";
type AssessmentField = { path: string; shape: AssessmentFieldShape; rows: number };

export function profileSunnahNowAssessmentFields(
  payload: unknown,
): { rows: number; fields: AssessmentField[] } {
  if (!Array.isArray(payload)) throw new Error("Sunnah.now returned invalid hadith data");
  const counts = new Map<string, AssessmentField>();
  for (const row of payload) {
    if (!isRecord(row)) throw new Error("Sunnah.now returned an invalid hadith");
    const seen = new Set<string>();
    const observe = (path: string, value: unknown) => {
      const shape = assessmentFieldShape(value);
      if (!shape) return;
      const key = path + ":" + shape;
      if (seen.has(key)) return;
      seen.add(key);
      const prior = counts.get(key);
      counts.set(key, { path, shape, rows: (prior?.rows ?? 0) + 1 });
    };
    profileAssessmentScope(row, "", observe);
    profileAssessmentScope(row.metadata, "metadata.", observe);
    if (isRecord(row.language)) {
      for (const value of Object.values(row.language)) {
        profileAssessmentScope(value, "language.*.", observe);
      }
    }
  }
  return {
    rows: payload.length,
    fields: [...counts.values()].sort((a, b) =>
      a.path.localeCompare(b.path) || a.shape.localeCompare(b.shape),
    ),
  };
}

function profileAssessmentScope(
  scope: unknown, prefix: string, observe: (path: string, value: unknown) => void,
) {
  if (!isRecord(scope)) return;
  for (const key of ["grade", "grades", "grading", "authenticity", "assessment", "assessments"]) {
    if (Object.hasOwn(scope, key)) observe(prefix + key, scope[key]);
  }
}

function assessmentFieldShape(value: unknown): AssessmentFieldShape | undefined {
  if (value === null) return "null";
  if (Array.isArray(value)) return "array";
  if (isRecord(value)) return "object";
  const type = typeof value;
  return type === "string" || type === "number" || type === "boolean" ? type : undefined;
}

function parseLanguageMap(
  value: unknown,
): Record<string, SunnahNowLanguageText> | undefined {
  if (!isRecord(value)) return undefined;
  const languages: Record<string, SunnahNowLanguageText> = Object.create(null);
  for (const [language, rawText] of Object.entries(value)) {
    if (!isRecord(rawText)) continue;
    const text = typeof rawText.text === "string" ? rawText.text : undefined;
    const narrator =
      typeof rawText.narrator === "string" ? rawText.narrator : undefined;
    if (text !== undefined || narrator !== undefined) {
      languages[language] = { text, narrator };
    }
  }
  return languages;
}

function parseProviderId(value: unknown): string | number {
  if (typeof value === "number" && Number.isFinite(value)) return value;
  if (typeof value === "string" && value.trim().length > 0) return value.trim();
  throw new Error("Sunnah.now returned an invalid hadith id");
}

function parseOptionalProviderId(value: unknown): string | number | undefined {
  return value === undefined || value === null ? undefined : parseProviderId(value);
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/**
 * One source-provided chapter inside a volume. Chapters come only from
 * provider metadata (`metadata.chapter`); Hadithly never invents one.
 * `firstProviderHadithId` is the jump target for contents navigation.
 */
export type ChapterOutlineEntry = {
  chapterId?: string;
  title: string;
  arabicTitle?: string;
  hadithCount: number;
  firstProviderHadithId: string;
};

export type VolumeOutlineEntry = {
  volumeId: string;
  title: string;
  firstChapterTitle?: string;
  firstChapterArabicTitle?: string;
  minProviderHadithId: string;
  maxProviderHadithId: string;
  hadithCount: number;
  chapters: ChapterOutlineEntry[];
};

/**
 * Aggregates normalized provider hadiths into a volume outline in source
 * order. Pure (no provider calls) so contents navigation can be tested
 * without network access. Hadiths without a volume are skipped; hadiths
 * without chapter identity still count toward the volume total.
 */
export function aggregateVolumeOutline(
  items: HadithRecord[],
): VolumeOutlineEntry[] {
  const volumes = new Map<string, VolumeOutlineEntry>();
  const chapters = new Map<string, ChapterOutlineEntry>();

  for (const hadith of items) {
    if (!hadith.volumeId) continue;
    let volume = volumes.get(hadith.volumeId);
    if (!volume) {
      volume = {
        volumeId: hadith.volumeId,
        title: `Volume ${hadith.volumeId}`,
        minProviderHadithId: hadith.providerHadithId,
        maxProviderHadithId: hadith.providerHadithId,
        hadithCount: 0,
        chapters: [],
      };
      volumes.set(hadith.volumeId, volume);
    }
    if (volume.firstChapterTitle === undefined && hadith.chapterName) {
      volume.firstChapterTitle = hadith.chapterName;
    }
    if (
      volume.firstChapterArabicTitle === undefined &&
      hadith.bookName &&
      hadith.bookName !== hadith.chapterName
    ) {
      volume.firstChapterArabicTitle = hadith.bookName;
    }
    const number = Number(hadith.providerHadithId.split(".")[0]);
    if (number < Number(volume.minProviderHadithId.split(".")[0])) {
      volume.minProviderHadithId = hadith.providerHadithId;
    }
    if (number > Number(volume.maxProviderHadithId.split(".")[0])) {
      volume.maxProviderHadithId = hadith.providerHadithId;
    }
    volume.hadithCount += 1;

    const chapterKey = hadith.chapterId ??
      (hadith.chapterName ? `name:${hadith.chapterName}` : undefined);
    if (chapterKey === undefined) continue;
    const scopedKey = `${hadith.volumeId}|${chapterKey}`;
    let chapter = chapters.get(scopedKey);
    if (!chapter) {
      chapter = {
        ...(hadith.chapterId ? { chapterId: hadith.chapterId } : {}),
        title: hadith.chapterName ?? `Chapter ${hadith.chapterId ?? ""}`.trim(),
        ...(hadith.bookName && hadith.bookName !== hadith.chapterName
          ? { arabicTitle: hadith.bookName }
          : {}),
        hadithCount: 0,
        firstProviderHadithId: hadith.providerHadithId,
      };
      chapters.set(scopedKey, chapter);
      volume.chapters.push(chapter);
    }
    chapter.hadithCount += 1;
  }

  return Array.from(volumes.values()).sort(
    (left, right) => Number(left.volumeId) - Number(right.volumeId),
  );
}

export async function buildCollectionOutline(
  collectionSlug: string,
): Promise<VolumeOutlineEntry[]> {
  const items: HadithRecord[] = [];
  let page = 1;
  let hasMore = true;

  while (hasMore && page <= MAX_PROVIDER_PAGES) {
    const nextPage = await fetchReaderPage({
      collectionSlug,
      page,
      pageSize: 50,
    });

    items.push(...nextPage.items);

    hasMore = nextPage.hasMore && nextPage.items.length > 0;
    page += 1;
  }

  return aggregateVolumeOutline(items);
}
