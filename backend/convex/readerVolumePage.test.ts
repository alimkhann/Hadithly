/// <reference types="vite/client" />

import { createHash } from "node:crypto";
import { appendFileSync } from "node:fs";
import { convexTest } from "convex-test";
import { afterEach, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import * as provider from "./lib/sunnahNow";
import { LEGACY_READER_LAYOUT_SEMANTICS_VERSION, readerVolumeDigestLine, sameReaderVolumeProjection } from "./lib/legacyReaderVolume";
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

test.each(["short", "full"])("an exact open never substitutes a neighbor after volume loss (%s cache)", async (cache) => {
  const t = convexTest(schema, modules);
  const volumeId = "5";
  const open = () => t.action(api.actions.hadithData.getReaderPage, {
    collectionSlug, volumeId, page: 1, pageSize: 1, targetHadithNumber: "6857",
  });
  const [original, neighbor, next] = volumeItems(volumeId, 6857, 3);
  await t.mutation(internal.collections.upsertOutline, {
    collectionSlug, volumes: [{ volumeId, title: "Volume 5", hadithCount: 2 }],
  });
  const [id] = await t.mutation(internal.hadiths.upsertPage, { items: [original, neighbor] });
  expect((await open()).items).toMatchObject([{ _id: id, providerHadithId: "6857" }]);
  const revised = provider.normalizeHadith(collectionSlug, { id: 6857, language: { ar: { text: "revised" } } });
  await t.mutation(internal.hadiths.upsertPage, { items: cache === "full" ? [revised, next] : [revised] });
  const fetchVolume = vi.spyOn(provider, "fetchVolumeHadiths").mockResolvedValue([neighbor, next]);
  await expect(open()).rejects.toThrow("Requested hadith unavailable in this volume");
  expect(fetchVolume).not.toHaveBeenCalled();

  await t.mutation(internal.hadiths.upsertPage, { items: [{ ...revised, volumeId }] });
  const restored = await open();
  expect(restored.items).toMatchObject([{ _id: id, providerHadithId: "6857", arabicText: "revised" }]);
  expect(restored.items[0].englishText).toBeUndefined();
  expect(fetchVolume).not.toHaveBeenCalled();
});

test("a provider refill cannot replace a known exact target with another passage", async () => {
  const t = convexTest(schema, modules);
  const [original, neighbor, next] = volumeItems("5", 6857, 3);
  await t.mutation(internal.collections.upsertOutline, {
    collectionSlug, volumes: [{ volumeId: "5", title: "Volume 5", hadithCount: 2 }],
  });
  await t.mutation(internal.hadiths.upsertPage, { items: [original] });
  const fetchVolume = vi.spyOn(provider, "fetchVolumeHadiths").mockResolvedValue([neighbor, next]);
  await expect(t.action(api.actions.hadithData.getReaderPage, {
    collectionSlug, volumeId: "5", targetHadithNumber: "6857",
  })).rejects.toThrow("Requested hadith unavailable in this volume");
  expect(fetchVolume).toHaveBeenCalledTimes(1);
  expect(await t.query(internal.hadiths.listByVolume, {
    provider: "sunnah_now", collectionSlug, volumeId: "5",
  })).toMatchObject([{ providerHadithId: "6857" }]);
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

test("sparse canonical link resolves from an exact cached row before outline refresh", async () => {
  vi.useFakeTimers();
  const t = convexTest(schema, modules);
  const slug = "tirmidhi";
  const counts = [
    {volumeId: "2", title: "Volume 2", hadithCount: 1},
    {volumeId: "3", title: "Volume 3", hadithCount: 1},
  ];
  const refreshed = [
    {...counts[0], minProviderHadithId: "15", maxProviderHadithId: "15", chapters: []},
    {...counts[1], minProviderHadithId: "19955", maxProviderHadithId: "19955", chapters: []},
  ];
  const make = (volumeId: string, id: number) => provider.normalizeHadith(slug, {
    id, metadata: {volume: {id: volumeId}},
    language: {ar: {text: "Synthetic Arabic."}, en: {text: `Synthetic ${id}.`}},
  });
  const exact = "19955";
  await t.mutation(internal.collections.upsertOutline, {collectionSlug: slug, volumes: counts});
  await t.mutation(internal.hadiths.upsertPage, {items: [make("2", 15), make("3", 19955)]});
  const refresh = vi.spyOn(provider, "buildCollectionOutline").mockResolvedValue(refreshed);
  const fetchVolume = vi.spyOn(provider, "fetchVolumeHadiths").mockRejectedValue(new Error("Unexpected provider read"));
  const outline = () => t.action(api.actions.hadithData.getCollectionOutline, { collectionSlug: slug, canonicalHadithNumber: exact });
  const page = (volumeId: string) => t.action(api.actions.hadithData.getReaderPage, {
    collectionSlug: slug, volumeId, page: 1, targetHadithNumber: exact,
  });
  try {
    const stale = await outline();
    expect(stale?.volumes).toEqual(counts);
    expect(stale?.canonicalVolumeId).toBe("3");
    if (!stale?.canonicalVolumeId) throw new Error("Missing exact cached volume");
    expect((await page(stale.canonicalVolumeId)).items.map(x => x.providerHadithId)).toEqual([exact]);
    expect((await t.action(api.actions.hadithData.getCollectionOutline, {
      collectionSlug: slug, canonicalHadithNumber: "99999",
    }))?.canonicalVolumeId).toBeUndefined();
    expect((await t.action(api.actions.hadithData.getCollectionOutline, {
      collectionSlug: slug,
    }))?.canonicalVolumeId).toBeUndefined();
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    expect(refresh).toHaveBeenCalledExactlyOnceWith(slug);
    const fresh = await outline();
    const freshVolume = fresh?.volumes.find(v => v.maxProviderHadithId === exact)?.volumeId;
    expect(freshVolume).toBe("3");
    expect(fresh?.canonicalVolumeId).toBeUndefined();
    if (!freshVolume) throw new Error("Missing refreshed volume");
    expect((await page(freshVolume)).items.map(x => x.providerHadithId)).toEqual([exact]);
    expect(fetchVolume).not.toHaveBeenCalled();
  } finally {
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    vi.useRealTimers();
  }
});


function traceVolumeReads() {
  const { Convex } = globalThis as typeof globalThis & {
    Convex: { asyncSyscall(op: string, args: string): Promise<string> };
  };
  const run = Convex.asyncSyscall.bind(Convex);
  const result = { hadithRows: 0, layoutRows: 0, rowJsonBytes: 0 };
  vi.spyOn(Convex, "asyncSyscall").mockImplementation(async (op, args) => {
    const response = await run(op, args);
    if (op === "1.0/get" || op === "1.0/queryStreamNext") {
      const outcome = JSON.parse(response);
      const row = op === "1.0/get" ? outcome : outcome?.value;
      if (row?.providerHadithId !== undefined) result.hadithRows++;
      else if (row?.passages !== undefined && row?.contentVersion !== undefined) result.layoutRows++;
      else return response;
      result.rowJsonBytes += Buffer.byteLength(JSON.stringify(row));
    }
    return response;
  });
  return () => {
    const sample = { ...result };
    result.hadithRows = result.layoutRows = result.rowJsonBytes = 0;
    return sample;
  };
}

test("an opted-in warmed Reader page fetches only its hadith rows and one layout", async () => {
  const t = convexTest(schema, modules);
  const address = { collectionSlug, volumeId: "1" };
  const request = { ...address, page: 1, pageSize: 10, targetHadithNumber: "25" };
  await t.mutation(internal.collections.upsertOutline, { collectionSlug, volumes });
  const items = volumeItems("1", 1, 800);
  for (let offset = 0; offset < items.length; offset += 100) {
    await t.mutation(internal.hadiths.upsertPage, { items: items.slice(offset, offset + 100) });
  }
  const fetch = vi.spyOn(provider, "fetchVolumeHadiths").mockRejectedValue(new Error("Unexpected provider read"));
  expect(await t.mutation(internal.hadiths.materializeLegacyReaderVolume, address)).toBe(true);
  const takeReads = traceVolumeReads();

  const baseline = await t.action(api.actions.hadithData.getReaderPage, request);
  const oldReads = takeReads();
  expect(oldReads.hadithRows).toBe(800);
  expect(oldReads.layoutRows).toBe(0);

  vi.stubEnv("HADITHLY_LEGACY_READER_PAGE_LAYOUT", "true");
  const exact = await t.action(api.actions.hadithData.getReaderPage, request);
  const newReads = takeReads();
  expect(exact).toEqual(baseline);
  expect(newReads.hadithRows).toBe(exact.items.length);
  expect(newReads.hadithRows).toBeLessThanOrEqual(10);
  expect(newReads.layoutRows).toBe(1);
  expect(newReads.rowJsonBytes).toBeLessThan(oldReads.rowJsonBytes / 10);

  const next = await t.action(api.actions.hadithData.getReaderPage, { ...address, page: exact.page + 1, pageSize: 10 });
  const nextReads = takeReads();
  expect(nextReads.hadithRows).toBe(next.items.length);
  expect(nextReads.layoutRows).toBe(1);
  expect(next.pageKey).not.toBe(exact.pageKey);
  expect(next.contentVersion).toBe(exact.contentVersion);
  expect(fetch).not.toHaveBeenCalled();
  report({ legacyReaderPageLayout: { oldReads, newReads, nextReads, exactPage: exact.page } });
});

test("an indexed volume preserves chapter ordering, variable page boundaries and guest access", async () => {
  const t = convexTest(schema, modules);
  const address = { collectionSlug, volumeId: "4" };
  const ids = ["242", "247", "135", "135.10", "135.2", "136", "1"];
  const rows = ids.map((id, index) => provider.normalizeHadith(collectionSlug, {
    id, metadata: { volume: { id: "4" }, chapter: { id: index < 2 ? 1 : 2 } },
    language: { ar: { text: "ع".repeat(index === 3 ? 5201 : 100) }, en: { text: id } },
  }));
  const otherVolume = volumeItems("5", 250, 1);
  await t.mutation(internal.collections.upsertOutline, {
    collectionSlug, volumes: provider.aggregateVolumeOutline([...rows, ...otherVolume]),
  });
  await t.mutation(internal.hadiths.upsertPage, { items: [...rows.slice().reverse(), ...otherVolume,
    { ...rows[0], provider: "sunnah_com", canonicalId: "sunnah_com:bukhari:242", arabicText: "Do not mix providers" },
    { ...rows[0], provider: "local_dump", canonicalId: "local_dump:bukhari:242", arabicText: "Do not mix providers" },
  ] });
  const requests = [
    { page: 1, pageSize: 4 },
    { page: 2, pageSize: 4 },
    { page: 3, pageSize: 4 },
    { page: 999, pageSize: 4 },
    { page: 1, pageSize: 10, targetHadithNumber: "135.10" },
    { page: 2, pageSize: 10, targetHadithNumber: "999" },
  ].map(args => ({ ...address, ...args }));
  const before = [];
  for (const args of requests) before.push(await t.action(api.actions.hadithData.getReaderPage, args));
  expect(before[0].items.map(row => row.providerHadithId)).toEqual(["242", "247", "1", "135"]);
  expect(before[1].items.map(row => row.providerHadithId)).toEqual(["135.2"]);
  expect(before[2].items.map(row => row.providerHadithId)).toEqual(["135.10"]);
  expect(before[3].items).toEqual([]);
  expect(before[4].items.map(row => row.providerHadithId)).toEqual(["135.10"]);
  expect(before[5]).toEqual(before[4]);
  expect(await t.mutation(internal.hadiths.materializeLegacyReaderVolume, address)).toBe(true);
  vi.stubEnv("HADITHLY_LEGACY_READER_PAGE_LAYOUT", "true");
  const member = t.withIdentity({ subject: "reader-test-account" });
  const order = vi.spyOn(provider, "orderSunnahNowVolume");
  for (let i = 0; i < requests.length; i++) {
    expect(await t.action(api.actions.hadithData.getReaderPage, requests[i])).toEqual(before[i]);
    expect(await member.action(api.actions.hadithData.getReaderPage, requests[i])).toEqual(before[i]);
  }
  await expect(t.action(api.actions.hadithData.getReaderPage, { ...address, targetHadithNumber: "250" }))
    .rejects.toThrow("Requested hadith unavailable in this volume");
  expect(order).not.toHaveBeenCalled();
});

test("incomplete, overfull and duplicate volumes do not get an exact layout", async () => {
  const t = convexTest(schema, modules);
  const address = { collectionSlug, volumeId: "1" };
  const setExpectedCount = (expected: number) => t.mutation(internal.collections.upsertOutline, {
    collectionSlug, volumes: [{ volumeId: address.volumeId, title: "Volume 1", hadithCount: expected }],
  });
  const [a, b] = volumeItems(address.volumeId, 1, 2);
  const [id] = await t.mutation(internal.hadiths.upsertPage, { items: [a, b] });
  await setExpectedCount(3);
  expect(await t.mutation(internal.hadiths.materializeLegacyReaderVolume, address)).toBe(false);
  await setExpectedCount(1);
  expect(await t.mutation(internal.hadiths.materializeLegacyReaderVolume, address)).toBe(false);
  await t.run(async ctx => {
    const row = await ctx.db.get("hadiths", id);
    if (!row) throw new Error("Missing fixture");
    const { _id, _creationTime, ...fields } = row;
    await ctx.db.insert("hadiths", fields);
  });
  await setExpectedCount(3);
  expect(await t.mutation(internal.hadiths.materializeLegacyReaderVolume, address)).toBe(false);
});

test("text revisions and volume moves invalidate both affected layouts without changing source IDs", async () => {
  const t = convexTest(schema, modules);
  const oldAddress = { collectionSlug, volumeId: "1" };
  const newAddress = { collectionSlug, volumeId: "2" };
  const [first, second] = volumeItems("1", 1, 2);
  const [destination] = volumeItems("2", 3, 1);
  await t.mutation(internal.collections.upsertOutline, {
    collectionSlug, volumes: provider.aggregateVolumeOutline([first, second, destination]),
  });
  const [firstId] = await t.mutation(internal.hadiths.upsertPage, { items: [first, second, destination] });
  const materialize = (address: typeof oldAddress) => t.mutation(internal.hadiths.materializeLegacyReaderVolume, address);
  const fast = (address: typeof oldAddress, expectedCount: number) => t.query(internal.hadiths.getLegacyReaderVolumePage, {
    ...address, expectedCount, requestedPage: 1, pageSize: 10,
  });
  expect(await materialize(oldAddress)).toBe(true);
  expect(await materialize(newAddress)).toBe(true);
  const before = await fast(oldAddress, 2);
  expect(await fast(oldAddress, 3)).toBeNull();

  await t.mutation(internal.hadiths.upsertPage, { items: [{ ...first, sourceUpdatedAt: 123 }] });
  expect(await fast(oldAddress, 2)).toEqual(before);
  const updated = { ...first, arabicText: "أ".repeat(first.arabicText.length) };
  expect(await t.mutation(internal.hadiths.upsertPage, { items: [updated] })).toEqual([firstId]);
  expect(await fast(oldAddress, 2)).toBeNull();
  expect(await fast(newAddress, 1)).not.toBeNull();
  expect(await materialize(oldAddress)).toBe(true);
  expect((await fast(oldAddress, 2))?.contentVersion).not.toBe(before?.contentVersion);

  expect(await t.mutation(internal.hadiths.upsertPage, { items: [{ ...updated, volumeId: "2" }] })).toEqual([firstId]);
  expect(await fast(oldAddress, 2)).toBeNull();
  expect(await fast(newAddress, 1)).toBeNull();
});


test("a missing or obsolete layout semantics version falls back to current content identity", async () => {
  const t = convexTest(schema, modules);
  const address = { collectionSlug, volumeId: "1" };
  const request = { ...address, page: 1, pageSize: 1 };
  const rows = volumeItems("1", 1, 2);
  await t.mutation(internal.collections.upsertOutline, {
    collectionSlug, volumes: provider.aggregateVolumeOutline(rows),
  });
  await t.mutation(internal.hadiths.upsertPage, { items: rows });
  const baseline = await t.action(api.actions.hadithData.getReaderPage, request);
  expect(await t.mutation(internal.hadiths.materializeLegacyReaderVolume, address)).toBe(true);
  vi.stubEnv("HADITHLY_LEGACY_READER_PAGE_LAYOUT", "true");
  const layout = () => t.run(ctx => ctx.db.query("legacyReaderVolumeLayouts").unique());
  expect((await layout())?.semanticsVersion).toBe(LEGACY_READER_LAYOUT_SEMANTICS_VERSION);
  for (const semanticsVersion of [undefined, LEGACY_READER_LAYOUT_SEMANTICS_VERSION - 1]) {
    const prior = await layout();
    if (!prior) throw new Error("Missing fixture layout");
    await t.run(ctx => ctx.db.patch(prior._id, {
      semanticsVersion, contentVersion: "cv1:" + "0".repeat(64),
    }));
    expect(await t.query(internal.hadiths.getLegacyReaderVolumePage, {
      ...address, expectedCount: 2, requestedPage: 1, pageSize: 1,
    })).toBeNull();
    expect(await t.action(api.actions.hadithData.getReaderPage, request)).toEqual(baseline);
    expect(await t.mutation(internal.hadiths.materializeLegacyReaderVolume, address)).toBe(true);
    expect((await layout())?.semanticsVersion).toBe(LEGACY_READER_LAYOUT_SEMANTICS_VERSION);
    expect(await t.action(api.actions.hadithData.getReaderPage, request)).toEqual(baseline);
  }
});

test("write-time projection equality is equivalent to exact digest input equality", () => {
  const [row] = volumeItems("1", 1, 1);
  const reversedClaim = Object.fromEntries(Object.entries(row.authenticity).reverse()) as typeof row.authenticity;
  const variants = [
    { ...row, authenticity: reversedClaim },
    { ...row, authenticity: { ...row.authenticity, sourceLabel: "Different source label" } },
    { ...row, chapterId: "other" },
    { ...row, volumeId: undefined },
    { ...row, englishText: "" },
    { ...row, arabicText: "أ".repeat(row.arabicText.length) },
    { ...row, narrator: "Synthetic narrator" },
    { ...row, narratorAr: "نص تجريبي" },
    { ...row, referenceDisplay: "Different reference" },
    { ...row, collectionName: "Different collection name" },
    { ...row, bookName: "Different book name" },
    { ...row, chapterName: "Different chapter name" },
    { ...row, canonicalId: "sunnah_now:bukhari:2" },
    { ...row, sourceUpdatedAt: 999 },
  ];
  for (const variant of variants) {
    expect(sameReaderVolumeProjection(row, variant))
      .toBe(readerVolumeDigestLine(row) === readerVolumeDigestLine(variant));
  }
});
