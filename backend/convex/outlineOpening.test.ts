import { convexTest } from "convex-test";
import { expect, test, vi } from "vitest";
import { api } from "./_generated/api";
import * as provider from "./lib/sunnahNow";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");

test("Reader opens concurrently from cache before one slow provider refresh completes", async () => {
  const t = convexTest(schema, modules);
  const args = { collectionSlug: "bukhari" };
  const cachedVolumes = [{ volumeId: "1", title: "Volume 1", hadithCount: 1 }];
  const refreshedVolumes = [{ ...cachedVolumes[0], firstChapterTitle: "Refreshed" }];
  await t.run((ctx) =>
    ctx.db.insert("collectionOutlines", { ...args, volumes: cachedVolumes, indexedAt: 123 }),
  );
  const cached = await t.query(api.collections.getOutline, args);
  let releaseProvider = () => {};
  const providerResponse = new Promise<typeof refreshedVolumes>((resolve) => {
    releaseProvider = () => resolve(refreshedVolumes);
  });
  let providerStarted = () => {};
  const providerStart = new Promise<"provider">((resolve) => {
    providerStarted = () => resolve("provider");
  });

  vi.useFakeTimers();
  vi.setSystemTime(new Date("2026-11-28T10:03:08Z"));
  const refresh = vi.spyOn(provider, "buildCollectionOutline").mockImplementation(() => {
    providerStarted();
    return providerResponse;
  });
  const open = () => t.action(api.actions.hadithData.getCollectionOutline, args);
  const openings = Promise.all([open(), open()]);
  try {
    expect(await Promise.race([openings, providerStart])).toEqual([cached, cached]);
    await vi.advanceTimersByTimeAsync(0);
    expect(await providerStart).toBe("provider");
    expect(await open()).toEqual(cached);
    releaseProvider();
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    expect(refresh).toHaveBeenCalledExactlyOnceWith("bukhari");
    expect((await open())?.volumes).toEqual(refreshedVolumes);
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    expect(refresh).toHaveBeenCalledTimes(1);
  } finally {
    releaseProvider();
    await openings;
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    vi.useRealTimers();
    refresh.mockRestore();
  }
});
