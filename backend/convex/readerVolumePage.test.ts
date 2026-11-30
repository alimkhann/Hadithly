/// <reference types="vite/client" />

import { createHash } from "node:crypto";
import { appendFileSync } from "node:fs";
import { convexTest } from "convex-test";
import { afterEach, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import * as provider from "./lib/sunnahNow";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const collectionSlug = "bukhari";
const volumes = [
  { volumeId: "1", title: "Volume 1", hadithCount: 800 },
  { volumeId: "2", title: "Volume 2", hadithCount: 12 },
];

afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllEnvs();
});

function report(metrics: object) {
  const path = process.env.HADITHLY_READER_VOLUME_REPORT;
  if (path) appendFileSync(path, JSON.stringify(metrics) + "\n");
}

function volumeItems(volumeId: string, start: number, count: number) {
  return Array.from({ length: count }, (_, index) => {
    const id = start + index;
    return provider.normalizeHadith(collectionSlug, {
      id,
      metadata: { volume: { id: volumeId } },
      language: {
        ar: { text: "نص تجريبي ".repeat(id % 25 === 0 ? 570 : 25) },
        en: { text: `Prepared text for hadith ${id}.` },
      },
    });
  });
}

test("a warm exact open and subsequent page turns keep the public page identity", async () => {
  const t = convexTest(schema, modules);
  await t.mutation(internal.collections.upsertOutline, { collectionSlug, volumes });
  await t.mutation(internal.hadiths.upsertPage, { items: volumeItems("1", 1, 800) });
  await t.mutation(internal.hadiths.upsertPage, { items: volumeItems("2", 801, 12) });
  const layout = vi.spyOn(provider, "chunkReaderHadiths");
  const fetchVolume = vi.spyOn(provider, "fetchVolumeHadiths").mockRejectedValue(new Error("Unexpected provider read"));
  const open = (volumeId: string, page: number, targetHadithNumber?: string) =>
    t.action(api.actions.hadithData.getReaderPage, { collectionSlug, volumeId, page, pageSize: 10, targetHadithNumber });

  const exact = await open("1", 1, "25");
  const exactPasses = layout.mock.calls.length;
  expect(exact.items.map((item) => item.canonicalId)).toContain("sunnah_now:bukhari:25");
  expect(exact).toEqual(await open("1", exact.page));

  const beforeTurns = layout.mock.calls.length;
  const turns = [];
  for (let offset = 1; offset <= 10; offset++) {
    turns.push(await open("1", exact.page + offset));
  }
  const turnPasses = layout.mock.calls.length - beforeTurns;
  expect(new Set(turns.map((page) => page.pageKey)).size).toBe(10);
  expect(turns.every((page) => page.contentVersion === exact.contentVersion)).toBe(true);

  const crossVolume = await open("2", 1);
  expect(crossVolume.items[0]?.canonicalId).toBe("sunnah_now:bukhari:801");
  expect(crossVolume.pageKey).not.toBe(exact.pageKey);
  expect(crossVolume.contentVersion).not.toBe(exact.contentVersion);

  const beforeMissing = layout.mock.calls.length;
  const missing = await open("1", exact.page + 1, "99999");
  const missingPasses = layout.mock.calls.length - beforeMissing;
  expect(missing).toEqual(turns[0]);
  expect(fetchVolume).not.toHaveBeenCalled();

  expect([exactPasses, turnPasses, missingPasses]).toEqual([1, 10, 1]);
  if (process.env.HADITHLY_READER_VOLUME_REPORT) {
    const cached = await Promise.all(volumes.map(({ volumeId }) =>
      t.query(internal.hadiths.listByVolume, { provider: "sunnah_now", collectionSlug, volumeId }),
    ));
    report({
      exactPasses, turnPasses, missingPasses,
      warmVolumeRows: cached.map((rows) => rows.length),
      warmVolumeJsonBytes: cached.map((rows) => Buffer.byteLength(JSON.stringify(rows))),
      exactPageJsonBytes: Buffer.byteLength(JSON.stringify(exact)),
      tenPageJsonBytes: turns.reduce((sum, page) => sum + Buffer.byteLength(JSON.stringify(page)), 0),
      exactPage: exact.page,
      exactPageKey: exact.pageKey,
      contentVersion: exact.contentVersion,
      crossVolumePageKey: crossVolume.pageKey,
      journeyDigest: createHash("sha256").update(JSON.stringify([exact, ...turns, crossVolume, missing])).digest("hex"),
    });
  }
});

test("a short volume response falls back to book pages and warms the cache", async () => {
  const t = convexTest(schema, modules);
  await t.mutation(internal.collections.upsertOutline, { collectionSlug, volumes });
  const requests = mockProviderVolume(1, 1_201);
  const request = { collectionSlug, volumeId: "1", page: 1, pageSize: 10, targetHadithNumber: "798" };
  const cold = await t.action(api.actions.hadithData.getReaderPage, request);
  expect(cold.items.map((item) => item.canonicalId)).toContain("sunnah_now:bukhari:798");
  expect(requests).toEqual([
    "volume/1:1:100",
    ...Array.from({ length: 8 }, (_, index) => `hadith:${index + 1}:100`),
  ]);
  const warm = await t.action(api.actions.hadithData.getReaderPage, request);
  expect(warm).toMatchObject({
    items: cold.items,
    page: cold.page,
    pageSize: cold.pageSize,
    totalPages: cold.totalPages,
    hasMore: cold.hasMore,
    paginationVersion: cold.paginationVersion,
  });
  report({
    providerContentVersion: cold.contentVersion, providerPageKey: cold.pageKey,
    warmContentVersion: warm.contentVersion, warmPageKey: warm.pageKey,
  });
  expect(requests).toHaveLength(9);
});

test("a cold exact open reads volume pages and reopens from the completed cache", async () => {
  const t = convexTest(schema, modules);
  await t.mutation(internal.collections.upsertOutline, { collectionSlug, volumes });
  const requests = mockProviderVolume(800, 800);
  const request = { collectionSlug, volumeId: "1", targetHadithNumber: "793" };

  const cold = await t.action(api.actions.hadithData.getReaderPage, request);
  expect(cold.items.map((item) => item.canonicalId)).toContain("sunnah_now:bukhari:793");
  expect(requests).toEqual(Array.from({ length: 8 }, (_, index) => `volume/1:${index + 1}:100`));

  const warm = await t.action(api.actions.hadithData.getReaderPage, request);
  expect(warm.items).toEqual(cold.items);
  expect(warm.page).toBe(cold.page);
  expect(requests).toHaveLength(8);
});

test("an incomplete volume and collection response leave the cache unwritten", async () => {
  const t = convexTest(schema, modules);
  await t.mutation(internal.collections.upsertOutline, { collectionSlug, volumes });
  const requests = mockProviderVolume(1, 12);

  await expect(t.action(api.actions.hadithData.getReaderPage, { collectionSlug, volumeId: "1" }))
    .rejects.toThrow("Incomplete provider volume");
  expect(requests).toEqual(["volume/1:1:100", "hadith:1:100"]);
  await expect(t.query(internal.hadiths.listByVolume, { provider: "sunnah_now", collectionSlug, volumeId: "1" }))
    .resolves.toEqual([]);
});

test("cold and cached volume openings preserve chapter order with nonmonotone labels", async () => {
  const t = convexTest(schema, modules);
  const source = [242, 247, 135, 136].map((id, index) => ({
    id,
    metadata: { volume: { id: 4 }, chapter: { id: index < 2 ? 1 : 2 } },
    language: { ar: { text: "Sample" } },
  }));
  const outline = provider.aggregateVolumeOutline(source.map(row => provider.normalizeHadith(collectionSlug, row)));
  expect(outline[0]).toMatchObject({ minProviderHadithId: "135", maxProviderHadithId: "247" });
  await t.mutation(internal.collections.upsertOutline, { collectionSlug, volumes: outline });
  vi.stubEnv("SUNNAH_NOW_API_KEY", "provider-fixture");
  const fetch = vi.spyOn(globalThis, "fetch").mockResolvedValueOnce(Response.json(source));
  const open = () => t.action(api.actions.hadithData.getReaderPage, { collectionSlug, volumeId: "4" });
  const cold = await open();
  expect(cold.items.map(row => row.providerHadithId)).toEqual(["242", "247", "135", "136"]);
  expect(await open()).toEqual(cold);
  expect(fetch).toHaveBeenCalledTimes(1);
});

test("a cached Muslim introduction resolves and opens under source ID zero", async () => {
  const t = convexTest(schema, modules);
  const slug = "muslim";
  const rows = [0, 1, 93].map(id => provider.normalizeHadith(slug, {
    id, metadata: { volume: { id: 1 }, chapter: { id: id < 93 ? 0 : 1 } },
    language: { ar: { text: "Sample" } },
  }));
  await t.mutation(internal.collections.upsertOutline, {
    collectionSlug: slug, volumes: provider.aggregateVolumeOutline(rows),
  });
  await t.mutation(internal.hadiths.upsertPage, {
    items: rows.map(row => ({ ...row, authenticity: rows[2].authenticity })),
  });
  const resolved = await t.query(api.hadiths.resolveCanonicalLink, { collectionSlug: slug, providerHadithId: "0" });
  expect(resolved).toMatchObject({
    status: "resolved", canonicalId: "sunnah_now:muslim:0", authenticity: { kind: "unverified" },
  });
  const page = await t.action(api.actions.hadithData.getReaderPage, {
    collectionSlug: slug, volumeId: "1", targetHadithNumber: "0", pageSize: 1,
  });
  expect(page.items[0]).toMatchObject({ providerHadithId: "0", authenticity: { kind: "unverified" } });
});

function mockProviderVolume(volumeCount: number, collectionCount: number) {
  vi.stubEnv("SUNNAH_NOW_API_KEY", "provider-fixture");
  vi.stubEnv("SUNNAH_NOW_BASE_URL", "https://provider.example.invalid");
  const requests: string[] = [];
  vi.spyOn(globalThis, "fetch").mockImplementation(async (input) => {
    const url = new URL(String(input));
    const route = url.pathname.split(`/book/${collectionSlug}/`)[1];
    const page = Number(url.searchParams.get("page") ?? 1);
    const size = Number(url.searchParams.get("pageSize") ?? 50);
    requests.push(`${route}:${page}:${size}`);
    const total = route === "volume/1" ? volumeCount : collectionCount;
    const start = (page - 1) * size;
    const count = Math.max(0, Math.min(size, total - start));
    return Response.json(Array.from({ length: count }, (_, index) => ({
      id: start + index + 1,
      metadata: { volume: { id: start + index < 800 ? 1 : 2 } },
      language: { ar: { text: "نص تجريبي" } },
    })));
  });
  return requests;
}
