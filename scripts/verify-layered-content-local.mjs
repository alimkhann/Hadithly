#!/usr/bin/env node
import assert from "node:assert/strict";
import { execFile, spawn } from "node:child_process";
import { createHash, generateKeyPairSync, randomBytes, sign } from "node:crypto";
import { cp, mkdir, mkdtemp, readFile, realpath, rm, stat, symlink, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { basename, dirname, join, resolve, sep } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import { parseArgs, promisify } from "node:util";

const { values } = parseArgs({ options: {
  output: { type: "string" }, "private-samt": { type: "string" }, "serve-native": { type: "boolean" },
  "native-paged-catalog": { type: "boolean" }, r2: { type: "boolean" },
} });
const root = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const require = createRequire(join(root, "backend/package.json"));
const { ConvexHttpClient } = require("convex/browser");
const { makeFunctionReference } = require("convex/server");
const { build } = require("esbuild");
const cli = require.resolve("convex/package.json").replace(/package\.json$/, "bin/main.js");
const exec = promisify(execFile);
const abort = new AbortController();
const scratch = await mkdtemp(join(tmpdir(), "had66-layered-local-"));
const home = join(scratch, "home");
const backend = join(scratch, "fixture");
const env = {
  PATH: process.env.PATH, HOME: home, CONVEX_AGENT_MODE: "anonymous",
  CONVEX_DISABLE_METRICS: "1", DISABLE_BEACON: "1",
};
const run = async (file, args, cwd = backend) => (await exec(file, args, {
  cwd, env, signal: abort.signal, timeout: 60_000, maxBuffer: 8 * 1024 * 1024,
})).stdout.trim();
const convex = (...args) => run(process.execPath, [cli, ...args]);
const digest = bytes => createHash("sha256").update(bytes).digest("hex");
const json = value => Buffer.from(JSON.stringify(value));
const receipt = bytes => ({ sha256: digest(bytes), byteSize: bytes.length });
const adminModule = "layeredContentAdmin";
const apiModule = "layeredContent";
const args = { schemaVersion: 3, collectionId: "synthetic-corpus" };
const now = Date.now();
let server;
for (const signal of ["SIGINT", "SIGTERM"]) process.once(signal, () => abort.abort());

async function exists(path) {
  return Boolean(await stat(path).catch(error => { if (error.code === "ENOENT") return null; throw error; }));
}

async function privateOutput(path) {
  const parent = await realpath(dirname(resolve(path)));
  for (let directory = parent; ; directory = dirname(directory)) {
    assert(!await exists(join(directory, ".git")), "Write evidence outside all Git worktrees");
    if (directory === dirname(directory)) break;
  }
  return join(parent, basename(path));
}

function signer() {
  const issuer = "https://had66-fixture.invalid";
  const keys = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const jwk = { ...keys.publicKey.export({ format: "jwk" }), kid: "local-had66", use: "sig", alg: "RS256" };
  const jwks = "data:text/plain;charset=utf-8;base64," + json({ keys: [jwk] }).toString("base64");
  return {
    config: "export default " + JSON.stringify({
      providers: [{ type: "customJwt", issuer, applicationID: "convex", algorithm: "RS256", jwks }],
    }) + " as const;\n",
    token(subject) {
      const seconds = Math.floor(Date.now() / 1000);
      const header = json({ kid: jwk.kid, alg: "RS256", typ: "JWT" }).toString("base64url");
      const claims = json({ iss: issuer, sub: subject, aud: "convex", iat: seconds, exp: seconds + 600 }).toString("base64url");
      const message = header + "." + claims;
      return message + "." + sign("RSA-SHA256", Buffer.from(message), keys.privateKey).toString("base64url");
    },
  };
}

function ownedProcessGroup(signal) {
  if (!server?.pid) return false;
  try { process.kill(-server.pid, signal); return true; }
  catch (error) { if (error.code === "ESRCH") return false; throw error; }
}

async function stop() {
  if (!ownedProcessGroup("SIGINT")) return;
  for (let attempt = 0; attempt < 40; attempt++) {
    if (!ownedProcessGroup(0)) return;
    await delay(125);
  }
  ownedProcessGroup("SIGKILL");
  for (let attempt = 0; attempt < 16; attempt++) {
    if (!ownedProcessGroup(0)) return;
    await delay(125);
  }
  throw new Error("The owned local Convex process group did not stop. Temporary state was retained.");
}

function start() {
  server = spawn(process.execPath, [cli, "dev", "--typecheck", "disable", "--tail-logs", "disable"], {
    cwd: backend, env, detached: true, stdio: ["ignore", "pipe", "pipe"],
  });
  return new Promise((done, fail) => {
    let output = "";
    const timer = setTimeout(() => fail(new Error("Anonymous local Convex startup timed out")), 90_000);
    const observe = data => {
      output = (output + data).slice(-18_000);
      if (/Convex functions ready/.test(output)) { clearTimeout(timer); done(); }
    };
    server.stdout.on("data", observe);
    server.stderr.on("data", observe);
    server.on("error", error => { clearTimeout(timer); fail(error); });
    server.on("exit", code => {
      clearTimeout(timer);
      fail(new Error("Anonymous local Convex stopped (" + code + ")\n" + output));
    });
    abort.signal.addEventListener("abort", () => { clearTimeout(timer); fail(abort.signal.reason); }, { once: true });
  });
}

const diagnostics = `
import { internalMutation, internalQuery } from "./_generated/server";
import { getDocumentSize, v } from "convex/values";
import { licenseRecordDescriptorValidator } from "./lib/contentLicense";
import { offlineReleaseGrantScope } from "./lib/contentRelease";
import { selectLayeredManifest, layeredManifestArgs, readLayeredCatalog } from "./layeredContent";
export const license = internalMutation({
  args: { license: licenseRecordDescriptorValidator },
  handler: async (ctx, { license }) => ctx.db.insert("licenseRecords", { ...license, createdAt: Date.now(), updatedAt: Date.now() }),
});
export const legacyGrant = internalMutation({
  args: { licenseId: v.id("licenseRecords"), scope: offlineReleaseGrantScope },
  handler: async (ctx, args) => ctx.db.insert("contentReleaseGrants", args),
});
export const legacyHadith = internalMutation({
  args: { licenseRecordId: v.id("licenseRecords"), providerHadithId: v.string(),
    collectionSlug: v.optional(v.string()) },
  handler: async (ctx, { licenseRecordId, providerHadithId, collectionSlug = "bukhari" }) => ctx.db.insert("hadiths", {
    provider: "sunnah_now", collectionSlug, providerHadithId, volumeId: "1",
    canonicalId: "sunnah_now:" + collectionSlug + ":" + providerHadithId, arabicText: "Synthetic legacy fixture",
    referenceDisplay: "Synthetic Bukhari " + providerHadithId, collectionName: "Synthetic Bukhari",
    licenseRecordId, createdAt: Date.now(),
  }),
});
export const uploads = internalMutation({
  args: { count: v.number() },
  handler: async (ctx, { count }) => {
    if (!Number.isSafeInteger(count) || count < 1 || count > 128) throw new Error("Invalid fixture upload count");
    return Promise.all(Array.from({ length: count }, () => ctx.storage.generateUploadUrl()));
  },
});
export const selection = internalQuery({
  args: layeredManifestArgs,
  handler: async (ctx, args) => {
    const value = await selectLayeredManifest(ctx, args);
    return { payloadBytes: new TextEncoder().encode(JSON.stringify(value)).length, metrics: await ctx.meta.getTransactionMetrics() };
  },
});
export const catalog = internalQuery({
  args: { after: v.optional(v.string()) },
  handler: async (ctx, { after }) => {
    const value = await readLayeredCatalog(ctx, after);
    return { payloadBytes: new TextEncoder().encode(JSON.stringify(value)).length, metrics: await ctx.meta.getTransactionMetrics() };
  },
});
export const sizes = internalQuery({
  args: {},
  handler: async ctx => {
    const result = {};
    for (const table of ["contentReleasePointers", "contentReleaseGrants", "licenseRecords",
      "layeredContentReleases", "layeredContentLocales", "layeredContentObjects", "layeredContentLocations"]) {
      const rows = await ctx.db.query(table).take(1024);
      const sizes = rows.map(row => getDocumentSize(row));
      result[table] = { rows: rows.length, bytes: sizes.reduce((sum, size) => sum + size, 0), max: Math.max(0, ...sizes) };
    }
    return result;
  },
});
`;

async function inspectSQLite(state) {
  const database = join(state, "convex_local_backend.sqlite3");
  const python = [
    "import sqlite3, json, sys",
    "from pathlib import Path",
    "db = sqlite3.connect(Path(sys.argv[1]).as_uri() + '?mode=ro', uri=True, timeout=10)",
    "print(json.dumps(dict(db.execute('SELECT name, SUM(pgsize) FROM dbstat GROUP BY name'))))",
  ].join("\n");
  return JSON.parse(await run("python3", ["-c", python, database], scratch));
}

async function recordedFunctions() {
  const child = spawn(process.execPath, [cli, "logs", "--history", "2000", "--jsonl"], {
    cwd: backend, env, detached: true, stdio: ["ignore", "pipe", "ignore"],
  });
  return new Promise((done, fail) => {
    let output = "";
    const stop = signal => {
      try { process.kill(-child.pid, signal); }
      catch (error) { if (error.code !== "ESRCH") fail(error); }
    };
    const timer = setTimeout(() => stop("SIGTERM"), 3_000);
    const deadline = setTimeout(() => stop("SIGKILL"), 7_000);
    child.stdout.on("data", data => { output += data; });
    child.on("error", fail);
    child.on("close", () => {
      clearTimeout(timer);
      clearTimeout(deadline);
      done(output.split("\n").flatMap(line => {
        try {
          const event = JSON.parse(line);
          return event.kind === "Completion" ? [event] : [];
        } catch { return []; }
      }));
    });
  });
}

function summarizeCalls(events, started, ended) {
  const grouped = {};
  for (const event of events) {
    if (event.timestamp < started || event.timestamp > ended) continue;
    const route = event.identifier.includes("/content/layered");
    if (!route && !event.identifier.includes("layeredContent")) continue;
    const row = grouped[route ? "GET /content/layered/" : event.identifier] ??= { calls: 0, cached: 0, failures: 0, readDocuments: 0,
      readBytes: 0, databaseIoReadBytes: 0, writtenDocuments: 0, writtenBytes: 0, databaseIoWriteBytes: 0,
      storageReadBytes: 0, storageWriteBytes: 0, executionSeconds: 0 };
    row.calls++;
    row.cached += Number(Boolean(event.cachedResult));
    row.failures += Number(Boolean(event.error));
    row.readDocuments += event.usageStats?.databaseReadDocuments ?? 0;
    row.readBytes += event.usageStats?.databaseReadBytes ?? 0;
    row.databaseIoReadBytes += event.usageStats?.databaseIoReadBytes ?? 0;
    row.writtenDocuments += event.usageStats?.databaseWriteDocuments ?? 0;
    row.writtenBytes += event.usageStats?.databaseWriteBytes ?? 0;
    row.databaseIoWriteBytes += event.usageStats?.databaseIoWriteBytes ?? 0;
    row.storageReadBytes += event.usageStats?.storageReadBytes ?? 0;
    row.storageWriteBytes += event.usageStats?.storageWriteBytes ?? 0;
    row.executionSeconds += event.executionTime ?? 0;
  }
  return grouped;
}

const refs = manifest => [
  ...(manifest.outline ?? []).map(shard => shard.object),
  ...manifest.shards.flatMap(shard => [shard.index, shard.pack]),
];
const edition = (locale, revision) => ({
  editionId: "synthetic-" + locale,
  publisher: "Synthetic publisher",
  revision,
  sourceUrl: "https://example.invalid/edition/" + locale,
  snapshotSHA256: digest("Synthetic " + locale + " " + revision),
});
const format = (locale, revision, license) => ({ edition: edition(locale, revision), license });
const headers = token => token ? { Authorization: "Bearer " + token } : {};
const request = (url, options = {}) => fetch(url, { redirect: "error", signal: AbortSignal.timeout(15_000), ...options });

async function loadTypeScript(file) {
  const bundle = await build({
    entryPoints: [join(root, "backend/convex/lib", file)], bundle: true,
    platform: "node", format: "esm", write: false,
  });
  return import("data:text/javascript;base64," + Buffer.from(bundle.outputFiles[0].text).toString("base64"));
}

async function localR2Worker(site, port, arabicManifestSHA256, destination) {
  const { Miniflare, Response } = require("miniflare");
  const r2Persist = destination + ".r2";
  await mkdir(r2Persist, { mode: 0o700 });
  const metrics = { grantChecks: 0, convexBodyBytes: 0, r2Reads: 0, r2Bytes: 0 };
  const network = { offline: false, delayMs: 0 };
  const worker = new Miniflare({
    cf: false, host: "127.0.0.1", port, r2Buckets: ["CONTENT"], r2Persist,
    modules: [
      { type: "ESModule", path: "local.mjs", contents: `
        import { createLayeredOrigin } from "./layered-r2-origin.mjs";
        export default { async fetch(request, env, ctx) {
          const origin = createLayeredOrigin(${JSON.stringify({ controlPlane: site, arabicManifestSHA256 })},
            await caches.open("hadithly-layered-private"));
          const CONTENT = { async get(key) {
            const object = await env.CONTENT.get(key);
            await env.RECORD.fetch("https://local.invalid/" + (object?.size ?? 0));
            return object;
          } };
          return origin.fetch(request, { CONTENT }, ctx);
        } };
      ` },
      { type: "ESModule", path: "layered-r2-origin.mjs", contents: await readFile(join(root, "scripts/content/layered-r2-origin.mjs"), "utf8") },
    ],
    serviceBindings: { RECORD: event => {
      metrics.r2Reads++;
      metrics.r2Bytes += Number(new URL(event.url).pathname.slice(1));
      return new Response(null);
    } },
    outboundService: async event => {
      assert.equal(event.method, "POST");
      assert(event.url.startsWith(site + "/content/layered-access/"));
      metrics.grantChecks++;
      if (network.delayMs) await delay(network.delayMs);
      if (network.offline) throw new Error("Dropped local grant connection");
      const result = await request(event.url, { method: "POST", headers: { Authorization: event.headers.get("Authorization") } });
      const body = Buffer.from(await result.arrayBuffer());
      if (result.ok) assert.deepEqual(Object.keys(JSON.parse(body)).sort(), ["authorizedUntil", "binary", "byteSize", "sha256"]);
      metrics.convexBodyBytes += body.length;
      return new Response(body, { status: result.status, headers: Object.fromEntries(result.headers) });
    },
  });
  return { worker, metrics, network };
}

let step = "prepare synthetic fixtures";
async function verify() {
  const destination = values.output ? await privateOutput(values.output) : null;
  assert(!values["serve-native"] || destination && !values["private-samt"],
    "Serving native tests requires a private connection receipt and uses synthetic content only");
  assert(!values["native-paged-catalog"] || values["serve-native"],
    "Paged catalog is a synthetic native fixture");
  assert(!values.r2 || destination && !values["serve-native"] && !values["private-samt"],
    "R2 replay requires a fresh private output and synthetic content only");
  if (destination) assert(!await exists(destination), "Choose a fresh path for evidence");
  const { syntheticVolumes } = await loadTypeScript("layeredContent.test-helper.ts");
  const { encodeLayeredJSON, verifyArabicLayer } = await loadTypeScript("layeredContent.ts");
  const volumes = syntheticVolumes(7277);
  const rows = volumes.flatMap(volume => volume.passages);
  const license = {
    sourceKey: "had66-synthetic-license", sourceName: "Synthetic publisher", sourceUrl: "https://example.invalid/terms",
    terms: {
      kind: "verified", licenseName: "Synthetic offline fixture", licenseUrl: "https://example.invalid/terms",
      permitsDisplay: true, permitsRedistribution: true, permitsOfflineDistribution: true, verifiedAt: now - 1_000,
    },
  };

  async function ingest(name, mode, input, options) {
    const file = join(scratch, name + "-input.json");
    const directory = join(scratch, name);
    if (typeof input !== "string") await writeFile(file, json(input), { mode: 0o600, flag: "wx" });
    const command = ["-B", join(root, "scripts/content/ingest_layered.py"), mode, typeof input === "string" ? input : file, directory, ...options];
    const summary = JSON.parse(await run("python3", command, scratch));
    const path = join(directory, summary.manifest.sha256 + ".json");
    const bytes = await readFile(path);
    assert.deepEqual(receipt(bytes), summary.manifest);
    return { directory, path, sha256: summary.manifest.sha256, contentDigest: summary.arabicContentSHA256, manifest: JSON.parse(bytes) };
  }

  const fixtureAppVersion = values["serve-native"] ? "0.1.0" : "1.2.0";
  const arabicOptions = collectionId => ["--collection-id", collectionId, "--collection-name", "Synthetic corpus",
    "--min-app-version", fixtureAppVersion];
  const arabic = await ingest("arabic", "arabic", { ...format("ar", "ar-1", license), volumes }, arabicOptions(args.collectionId));
  const nextArabic = await ingest("next-arabic", "arabic", { ...format("ar", "ar-2", license), volumes }, arabicOptions(args.collectionId));
  async function translation(name, locale, revision, every) {
    const passages = rows.filter((_, index) => (index + 1) % every === 0).map(({ canonicalId, sourceRecordId }) => ({
      canonicalId, sourceRecordId: locale + ":" + sourceRecordId, printedNumbers: [],
      text: (`Synthetic ${locale} sentence for ${sourceRecordId} revision ${revision}. `).repeat(5).trim(),
    }));
    const layer = await ingest(name, "translation", { ...format(locale, revision, license), locale,
      arabicContentSHA256: arabic.contentDigest, passages }, ["--arabic-manifest", arabic.path]);
    layer.reviews = passages.map(row => ({ collectionId: args.collectionId, canonicalId: row.canonicalId,
      arabicContentSHA256: arabic.contentDigest, reviewRef: "synthetic-reviewed-alignment",
      address: { kind: "edition", collectionId: args.collectionId, editionId: layer.manifest.edition.editionId,
        snapshotSHA256: layer.manifest.edition.snapshotSHA256, sourceRecordId: row.sourceRecordId },
    }));
    return layer;
  }
  const english = await translation("english", "en", "en-1", 5);
  const nextEnglish = await translation("next-english", "en", "en-2", 5);
  const russian = await translation("russian", "ru", "ru-1", 17);
  const small = await ingest("private-template", "arabic", { ...format("ar", "small", license),
    volumes: syntheticVolumes(3) }, arabicOptions("private-corpus-template"));
  const privateProjection = values["private-samt"] ? await ingest("private-samt", "arabic",
    resolve(values["private-samt"]), arabicOptions("private-samt-check")) : null;
  assert.equal(arabic.manifest.passageCount, 7277);
  assert.equal(english.manifest.passageCount, 1455);
  assert.equal(russian.manifest.passageCount, 428);
  assert.notEqual(nextArabic.contentDigest, arabic.contentDigest);

  step = "start anonymous local Convex";
  await mkdir(join(home, ".cache"), { recursive: true });
  const cached = join(process.env.HOME, ".cache/convex");
  if (await exists(join(cached, "binaries"))) {
    await mkdir(join(home, ".cache/convex"));
    await cp(join(cached, "binaries"), join(home, ".cache/convex/binaries"), { recursive: true });
  }
  await mkdir(backend);
  await cp(join(root, "backend/convex"), join(backend, "convex"), { recursive: true, filter: path =>
    !/(\/(_generated|__pycache__)($|\/)|\.test(?:-helper)?\.ts$)/.test(path),
  });
  await symlink(join(root, "backend/node_modules"), join(backend, "node_modules"));
  await writeFile(join(backend, "package.json"), JSON.stringify({
    private: true, type: "module", dependencies: { convex: require("convex/package.json").version },
  }));
  await writeFile(join(backend, "convex.json"), '{"aiFiles":{"enabled":false}}');
  const auth = signer();
  await writeFile(join(backend, "convex/auth.config.ts"), auth.config);
  await writeFile(join(backend, "convex/crons.ts"), 'import { cronJobs } from "convex/server"; export default cronJobs();\n');
  await writeFile(join(backend, "convex/layeredFixture.ts"), diagnostics);
  await start();
  const state = await realpath(join(backend, ".convex/local/default"));
  assert(state.startsWith(backend + sep), "Local deployment state must remain in the temporary project");
  const config = JSON.parse(await readFile(join(state, "config.json")));
  assert.equal(config.deploymentName, "anonymous-agent");
  assert.equal(config.cloudProjectId, undefined, "Do not use linked deployments");
  assert([config.ports.cloud, config.ports.site].every(port => Number.isInteger(port) && port > 0 && port < 65536));
  if (values["serve-native"]) assert.equal(config.ports.site, config.ports.cloud + 1);
  const cloud = "http://127.0.0.1:" + config.ports.cloud;
  const site = "http://127.0.0.1:" + config.ports.site;
  const dotenv = await readFile(join(backend, ".env.local"), "utf8");
  assert(dotenv.split(/\r?\n/).includes("CONVEX_URL=" + cloud));
  await convex("env", "set", "HADITHLY_LAYERED_CONTENT_ENABLED", "true");
  await convex("env", "set", "HADITHLY_LAYERED_CONTENT_METRICS", "true");

  const operator = new ConvexHttpClient(cloud, { logger: false });
  operator.setAdminAuth(config.adminKey);
  const internal = (module, method, input = {}) => operator.function(module + ":" + method, undefined, input);
  const admin = (method, input) => internal(adminModule, method, input);
  const guest = new ConvexHttpClient(cloud, { logger: false });
  const aliceToken = auth.token("synthetic-alice"), bobToken = auth.token("synthetic-bob");
  const alice = new ConvexHttpClient(cloud, { logger: false, auth: aliceToken });
  const bob = new ConvexHttpClient(cloud, { logger: false, auth: bobToken });
  const query = (client, method, input) => client.query(makeFunctionReference(apiModule + ":" + method), input);
  const publicAudience = { kind: "public" };
  const privateAudience = { kind: "account", tokenIdentifier: "https://had66-fixture.invalid|synthetic-alice" };
  const licenseId = await internal("layeredFixture", "license", { license });
  const uploaded = new Map();
  const uploadStats = { requests: 0, bytes: 0 };

  async function upload(objects) {
    const missing = [...new Map(objects.map(object => [object.sha256, object])).values()]
      .filter(object => !uploaded.has(object.sha256));
    for (let offset = 0; offset < missing.length; offset += 12) {
      const batch = missing.slice(offset, offset + 12);
      const urls = await internal("layeredFixture", "uploads", { count: batch.length });
      await Promise.all(batch.map(async ({ sha256, byteSize, bytes }, index) => {
        const url = new URL(urls[index]);
        assert.equal(url.origin, cloud, "No hosted file uploads");
        const response = await request(url, { method: "POST", headers: { "Content-Type": "application/json" }, body: bytes });
        const { storageId } = await response.json();
        assert(response.ok && typeof storageId === "string");
        uploaded.set(sha256, { sha256, byteSize, storageId });
        uploadStats.requests++;
        uploadStats.bytes += bytes.length;
      }));
    }
  }

  async function stage(layer, audience = publicAudience, options = {}) {
    const grantId = await admin("issueLayerGrant", {
      licenseId, manifestSHA256: layer.sha256, expiresAt: options.expiresAt ?? now + (values["serve-native"] ? 6 * 60 * 60 * 1000 : 600_000), audience,
    });
    const objects = await Promise.all(refs(layer.manifest).map(async object => ({ ...object,
      bytes: await readFile(join(layer.directory, object.sha256 + ".json")),
    })));
    const reviewBytes = layer.reviews && json(layer.reviews);
    const review = reviewBytes && { ...receipt(reviewBytes), bytes: reviewBytes };
    await upload(review ? [...objects, review] : objects);
    const releaseId = await admin("stageLayer", { manifest: layer.manifest, grantId,
      objects: [...new Set(objects.map(object => object.sha256))].map(sha => uploaded.get(sha)),
      ...(options.arabicReleaseId ? { arabicReleaseId: options.arabicReleaseId } : {}),
      ...(review ? { reviewReceipt: uploaded.get(review.sha256) } : {}),
    });
    return { ...layer, releaseId, grantId };
  }

  const activate = (layer, expected = null) => admin("activateLayer", {
    releaseId: layer.releaseId, expectedActiveManifestSHA256: expected,
  });
  const selected = (client, locale, expectedArabicContentSHA256) =>
    query(client, "getLayeredManifest", { ...args, locale, expectedArabicContentSHA256 });
  const installed = (client, ar, translation) => query(client, "getLayeredInstalledAccess", {
    schemaVersion: 3, arabicManifestSHA256: ar.sha256, translationManifestSHA256: translation.sha256,
  });
  const objectURL = (ar, layer, sha) => site + "/content/layered/" + [ar, layer, sha].join("/");
  if (values.r2) {
    step = "stage private book, translation and verified SQLite search index";
    const ar = await stage(arabic, privateAudience);
    const en = await stage(english, privateAudience, { arabicReleaseId: ar.releaseId });
    const searchDirectory = join(scratch, "search");
    await run("python3", ["-B", join(root, "scripts/content/ingest_layered_search.py"), ar.path, searchDirectory]);
    const searchCLI = [join(root, "scripts/content/stage-layered-release.mjs"), "--backend", backend, "--search-index", searchDirectory];
    await run(process.execPath, [...searchCLI, "--approve-search-manifest", ar.path, "--search-permission", "https://example.invalid/search"]);
    await run(process.execPath, searchCLI);
    await activate(ar);
    await activate(en);
    const selection = await selected(alice, "en");
    const indexes = await query(alice, "getLayeredSearchIndexes", { schemaVersion: 3, arabicManifestSHA256: ar.sha256 });
    assert.equal(indexes.length, 1);
    const objects = new Map();
    for (const layer of [selection.arabic, selection.translation, ...indexes]) {
      for (const object of layer.index?.chunks ?? refs(layer.manifest)) {
        const url = objectURL(ar.sha256, layer.access.manifestSHA256, object.sha256);
        objects.set(object.sha256, { ...object, url, binary: Boolean(layer.index) });
      }
    }
    const pack = objects.get(en.manifest.shards[0].pack.sha256);
    const chunk = objects.get(indexes[0].index.chunks[0].sha256);
    const read = async ({ sha256 }) => {
      const result = await request(objects.get(sha256).url, { headers: headers(aliceToken) });
      assert.equal(result.status, 200);
      return Buffer.from(await result.arrayBuffer());
    };
    step = "copy authorized Convex downloads into a fresh private local R2 bucket";
    const { migrateLayeredObjects } = await import("./content/migrate-layered-r2.mjs");
    const { worker, metrics, network } = await localR2Worker(site, config.ports.cloud + 2, ar.sha256, destination);
    try {
      const bucket = await worker.getR2Bucket("CONTENT");
      const migrate = source => migrateLayeredObjects({ objects: [...objects.values()], read: source, bucket });
      const before = { requests: 0, convexBodyBytes: 0 };
      const migration = await migrate(async object => {
        const bytes = await read(object);
        before.requests++;
        before.convexBodyBytes += bytes.length;
        return bytes;
      });
      assert.equal(before.convexBodyBytes, migration.bytes);
      assert.equal(before.requests, objects.size);
      assert.equal(migration.created, objects.size);
      const retry = await migrate(() => assert.fail("Retry should reuse all verified local R2 objects"));
      assert.equal(retry.created, 0);
      const origin = (await worker.ready).origin;
      async function get(object, token = aliceToken, extra = {}, method = "GET") {
        const checks = metrics.grantChecks;
        const url = origin + new URL(object.url).pathname;
        const response = await request(url, { method, headers: { ...headers(token), ...extra } });
        assert.equal(metrics.grantChecks - checks, token ? 1 : 0);
        return response;
      }
      async function install() {
        for (const name in metrics) metrics[name] = 0;
        let workerBodyBytes = 0;
        for (const object of objects.values()) {
          const result = await get(object);
          assert.equal(result.status, 200);
          assert.equal(result.headers.get("Content-Type"), object.binary ? "application/octet-stream" : "application/json");
          const bytes = Buffer.from(await result.arrayBuffer());
          assert.deepEqual(receipt(bytes), { sha256: object.sha256, byteSize: object.byteSize });
          workerBodyBytes += bytes.length;
        }
        assert.equal(metrics.grantChecks, objects.size);
        assert.equal(workerBodyBytes, migration.bytes);
        return { ...metrics, workerBodyBytes };
      }

      step = "verify cold and repeat private Worker downloads";
      const gate = "HADITHLY_LAYERED_EDGE_ARABIC_SHA256";
      assert.equal((await get(pack)).status, 404);
      await convex("env", "set", gate, ar.sha256);
      const cold = await install();
      assert.equal(cold.r2Reads, objects.size);
      assert.equal(cold.r2Bytes, migration.bytes);
      const repeat = await install();
      assert.equal(repeat.r2Reads, 0);

      step = "verify account isolation, conditions, dropped connection, rollback and withdrawal";
      for (const object of [pack, chunk]) {
        const condition = { "If-None-Match": '"' + object.sha256 + '"' };
        assert.equal((await get(object, null)).status, 404);
        assert.equal((await get(object, bobToken, condition)).status, 404);
        assert.equal((await get(object, aliceToken, condition)).status, 304);
        assert.equal((await get(object, aliceToken, {}, "HEAD")).status, 200);
        const range = await get(object, aliceToken, { Range: "bytes=0-7" });
        assert.equal(range.status, 206);
        assert.equal(range.headers.get("Content-Range"), "bytes 0-7/" + object.byteSize);
        assert.deepEqual(Buffer.from(await range.arrayBuffer()), (await read(object)).subarray(0, 8));
      }
      const slowGrantDelayMs = 250;
      network.delayMs = slowGrantDelayMs;
      assert.equal((await get(chunk, aliceToken, {}, "HEAD")).status, 200);
      network.delayMs = 0;
      network.offline = true;
      assert.equal((await get(pack)).status, 404);
      network.offline = false;
      await convex("env", "remove", gate);
      for (const object of [pack, chunk]) {
        assert.equal((await get(object)).status, 404);
        assert.equal(digest(await read(object)), object.sha256);
      }
      await convex("env", "set", gate, ar.sha256);
      assert.equal((await get(chunk, aliceToken, {}, "HEAD")).status, 200);
      await internal(apiModule, "withdrawLayeredSearch", { digest: ar.sha256 });
      assert.equal((await get(chunk)).status, 404);
      assert.equal((await get(pack, aliceToken, {}, "HEAD")).status, 200);
      await admin("withdrawLayer", { releaseId: en.releaseId });
      assert.equal((await get(pack)).status, 404);
      const evidence = {
        scope: "Synthetic account-only book, translation and SQLite search on anonymous local Convex and Miniflare R2",
        capturedAtUtc: new Date().toISOString(), passageCount: ar.manifest.passageCount, translations: en.manifest.passageCount,
        searchBytes: indexes[0].index.byteSize, searchChunks: indexes[0].index.chunks.length, migration, retry,
        sharedManifestPayloadBytes: json(selection).length + json(indexes).length,
        before, cold, repeat, slowGrantDelayMs,
        verified: { accountIsolation: true, ranges: true, conditional: true, droppedGrantConnection: true, rollback: true, withdrawal: true },
        hostedServicesChanged: false, billedUsageMeasured: false,
      };
      await writeFile(destination, JSON.stringify(evidence, null, 2) + "\n", { mode: 0o600, flag: "wx" });
      process.stdout.write(JSON.stringify(evidence, null, 2) + "\n");
    } finally {
      await worker.dispose();
    }
    return;
  }
  const before = await inspectSQLite(state);
  const stageStart = Date.now() / 1000;

  step = "stage live Arabic and sparse translation";
  const ar = await stage(arabic);
  await activate(ar);
  const en = await stage(english, publicAudience, { arabicReleaseId: ar.releaseId });
  await activate(en);
  const ru = await stage(russian, publicAudience, { arabicReleaseId: ar.releaseId });
  await activate(ru);
  await delay(150, undefined, { signal: abort.signal });
  const stageEnd = Date.now() / 1000;
  step = "verify bounded native Contents summary";
  const volume = volumes[1];
  const outlineShard = ar.manifest.outline.findIndex(shard => shard.volumeId === volume.id);
  const firstPassage = { canonicalId: volume.passages[0].canonicalId,
    shard: ar.manifest.shards.findIndex(shard => shard.volumeId === volume.id), row: 0 };
  const contentsSummary = await query(guest, "getLayeredContents", {
    schemaVersion: 3, arabicManifestSHA256: ar.sha256, outlineShard,
  });
  assert.deepEqual(contentsSummary, [
    { headingId: volume.outline[1].id, count: volume.passages.length, first: firstPassage },
    { headingId: volume.outline[3].id, count: volume.passages.length, first: firstPassage },
  ]);
  const storageAtFirstInstall = { ...uploadStats };
  const documentSizes = await internal("layeredFixture", "sizes");
  const after = await inspectSQLite(state);
  const sqliteBtreeGrowthBytes = Object.fromEntries(Object.entries(after)
    .map(([tree, bytes]) => [tree, bytes - (before[tree] ?? 0)]).filter(([, bytes]) => bytes !== 0));

  async function seedCatalog(prefix, audience) {
    const layers = [];
    for (let i = 0; i < 16; i++) {
      const manifest = { ...small.manifest, collectionId: `${prefix}-corpus-${String(i).padStart(2, "0")}` };
      const layer = await stage({ ...small, manifest, sha256: digest(encodeLayeredJSON(manifest)) }, audience);
      await activate(layer);
      layers.push(layer);
    }
    return layers;
  }

  if (values["serve-native"]) {
    step = "serve native synthetic fixture";
    await seedCatalog("private", privateAudience);
    if (values["native-paged-catalog"]) {
      await seedCatalog("sample", publicAudience);
      const middle = await query(guest, "listLayeredCatalog", { schemaVersion: 3, after: "private-corpus-15" });
      assert.equal(middle.items.length, 16);
      assert.equal(middle.next, "sample-corpus-15");
      const end = await query(guest, "listLayeredCatalog", { schemaVersion: 3, after: middle.next });
      assert.deepEqual(end.items.map(item => item.collectionId), [args.collectionId]);
    }
    const canonicalId = volumes[1].passages[0].canonicalId;
    const address = { kind: "legacy", provider: "sunnah_now", collectionSlug: args.collectionId, providerHadithId: "7" };
    await internal("layeredFixture", "legacyHadith", {
      licenseRecordId: licenseId, collectionSlug: args.collectionId, providerHadithId: "7",
    });
    await admin("recordLayerAlias", {
      arabicManifestSHA256: ar.sha256, address, canonicalId, reviewRef: "synthetic-native-review",
    });
    const reply = await request(cloud + "/api/query", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ path: apiModule + ":getLayeredManifest", format: "convex_encoded_json",
        args: { ...args, locale: "en" } }),
    });
    assert.equal(reply.status, 200);
    const body = await reply.json();
    assert.equal(body.status, "success");
    assert.equal(body.value.translation.access.manifestSHA256, en.sha256);
    const canonicalLocation = await query(guest, "locateLayeredPassage", {
      schemaVersion: 3, arabicManifestSHA256: ar.sha256, target: { canonicalId },
    });
    assert.equal(canonicalLocation.legacyAnchor.providerHadithId, address.providerHadithId);
    const nearby = await query(guest, "getLayeredLegacyAnchors", {
      schemaVersion: 3, arabicManifestSHA256: ar.sha256,
      canonicalIds: volumes[1].passages.slice(0, 32).map(passage => passage.canonicalId),
    });
    assert.deepEqual(nearby, [canonicalLocation]);
    const reviews = await query(guest, "listLayeredReviewedAliases", {
      schemaVersion: 3, arabicManifestSHA256: ar.sha256,
    });
    assert.deepEqual(reviews, { items: [{ location: canonicalLocation, canonical: true }], next: null });
    await writeFile(destination, JSON.stringify({ cloud, site, collectionId: args.collectionId, canonicalId,
      nativePortPair: [config.ports.cloud, config.ports.site] }) + "\n", { mode: 0o600, flag: "wx" });
    process.stdout.write("Isolated synthetic native backend ready. Stop with SIGINT or SIGTERM.\n");
    if (!abort.signal.aborted) {
      await new Promise(resolve => abort.signal.addEventListener("abort", resolve, { once: true }));
    }
    return;
  }

  step = "measure selected legacy-compatible install and locale switch";
  const readStart = Date.now() / 1000;
  const downloaded = new Set();
  async function download(selection) {
    assert(selection?.arabic && selection.translation);
    let objects = 0;
    let transferBytes = 0;
    let reused = 0;
    for (const layer of [selection.arabic, selection.translation]) {
      const layerHash = layer.access.manifestSHA256;
      for (const object of refs(layer.manifest)) {
        if (downloaded.has(object.sha256)) { reused++; continue; }
        const response = await request(objectURL(selection.arabic.access.manifestSHA256, layerHash, object.sha256));
        assert.equal(response.status, 200);
        const bytes = Buffer.from(await response.arrayBuffer());
        assert.deepEqual(receipt(bytes), object);
        downloaded.add(object.sha256);
        objects++;
        transferBytes += bytes.length;
      }
    }
    return { functionCallsFromClient: 1, artifactsRequested: objects, verifiedObjectsReused: reused,
      artifactTransferBytes: transferBytes, manifestPayloadBytes: json(selection).length };
  }
  const cold = await selected(guest, "en");
  assert.equal(cold.arabic.access.manifestSHA256, ar.sha256);
  assert.equal(cold.translation.access.manifestSHA256, en.sha256);
  const englishInstall = await download(cold);
  const warm = await selected(guest, "ru", ar.contentDigest);
  assert.equal(warm.arabic.access.manifestSHA256, ar.sha256);
  assert.equal(warm.translation.access.manifestSHA256, ru.sha256);
  const russianSwitch = await download(warm);
  await delay(150, undefined, { signal: abort.signal });
  const readEnd = Date.now() / 1000;
  assert.equal(englishInstall.artifactsRequested, 66);
  assert.equal(russianSwitch.artifactsRequested, 32);
  assert.equal(russianSwitch.verifiedObjectsReused, 34);
  const localeCoverage = await query(guest, "listLayeredLocales", {
    schemaVersion: 3, arabicManifestSHA256: ar.sha256,
  });
  assert.deepEqual(localeCoverage.items.map(item => [item.locale, item.passageCount]), [["en", 1455], ["ru", 428]]);
  assert.equal(localeCoverage.next, null);
  assert.equal((await selected(guest, "en-GB")).translation, null);
  assert.equal(await selected(guest, "en", "0".repeat(64)), null);
  const apiMetrics = {
    english: await internal("layeredFixture", "selection", { ...args, locale: "en" }),
    russian: await internal("layeredFixture", "selection", { ...args, locale: "ru", expectedArabicContentSHA256: ar.contentDigest }),
  };
  assert(apiMetrics.english.metrics.documentsRead.used > 0);
  const located = await query(guest, "locateLayeredPassage", {
    schemaVersion: 3, arabicManifestSHA256: ar.sha256, target: { canonicalId: volumes[1].passages[0].canonicalId },
  });
  assert.equal(located.volumeId, "volume-2");
  assert.equal(located.row, 0);

  step = "verify incompatible revisions, rollback and artifact authorization";
  const changedAr = await stage(nextArabic);
  await activate(changedAr, ar.sha256);
  assert.equal((await selected(guest, "en")).translation, null);
  assert.equal(await selected(guest, "en", ar.contentDigest), null);
  assert.equal((await installed(guest, changedAr, en)).translation, null);
  assert.equal((await request(objectURL(changedAr.sha256, en.sha256, en.manifest.shards[0].pack.sha256))).status, 404);
  await assert.rejects(() => activate(ar));
  await activate(ar, changedAr.sha256);
  assert.equal((await selected(guest, "en")).translation.access.manifestSHA256, en.sha256);

  const revisedEn = await stage(nextEnglish, privateAudience, { arabicReleaseId: ar.releaseId });
  await activate(revisedEn, en.sha256);
  assert.equal((await selected(alice, "en")).translation.access.manifestSHA256, revisedEn.sha256);
  assert.equal((await selected(bob, "en")).translation, null);
  assert.equal((await selected(guest, "en")).translation, null);
  const pack = revisedEn.manifest.shards[0].pack;
  const privateURL = objectURL(ar.sha256, revisedEn.sha256, pack.sha256);
  const slice = await request(privateURL, { headers: { ...headers(aliceToken), Range: "bytes=0-7" } });
  assert.equal(slice.status, 206);
  assert.equal(slice.headers.get("Content-Range"), "bytes 0-7/" + pack.byteSize);
  assert.deepEqual(Buffer.from(await slice.arrayBuffer()), (await readFile(join(revisedEn.directory, pack.sha256 + ".json"))).subarray(0, 8));
  assert.equal((await request(privateURL, { headers: { ...headers(bobToken), "If-None-Match": '"' + pack.sha256 + '"' } })).status,
    404, "Authorization precedes a conditional hit");
  await admin("withdrawLayer", { releaseId: revisedEn.releaseId });
  assert.equal((await request(privateURL, { headers: headers(aliceToken) })).status, 404);
  assert.equal((await installed(alice, ar, revisedEn)).translation, null);
  assert((await installed(alice, ar, revisedEn)).arabic);
  await assert.rejects(() => activate(revisedEn));
  await activate(en);
  assert.equal((await selected(guest, "en")).translation.access.manifestSHA256, en.sha256);

  step = "verify local QA across guest and signed-in clients";
  const reviewed = await seedCatalog("private", privateAudience);
  const localQaKey = randomBytes(32).toString("hex");
  await convex("env", "set", "HADITHLY_LOCAL_QA_KEY_SHA256", digest(localQaKey));
  await convex("env", "set", "HADITHLY_LOCAL_QA_GRANTS",
    reviewed.map(layer => layer.manifest.collectionId + ":" + layer.grantId).join(","));
  const first = await query(guest, "listLayeredCatalog", { schemaVersion: 3 });
  assert.deepEqual(first.items.map(item => item.collectionId), [args.collectionId]);
  assert.equal(first.next, null);
  const qa = { schemaVersion: 3, localQaKey };
  const example = reviewed[0];
  const shard = example.manifest.shards[0].pack;
  const qaURL = objectURL(example.sha256, example.sha256, shard.sha256);
  assert.equal((await request(qaURL)).status, 404);
  for (const [client, token] of [[guest], [alice, aliceToken], [bob, bobToken]]) {
    const page = await query(client, "listLayeredCatalog", qa);
    assert.deepEqual(page.items.map(item => item.manifestSHA256), reviewed.map(layer => layer.sha256));
    assert.equal(page.next, "private-corpus-15");
    const second = await query(client, "listLayeredCatalog", { ...qa, after: page.next });
    assert.deepEqual(second.items.map(item => item.collectionId), [args.collectionId]);
    assert.equal(second.next, null);
    const view = await query(client, "getLayeredManifest", { ...qa, collectionId: example.manifest.collectionId });
    assert.equal(view.arabic.access.manifestSHA256, example.sha256);
    const response = await request(qaURL, { headers: {
      ...(token ? headers(token) : {}), "X-Hadithly-Local-QA": localQaKey,
    } });
    assert.equal(response.status, 200);
    assert.equal(digest(Buffer.from(await response.arrayBuffer())), shard.sha256);
  }
  const firstPage = await internal("layeredFixture", "catalog");
  const secondPage = await internal("layeredFixture", "catalog", { after: "private-corpus-15" });

  step = "verify private Samt remains ineligible";
  if (privateProjection) {
    const { manifest, sha256 } = privateProjection;
    assert.equal(manifest.passageCount, 1903);
    assert.equal(new Set(manifest.shards.map(shard => shard.volumeId)).size, 2);
    assert.equal(manifest.license.terms.kind, "unverified");
    const verified = await verifyArabicLayer(manifest, async object =>
      await readFile(join(privateProjection.directory, object.sha256 + ".json")));
    assert.equal(verified.contentSHA256, privateProjection.contentDigest);
    const privateLicenseId = await internal("layeredFixture", "license", { license: manifest.license });
    await assert.rejects(() => admin("issueLayerGrant", {
      licenseId: privateLicenseId, manifestSHA256: sha256, expiresAt: now + 600_000, audience: publicAudience,
    }));
    assert.equal(await query(guest, "getLayeredManifest", { schemaVersion: 3, collectionId: manifest.collectionId }), null);
  }

  step = "verify expiry and independent Arabic authorization";
  const shortLocale = {
    ...russian,
    manifest: { ...russian.manifest, edition: edition("ru", "ru-short-lease") },
    reviews: russian.reviews.map(review => ({ ...review, address: {
      ...review.address, snapshotSHA256: edition("ru", "ru-short-lease").snapshotSHA256,
    } })),
  };
  shortLocale.sha256 = digest(encodeLayeredJSON(shortLocale.manifest));
  const expiresAt = Date.now() + 6_000;
  const short = await stage(shortLocale, publicAudience, { arabicReleaseId: ar.releaseId, expiresAt });
  await activate(short, ru.sha256);
  assert.equal((await selected(guest, "ru")).translation.access.manifestSHA256, short.sha256);
  while (Date.now() <= expiresAt) await delay(100, undefined, { signal: abort.signal });
  const expired = await installed(guest, ar, short);
  assert.equal(expired.translation, null);
  assert.equal(expired.arabic.manifestSHA256, ar.sha256);
  assert.equal((await request(objectURL(ar.sha256, short.sha256, short.manifest.shards[0].pack.sha256))).status, 404);
  await assert.rejects(() => activate(short, short.sha256));

  step = "verify dormant v2, legacy routes, Saved and Continue";
  await convex("env", "set", "HADITHLY_PUBLISHED_CONTENT_ORIGIN", "https://synthetic-v2.invalid");
  const contentVersion = "od2:" + digest("synthetic v2");
  const legacyEdition = { locale: "ar", edition: "synthetic-v2", version: "1",
    snapshotSHA256: digest("synthetic v2 source"), count: 1 };
  const offlineAccessUntil = now + 600_000;
  const index = { ...receipt(Buffer.from("index")), count: 1 };
  const legacyPack = receipt(Buffer.from("pack"));
  const legacyGrant = await internal("layeredFixture", "legacyGrant", { licenseId, scope: {
    collectionSlug: args.collectionId, contentVersion, indexSHA256: index.sha256, packSHA256: legacyPack.sha256,
    offlineAccessUntil, editions: [legacyEdition],
  } });
  const legacyRelease = await internal("contentReleases", "stage", { release: {
    collectionSlug: args.collectionId, collectionName: "Synthetic v2 corpus", contentVersion, generatedAt: now,
    offlineAccessUntil, minAppVersion: "1.0.0", pack: legacyPack, index,
    editions: [legacyEdition], licenseSourceKey: license.sourceKey, grantId: legacyGrant,
  } });
  await internal("contentReleases", "activate", { releaseId: legacyRelease, expectedActiveVersion: null });
  const legacyManifest = () => guest.query(makeFunctionReference("contentReleases:getPublishedManifest"), {
    collectionSlug: args.collectionId,
  });
  assert.equal(await legacyManifest(), null);
  assert.equal((await selected(guest, "en")).translation.access.manifestSHA256, en.sha256);
  await convex("env", "set", "HADITHLY_CONTENT_DELIVERY_ENABLED", "true");
  const v2 = await legacyManifest();
  assert.equal(v2.schemaVersion, 2);
  assert.equal(v2.contentVersion, contentVersion);
  assert.equal(v2.index.sha256, index.sha256);

  const hadithId = await internal("layeredFixture", "legacyHadith", { licenseRecordId: licenseId, providerHadithId: "7" });
  const legacyAddress = { kind: "legacy", provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "7" };
  const unresolvedAddress = { ...legacyAddress, providerHadithId: "8" };
  const canonicalId = volumes[1].passages[0].canonicalId;
  const editionAddress = { kind: "edition", collectionId: args.collectionId, editionId: ar.manifest.edition.editionId,
    snapshotSHA256: ar.manifest.edition.snapshotSHA256, sourceRecordId: volumes[1].passages[0].sourceRecordId };
  const locate = target => query(guest, "locateLayeredPassage", { schemaVersion: 3, arabicManifestSHA256: ar.sha256, target });
  assert.equal(await locate(legacyAddress), null);
  for (const address of [legacyAddress, editionAddress]) {
    await admin("recordLayerAlias", { arabicManifestSHA256: ar.sha256, address, canonicalId, reviewRef: "synthetic-review" });
  }
  const resolved = await locate(legacyAddress);
  assert.equal(resolved.canonicalId, canonicalId);
  assert.equal(resolved.savedHadithId, hadithId);
  assert.equal(resolved.volumeId, "volume-2");
  assert.equal((await locate(editionAddress)).canonicalId, canonicalId);
  const ordinaryAliasArgs = { schemaVersion: 3, arabicManifestSHA256: ar.sha256,
    canonicalIds: volumes[1].passages.slice(0, 32).map(passage => passage.canonicalId) };
  const ordinaryAliases = await query(guest, "getLayeredLegacyAnchors", ordinaryAliasArgs);
  assert.deepEqual(ordinaryAliases, [resolved]);
  await admin("recordLayerCrosswalk", { decision: {
    relation: "exact", from: [unresolvedAddress], to: [editionAddress], reviewRef: "synthetic-compare-only",
  } });
  assert.equal(await locate(unresolvedAddress), null, "A reviewed crosswalk must not register an alias");
  const ref = makeFunctionReference;
  const route = await guest.query(ref("hadiths:resolveCanonicalLink"), { collectionSlug: "bukhari", providerHadithId: "7" });
  assert.equal(route.status, "resolved");
  assert.equal(route.canonicalId, "sunnah_now:bukhari:7");
  assert.equal(route.providerHadithId, "7");
  assert.equal(route.collectionSlug, "bukhari");
  await alice.mutation(ref("users:ensureCurrentUser"), {});
  await bob.mutation(ref("users:ensureCurrentUser"), {});
  await alice.mutation(ref("library:toggleSavedBookmark"), { hadithId });
  await alice.mutation(ref("library:saveReadingProgress"), { position: {
    schemaVersion: 1, anchor: { provider: legacyAddress.provider, collectionSlug: "bukhari", providerHadithId: "7" },
    contentVersion: "cv1:synthetic", pageKey: "pg1:synthetic", volumeId: "1", displayPageIndex: 2,
    rawPageOffset: 5, normalizedOffset: 0.2, layoutSignature: "ls1:synthetic", updatedAt: Date.now(),
  } });
  await alice.mutation(ref("library:upsertNote"), { hadithId, content: "Private fixture note" });
  const note = client => client.query(ref("library:getNote"), { hadithId });
  assert.equal((await note(alice)).content, "Private fixture note");
  assert.equal(await note(bob), null);
  await assert.rejects(() => note(guest));
  const saved = client => client.query(ref("library:listSavedSnapshot"), {});
  const progress = client => client.query(ref("library:listReadingProgressDetailed"), {});
  assert(json(await saved(alice)).includes(hadithId));
  assert(json(await progress(alice)).includes('"normalizedOffset":0.2'));
  assert(!json(await saved(bob)).includes(hadithId));
  assert(!json(await progress(bob)).includes('"providerHadithId":"7"'));
  await activate(changedAr, ar.sha256);
  assert.deepEqual(await legacyManifest(), v2);
  await activate(ar, changedAr.sha256);

  step = "stage and retry through the operator staging command";
  const stageCLI = join(root, "scripts/content/stage-layered-release.mjs");
  const uniqueVolumes = syntheticVolumes(1);
  uniqueVolumes[0].passages[0].text = "Unique local operator upload fixture";
  const bridge = await ingest("operator-upload", "arabic", {
    ...format("ar", "operator-upload", license), volumes: uniqueVolumes,
  }, arabicOptions("operator-upload"));
  const bridgeGrant = await admin("issueLayerGrant", {
    licenseId, manifestSHA256: bridge.sha256, expiresAt: now + 600_000, audience: publicAudience,
  });
  const firstUpload = JSON.parse(await run(process.execPath, [stageCLI, "--backend", backend,
    "--manifest", bridge.path, "--grant", bridgeGrant]));
  assert.equal(firstUpload.manifestSHA256, bridge.sha256);
  assert(firstUpload.uploadedObjects > 0);
  assert.equal(typeof firstUpload.releaseId, "string");
  const reviewPath = join(scratch, "english-reviewed-alignment.json");
  await writeFile(reviewPath, json(en.reviews), { mode: 0o600, flag: "wx" });
  const retried = JSON.parse(await run(process.execPath, [stageCLI, "--backend", backend,
    "--manifest", en.path, "--grant", en.grantId, "--arabic-release", ar.releaseId, "--review", reviewPath]));
  assert.deepEqual(retried, { releaseId: en.releaseId, manifestSHA256: en.sha256, uploadedObjects: 0 });

  step = "read actual local metrics";
  const events = await recordedFunctions();
  const stagingExecution = summarizeCalls(events, stageStart, stageEnd);
  const readerExecution = summarizeCalls(events, readStart, readEnd);
  assert(Object.keys(stagingExecution).some(identifier => identifier.includes("stageLayer")), "Missing measured staging log events");
  assert.equal(stagingExecution["layeredContentAdmin:activateLayer"]?.calls, 3, "Missing measured activation log events");
  assert.equal(readerExecution["layeredContent:getLayeredManifest"]?.calls, 2, "Missing measured Reader log events");
  assert.equal(readerExecution["layeredContent:authorizeLayeredArtifact"]?.calls, 98, "Missing measured authorization events");
  const measuredWrites = Object.values(stagingExecution);
  const retainedDocumentBytes = Object.entries(documentSizes).filter(([table]) => table !== "licenseRecords")
    .reduce((total, [, value]) => total + value.bytes, 0);
  const physicalIndexGrowthBytes = Object.entries(sqliteBtreeGrowthBytes)
    .filter(([tree]) => tree.includes("index") || tree.startsWith("documents_by_"))
    .reduce((total, [, bytes]) => total + bytes, 0);
  const sources = await Promise.all(["layeredContent.ts", "layeredContentAdmin.ts", "schema.ts",
    "lib/layeredRelease.ts", "lib/layeredContentHttp.ts"].map(async file =>
      [file, digest(await readFile(join(backend, "convex", file)))]));
  const evidence = {
    scope: "isolated anonymous local Convex and identity-encoded local artifact delivery",
    convexVersion: require("convex/package.json").version,
    localBackendVersion: config.backendVersion,
    capturedAtUtc: new Date().toISOString(),
    passageCount: arabic.manifest.passageCount, translations: { en: english.manifest.passageCount, ru: russian.manifest.passageCount },
    englishInstall, russianSwitch, storageAtFirstInstall, documentSizes, sqliteBtreeGrowthBytes,
    contentsSummary: { requests: 1, responseBytes: json(contentsSummary).length, passagePacksRequested: 0 },
    ordinaryAliasWindow: { requests: 1, passagesChecked: 32, responseBytes: json(ordinaryAliases).length },
    writeAmplification: {
      retainedDocumentBytes, physicalIndexGrowthBytes,
      databaseIoWrittenBytes: measuredWrites.reduce((total, value) => total + value.databaseIoWriteBytes, 0),
      documentsWritten: measuredWrites.reduce((total, value) => total + value.writtenDocuments, 0),
    },
    implementationSourceSHA256: Object.fromEntries(sources),
    stagingExecution, readerExecution, apiMetrics, catalog: { firstPage, secondPage },
    verified: { exactLocale: true, compatibleRollback: true, staleRevisionDenied: true,
      accountIsolation: true, authorizationBeforeConditionalHit: true, withdrawal: true,
      localQaGuestAndTwoAccounts: true, noteIsolation: true, independentExpiry: true, dormantV2AndLegacyCompatibility: true,
      reviewedAliasAndCrosswalk: true, operatorStageAndRetryWithoutDuplicateUploads: true, privateSamtRightsDenied: Boolean(privateProjection) },
    hostedServicesChanged: false, billedUsageMeasured: false,
  };
  if (destination) await writeFile(destination, JSON.stringify(evidence, null, 2) + "\n", { mode: 0o600, flag: "wx" });
  process.stdout.write(JSON.stringify(evidence, null, 2) + "\n");
}

try {
  await verify();
} catch (error) {
  if (abort.signal.aborted) throw abort.signal.reason;
  throw new Error(`Layered content replay failed during ${step}: ${error.message}`, { cause: error });
} finally {
  await stop();
  await rm(scratch, { recursive: true, force: true });
}
