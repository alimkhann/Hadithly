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
  const send = vi.fn(async (_url: string, _request: RequestInit) => Response.json([{ id, score: 0.8 }, { id: "b".repeat(64), score: 0.55 }]));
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
  expect(await search("word " + " ".repeat(3000))).toBeNull();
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
  const valid = await search();
  expect(valid?.meaningReceipt).toMatch(/^[a-f0-9]{64}$/);
  const access = { schemaVersion: 3 as const, arabicManifestSHA256: digest, locale: "en", meaningReceipt: valid.meaningReceipt };
  expect(await client.query(api.layeredContent.validateMeaningAccess, access)).toBe(true);
  await t.mutation(internal.layeredContent.withdrawLayeredSearch, { digest });
  expect(await client.query(api.layeredContent.validateMeaningAccess, access)).toBe(false);
  const target = { canonicalId: "fawaz-" + id };
  expect(await client.query(internal.semantic.resolve, { ...target, manifestSHA256: digest, locale: "en", meaningReceipt: valid.meaningReceipt })).toBeNull();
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

test("hosted meaning requires explicit current semantic approval for the exact grant, index and locale", async () => {
  const { t, client, grantId, send, search } = await setup();
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  const args = { schemaVersion: 3 as const, arabicManifestSHA256: digest };
  expect(await client.query(api.layeredContent.getMeaningLocales, args)).toEqual([]);
  expect(await search()).toBeNull();
  const approval = { manifestSHA256: digest, grantId, indexSHA256: digest,
    permissionRef: "https://fixture.invalid/semantic-rights", approvalRevision: "c".repeat(64),
    workerHost: "had70-private-local.example.workers.dev", workerVersion: "aaaabbbb-1111-2222-3333-ccccdddd0000",
    vectorMutation: "bbbbcccc-0000-1111-2222-ddddeeee0000", vectorCount: 42, modelRevision: "d".repeat(64),
    locales: ["en"], expiresAt: fixtureTime + 15_000 };
  const configure = (row: object) => vi.stubEnv("HADITHLY_HOSTED_MEANING_APPROVALS", JSON.stringify([row]));
  for (const row of [
    { ...approval, grantId: "other" }, { ...approval, indexSHA256: "b".repeat(64) },
    { ...approval, permissionRef: "https://fixture.invalid/permission" },
    { ...approval, workerHost: "other" }, { ...approval, modelRevision: "" },
    { ...approval, vectorCount: 41 }, { ...approval, workerVersion: "" }, { ...approval, vectorMutation: "" },
    { ...approval, locales: ["kk"] }, { ...approval, expiresAt: fixtureTime },
  ]) {
    configure(row);
    expect(await search()).toBeNull();
    expect(await client.query(api.layeredContent.getMeaningLocales, args)).toEqual([]);
  }
  configure(approval);
  expect(await t.query(api.layeredContent.getMeaningLocales, args)).toEqual([]);
  const other = t.withIdentity({ subject: "other", tokenIdentifier: "https://fixture.invalid|other" });
  expect(await other.query(api.layeredContent.getMeaningLocales, args)).toEqual([]);
  expect(await other.mutation(internal.semantic.reserve, { manifestSHA256: digest, locale: "en" })).toBeNull();
  expect(await client.mutation(internal.semantic.reserve,
    { manifestSHA256: digest, locale: "en", localQaKey: "a".repeat(64) })).toBeNull();
  expect(await search(query, "ru")).toBeNull();
  expect(await search(query, "en", digest, true)).toBeNull();
  expect(send).not.toHaveBeenCalled();
  expect(await client.query(api.layeredContent.getMeaningLocales, args)).toEqual(["en"]);
  const scores = [{ id, score: 0.8 }, { id: "b".repeat(64), score: 0.55 }];
  const bound = (request: RequestInit, mismatch = false) => {
    const headers = new Headers(request.headers);
    if (mismatch) headers.set("X-Meaning-Vector-Mutation", "unexpected");
    return request.method === "HEAD" ? new Response(null, { status: 204, headers }) : Response.json(scores, { headers });
  };
  send.mockImplementationOnce(async () => new Response(null, { status: 404 }));
  expect(await search()).toBeNull();
  expect(send).toHaveBeenCalledTimes(1);
  expect(send.mock.calls[0]?.[1]).toMatchObject({ method: "HEAD" });
  send.mockImplementation(async (_url, request) => bound(request));
  const hit = await search();
  expect(hit).toMatchObject({ canonicalId: "fawaz-" + id, manifestSHA256: digest, expiresAt: approval.expiresAt });
  expect(hit.meaningReceipt).toMatch(/^[a-f0-9]{64}$/);
  const access = { ...args, locale: "en", meaningReceipt: hit.meaningReceipt };
  expect(await client.query(api.layeredContent.validateMeaningAccess, access)).toBe(true);
  expect(await other.query(api.layeredContent.validateMeaningAccess, access)).toBe(false);
  const usage = await t.run(ctx => ctx.db.query("semanticSearchUsage").unique());
  await t.run(ctx => ctx.db.patch(usage!._id, { requests: 250 }));
  expect(await client.query(api.layeredContent.validateMeaningAccess, access)).toBe(true);
  await t.run(ctx => ctx.db.patch(usage!._id, { requests: 3 }));
  send.mockImplementationOnce(async (_url, request) => bound(request))
    .mockImplementationOnce(async (_url, request) => bound(request, true));
  expect(await search()).toBeNull();
  send.mockImplementation(async (_url, request) => {
    if (request.method === "POST") configure({ ...approval, approvalRevision: "e".repeat(64) });
    return bound(request);
  });
  expect(await search()).toBeNull();
  expect(await client.query(api.layeredContent.validateMeaningAccess, access)).toBe(false);
  configure(approval);
  send.mockImplementation(async (_url, request) => {
    if (request.method === "POST") configure({ ...approval, vectorMutation: "ccccdddd-1111-2222-3333-eeeeffff0000" });
    return bound(request);
  });
  expect(await search()).toBeNull();
  configure(approval);
  send.mockImplementation(async (_url, request) => {
    if (request.method === "HEAD") configure({ ...approval, approvalRevision: "e".repeat(64) });
    return bound(request);
  });
  const prior = send.mock.calls.length;
  expect(await search()).toBeNull();
  expect(send.mock.calls.length).toBe(prior + 1);
  configure(approval);
  send.mockImplementation(async (_url, request) => {
    if (request.method === "POST") await t.run(ctx => ctx.db.patch(grantId, { revokedAt: fixtureTime }));
    return bound(request);
  });
  expect(await search()).toBeNull();
  expect(await search()).toBeNull();
  expect(await client.query(api.layeredContent.getMeaningLocales, args)).toEqual([]);
  expect(await client.query(api.layeredContent.validateMeaningAccess, access)).toBe(false);
});

test("hosted reading invitation alone does not grant meaning, and an effective invite change fences the tap receipt", async () => {
  const { t, client, grantId, send } = await setup();
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  vi.stubEnv("HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY", "true");
  const release = await t.run(async ctx => {
    const row = await ctx.db.query("layeredContentReleases").unique();
    if (!row) throw new Error("Missing release");
    await ctx.db.insert("contentReleasePointers", { collectionSlug: row.manifest.collectionId,
      active: false, layeredActive: true, layeredVisibleTo: owner.tokenIdentifier, layeredArabicReleaseId: row._id });
    return row;
  });
  const identity = { subject: "invitee", tokenIdentifier: "https://fixture.invalid|invitee" };
  const invitee = t.withIdentity(identity);
  const inviteArgs = { manifestSHA256: digest, tokenIdentifier: identity.tokenIdentifier, expiresAt: fixtureTime + 20_000 };
  await t.mutation(internal.layeredInvitations.approveInvitations, { manifestSHA256: digest,
    permissionRef: "https://fixture.invalid/invitation-rights", approvalRevision: "f".repeat(64), expiresAt: fixtureTime + 30_000 });
  const invitedGrant = await t.mutation(internal.layeredInvitations.inviteReader, inviteArgs);
  const approval = { manifestSHA256: digest, grantId, indexSHA256: digest,
    permissionRef: "https://fixture.invalid/semantic-rights", approvalRevision: "c".repeat(64),
    workerHost: "had70-private-local.example.workers.dev", workerVersion: "aaaabbbb-1111-2222-3333-ccccdddd0000",
    vectorMutation: "bbbbcccc-0000-1111-2222-ddddeeee0000", vectorCount: 42, modelRevision: "d".repeat(64),
    locales: ["en"], expiresAt: fixtureTime + 15_000 };
  const configure = (row: object) => vi.stubEnv("HADITHLY_HOSTED_MEANING_APPROVALS", JSON.stringify([row]));
  const args = { schemaVersion: 3 as const, arabicManifestSHA256: digest };
  configure(approval);
  expect(await invitee.query(api.layeredContent.getLayeredManifest, {
    schemaVersion: 3, collectionId: release.manifest.collectionId,
  })).not.toBeNull();
  expect(await invitee.query(api.layeredContent.getMeaningLocales, args)).toEqual([]);
  expect(await client.query(api.layeredContent.getMeaningLocales, args)).toEqual(["en"]);
  const lookup = () => invitee.fetch("/content/meaning", { method: "POST",
    body: JSON.stringify({ manifestSHA256: digest, locale: "en", query }) }).then(response => response.json());
  expect(await lookup()).toBeNull();
  expect(send).not.toHaveBeenCalled();
  configure({ ...approval, invitedGrantIds: [invitedGrant] });
  send.mockImplementation(async (_url, request) => {
    const headers = new Headers(request.headers);
    return request.method === "HEAD" ? new Response(null, { status: 204, headers }) :
      Response.json([{ id, score: 0.8 }, { id: "b".repeat(64), score: 0.55 }], { headers });
  });
  const hit = await lookup();
  expect(hit).toMatchObject({ canonicalId: "fawaz-" + id, manifestSHA256: digest });
  const access = { ...args, locale: "en", meaningReceipt: hit.meaningReceipt };
  expect(await invitee.query(api.layeredContent.validateMeaningAccess, access)).toBe(true);
  expect(await client.query(api.layeredContent.validateMeaningAccess, access)).toBe(false);
  await t.mutation(internal.layeredInvitations.revokeReader, { manifestSHA256: digest,
    tokenIdentifier: identity.tokenIdentifier, expectedGrantId: invitedGrant });
  expect(await invitee.query(api.layeredContent.validateMeaningAccess, access)).toBe(false);
  const replacement = await t.mutation(internal.layeredInvitations.inviteReader, inviteArgs);
  expect(replacement).not.toBe(invitedGrant);
  expect(await lookup()).toBeNull();
  configure({ ...approval, approvalRevision: "e".repeat(64), invitedGrantIds: [replacement] });
  expect(await invitee.query(api.layeredContent.validateMeaningAccess, access)).toBe(false);
  const restarted = await lookup();
  expect(restarted.meaningReceipt).not.toBe(hit.meaningReceipt);
});
