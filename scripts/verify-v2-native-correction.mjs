// Run from the repository root with dependencies installed and anonymous local Convex available.
// The supplied native command opts into the loopback fixture by setting CONVEX_URL to 127.0.0.1:3290.
// Run both EvidenceProcessingLiveTests/testLoopbackV2CorrectionAccountSwitchAndUpload and
// V2CorrectionLoopbackTest on an iOS simulator and an Android emulator, respectively.
// Android requires adb reverse for ports 3290, 3291, and 3292 on the selected emulator.
import assert from "node:assert/strict";
import { execFile, spawn } from "node:child_process";
import { createHash, generateKeyPairSync, randomUUID, sign } from "node:crypto";
import { once } from "node:events";
import { mkdtemp, readFile, rename, rm, stat, symlink, writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { basename, join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { promisify } from "node:util";

const exec = promisify(execFile);
const repository = process.cwd();
const dependencies = join(repository, "backend/node_modules");
const cliScript = join(dependencies, "convex/bin/main.js");
const issuer = "https://had34-fixture.invalid";
const [, , separator, command, ...commandArgs] = process.argv;
assert(separator === "--" && command, "Usage: node scripts/verify-v2-native-correction.mjs -- <native test command>");
const port = 3290;
const loopback = "http://127.0.0.1:" + port;
const childEnvironment = {
  ...Object.fromEntries(["PATH", "HOME", "USER", "TMPDIR", "LANG", "LC_ALL"]
    .filter(name => process.env[name]).map(name => [name, process.env[name]])),
  CONVEX_AGENT_MODE: "anonymous",
};
const digest = value => createHash("sha256").update(value).digest("hex");
const encode = value => Buffer.from(JSON.stringify(value));
const bytesReceipt = bytes => ({ sha256: digest(bytes), byteSize: bytes.length });
const abort = new AbortController();
for (const signal of ["SIGTERM", "SIGINT"]) process.once(signal, () => abort.abort());
const scratch = await mkdtemp(join(tmpdir(), "had34-native-correction-"));
const backend = join(scratch, basename(scratch) + "-backend");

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
  const jwk = { ...key.publicKey.export({ format: "jwk" }), kid: "had34-disposable", use: "sig", alg: "RS256" };
  const jwks = "data:text/plain;charset=utf-8;base64," + encode({ keys: [jwk] }).toString("base64");
  const configuration = "export default " + JSON.stringify({
    providers: [{ type: "customJwt", issuer, applicationID: "convex", algorithm: "RS256", jwks }],
  }) + " as const;\n";
  return { configuration, signFor(subject, aud = "convex") {
    const now = Math.floor(Date.now() / 1000);
    const header = encode({ kid: jwk.kid, alg: "RS256", typ: "JWT" }).toString("base64url");
    const claims = encode({ sub: subject, aud, iss: issuer, iat: now, exp: now + 600 }).toString("base64url");
    const material = header + "." + claims;
    return material + "." + sign("RSA-SHA256", Buffer.from(material), key.privateKey).toString("base64url");
  } };
}

async function rpc(kind, path, args = {}, token) {
  const response = await fetch(loopback + "/api/" + kind, {
    method: "POST", redirect: "error", signal: AbortSignal.timeout(5_000),
    headers: { "Content-Type": "application/json", ...(token ? { Authorization: "Bearer " + token } : {}) },
    body: JSON.stringify({ path, args }),
  });
  const value = await response.json();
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
const nativeFixtures = new Map();
const accessed = new Set();
const heldUploads = new Map();
let ownedAssetReads = 0;
async function holdUpload(req, res, receipt) {
  if (req.method === "GET") return res.writeHead(200, { "Cache-Control": "no-store" }).end(receipt.state);
  if (req.method !== "POST" || receipt.state !== "idle") return res.writeHead(405).end();
  receipt.state = "receiving";
  try {
    const chunks = [];
    let size = 0;
    for await (const chunk of req) {
      size += chunk.length;
      assert(size <= receipt.size);
      chunks.push(chunk);
    }
    const bytes = Buffer.concat(chunks);
    assert.equal(digest(bytes), receipt.sha256);
    const headers = Object.fromEntries(["authorization", "content-type", "x-evidence-submission-id", "x-evidence-item-id"]
      .map(name => [name, req.headers[name]]));
    const accepted = await fetch("http://127.0.0.1:" + (port + 1) + "/evidence/upload", {
      method: "POST", headers, body: bytes, redirect: "error", signal: AbortSignal.timeout(5_000),
    });
    const result = await accepted.json();
    assert.equal(accepted.status, 200);
    assert.equal(result.state, "quarantined_unscanned");
    assert.equal(result.size, receipt.size);
    receipt.state = "stored";
    const storedAt = performance.now();
    const timeout = setTimeout(() => {
      receipt.state = "timed_out";
      res.writeHead(200, { "Content-Type": "application/json" }).end(encode(result));
    }, 5_000);
    res.once("close", () => {
      clearTimeout(timeout);
      if (receipt.state === "stored") {
        receipt.state = "client_closed";
        receipt.responseHeldMs = Math.round(performance.now() - storedAt);
      }
    });
  } catch {
    receipt.state = "error";
    res.writeHead(500).end();
  }
}

const originServer = createServer((req, res) => {
  const held = heldUploads.get(req.url);
  if (held) {
    void holdUpload(req, res, held);
    return;
  }
  if (req.method !== "GET") return res.writeHead(405).end();
  const fixture = nativeFixtures.get(req.url);
  if (fixture) {
    accessed.add(req.url);
    return res.writeHead(200, { "Content-Type": "application/json", "Cache-Control": "no-store" }).end(encode(fixture()));
  }
  const bytes = artifacts.get(req.url);
  if (!bytes) return res.writeHead(404).end();
  ownedAssetReads++;
  res.writeHead(200, { "Content-Type": "application/json", "Content-Length": bytes.length }).end(bytes);
});
let daemon;
let startupOutput = "";
let stage = "snapshot";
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
  await new Promise((ok, fail) => originServer.once("error", fail).listen(port + 2, "127.0.0.1", ok));
  const origin = "http://127.0.0.1:" + originServer.address().port;
  const tokens = makeTokens();
  await writeFile(join(backend, "convex/auth.config.ts"), tokens.configuration);
  await writeFile(join(backend, "convex/crons.ts"), 'import { cronJobs } from "convex/server";\nexport default cronJobs();\n');
  const originFile = join(backend, "convex/lib/contentRelease.ts");
  const originCode = await readFile(originFile, "utf8");
  assert.equal(originCode.split("http://127.0.0.1:8745").length, 2);
  await writeFile(originFile, originCode.replace("http://127.0.0.1:8745", origin));
  stage = "anonymous local deployment";
  daemon = spawn(process.execPath, [cliScript, "dev", "--typecheck", "disable", "--tail-logs", "disable",
    "--local-cloud-port", String(port), "--local-site-port", String(port + 1)],
  { cwd: backend, env: childEnvironment, stdio: ["ignore", "pipe", "pipe"], detached: true });
  for (const pipe of [daemon.stdout, daemon.stderr]) pipe.setEncoding("utf8").on("data", chunk => {
    startupOutput = (startupOutput + chunk).slice(-48_000);
  });
  await waitFor(() => {
    if (daemon.exitCode !== null) throw new Error("Anonymous local deployment exited");
    return /Convex functions ready/.test(startupOutput);
  }, "Local deployment startup timed out", 55);
  stage = "confirm fixture URL";
  const dotenv = await readFile(join(backend, ".env.local"), "utf8");
  assert(dotenv.split(/\r?\n/).includes("CONVEX_URL=" + loopback), "Convex URL is outside the fixture");
  assert((await stat(join(backend, ".convex/local/default/config.json"))).isFile(),
    "Convex must store deployment state in the isolated fixture");
  assert.deepEqual(await getRows("users", 1), [],
    "Refuse to use an isolated fixture with existing identities");
  stage = "set isolated fixture flags";
  for (const [name, value] of Object.entries({
    HADITHLY_PUBLISHED_CONTENT_ORIGIN: origin, HADITHLY_CONTENT_DELIVERY_ENABLED: "true",
  })) await cli(["env", "set", name, value]);

  stage = "synthetic v2 release";
  const collectionSlug = "had34-fixture";
  const canonicalId = randomUUID();
  const now = Date.now();
  const contentVersion = "od2:" + digest(canonicalId);
  const sourceKey = "had34-synthetic-license";
  const arabicText = "هذا نص مصطنع للتحقق من التصحيح.";
  const edition = { locale: "ar", edition: "fixture-ar", version: "1", snapshotSHA256: digest("had34",), count: 1 };
  const row = { canonicalId, collectionSlug, providerHadithId: "1", arabicText,
    sourceEditions: { ar: [{ source: { ...edition, publisher: "Synthetic publisher", collection: collectionSlug, number: "1", url: "https://had34-fixture.invalid/original/1" },
      rights: { id: sourceKey, display: true, offline: true, freeAccess: true }, text: null }] } };
  const pack = encode({ format: "hadithly-content", schemaVersion: 2, collectionSlug, contentVersion,
    license: { sourceKey }, hadiths: [row] });
  const index = encode([{ canonicalId, number: "1", ...bytesReceipt(pack) }]);
  artifacts.set("/index-" + digest(index) + ".json", index);
  for (const kind of ["pack", "chunk"]) artifacts.set("/" + kind + "-" + digest(pack) + ".json", pack);
  const offlineAccessUntil = now + 3_600_000;
  const license = { sourceKey, sourceName: "Synthetic developer fixture", sourceUrl: "https://had34-fixture.invalid",
    terms: { kind: "verified", licenseName: "Synthetic", licenseUrl: "https://had34-fixture.invalid/terms",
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

  stage = "exact approved shared revision";
  const locale = "ru";
  const content = "Synthetic existing shared rendering.";
  const grantId = await internal("v2Translations:recordSharingGrant", { ...passage, approvalReceipt: digest("synthetic sharing approval"),
    expiresAt: now + 600_000, scope: { originalKey: verified.originalKey, locale, kind: "gemini_ai", contentSHA256: digest(content) } });
  const revisionId = await internal("v2Translations:publishApproved", { ...passage, grantId, expectedRevision: null, content });

  stage = "signed fixture identities";
  const png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lXcAAAAASUVORK5CYII=";
  const v2Target = { ...passage, locale, originalRevision: verified.originalRevision, revisionId };
  const platforms = ["ios", "android"];
  for (const platform of platforms) {
    const subject = "user_had34_" + platform + "_" + randomUUID();
    const other = "user_had34_" + platform + "_" + randomUUID();
    for (const account of [subject, other]) await rpc("mutation", "users:ensureCurrentUser", {}, tokens.signFor(account));
    const fixturePath = "/native-correction/" + platform;
    const pngBytes = Buffer.from(png, "base64");
    heldUploads.set(fixturePath + "/hold-upload", { state: "idle", size: pngBytes.length, sha256: digest(pngBytes) });
    nativeFixtures.set(fixturePath, () => ({
      ...v2Target, subject, token: tokens.signFor(subject), otherToken: tokens.signFor(other), png,
    }));
  }
  stage = "native replay";
  const native = spawn(command, commandArgs, { cwd: repository, stdio: "inherit", signal: abort.signal });
  const [exitCode] = await once(native, "close");
  if (exitCode !== 0) {
    console.error("Held uploads: " + [...heldUploads].map(([path, receipt]) => path + "=" + receipt.state).join(", "));
  }
  assert.equal(exitCode, 0, "Native replay command failed");
  assert.deepEqual([...accessed].sort(), [...nativeFixtures.keys()].sort(), "Both native suites must exercise the fixture");

  const cancelledTransfers = Object.fromEntries(platforms.map(platform => {
    const { state, responseHeldMs } = heldUploads.get("/native-correction/" + platform + "/hold-upload");
    assert.equal(state, "client_closed");
    return [platform, { state, responseHeldMs }];
  }));

  stage = "disposable deployment readback";
  const confirmedEmptyTables = ["communitySubmissions", "evidenceItems", "evidenceExtractions",
    "evidenceReviewSpendEvents", "aiGenerationJobs", "aiCostEvents", "aiSpendReservations"];
  for (const table of confirmedEmptyTables) assert.deepEqual(await getRows(table, 1), []);
  const published = await rpc("query", "v2Translations:resolve", { collectionSlug, contentVersion, canonicalIds: [canonicalId], locale });
  assert.equal(published[0].outcome.translation.revisionId, revisionId);
  assert.equal(published[0].outcome.translation.content, content);
  console.log(JSON.stringify({
    commit: head, deployment: "disposable loopback", platforms, signedFixtureIdentities: 4,
    cancelledTransfers, confirmedEmptyTables, originalSharedRevisionPreserved: true, ownedAssetReads, hostedProviderCalls: 0,
  }, null, 2));
} catch (error) {
  const info = String(error?.stderr ?? "") + "\n" + startupOutput;
  const errorType = info.match(/UnexpectedRead|InvalidAuthConfig|AuthProvider|Cannot find module|No local deployment|ECONNREFUSED|EADDRINUSE|Unable to connect|Error fetching JWKS|Error importing|Unsupported|Validation Error|Schema validation failed|Error deploying|ArgumentValidationError|Could not resolve|environment variable|Function not found|Could not find function/i)?.[0];
  const localReason = String(error?.message ?? "").match(/Local deployment startup timed out|Anonymous local deployment exited|Native replay command failed/)?.[0];
  const message = error?.code === "ERR_ASSERTION" && typeof error.message === "string"
    ? error.message.split("\n")[0] : localReason ?? errorType ?? "Fixture check failed";
  console.error(stage + ": " + message + (localReason && errorType ? " (" + errorType + ")" : ""));
  process.exitCode = 1;
} finally {
  if (daemon?.pid && daemon.exitCode === null) {
    const closed = once(daemon, "close");
    try { process.kill(-daemon.pid, "SIGTERM"); } catch (error) { if (error.code !== "ESRCH") throw error; }
    const stopped = await Promise.race([closed.then(() => true), delay(3_000).then(() => false)]);
    if (!stopped) {
      try { process.kill(-daemon.pid, "SIGKILL"); } catch (error) { if (error.code !== "ESRCH") throw error; }
      await closed;
    }
  }
  originServer.close();
  await rm(scratch, { recursive: true, force: true });
}
