/// <reference types="vite/client" />

import { convexTest } from "convex-test";
import { afterEach, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import { buildArabic, FixtureArtifacts, fixtureTime, syntheticVolumes, verifiedLicense } from "./lib/layeredContent.test-helper";
import { nawawiManifest as digest, malikManifest } from "./lib/semanticSearch";
import schema from "./schema";

afterEach(() => {
  vi.unstubAllEnvs();
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

const id = "a".repeat(64);
const query = "the boy taught to ask for help";
const owner = { subject: "owner", tokenIdentifier: "https://fixture.invalid|owner" };

async function setup(manifestSHA256 = digest, canonicalId = "fawaz-" + id) {
  vi.useFakeTimers();
  vi.setSystemTime(fixtureTime);
  vi.stubEnv("CONVEX_CLOUD_URL", "http://127.0.0.1:3210");
  vi.stubEnv("HADITHLY_LAYERED_CONTENT_ENABLED", "true");
  vi.stubEnv("HADITHLY_MEANING_HOST", "had70-private-local.example.workers.dev");
  vi.stubEnv("HADITHLY_MEANING_TOKEN", "fixture");
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const manifest = await buildArabic(new FixtureArtifacts(), syntheticVolumes(2));
  const grantId = await t.run(async ctx => {
    const licenseId = await ctx.db.insert("licenseRecords", {
      ...verifiedLicense, createdAt: fixtureTime, updatedAt: fixtureTime,
    });
    const grantId = await ctx.db.insert("contentReleaseGrants", {
      licenseId, scope: {
        kind: "layer", manifestSHA256, expiresAt: fixtureTime + 60_000,
        audience: { kind: "account", tokenIdentifier: owner.tokenIdentifier },
      },
    });
    await ctx.db.insert("layeredContentReleases", {
      manifest, manifestSHA256, grantId, publishedAt: fixtureTime,
      arabicContentSHA256: digest, locator: { sha256: digest, bits: 0 },
    });
    await ctx.db.insert("layeredContentLocations", {
      locatorSHA256: digest, bucket: 0, records: [{ canonicalId, shard: manifestSHA256 === malikManifest ? 1 : 0, row: 0 }],
    });
    await ctx.db.insert("layeredContentSearchIndexes", {
      grantId, stagedAt: fixtureTime, permissionRef: "https://fixture.invalid/permission",
      index: { searchSchemaVersion: 1, indexSHA256: digest, manifestSHA256, byteSize: 4096, chunks: [] },
    });
    return grantId;
  });
  const send = vi.fn(async () => Response.json([{ id, score: 0.8 }, { id: "b".repeat(64), score: 0.55 }]));
  vi.stubGlobal("fetch", send);
  const client = t.withIdentity(owner);
  async function search(text = query, locale = "en", selected = manifestSHA256, guest = false) {
    const response = await (guest ? t : client).fetch("/content/meaning", {
      method: "POST", body: JSON.stringify({ manifestSHA256: selected, locale, query: text }),
    });
    expect(response.headers.get("cache-control")).toContain("no-store");
    return response.json();
  }
  return { t, client, grantId, send, search };
}

test("unapproved requests never reach the provider and only aggregate daily consumption persists", async () => {
  const { t, client, send, search } = await setup();
  const args = { schemaVersion: 3 as const, arabicManifestSHA256: digest };
  expect(await t.query(api.layeredContent.getMeaningLocales, args)).toEqual([]);
  const locales = await client.query(api.layeredContent.getMeaningLocales, args);
  expect(locales).toEqual(["en", "ru", "es", "tr", "id", "hi", "bn"]);
  expect(await search("نية السفر", "ar")).toBeNull();
  expect(await search("көмек сұрау", "kk")).toBeNull();
  expect(await search("نية السفر")).toBeNull();
  expect(await search("көмек сұрау", "ru")).toBeNull();
  for (const text of ["", "16", "فواز:١٦", "fawaz-book-1:10", "x".repeat(513)]) {
    expect(await search(text)).toBeNull();
  }
  expect(await search(query, "unsupported")).toBeNull();
  expect(await search(query, "en", "0".repeat(64))).toBeNull();
  expect(await search(query, "en", digest, true)).toBeNull();
  expect(send).not.toHaveBeenCalled();
  expect(await search()).toMatchObject({ canonicalId: "fawaz-" + id, number: 1, manifestSHA256: digest });
  expect(send).toHaveBeenCalledWith("https://had70-private-local.example.workers.dev/",
    expect.objectContaining({ body: query, method: "POST", redirect: "error" }));
  const usage = await t.run(ctx => ctx.db.query("semanticSearchUsage").unique());
  expect(usage).toMatchObject({ requests: 1 });
  expect(JSON.stringify(usage)).not.toContain(query);
  await t.run(ctx => ctx.db.patch(usage!._id, { requests: 250 }));
  expect(await search()).toBeNull();
  expect(await client.query(api.layeredContent.getMeaningLocales, args)).toEqual([]);
  expect(send).toHaveBeenCalledTimes(1);
});

test("an in-flight withdrawal, wrong canonical ID, quota error or offline provider cannot yield a hit", async () => {
  const { t, client, send, search, grantId } = await setup();
  send.mockRejectedValueOnce(new Error("offline")).mockResolvedValueOnce(new Response(null, { status: 429 }))
    .mockResolvedValueOnce(Response.json([{ id: "c".repeat(64), score: 0.9 }, { id, score: 0.7 }]));
  for (let i = 0; i < 3; i++) expect(await search()).toBeNull();
  expect(await search()).not.toBeNull();
  await t.mutation(internal.layeredContent.withdrawLayeredSearch, { digest });
  const target = { canonicalId: "fawaz-" + id };
  expect(await client.query(internal.semantic.resolve, { ...target, manifestSHA256: digest })).toBeNull();
  expect(await client.query(api.layeredContent.getLayeredSearchIndexes,
    { schemaVersion: 3, arabicManifestSHA256: digest })).toEqual([]);
  expect(await search()).toBeNull();
  expect(send).toHaveBeenCalledTimes(4);
  await t.run(ctx => ctx.db.patch(grantId, { revokedAt: fixtureTime }));
  expect(await client.query(api.layeredContent.locateLayeredPassage,
    { schemaVersion: 3, arabicManifestSHA256: digest, target })).toBeNull();
});

test("Samt resolves an unnumbered second volume record only within its own active grant", async () => {
  const samt = malikManifest;
  const canonicalId = "8d7e6c4e-0f95-58e4-839c-d9cb24fdbf19";
  const { client, search, send, t } = await setup(samt, canonicalId);
  const args = { schemaVersion: 3 as const, arabicManifestSHA256: samt };
  expect(await client.query(api.layeredContent.getMeaningLocales, args)).toEqual(
    ["en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es", "pt", "sw", "hi", "bn"],
  );
  expect(await search("نية السفر", "ar", digest)).toBeNull();
  expect(await search("كلام الناس", "ar", samt)).toBeNull();
  const scores = [{ id: canonicalId, score: 0.78 }, { id: "fb2d6026-93fc-5231-95b1-2970cb265b0b", score: 0.44 }];
  send.mockResolvedValueOnce(Response.json(scores));
  expect(await search("жолаушының дұғасы", "kk", samt))
    .toMatchObject({ canonicalId, manifestSHA256: samt, number: 2 });
  send.mockImplementationOnce(async () => {
    await t.mutation(internal.layeredContent.withdrawLayeredSearch, { digest: samt });
    return Response.json(scores);
  });
  expect(await search("صلاة المسافر", "ar", samt)).toBeNull();
  expect(await client.query(api.layeredContent.getMeaningLocales, args)).toEqual([]);
});
