import { convexTest } from "convex-test";
import { afterEach, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const collectionSlug = "muslim";
const volumeId = "1";
const volumePath = "/api/early-access/book/muslim/volume/1";
const bookPath = "/api/early-access/book/muslim/hadith";

function records(count: number, firstId = 1, volume = volumeId) {
  return Array.from({ length: count }, (_, index) => ({
    id: firstId + index,
    metadata: { volume: { id: volume } },
    language: { ar: { text: "نص اختبار" }, en: { text: "Fixture text" } },
  }));
}

function fakeProvider(
  volume: ReturnType<typeof records>,
  book = volume,
  requestedVolumePath = volumePath,
) {
  vi.stubEnv("SUNNAH_NOW_BASE_URL", "https://example.invalid");
  vi.stubEnv("SUNNAH_NOW_API_KEY", "test-token");
  const requests: { path: string; page: number }[] = [];
  vi.stubGlobal("fetch", vi.fn(async (input: string) => {
    const url = new URL(input);
    const page = Number(url.searchParams.get("page") ?? 1);
    const size = Number(url.searchParams.get("pageSize") ?? 50);
    const data = url.pathname === requestedVolumePath ? volume : book;
    requests.push({ path: url.pathname, page });
    return Response.json(data.slice((page - 1) * size, page * size));
  }));
  return requests;
}

afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

async function setup(hadithCount: number) {
  const t = convexTest(schema, modules);
  await t.mutation(internal.collections.upsertOutline, {
    collectionSlug,
    volumes: [{ volumeId, title: "Volume 1", hadithCount }],
  });
  const open = (targetHadithNumber: string) => t.action(
    api.actions.hadithData.getReaderPage,
    { collectionSlug, volumeId, targetHadithNumber },
  );
  const cached = () => t.query(internal.hadiths.listByVolume, {
    provider: "sunnah_now",
    collectionSlug,
    volumeId,
  });
  return { open, cached };
}

test("cold Reader fetches and caches every page of the provider volume", async () => {
  const { open, cached } = await setup(205);
  const requests = fakeProvider(records(205).reverse());
  const page = await open("202");
  expect(page.items.some(item => item.providerHadithId === "202")).toBe(true);
  expect(await cached()).toHaveLength(205);
  expect(requests).toEqual([1, 2, 3].map(number => ({ path: volumePath, page: number })));
  expect(await open("202")).toMatchObject(page);
  expect(requests).toHaveLength(3);
});

test("a short first result falls back to the book for records in the requested volume", async () => {
  const { open, cached } = await setup(102);
  const volume = records(102, 11);
  const requests = fakeProvider(volume.slice(0, 1), [...records(10, 1, "2"), ...volume]);
  const page = await open("101");
  expect(page.items.some(item => item.providerHadithId === "101")).toBe(true);
  expect(await cached()).toHaveLength(102);
  expect(requests).toEqual([
    { path: volumePath, page: 1 },
    ...[1, 2, 3].map(number => ({ path: bookPath, page: number })),
  ]);
});

test("a volume still short after fallback does not masquerade as a complete cached volume", async () => {
  const { open, cached } = await setup(105);
  const volume = records(102);
  fakeProvider(volume.slice(0, 1), volume);
  await expect(open("105")).rejects.toThrow("Incomplete provider volume");
  expect(await cached()).toEqual([]);
});

test("Daily Hadith uses the original provider sample when the cache is empty", async () => {
  vi.setSystemTime(new Date("2026-11-28T12:00:00Z"));
  const t = convexTest(schema, modules);
  const dailyVolumePath = "/api/early-access/book/bukhari/volume/1";
  const requests = fakeProvider(records(205), [], dailyVolumePath);

  const daily = await t.action(api.actions.daily.getDailyHadith, {});
  expect(daily?.providerHadithId).toBe("21");
  expect(requests).toEqual([{ path: dailyVolumePath, page: 1 }]);
  const cached = await t.query(internal.hadiths.listByVolume, {
    provider: "sunnah_now", collectionSlug: "bukhari", volumeId,
  });
  expect(cached).toHaveLength(50);
});

test("a cached outline seed keeps its source timestamp and any existing production row", async () => {
  const t = convexTest(schema, modules);
  const existing = { collectionSlug, volumes: [{ volumeId, title: "Volume 1", hadithCount: 205 }] };
  await expect(t.mutation(internal.collections.upsertOutline, {
    collectionSlug, volumes: [], seedIndexedAt: Date.now() - 5_000,
  })).rejects.toThrow("Invalid cached outline seed");
  const timestamp = Date.now() - 5_000;
  const firstId = await t.mutation(internal.collections.upsertOutline, { ...existing, seedIndexedAt: timestamp });
  await expect(t.mutation(internal.collections.upsertOutline, {
    ...existing, volumes: [{ volumeId, title: "Changed", hadithCount: 101 }], seedIndexedAt: timestamp + 1_000,
  })).resolves.toBe(firstId);
  expect(await t.query(api.collections.getOutline, { collectionSlug })).toMatchObject({
    _id: firstId, indexedAt: timestamp, volumes: existing.volumes,
  });
});
