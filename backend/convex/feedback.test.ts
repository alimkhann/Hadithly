/// <reference types="vite/client" />
import { readFileSync } from "node:fs";
import { convexTest } from "convex-test";
import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { internal } from "./_generated/api";
import schema from "./schema";
import { feedbackFingerprint, hashBytes, parseMetadata, HOSTED_MEDIA_LIMIT, type Attachment } from "./lib/feedbackProtocol";
import { limits } from "./lib/feedbackPolicy";
import { buildArabic, buildTranslation, FixtureArtifacts, fixtureTime, syntheticVolumes, verifiedLicense } from "./lib/layeredContent.test-helper";
import { arabicContentSHA256, layerManifestReceipt } from "./lib/layeredContent";
import type { LayerManifest } from "./lib/layeredContentContract";
import { locatorBucket } from "./lib/layeredRelease";

const localQa = "a".repeat(64);
const guestInstall = "11111111-1111-4111-8111-111111111111";
const at = Date.parse("2026-12-26T00:00:00Z");
const fixture = (name: string) => readFileSync(new URL("../workers/feedback/testdata/" + name, import.meta.url));
const media = [
  ["synthetic.png", "image/png", "image"], ["synthetic.jpg", "image/jpeg", "image"],
  ["synthetic.mp4", "video/mp4", "video"],
] as const;
const owner = { subject: "account-one", tokenIdentifier: "https://fixture.example|account-one" };
const other = { subject: "account-two", tokenIdentifier: "https://fixture.example|account-two" };
const makeRequest = (id: string, text = "A synthetic report", files: readonly (readonly [string, Attachment["mimeType"], Attachment["kind"]])[] = [],
  installId = guestInstall, consent = true, extra: Record<string, unknown> = {}) => {
  const parts = files.map(([name, mimeType, kind]) => ({ data: fixture(name), mimeType, kind }));
  const form = new FormData();
  form.set("metadata", JSON.stringify({ version: 1, requestId: id, installId, platform: "ios", appVersion: "0.1.1 (3)", text, consent,
    attachments: parts.map(a => ({ kind: a.kind, mimeType: a.mimeType, byteSize: a.data.length })), ...extra }));
  parts.forEach((a, i) => form.set("attachment" + i, new Blob([Uint8Array.from(a.data)], { type: a.mimeType }), "media" + i));
  return form;
};
beforeEach(async () => {
  vi.useFakeTimers(); vi.setSystemTime(at);
  vi.stubEnv("CONVEX_CLOUD_URL", "http://127.0.0.1:3210");
  vi.stubEnv("FEEDBACK_LOCAL_ENABLED", "1");
  vi.stubEnv("HADITHLY_LOCAL_QA_KEY_SHA256", await hashBytes(new TextEncoder().encode(localQa)));
});
afterEach(() => { vi.unstubAllEnvs(); vi.useRealTimers(); });

test("ordinary local endpoint accepts verified text, PNG/JPEG and actual video, exact retry, owner isolation and retention", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const a = t.withIdentity(owner), b = t.withIdentity(other);
  const id = crypto.randomUUID();
  const send = (client: typeof a, text: string) => client.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(id, text, media) });
  const first = await send(a, "A synthetic report");
  expect(first.status).toBe(201);
  const receipt = await first.json() as { reportId: string };
  const retry = await send(a, "A synthetic report");
  expect(retry.status).toBe(200); expect(await retry.json()).toEqual({ status: "accepted", reportId: receipt.reportId });
  expect((await send(a, "Different text")).status).toBe(409);
  const independent = await send(b, "A synthetic report");
  expect(independent.status).toBe(201); expect((await independent.json() as { reportId: string }).reportId).not.toBe(receipt.reportId);
  const state = await t.run(async ctx => ({
    reports: await ctx.db.query("feedbackReports").take(100), media: await ctx.db.query("feedbackLocalMedia").take(100),
  }));
  expect(state.reports).toHaveLength(2); expect(state.media).toHaveLength(6);
  expect(state.reports.every(x => x.state === "accepted" && x.consent && x.ownerDigest !== owner.tokenIdentifier)).toBe(true);
  expect(state.reports[0]).not.toHaveProperty("installId"); expect(state.reports[0]).not.toHaveProperty("email");
  await t.mutation(internal.evidence.sweepStorageOrphans, { nowMs: at + 3 * 60 * 60_000 });
  expect(await t.run(ctx => ctx.db.system.get("_storage", state.media[0].storageId))).not.toBeNull();
  vi.setSystemTime(at + limits.retention + 1);
  await t.mutation(internal.feedback.retain, {});
  expect(await t.run(ctx => ctx.db.query("feedbackReports").take(100))).toEqual([]);
  expect(await t.run(ctx => ctx.db.query("feedbackLocalMedia").take(100))).toEqual([]);
  expect(await t.run(ctx => ctx.db.system.get("_storage", state.media[0].storageId))).toBeNull();
});

test("local guests require exact QA, malformed media and authorization deny, guest and global caps reject", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const submit = (body: FormData, headers: Record<string, string> = {}) => t.fetch("/feedback/v1/report", { method: "POST", body, headers });
  const qa = { "X-Hadithly-Local-QA": localQa };
  expect((await submit(makeRequest(crypto.randomUUID()))).status).toBe(401);
  expect((await submit(makeRequest(crypto.randomUUID()), { ...qa, authorization: "Bearer invalid" })).status).toBe(401);
  expect((await submit(makeRequest(crypto.randomUUID(), "No consent", [], guestInstall, false), qa)).status).toBe(400);
  expect((await submit(makeRequest(crypto.randomUUID(), "Wrong type", [["synthetic.jpg", "image/png", "image"]]), qa)).status).toBe(415);
  expect((await submit(makeRequest(crypto.randomUUID(), "Too long", [["too-long.mp4", "video/mp4", "video"]]), qa)).status).toBe(415);
  expect((await submit(makeRequest(crypto.randomUUID(), "One"), qa)).status).toBe(201);
  expect((await submit(makeRequest(crypto.randomUUID(), "Two"), qa)).status).toBe(201);
  expect((await submit(makeRequest(crypto.randomUUID(), "Three"), qa)).status).toBe(429);
  await t.run(async ctx => {
    const budget = await ctx.db.query("feedbackBudgets").first();
    await ctx.db.patch(budget!._id, { guests: limits.guestTotal });
  });
  expect((await submit(makeRequest(crypto.randomUUID(), "Global", [], crypto.randomUUID()), qa)).status).toBe(429);
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  expect((await submit(makeRequest(crypto.randomUUID()), qa)).status).toBe(503);
});

test("hosted metadata control requires configured service secret; no raw media enters it", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const metadata = { version: 1, requestId: crypto.randomUUID(), installId: guestInstall, platform: "android",
    appVersion: "0.1.1", text: "Fixture", consent: true, attachments: [] };
  const fingerprint = await hashBytes(new TextEncoder().encode(JSON.stringify({ ...metadata, attachments: [] })));
  const body = JSON.stringify({ metadata, attachments: [], fingerprint });
  const call = (headers: Record<string, string>) => t.fetch("/feedback/v1/control/reserve", { method: "POST", headers: { "content-type": "application/json", ...headers }, body });
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  vi.stubEnv("FEEDBACK_HOSTED_ENABLED", "1"); vi.stubEnv("FEEDBACK_WORKER_SECRET", "b".repeat(64));
  const secret = { "X-Hadithly-Feedback-Secret": "b".repeat(64) };
  expect((await call({})).status).toBe(401);
  expect((await call({ ...secret, "X-Hadithly-Local-QA": localQa })).status).toBe(401);
  expect((await call({ ...secret, authorization: "Bearer invalid" })).status).toBe(401);
  const fresh = await call(secret); expect(fresh.status).toBe(200);
  const reserved = await fresh.json() as { reportId: string; attemptId: string; status: string };
  expect(reserved.status).toBe("reserved");
  const done = await t.fetch("/feedback/v1/control/commit", { method: "POST", headers: { "content-type": "application/json", ...secret },
    body: JSON.stringify({ reportId: reserved.reportId, attemptId: reserved.attemptId, fingerprint, objects: [] }) });
  expect(done.status).toBe(200);
  const again = await call(secret); expect(await again.json()).toEqual({ status: "accepted", reportId: reserved.reportId });
});

test("signed-in report quota stays account-scoped and deletion marker blocks new submissions", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const a = t.withIdentity(owner), b = t.withIdentity(other);
  for (let i = 0; i < limits.accountReports; i++)
    expect((await a.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(crypto.randomUUID(), "Fixture " + i) })).status).toBe(201);
  expect((await a.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(crypto.randomUUID()) })).status).toBe(429);
  expect((await b.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(crypto.randomUUID()) })).status).toBe(201);
  const subjectDigest = await hashBytes(new TextEncoder().encode(other.subject));
  await t.run(ctx => ctx.db.insert("accountDeletionMarkers", { subjectDigest, requestedAt: at }));
  expect((await b.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(crypto.randomUUID()) })).status).toBe(401);
});

test("general feedback keeps canonical subject and message, shares quotas, and isolates idempotent receipts by owner", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const a = t.withIdentity(owner), b = t.withIdentity(other);
  const id = crypto.randomUUID();
  const send = (client: typeof a, fields: Record<string, unknown>, text: string, requestId = id) =>
    client.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(requestId, text, [], guestInstall, true, fields) });
  const general = { kind: "general", subject: "Спасибо" };
  const first = await send(a, { ...general, subject: "  Спасибо " }, "  Отлично!  ");
  expect(first.status).toBe(201);
  const receipt = await first.json();
  const retry = await send(a, general, "Отлично!");
  expect(retry.status).toBe(200); expect(await retry.json()).toEqual(receipt);
  expect((await send(a, { ...general, subject: "Different" }, "Отлично!")).status).toBe(409);
  expect((await send(a, general, "Different message")).status).toBe(409);
  expect((await send(a, {}, "Отлично!")).status).toBe(409);
  const independent = await send(b, general, "Отлично!");
  expect(independent.status).toBe(201); expect(await independent.json()).not.toEqual(receipt);
  const rows = await t.run(ctx => ctx.db.query("feedbackReports").take(100));
  expect(rows).toHaveLength(2);
  expect(rows.every(row => row.kind === "general" && row.subject === general.subject && row.text === "Отлично!" &&
    !row.attachments.length && row.state === "accepted")).toBe(true);
  expect(await t.run(ctx => ctx.db.query("feedbackLocalMedia").take(100))).toEqual([]);
  for (let i = 1; i < limits.accountReports; i++)
    expect((await send(a, {}, "Issue", crypto.randomUUID())).status).toBe(201);
  expect((await send(a, general, "Another message", crypto.randomUUID())).status).toBe(429);
  expect((await send(a, general, "Отлично!")).status).toBe(200);
});

test("general feedback rejects absent, malformed, excessive or media-bearing inputs before allocating quota", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const a = t.withIdentity(owner);
  const submit = (extra: Record<string, unknown>, text = "Message", files: typeof media[number][] = [], consent = true) =>
    a.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(crypto.randomUUID(), text, files, guestInstall, consent, extra) });
  const general = { kind: "general", subject: "Subject" };
  for (const fields of [{ kind: "general" }, { subject: "Subject" }, { ...general, kind: "issue" },
    { ...general, subject: " " }, { ...general, subject: "Line\nBreak" }, { ...general, subject: "a\u2028b" },
    { ...general, subject: "a\u0085b" }, { ...general, subject: "\ud800" }, { ...general, subject: "😀".repeat(121) },
    { ...general, unexpected: "x" }]) expect((await submit(fields)).status).toBe(400);
  for (const text of [" ", "\u0000", "\ud800", "a".repeat(1992)])
    expect((await submit(general, text)).status).toBe(400);
  expect((await submit(general, "Message", [media[0]])).status).toBe(400);
  expect((await submit(general, "Message", [], false)).status).toBe(400);
  expect(await t.run(ctx => ctx.db.query("feedbackRates").take(100))).toEqual([]);
  expect(await t.run(ctx => ctx.db.query("feedbackReports").take(100))).toEqual([]);
  expect((await submit({ ...general, subject: "😀".repeat(120) }, "a".repeat(1878))).status).toBe(201);
});

test("hosted reserve commits normalized general feedback without media", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  vi.stubEnv("FEEDBACK_HOSTED_ENABLED", "1"); vi.stubEnv("FEEDBACK_WORKER_SECRET", "b".repeat(64));
  const metadata = parseMetadata({ version: 1, requestId: crypto.randomUUID(), installId: guestInstall, platform: "android",
    appVersion: "0.1.1", text: " Thank you ", consent: true, attachments: [], kind: "general", subject: " Suggestion " }, HOSTED_MEDIA_LIMIT);
  const fingerprint = await feedbackFingerprint(metadata, []);
  const headers = { "content-type": "application/json", "X-Hadithly-Feedback-Secret": "b".repeat(64) };
  const submit = (path: string, body: object) => t.fetch("/feedback/v1/control/" + path, { method: "POST", headers, body: JSON.stringify(body) });
  expect((await submit("reserve", { metadata: { ...metadata, subject: "Changed" }, attachments: [], fingerprint })).status).toBe(400);
  const reserved = await submit("reserve", { metadata, attachments: [], fingerprint });
  expect(reserved.status).toBe(200);
  const { reportId, attemptId } = await reserved.json() as { reportId: string; attemptId: string };
  expect((await submit("commit", { reportId, attemptId, fingerprint, objects: [] })).status).toBe(200);
  expect(await t.run(ctx => ctx.db.query("feedbackReports").first())).toMatchObject({
    reportId, kind: "general", subject: "Suggestion", text: "Thank you", state: "accepted", transport: "r2", attachments: [],
  });
});


const manualTranslation = { kind: "manual", collection: "Bukhari", reference: "1", language: "ru" } as const;
const translationFields = (translation: object) => ({ kind: "translation", translation });
test("manual translation reports preserve only typed user-entered locator, require consent, and share quotas and exact receipts", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const a = t.withIdentity(owner), b = t.withIdentity(other);
  const send = (client: typeof a, context: object, id = crypto.randomUUID(), consent = true, files: typeof media[number][] = []) =>
    client.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(id, "Check wording", files, guestInstall, consent, translationFields(context)) });
  for (const context of [{ ...manualTranslation, collection: " " }, { ...manualTranslation, reference: "1\n2" },
    { ...manualTranslation, language: "RU" }, { ...manualTranslation, language: "private-email@example.com" },
    { ...manualTranslation, reference: "a".repeat(121) }, { ...manualTranslation, account: "not permitted" },
    { ...manualTranslation, source: "gemini_ai" }, { ...manualTranslation, translationText: "not permitted" }]) {
    expect((await send(a, context)).status).toBe(400);
  }
  expect((await send(a, manualTranslation, crypto.randomUUID(), false)).status).toBe(400);
  expect((await send(a, manualTranslation, crypto.randomUUID(), true, [media[0]])).status).toBe(400);
  expect(await t.run(ctx => ctx.db.query("feedbackRates").take(100))).toEqual([]);
  const id = crypto.randomUUID();
  const first = await send(a, { ...manualTranslation, collection: " Bukhari " }, id);
  expect(first.status).toBe(201);
  const receipt = await first.json();
  const retry = await send(a, manualTranslation, id);
  expect(retry.status).toBe(200); expect(await retry.json()).toEqual(receipt);
  expect((await send(a, { ...manualTranslation, reference: "2" }, id)).status).toBe(409);
  const independent = await send(b, manualTranslation, id);
  expect(independent.status).toBe(201); expect(await independent.json()).not.toEqual(receipt);
  for (let i = 1; i < limits.accountReports; i++) {
    expect((await a.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(crypto.randomUUID()) })).status).toBe(201);
  }
  expect((await send(a, manualTranslation)).status).toBe(429);
  expect((await send(a, manualTranslation, id)).status).toBe(200);
  const rows = await t.run(ctx => ctx.db.query("feedbackReports").take(100));
  expect(rows).toHaveLength(limits.accountReports + 1);
  expect(rows.filter(x => x.kind === "translation")).toHaveLength(2);
  expect(rows.find(x => x.kind === "translation")?.translation).toEqual(manualTranslation);
});

test("layered translation context validates authorized exact base, canonical passage, pack locale and account; sparse coverage remains explicit", async () => {
  vi.setSystemTime(fixtureTime);
  vi.stubEnv("HADITHLY_LAYERED_CONTENT_ENABLED", "true");
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const artifacts = new FixtureArtifacts(), volumes = syntheticVolumes(20);
  const base = await buildArabic(artifacts, volumes, verifiedLicense);
  const full = await buildTranslation(artifacts, base, "ru", "4.2", 1);
  const sparse = await buildTranslation(artifacts, base, "ru", "4.3", 5);
  const canonicalId = volumes[0].passages[0].canonicalId;
  const digest = await arabicContentSHA256(base);
  const stage = async (manifest: LayerManifest) => {
    const { sha256 } = await layerManifestReceipt(manifest);
    const id = await t.run(async ctx => {
      const licenseId = await ctx.db.insert("licenseRecords", { ...manifest.license, createdAt: fixtureTime, updatedAt: fixtureTime });
      const grantId = await ctx.db.insert("contentReleaseGrants", { licenseId,
        scope: { kind: "layer", manifestSHA256: sha256, expiresAt: fixtureTime + 100_000, audience: { kind: "account", tokenIdentifier: owner.tokenIdentifier } } });
      return ctx.db.insert("layeredContentReleases", { manifest, manifestSHA256: sha256, arabicContentSHA256: digest,
        grantId, publishedAt: fixtureTime, ...(manifest.kind === "base" ? { locator: { sha256: "b".repeat(64), bits: 2 } } : {}) });
    });
    return { sha256, id };
  };
  const arabic = await stage(base), pack = await stage(full), partial = await stage(sparse);
  await t.run(ctx => ctx.db.insert("layeredContentLocations", { locatorSHA256: "b".repeat(64), bucket: locatorBucket(canonicalId, 2),
    records: [{ canonicalId, shard: 0, row: 0 }] }));
  const context = { kind: "layered", collectionId: base.collectionId, canonicalId, language: "ru",
    arabicManifestSHA256: arabic.sha256, translationManifestSHA256: pack.sha256 };
  const a = t.withIdentity(owner), b = t.withIdentity(other);
  const send = (client: typeof a, translation: object, id = crypto.randomUUID()) =>
    client.fetch("/feedback/v1/report", { method: "POST", body: makeRequest(id, "Check this passage", [], guestInstall, true, translationFields(translation)) });
  for (const forged of [{ ...context, language: "en" }, { ...context, canonicalId: "not-a-passage" },
    { ...context, collectionId: "other" }, { ...context, arabicManifestSHA256: "d".repeat(64) },
    { ...context, translationManifestSHA256: "f".repeat(64) }]) expect((await send(a, forged)).status).toBe(422);
  const wrongOwner = await send(b, context);
  expect(wrongOwner.status).toBe(422);
  expect(await wrongOwner.json()).toEqual({ status: "rejected", code: "reference_unavailable" });
  expect(await t.run(ctx => ctx.db.query("feedbackReports").take(100))).toEqual([]);
  const id = crypto.randomUUID();
  expect((await send(a, context, id)).status).toBe(201);
  expect((await send(a, { ...context, translationManifestSHA256: partial.sha256 })).status).toBe(201);
  const rows = await t.run(ctx => ctx.db.query("feedbackReports").take(100));
  expect(rows).toHaveLength(2);
  expect(rows[0].translation).toEqual({ ...context, editionId: full.edition.editionId, revision: full.edition.revision,
    sourceKey: full.license.sourceKey, passageCoverageVerified: true });
  expect(rows[1].translation).toMatchObject({ kind: "layered", revision: sparse.edition.revision, passageCoverageVerified: false });
  await t.run(ctx => ctx.db.patch(pack.id, { withdrawnAt: fixtureTime }));
  expect((await send(a, context)).status).toBe(422);
  expect((await send(a, context, id)).status).toBe(200);

  const active = { ...context, translationManifestSHA256: partial.sha256 };
  const grants = await t.run(async ctx => [await ctx.db.get(arabic.id), await ctx.db.get(partial.id)]);
  const scope = grants.map(layer => `${base.collectionId}:${layer?.grantId}`).join(",");
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS", scope);
  const signed = (key?: string) => b.fetch("/feedback/v1/report", { method: "POST", headers: key ? { "X-Hadithly-Local-QA": key } : {},
    body: makeRequest(crypto.randomUUID(), "Check this passage", [], guestInstall, true, translationFields(active)) });
  const guest = (key?: string) => t.fetch("/feedback/v1/report", { method: "POST", headers: key ? { "X-Hadithly-Local-QA": key } : {},
    body: makeRequest(crypto.randomUUID(), "Check this passage", [], guestInstall, true, translationFields(active)) });
  expect((await signed()).status).toBe(422);
  expect((await signed("c".repeat(64))).status).toBe(422);
  expect((await guest()).status).toBe(401);
  expect((await guest("c".repeat(64))).status).toBe(401);
  expect((await signed(localQa)).status).toBe(201);
  expect((await guest(localQa)).status).toBe(201);
  const scopedReports = await t.run(ctx => ctx.db.query("feedbackReports").take(100));
  expect(scopedReports).toHaveLength(4);
  for (const row of scopedReports) {
    expect(row).not.toHaveProperty("localQaVerified");
    expect(JSON.stringify(row)).not.toContain(localQa);
  }
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS", `${base.collectionId}:${grants[0]?.grantId}`);
  expect((await guest(localQa)).status).toBe(422);
  vi.stubEnv("HADITHLY_LOCAL_QA_GRANTS", scope);
  vi.stubEnv("HADITHLY_LOCAL_QA_KEY_SHA256", "d".repeat(64));
  expect((await signed(localQa)).status).toBe(422);
  expect((await guest(localQa)).status).toBe(401);
  vi.stubEnv("CONVEX_CLOUD_URL", "https://fixture.convex.cloud");
  vi.stubEnv("FEEDBACK_HOSTED_ENABLED", "1");
  vi.stubEnv("FEEDBACK_WORKER_SECRET", "b".repeat(64));
  const metadata = parseMetadata({ version: 1, requestId: crypto.randomUUID(), installId: guestInstall, platform: "ios",
    appVersion: "0.1.1", text: "Check this passage", consent: true, attachments: [], ...translationFields(active) }, HOSTED_MEDIA_LIMIT);
  const fingerprint = await feedbackFingerprint(metadata, []);
  const hostedBody = JSON.stringify({ metadata, attachments: [], fingerprint });
  expect((await b.fetch("/feedback/v1/control/reserve", { method: "POST", headers: {
    "content-type": "application/json", "X-Hadithly-Feedback-Secret": "b".repeat(64), "X-Hadithly-Local-QA": localQa,
  }, body: hostedBody })).status).toBe(401);
  expect((await b.fetch("/feedback/v1/control/reserve", { method: "POST", headers: {
    "content-type": "application/json", "X-Hadithly-Feedback-Secret": "b".repeat(64),
  }, body: JSON.stringify({ metadata: { ...metadata, localQaVerified: true }, attachments: [], fingerprint }) })).status).toBe(400);
});

test("legacy context derives canonical source from visible registered translation rather than trusting client attribution", async () => {
  const t = convexTest(schema, import.meta.glob("./**/*.ts"));
  const a = t.withIdentity(owner);
  const translationId = await t.run(async ctx => {
    const licenseRecordId = await ctx.db.insert("licenseRecords", { ...verifiedLicense, createdAt: at, updatedAt: at });
    const hadithId = await ctx.db.insert("hadiths", { provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "1",
      arabicText: "Synthetic Arabic", referenceDisplay: "Bukhari 1", collectionName: "Bukhari", licenseRecordId, createdAt: at });
    return ctx.db.insert("translations", { hadithId, language: "ru", source: "official", sourceLabel: "Synthetic translator",
      status: "live", isDefault: true, groundingUsed: false, content: "Synthetic text", createdAt: at, updatedAt: at });
  });
  const context = { kind: "legacy", translationId, language: "ru" };
  const send = (translation: object) => a.fetch("/feedback/v1/report", { method: "POST",
    body: makeRequest(crypto.randomUUID(), "Check this passage", [], guestInstall, true, translationFields(translation)) });
  expect((await send({ ...context, source: "gemini_ai" })).status).toBe(400);
  expect((await send({ ...context, language: "en" })).status).toBe(422);
  expect((await send({ ...context, translationId: "nonexistent" })).status).toBe(422);
  expect((await send(context)).status).toBe(201);
  const report = await t.run(ctx => ctx.db.query("feedbackReports").first());
  expect(report?.translation).toEqual({ ...context, source: "official", canonicalId: "sunnah_now:bukhari:1", collectionSlug: "bukhari" });
  await t.run(ctx => ctx.db.patch(translationId, { status: "archived" }));
  expect((await send(context)).status).toBe(422);
});
