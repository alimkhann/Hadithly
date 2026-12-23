import assert from "node:assert/strict";
import { execFile, spawn } from "node:child_process";
import { generateKeyPairSync, randomUUID, sign } from "node:crypto";
import { once } from "node:events";
import { mkdir, mkdtemp, readFile, realpath, rename, rm, stat, symlink, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { basename, dirname, isAbsolute, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { setTimeout as delay } from "node:timers/promises";
import { promisify } from "node:util";
import { bytesReceipt, digest, importVerifiedFixtureZip } from "./fixtures/fixture-zip.mjs";
import { createRecoveryJournal, reconcileQuarantinedRestore } from "./fixtures/recovery-journal.mjs";

const exec = promisify(execFile);
const repository = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const dependencies = join(repository, "backend/node_modules");
const cliScript = join(dependencies, "convex/bin/main.js");
const issuer = "https://had49-fixture.invalid";
const fixtureKey = "had49-inert-provider-fixture";
const drafts = {
  ru: "Проверочный текст.", kk: "Сынақ мәтіні.", "es-419": "Texto de prueba.", fr: "Texte de test.",
  tr: "Deneme metni.", ur: "آزمائشی متن۔", uz: "Sinov matni.", "pt-BR": "Texto de teste.",
};
const suppliedPort = process.argv[2] ?? "3270";
const port = Number(suppliedPort);
const recovery = process.argv[3] === "--recovery";
assert(process.argv.length <= (recovery ? 4 : 3) && /^\d+$/.test(suppliedPort) && port > 1024 && port < 65535, "Pass one local port");
const loopback = "http://127.0.0.1:" + port;
const site = "http://127.0.0.1:" + (port + 1);
const binary = process.env.HADITHLY_FIXTURE_CONVEX_BINARY;
assert(binary && isAbsolute(binary), "Set HADITHLY_FIXTURE_CONVEX_BINARY to a pinned local Convex binary");
const instanceName = "had39-" + randomUUID();
const instanceSecret = randomUUID().replaceAll("-", "") + randomUUID().replaceAll("-", "");
const childEnvironment = {
  ...Object.fromEntries(["PATH", "HOME", "USER", "TMPDIR", "LANG", "LC_ALL"]
    .filter(name => process.env[name]).map(name => [name, process.env[name]])),
  CONVEX_DISABLE_METRICS: "1", DISABLE_BEACON: "1", DISABLE_METRICS_ENDPOINT: "true",
};
const encode = value => Buffer.from(JSON.stringify(value));
const abort = new AbortController();
for (const signal of ["SIGTERM", "SIGINT"]) process.once(signal, () => abort.abort());
const scratch = await mkdtemp(join(tmpdir(), "had49-v2-entitlement-"));
const backend = join(scratch, basename(scratch) + "-backend");
const state = join(scratch, "convex-state");

const runLocal = (command, argv, cwd, options = {}) =>
  exec(command, argv, { cwd, env: childEnvironment, timeout: 45_000, maxBuffer: 16 * 1024 * 1024,
    signal: abort.signal, ...options });

const cli = async (args) => (await runLocal(process.execPath, [cliScript, ...args], backend)).stdout.trim();
async function internal(name, args) {
  const output = await cli(["run", name, JSON.stringify(args)]);
  return output ? JSON.parse(output) : null;
}

const getRows = async (table, limit = 25) => {
  const output = await cli(["data", table, "--format", "json", "--limit", String(limit)]);
  return output ? JSON.parse(output) : [];
};

function makeTokens() {
  const key = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const jwk = { ...key.publicKey.export({ format: "jwk" }), kid: "had49-disposable", use: "sig", alg: "RS256" };
  const jwks = "data:text/plain;charset=utf-8;base64," + encode({ keys: [jwk] }).toString("base64");
  const configuration = "export default " + JSON.stringify({
    providers: [{ type: "customJwt", issuer, applicationID: "convex", algorithm: "RS256", jwks }],
  }) + " as const;\n";
  return { configuration, signFor(subject, aud = "convex") {
    const now = Math.floor(Date.now() / 1000);
    const header = encode({ kid: jwk.kid, alg: "RS256", typ: "JWT" }).toString("base64url");
    const claims = encode({ sub: subject, jti: randomUUID(), aud, iss: issuer, iat: now, exp: now + 600 }).toString("base64url");
    const material = header + "." + claims;
    return material + "." + sign("RSA-SHA256", Buffer.from(material), key.privateKey).toString("base64url");
  } };
}

async function rpc(kind, path, args = {}, token, allowFailure = false) {
  const response = await fetch(loopback + "/api/" + kind, {
    method: "POST", redirect: "error", signal: AbortSignal.timeout(5_000),
    headers: { "Content-Type": "application/json", ...(token ? { Authorization: "Bearer " + token } : {}) },
    body: JSON.stringify({ path, args }),
  });
  const value = await response.json();
  if (allowFailure) {
    assert(!response.ok || value.status === "error", path + " unexpectedly accepted a missing or invalid identity");
    return;
  }
  assert(response.ok && value.status === "success", path + " failed");
  return value.value;
}

async function waitFor(look, message, seconds = 12) {
  const deadline = Date.now() + seconds * 1000;
  while (Date.now() < deadline) {
    abort.signal.throwIfAborted();
    const found = await look();
    if (found) return found;
    await delay(150, undefined, { signal: abort.signal });
  }
  throw new Error(message);
}

const artifacts = new Map();
const subscriberKey = randomUUID();
let subscriber;
let subscriberCalls = 0;
const originServer = createServer((req, res) => {
  if (req.url?.startsWith("/v1/subscribers/")) {
    subscriberCalls++;
    if (req.method !== "GET" || req.headers.authorization !== "Bearer " + subscriberKey ||
        req.url !== "/v1/subscribers/" + subscriber?.original_app_user_id) {
      res.writeHead(403).end();
      return;
    }
    res.writeHead(200, { "Content-Type": "application/json" });
    res.end(encode({ request_date_ms: Date.now(), subscriber }));
    return;
  }
  const bytes = req.method === "GET" && artifacts.get(req.url);
  if (bytes) {
    res.writeHead(200, { "Content-Type": "application/json", "Content-Length": bytes.length });
    res.end(bytes);
  } else {
    res.writeHead(404).end();
  }
});
let daemon;
let startupOutput = "";
let stage = "snapshot";
async function startFixture() {
  startupOutput = "";
  await mkdir(state, { recursive: true, mode: 0o700 });
  daemon = spawn(binary, ["--interface", "127.0.0.1", "--port", String(port),
    "--site-proxy-port", String(port + 1), "--convex-origin", loopback, "--convex-site", site,
    "--instance-name", instanceName, "--instance-secret", instanceSecret, "--disable-beacon",
    "--local-storage", join(state, "storage"), join(state, "fixture.sqlite")],
  { cwd: backend, env: childEnvironment, stdio: ["ignore", "pipe", "pipe"], detached: true });
  for (const pipe of [daemon.stdout, daemon.stderr]) pipe.setEncoding("utf8").on("data", chunk => {
    startupOutput = (startupOutput + chunk).slice(-48_000);
  });
  await waitFor(async () => {
    if (daemon.exitCode !== null) throw new Error("Local standalone backend exited");
    try { return await (await fetch(loopback + "/instance_name", { signal: AbortSignal.timeout(800) })).text() === instanceName; }
    catch { return false; }
  }, "Local deployment startup timed out", 55);
  const { stdout } = await runLocal("lsof", ["-nP", "-a", "-p", String(daemon.pid), "-iTCP", "-sTCP:LISTEN", "-Fn"], backend);
  const listeners = stdout.split("\n").filter(line => line.startsWith("n")).map(line => line.slice(1)).sort();
  assert.deepEqual(listeners, [`127.0.0.1:${port}`, `127.0.0.1:${port + 1}`].sort(),
    "Refusing to load a backend that is not bound only to loopback");
  const push = await cli(["dev", "--once", "--typecheck", "disable", "--tail-logs", "disable"]);
  if (!push.includes("Convex functions ready")) {
    const response = await fetch(loopback + "/version", { signal: AbortSignal.timeout(1_000) });
    assert(response.ok, "Fixture code push did not leave a ready backend");
  }
}

async function stopFixture() {
  if (!daemon?.pid || daemon.exitCode !== null) return;
  const closed = once(daemon, "close");
  try { process.kill(-daemon.pid, "SIGTERM"); } catch (error) { if (error.code !== "ESRCH") throw error; }
  const stopped = await Promise.race([closed.then(() => true), delay(3_000).then(() => false)]);
  if (!stopped) {
    try { process.kill(-daemon.pid, "SIGKILL"); } catch (error) { if (error.code !== "ESRCH") throw error; }
    await closed;
  }
  for (const local of [port, port + 1]) {
    await assert.rejects(fetch("http://127.0.0.1:" + local, { signal: AbortSignal.timeout(1_000) }));
  }
}

try {
  const { stdout: headOutput } = await runLocal("git", ["rev-parse", "HEAD"], repository);
  const head = headOutput.trim();
  assert(/^[0-9a-f]{40}$/.test(head));
  const { stdout: archive } = await runLocal("git", ["archive", "--format=tar", head, "backend"], repository, { encoding: "buffer" });
  const snapshot = join(scratch, "snapshot.tar");
  await writeFile(snapshot, archive);
  await runLocal("tar", ["-xf", snapshot], scratch);
  await rename(join(scratch, "backend"), backend);
  await symlink(dependencies, join(backend, "node_modules"), "dir");
  await stat(cliScript);
  await assert.rejects(readFile(join(backend, ".env.local")), { code: "ENOENT" });

  stage = "local fixture setup";
  for (const local of [port, port + 1]) {
    const probe = createServer();
    await new Promise((ok, fail) => probe.once("error", fail).listen(local, "127.0.0.1", ok));
    await new Promise(ok => probe.close(ok));
  }
  originServer.listen(0, "127.0.0.1");
  await once(originServer, "listening");
  const origin = "http://127.0.0.1:" + originServer.address().port;
  const subscriberFile = join(backend, "convex/actions/subscriptions.ts");
  const subscriberCode = await readFile(subscriberFile, "utf8");
  const vendor = "https://api.revenuecat.com";
  assert.equal(subscriberCode.split(vendor).length, 2);
  await writeFile(subscriberFile, subscriberCode.replace(vendor, origin));
  const webhookSecret = randomUUID();
  const tokens = makeTokens();
  await writeFile(join(backend, "convex/auth.config.ts"), tokens.configuration);
  await writeFile(join(backend, "convex/crons.ts"), 'import { cronJobs } from "convex/server";\nexport default cronJobs();\n');
  const originFile = join(backend, "convex/lib/contentRelease.ts");
  const originCode = await readFile(originFile, "utf8");
  assert.equal(originCode.split("http://127.0.0.1:8745").length, 2);
  await writeFile(originFile, originCode.replace("http://127.0.0.1:8745", origin));
  await writeFile(join(backend, "convex/actions/translationProvider.ts"), [
    '"use node";',
    "export async function requestGeminiTranslation(key: string, _prompt: string[]) {",
    "  if (key !== " + JSON.stringify(fixtureKey) + ") throw new Error('INACTIVE_FIXTURE_TRANSPORT');",
    "  const drafts: Record<string, string> = " + JSON.stringify(drafts) + ";",
    "  const translation = drafts[_prompt[1].slice('Target locale: '.length, -1)];",
    "  return { candidates: [{ finishReason: 'STOP' }], text: JSON.stringify({ translation, confidence: 0.99,",
    "    riskFlags: [], glossaryNotes: [], usedReferenceIds: [] }),",
    "    usageMetadata: { promptTokenCount: 3000, candidatesTokenCount: 500, thoughtsTokenCount: 0 } };",
    "}",
    "",
  ].join("\n"));

  stage = "loopback standalone deployment";
  childEnvironment.HOME = join(scratch, "home");
  await mkdir(childEnvironment.HOME, { mode: 0o700 });
  const { stdout: admin } = await runLocal(binary, ["keygen", "admin-key", "--instance-name", instanceName, "--instance-secret", instanceSecret], backend);
  assert(admin.trim().startsWith(instanceName + "|"));
  childEnvironment.CONVEX_SELF_HOSTED_URL = loopback;
  childEnvironment.CONVEX_SELF_HOSTED_ADMIN_KEY = admin.trim();
  await startFixture();
  assert.deepEqual(await getRows("users", 1), [], "Refusing a fixture that already holds user rows");
  stage = "set isolated fixture flags";
  for (const [name, value] of Object.entries({
    HADITHLY_PUBLISHED_CONTENT_ORIGIN: origin, HADITHLY_CONTENT_DELIVERY_ENABLED: "true",
    REVENUECAT_REST_API_KEY: subscriberKey, REVENUECAT_WEBHOOK_SECRET: webhookSecret,
    REVENUECAT_APP_IDS: "app_fixture", REVENUECAT_ENVIRONMENT: "PRODUCTION",
    AI_ENABLE_V2_GENERATION: "true", AI_V2_TRANSLATION_LOCALES: Object.keys(drafts).join(","), GEMINI_API_KEY: fixtureKey,
  })) await cli(["env", "set", name, value]);

  stage = "signed fixture identities";
  const subjects = ["free", "pro"].map(tier => "user_had49_" + tier + "_" + randomUUID());
  const [free, pro] = subjects.map(subject => tokens.signFor(subject));
  await rpc("query", "quotas:getTranslationAllowance", {}, undefined, true);
  await rpc("query", "quotas:getTranslationAllowance", {}, tokens.signFor(subjects[0], "wrong-audience"), true);
  for (const token of [free, pro]) await rpc("mutation", "users:ensureCurrentUser", {}, token);
  const allowance = token => rpc("mutation", "quotas:readTranslationAllowance",
    { expectedAccountId: token === free ? subjects[0] : subjects[1] }, token);
  await rpc("mutation", "quotas:readTranslationAllowance", { expectedAccountId: subjects[1] }, free, true);
  assert.equal((await allowance(free)).remaining, 5);
  assert.equal((await allowance(pro)).remaining, 5);
  stage = "webhook ownership and lifecycle";
  const product = "com.hadithly.app.pro.monthly";
  const paid = { store: "app_store", ownership_type: "PURCHASED", is_sandbox: false, refunded_at: null,
    expires_date: new Date(Date.now() + 3600000).toISOString() };
  const setSubscription = row => {
    subscriber = { original_app_user_id: subjects[1], entitlements: { pro: { product_identifier: product } },
      subscriptions: { [product]: row } };
  };
  const post = async (event, authorization = webhookSecret) => {
    const response = await fetch("http://127.0.0.1:" + (port + 1) + "/webhooks/revenuecat", {
      method: "POST", redirect: "error", signal: AbortSignal.timeout(5000),
      headers: { Authorization: authorization, "Content-Type": "application/json" }, body: encode({ event }),
    });
    return response.status;
  };
  const event = type => ({ id: randomUUID(), type, app_id: "app_fixture", environment: "PRODUCTION",
    app_user_id: subjects[1], event_timestamp_ms: Date.now() });
  const deviceB = tokens.signFor(subjects[1]);
  assert.notEqual(deviceB, pro);
  const status = token => rpc("query", "subscriptions:getStatus", {}, token);
  const deliver = async (delivery, row, phase) => {
    setSubscription(row);
    assert.equal(await post(delivery), 200);
    await waitFor(async () => (await getRows("subscriptionWebhookReceipts"))
      .some(receipt => receipt.eventId === delivery.id && receipt.state === "completed"), "Webhook did not settle");
    const access = await status(deviceB);
    assert.equal(access.accountId, subjects[1]);
    assert.equal(access.phase, phase);
    assert.equal((await allowance(pro)).limit, phase === "free" ? 5 : 100);
    assert.equal((await allowance(free)).limit, 5);
  };
  const initial = event("INITIAL_PURCHASE");
  assert.equal(await post(initial, "wrong"), 401);
  assert.equal(await post({ ...initial, app_id: "other" }), 400);
  assert.equal(await post({ ...initial, environment: "SANDBOX" }), 200);
  assert.deepEqual(await getRows("subscriptionWebhookReceipts"), []);
  assert.equal(subscriberCalls, 0);
  await deliver(initial, paid, "paid");
  await deliver(initial, paid, "paid");
  assert.equal(subscriberCalls, 1);
  const past = new Date(Date.now() - 60000).toISOString();
  await deliver(event("CANCELLATION"), { ...paid, unsubscribe_detected_at: past }, "cancelled");
  await deliver(event("BILLING_ISSUE"), { ...paid, expires_date: past,
    grace_period_expires_date: paid.expires_date, billing_issues_detected_at: past }, "grace");
  await deliver(event("EXPIRATION"), { ...paid, expires_date: past }, "free");
  await deliver(event("RENEWAL"), paid, "paid");
  await deliver({ ...event("EXPIRATION"), event_timestamp_ms: initial.event_timestamp_ms }, paid, "paid");
  await deliver({ ...event("CANCELLATION"), cancel_reason: "CUSTOMER_SUPPORT" }, { ...paid, refunded_at: past }, "free");
  setSubscription(paid);
  await rpc("action", "actions/subscriptions:refresh", { expectedAccountId: subjects[0] }, deviceB, true);
  assert.equal(await rpc("action", "actions/subscriptions:refresh", { expectedAccountId: subjects[1] }, deviceB), true);
  assert.equal((await allowance(pro)).remaining, 100);
  assert.equal((await rpc("query", "subscriptions:getStatus", {}, pro)).subscriptionTier, "pro");
  assert.equal((await allowance(free)).remaining, 5);
  assert.equal((await rpc("query", "subscriptions:getStatus", {}, free)).subscriptionTier, "free");

  stage = "expiry without webhook";
  const deadline = Date.now() + 3500;
  setSubscription({ ...paid, expires_date: new Date(deadline).toISOString() });
  const refresh = () => rpc("action", "actions/subscriptions:refresh", { expectedAccountId: subjects[1] }, deviceB);
  assert.equal(await refresh(), true);
  assert.equal((await status(pro)).subscriptionTier, "pro");
  assert.equal((await rpc("query", "quotas:getTranslationAllowance", {}, pro)).limit, 100);
  await delay(Math.max(0, deadline - Date.now()));
  assert.equal((await allowance(pro)).limit, 5);
  await waitFor(async () => (await status(pro)).subscriptionTier === "free", "Cached Pro did not expire", 3);
  assert.equal((await rpc("query", "quotas:getTranslationAllowance", {}, pro)).limit, 5);
  setSubscription(paid);
  assert.equal(await refresh(), true);

  stage = "synthetic v2 release";
  const collectionSlug = "had49-fixture";
  const canonicalId = randomUUID();
  const now = Date.now();
  const contentVersion = "od2:" + digest(canonicalId);
  const sourceKey = "had49-synthetic-license";
  const arabicText = "هذا نص مصطنع للتحقق من حصة الترجمة.";
  const edition = { locale: "ar", edition: "fixture-ar", version: "1", snapshotSHA256: digest("had49",), count: 1 };
  const row = { canonicalId, collectionSlug, providerHadithId: "1", arabicText,
    sourceEditions: { ar: [{ source: { ...edition, publisher: "Synthetic publisher", collection: collectionSlug, number: "1" },
      rights: { id: sourceKey, display: true, offline: true, freeAccess: true }, text: null }] } };
  const pack = encode({ format: "hadithly-content", schemaVersion: 2, collectionSlug, contentVersion,
    license: { sourceKey }, hadiths: [row] });
  const index = encode([{ canonicalId, number: "1", ...bytesReceipt(pack) }]);
  artifacts.set("/index-" + digest(index) + ".json", index);
  for (const kind of ["pack", "chunk"]) artifacts.set("/" + kind + "-" + digest(pack) + ".json", pack);
  const offlineAccessUntil = now + 3_600_000;
  const license = { sourceKey, sourceName: "Synthetic developer fixture", sourceUrl: "https://had49-fixture.invalid",
    terms: { kind: "verified", licenseName: "Synthetic", licenseUrl: "https://had49-fixture.invalid/terms",
      permitsDisplay: true, permitsOfflineDistribution: true, permitsRedistribution: true, verifiedAt: now },
    createdAt: now, updatedAt: now };
  // Only the isolated temporary deployment has any rows when these imports run.
  const importRows = async (table, rows) => {
    const file = join(scratch, table + ".json");
    await writeFile(file, encode(rows));
    await cli(["import", "--append", "--table", table, file]);
  };
  await importRows("licenseRecords", [license]);
  const [storedLicense] = await getRows("licenseRecords");
  assert.equal(storedLicense.sourceKey, sourceKey);
  await importRows("contentReleaseGrants", [{ licenseId: storedLicense._id, scope: {
    collectionSlug, contentVersion, offlineAccessUntil, packSHA256: digest(pack), indexSHA256: digest(index), editions: [edition],
  } }]);
  const [contentGrant] = await getRows("contentReleaseGrants");
  const releaseId = await internal("contentReleases:stage", { release: {
    collectionSlug, collectionName: "Synthetic developer fixture", contentVersion, generatedAt: now, minAppVersion: "0.1.0",
    offlineAccessUntil, editions: [edition], pack: bytesReceipt(pack), index: { ...bytesReceipt(index), count: 1 },
    licenseSourceKey: sourceKey, grantId: contentGrant._id,
  } });
  await internal("contentReleases:activate", { releaseId, expectedActiveVersion: null });
  const passage = { collectionSlug, contentVersion, canonicalId };
  const verifiedId = await internal("v2Translations:registerPassage", passage);
  const [verified] = await getRows("v2TranslationSources");
  assert.equal(verified._id, verifiedId);
  const targets = ["ru", "kk", "es-419", "fr", "tr", "ur", "uz", "pt-BR"].map(locale => ({ ...passage, locale }));
  for (const target of targets) {
    await internal("v2Translations:recordProcessingGrant", { ...target, permitsPrivateDisplay: true,
      termsReceipt: digest("Synthetic fixture model processing"), expiresAt: now + 900_000 });
  }

  stage = "entitlement, cache and ownership";
  const enqueue = async (target, clerkId) => {
    const context = await internal("v2TranslationJobs:requestContext", { target });
    assert.equal(context.state, "ready");
    // This trusted fixture admission substitutes the platform verdict. The runner exercises signed clients for reads.
    return internal("v2TranslationJobs:enqueue", { target, clerkId, verifiedGenerationKey: context.generationKey, signal: "app_attest" });
  };
  const complete = async (target, subject, token, otherToken) => {
    const admitted = await enqueue(target, subject);
    assert.equal(admitted.kind, "job");
    const job = { jobId: admitted.jobId };
    const result = await waitFor(async () => {
      const state = await rpc("query", "v2TranslationJobs:status", job, token);
      if (state?.phase === "failed" || state?.phase === "superseded") throw new Error("Fixture worker failed");
      return state?.phase === "complete" ? state : null;
    }, "Fixture worker did not finish");
    assert.equal(result.result.content, drafts[target.locale]);
    assert.equal(await rpc("query", "v2TranslationJobs:status", job, otherToken), null);
  };
  for (const target of targets.slice(0, 5)) await complete(target, subjects[0], free, pro);
  const sixth = targets[5];
  const denied = await enqueue(sixth, subjects[0]);
  assert.equal(denied.kind, "rejected");
  assert.equal(denied.code, "AI_GENERATION_QUOTA_EXCEEDED");
  assert.equal((await allowance(free)).remaining, 0);
  assert.equal((await allowance(pro)).remaining, 100);
  await complete(sixth, subjects[1], pro, free);
  assert.equal((await allowance(pro)).remaining, 99);

  stage = "Pro quota boundary";
  const proAccount = (await getRows("users")).find(user => user.clerkId === subjects[1]);
  assert(proAccount, "Missing disposable Pro account");
  const historyAt = Date.now() - 10_000;
  const fixtureHistory = Array.from({ length: 98 }, (_, index) => ({
    generationKey: "had49-pro-history-" + index, createdAt: historyAt,
  }));
  await importRows("aiUsageEvents", fixtureHistory);
  const historical = (await getRows("aiUsageEvents", 110)).filter(event => event.generationKey.startsWith("had49-pro-history-"));
  assert.equal(historical.length, fixtureHistory.length);
  await importRows("aiUsageCharges", historical.map(event => ({
    userId: proAccount._id, eventId: event._id, createdAt: historyAt,
  })));
  assert.equal((await allowance(pro)).remaining, 1);
  assert.equal((await allowance(free)).remaining, 0);
  await complete(targets[6], subjects[1], pro, free);
  const deniedPro = await enqueue(targets[7], subjects[1]);
  assert.equal(deniedPro.kind, "rejected");
  assert.equal(deniedPro.code, "AI_GENERATION_QUOTA_EXCEEDED");
  assert.equal((await allowance(pro)).remaining, 0);

  stage = "approved cache and downgrade";
  const sharedContent = "Synthetic separately approved shared translation.";
  const share = await internal("v2Translations:recordSharingGrant", { ...passage,
    scope: { originalKey: verified.originalKey, locale: "id", kind: "community", contentSHA256: digest(sharedContent) },
    approvalReceipt: digest("Synthetic shared consent"), expiresAt: now + 900_000 });
  await internal("v2Translations:publishApproved", { ...passage, grantId: share, expectedRevision: null, content: sharedContent });
  assert.deepEqual(await rpc("action", "actions/v2TranslationGeneration:start", { target: { ...passage, locale: "id" } }, free),
    { kind: "cached" });
  const guest = await rpc("query", "v2Translations:resolve", { collectionSlug, contentVersion, canonicalIds: [canonicalId], locale: "id" });
  assert.equal(guest[0].outcome.translation.content, sharedContent);
  assert.equal((await allowance(free)).remaining, 0);
  assert.equal((await allowance(pro)).remaining, 0);
  assert.deepEqual(await rpc("action", "actions/v2TranslationGeneration:start", { target: { ...passage, locale: "id" } }, pro),
    { kind: "cached" });

  const costs = await getRows("aiCostEvents");
  const reservations = await getRows("aiSpendReservations");
  assert.equal(costs.length, 7);
  assert(costs.every(item => item.outcome === "private" && item.estimatedMicroUsd === 500));
  assert.equal(reservations.filter(item => item.freePool && item.settled).length, 5);
  assert.equal(reservations.filter(item => !item.freePool && item.settled).length, 2);
  const backup = join(scratch, "paid.zip");
  const requireFixture = async () => {
    assert.equal(await realpath(state), join(await realpath(scratch), "convex-state"));
    assert.equal(childEnvironment.CONVEX_SELF_HOSTED_URL, loopback);
    assert.equal(daemon.exitCode, null);
    assert.equal(await (await fetch(loopback + "/instance_name", { signal: AbortSignal.timeout(1_000) })).text(), instanceName);
  };
  const source = { sourceName: "Synthetic recovery fixture", sourceUrl: "https://example.invalid" };
  const [savedHadith] = await internal("hadiths:upsertPage", { items: [{
    provider: "local_dump", canonicalId: "local_dump:bukhari:1", providerHadithId: "1", collectionSlug: "bukhari",
    arabicText: "Synthetic fixture", referenceDisplay: "Fixture 1", collectionName: "Synthetic",
    authenticity: { ...source, kind: "unverified", claimScope: "none", sourceLabel: "Fixture", verificationMethod: "unavailable" },
    licenseRecord: { ...source, sourceKey: "synthetic-had39", terms: { kind: "unverified" } },
  }] });
  for (const [i, token] of [free, pro].entries()) {
    await rpc("mutation", "library:upsertSavedNote", { hadithId: savedHadith, content: "Synthetic private note " + i }, token);
    await rpc("mutation", "library:saveReadingProgress", { hadithId: savedHadith, collectionSlug: "bukhari" }, token);
  }
  let snapshotReceipt, journal;
  const path = join(scratch, "independent-recovery-journal");
  const record = (kind, action) => journal
    ? journal.record({ kind, userId: proAccount._id, subjectDigest: digest(subjects[1]) }, action)
    : action();
  if (recovery) {
    stage = "isolated paid snapshot";
    await requireFixture();
    await cli(["export", "--path", backup]);
    snapshotReceipt = bytesReceipt(await readFile(backup));
    journal = await createRecoveryJournal(path, snapshotReceipt.sha256);
  }
  const expiry = event("EXPIRATION");
  const freeAccount = (await getRows("users")).find(row => row.clerkId === subjects[0]);
  const controlCharges = (await getRows("aiUsageCharges", 120)).filter(row => row.userId === freeAccount._id);
  const readPrivateRows = async () => Object.fromEntries(await Promise.all(
    ["savedItems", "notes", "readingProgress"].map(async table => [table, await getRows(table)]),
  ));
  const privateRows = await readPrivateRows();
  for (const rows of Object.values(privateRows)) assert.equal(rows.length, 2);
  const controlPrivateRows = Object.fromEntries(Object.entries(privateRows).map(([table, rows]) =>
    [table, rows.filter(row => row.userId === freeAccount._id)]));
  const checkErasure = async jobs => {
    const charges = await getRows("aiUsageCharges", 120);
    assert.equal(charges.length, 5);
    assert.deepEqual(charges, controlCharges);
    const after = await getRows("aiGenerationJobs");
    for (const job of jobs) {
      const retained = after.find(row => row._id === job._id);
      assert(retained);
      assert.equal(retained.userId, undefined);
      assert.equal(retained.v2?.result, undefined);
    }
    assert.deepEqual(await getRows("subscriptionWebhookTargets"), []);
    assert.deepEqual((await getRows("accountDeletionMarkers")).map(row => row.subjectDigest), [digest(subjects[1])]);
    assert.deepEqual(await getRows("users"), [freeAccount]);
    assert.deepEqual(await readPrivateRows(), controlPrivateRows);
    return true;
  };
  const revokeAndDelete = async () => {
    const jobs = (await getRows("aiGenerationJobs")).filter(row => row.userId === proAccount._id);
    assert.equal(jobs.length, 2);
    assert(jobs.every(job => job.v2?.result?.content === drafts[job.language]));
    await record("revoke", async () => {
      await deliver(expiry, { ...paid, expires_date: past }, "free");
      const downgraded = await allowance(pro);
      assert.equal(downgraded.limit, 5);
      assert.equal(downgraded.remaining, 0);
      assert.equal(downgraded.used, 100);
    });
    const { authorization } = await rpc("mutation", "users:prepareAccountDeletion", {}, deviceB);
    await rpc("mutation", "users:deleteCurrentUser", { authorization }, free, true);
    await record("erase", async () => {
      const result = await rpc("mutation", "users:deleteCurrentUser", { authorization }, pro);
      assert.equal(result.deleted, true);
    });
    const retry = await rpc("mutation", "users:prepareAccountDeletion", {}, deviceB);
    assert.equal((await rpc("mutation", "users:deleteCurrentUser", { authorization: retry.authorization }, pro)).deleted, false);
    await rpc("mutation", "users:ensureCurrentUser", {}, deviceB, true);
    assert.equal(await rpc("query", "users:getCurrentUser", {}, pro), null);
    await checkErasure(jobs);
    const calls = subscriberCalls;
    assert.equal(await rpc("action", "actions/subscriptions:refresh", {}, pro), false);
    assert.equal(subscriberCalls, calls);
    assert.equal((await allowance(free)).used, 5);
    return jobs;
  };
  stage = "expiry, deletion and lost response";
  const jobs = await revokeAndDelete();
  let restoreReceipt;
  if (recovery) {
    const trustedSeal = await journal.seal();
    const start = Date.now();
    stage = "remove original disposable database";
    await requireFixture();
    await stopFixture();
    await rm(state, { recursive: true });
    await assert.rejects(stat(state), { code: "ENOENT" });
    assert.deepEqual(bytesReceipt(await readFile(path)), { sha256: trustedSeal.sha256, byteSize: trustedSeal.byteSize });

    stage = "quarantined fixture restore";
    const authPath = join(backend, "convex/auth.config.ts");
    await writeFile(authPath, "export default { providers: [] };\n");
    await startFixture();
    await requireFixture();
    assert.deepEqual(await getRows("users"), []);
    await importVerifiedFixtureZip(backup, snapshotReceipt, file => cli(["import", "--replace-all", "--yes", file]));
    const before = (await getRows("users")).find(row => row._id === proAccount._id);
    assert.equal(before?.subscriptionTier, "pro");
    assert.deepEqual(await readPrivateRows(), privateRows);
    assert.deepEqual(await getRows("accountDeletionMarkers"), []);
    await rpc("mutation", "quotas:readTranslationAllowance", { expectedAccountId: subjects[0] }, free, true);
    const calls = subscriberCalls;
    const apply = op => internal("users:reconcileLocalRecoveryRecord", op);
    await assert.rejects(apply({ kind: "erase", userId: proAccount._id, subjectDigest: digest(subjects[1]) }));
    await cli(["env", "set", "HADITHLY_LOCAL_RECOVERY", "isolated-fixture"]);
    await assert.rejects(apply({ kind: "erase", userId: freeAccount._id, subjectDigest: digest(subjects[1]) }));

    stage = "reconcile without deleted-user credentials";
    let releaseCount = 0;
    const options = {
      path, trustedSeal, snapshotSha256: snapshotReceipt.sha256, apply,
      verify: () => checkErasure(jobs),
      reopen: async () => { releaseCount++; },
    };
    await assert.rejects(reconcileQuarantinedRestore({ ...options, apply: async op => {
      if (op.kind === "erase") throw new Error("Interrupted replay");
      assert.equal(await apply(op), "applied");
      const revoked = (await getRows("users")).find(row => row._id === proAccount._id);
      assert.equal(revoked?.subscriptionTier, "free");
      assert.deepEqual(revoked?.subscriptionPurchases, []);
    } }), /Interrupted replay/);
    assert.equal(releaseCount, 0);
    await rpc("mutation", "quotas:readTranslationAllowance", { expectedAccountId: subjects[0] }, free, true);
    await reconcileQuarantinedRestore(options);
    const final = { users: await getRows("users"), markers: await getRows("accountDeletionMarkers"), charges: await getRows("aiUsageCharges", 120) };
    await reconcileQuarantinedRestore(options);
    assert.deepEqual({ users: await getRows("users"), markers: await getRows("accountDeletionMarkers"), charges: await getRows("aiUsageCharges", 120) }, final);
    assert.equal(releaseCount, 2);
    assert.equal(subscriberCalls, calls);

    stage = "reopen reconciled fixture";
    await cli(["env", "remove", "HADITHLY_LOCAL_RECOVERY"]);
    await stopFixture();
    await writeFile(authPath, tokens.configuration);
    await startFixture();
    await requireFixture();
    assert.equal(await rpc("query", "users:getCurrentUser", {}, pro), null);
    await rpc("mutation", "users:ensureCurrentUser", {}, deviceB, true);
    await rpc("mutation", "quotas:readTranslationAllowance", { expectedAccountId: subjects[1] }, pro, true);
    assert.equal(await rpc("action", "actions/subscriptions:refresh", {}, pro), false);
    assert.equal(subscriberCalls, calls);
    assert.equal((await allowance(free)).used, 5);
    restoreReceipt = { originalStateRemoved: true, independentRecords: trustedSeal.count,
      restoredStalePro: true, authenticatedTrafficQuarantined: true, interruptionStayedClosed: true,
      expiryReconciled: true, erasureReplayedWithoutUserCredentials: true, idempotent: true,
      erasedPrivateResults: 2, retainedOtherUserCharges: 5, savedNotesAndProgressReconciled: true, restoreAndReplayMs: Date.now() - start,
      snapshot: snapshotReceipt, productionRestoreTested: false };
  }
  console.log(JSON.stringify({ commit: head, restoreReceipt, subscriberCalls, expiryWithoutWebhook: true, crossSessionRestore: true, deletionReplay: true,
    webhookPhases: ["paid", "replay", "cancelled", "grace", "expired", "renewed", "delayed expiry", "refunded", "restored", "expired"], deployment: "disposable loopback", signedFixtureIdentities: 2,
    guestAndWrongAudienceDenied: true, freeCompleted: 5, sixthFreeDenied: true, proLimit: 100, proAtLimitDenied: true, proSeededHistory: 98,
    ownerIsolation: true, guestAndExhaustedClientCacheReuse: true, proAfterDowngradeUsed: 100,
    fixtureProviderCompletions: 7, fixtureMicroUsd: 3_500, hostedProviderCalls: 0 }, null, 2));
} catch (error) {
  const info = String(error?.stderr ?? "") + "\n" + startupOutput;
  const errorType = info.match(/UnexpectedRead|InvalidAuthConfig|AuthProvider|Cannot find module|No local deployment|ECONNREFUSED|EADDRINUSE|Unable to connect|Error fetching JWKS|Error importing|Unsupported|Validation Error|Schema validation failed|Error deploying|ArgumentValidationError|Could not resolve|environment variable|Function not found|Could not find function/i)?.[0];
  const localReason = String(error?.message ?? "").match(/Local deployment startup timed out|Local standalone backend exited|Fixture worker failed|Fixture worker did not finish/)?.[0];
  const message = error?.code === "ERR_ASSERTION" && typeof error.message === "string"
    ? error.message.split("\n")[0] : localReason ?? errorType ?? "Fixture check failed";
  console.error(stage + ": " + message + (localReason && errorType ? " (" + errorType + ")" : ""));
  process.exitCode = 1;
} finally {
  try { await stopFixture(); } finally {
    originServer.close();
    await rm(scratch, { recursive: true, force: true });
  }
}
