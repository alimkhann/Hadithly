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

afterEach(() => vi.restoreAllMocks());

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

test("an incomplete provider volume still falls back to the full collection and warms the cache", async () => {
  const t = convexTest(schema, modules);
  const items = volumeItems("2", 801, 12);
  await t.mutation(internal.collections.upsertOutline, { collectionSlug, volumes });
  const fetchVolume = vi.spyOn(provider, "fetchVolumeHadiths").mockResolvedValue(items.slice(0, 2));
  const fetchCollection = vi.spyOn(provider, "fetchCollectionVolumeHadiths").mockResolvedValue(items);
  const request = { collectionSlug, volumeId: "2", page: 1, pageSize: 10, targetHadithNumber: "812" };
  const cold = await t.action(api.actions.hadithData.getReaderPage, request);
  expect(cold.items.map((item) => item.canonicalId)).toContain("sunnah_now:bukhari:812");
  expect(fetchVolume).toHaveBeenCalledOnce();
  expect(fetchCollection).toHaveBeenCalledOnce();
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
  expect(fetchVolume).toHaveBeenCalledOnce();
  expect(fetchCollection).toHaveBeenCalledOnce();
});
