#!/usr/bin/env node
import { createHash } from "node:crypto";
import { execFile, execFileSync } from "node:child_process";
import { readFile, realpath, stat } from "node:fs/promises";
import { createRequire } from "node:module";
import { basename, dirname, isAbsolute, join, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import { promisify } from "node:util";

const { values } = parseArgs({ options: {
  backend: { type: "string" },
  manifest: { type: "string" },
  "search-index": { type: "string" },
  "search-permission": { type: "string" },
  "approve-search-manifest": { type: "string" },
  grant: { type: "string" },
  "arabic-release": { type: "string" },
  review: { type: "string" },
  deployment: { type: "string" },
  "cloud-url": { type: "string" },
  "existing-r2": { type: "boolean" },
  plan: { type: "boolean" },
  "local-r2": { type: "string" },
  "object-dir": { type: "string" },
} });
const digest = /^[a-f0-9]{64}$/;
const limits = { manifest: 131_072, pack: 2_097_152, index: 131_072, outline: 262_144, review: 8_388_608, search: 32 * 1024 * 1024 };
const sha256 = bytes => createHash("sha256").update(bytes).digest("hex");
class StagingInputError extends Error {}

async function boundedFile(path, limit) {
  const info = await stat(path);
  if (!info.isFile() || info.size <= 0 || info.size > limit) throw new StagingInputError("File outside artifact bounds");
  const bytes = await readFile(path);
  if (bytes.length !== info.size) throw new StagingInputError("File changed during staging");
  return bytes;
}

async function localRegistry(project, require) {
  const local = await realpath(join(project, ".convex/local/default"));
  if (!local.startsWith(project + sep)) throw new StagingInputError("Deployment state must remain inside the local project");
  const config = JSON.parse(await boundedFile(join(local, "config.json"), 65_536));
  if (config.deploymentName !== "anonymous-agent" || config.cloudProjectId !== undefined ||
    !Number.isSafeInteger(config.ports?.cloud) || config.ports.cloud < 1 || config.ports.cloud > 65535 ||
    typeof config.adminKey !== "string" || config.adminKey.length === 0) {
    throw new StagingInputError("Expected an anonymous, project-local Convex backend");
  }
  const cloud = "http://127.0.0.1:" + config.ports.cloud;
  const settings = (await boundedFile(join(project, ".env.local"), 65_536)).toString().split(/\r?\n/);
  if (!settings.includes("CONVEX_URL=" + cloud) || !settings.includes("CONVEX_DEPLOYMENT=anonymous:anonymous-agent")) {
    throw new StagingInputError("Local project URL does not match anonymous deployment state");
  }
  const { ConvexHttpClient } = require("convex/browser");
  const operator = new ConvexHttpClient(cloud, {
    logger: false,
    fetch: (url, options) => fetch(url, { ...options, redirect: "error", signal: AbortSignal.timeout(180_000) }),
  });
  operator.setAdminAuth(config.adminKey);
  return { cloud, run: (method, args) => operator.function(method, undefined, args), putObject: null };
}

async function hostedRegistry(project, require, deployment, cloud, existingR2, operatorAction, allowUpload = true) {
  const hostname = /^(https:\/\/([a-z0-9-]+)(?:\.[a-z0-9-]+)?\.convex\.cloud)$/.exec(cloud);
  if (!hostname || hostname[2] !== deployment) {
    throw new StagingInputError("Cloud Development or pre-release Production requires an exact deployment name and URL");
  }
  const {
    HADITHLY_LAYERED_R2_ACCOUNT: account, HADITHLY_LAYERED_R2_BUCKET: bucket,
    HADITHLY_LAYERED_R2_UPLOAD_ACCESS_KEY_ID: accessKeyId, HADITHLY_LAYERED_R2_UPLOAD_SECRET_ACCESS_KEY: secretAccessKey,
    HADITHLY_LAYERED_R2_UPLOAD_SESSION_TOKEN: sessionToken,
  } = process.env;
  if (allowUpload && !existingR2 && (!account || !/^[a-f0-9]{32}$/.test(account) || !bucket ||
    !/^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$/.test(bucket) || !accessKeyId || !secretAccessKey)) {
    throw new StagingInputError("Configure the intended private R2 bucket and a scoped upload credential");
  }
  const cliPath = join(dirname(require.resolve("convex/package.json")), "bin/main.js");
  const execute = promisify(execFile);
  const env = Object.fromEntries(Object.entries(process.env).filter(([name]) =>
    !name.startsWith("CONVEX_") && !name.startsWith("HADITHLY_LAYERED_R2_")));
  const convex = async (...args) => {
    const result = await execute(process.execPath, [cliPath, ...args, "--deployment", deployment], {
      cwd: project, env, timeout: 240_000, maxBuffer: 4 * 1024 * 1024,
    });
    return JSON.parse(result.stdout.trim() || "null");
  };
  const spec = await convex("function-spec");
  if (spec?.url !== cloud || !spec.functions?.some(func => func.identifier === operatorAction)) {
    throw new StagingInputError("Hosted registry does not match the selected deployment and schema 3 operator API");
  }
  // A valid manifest and its receipts can exceed Linux's limit for a single argument.
  const cliFromStandardInput = `
    const { readFileSync } = require("node:fs");
    const [main, functionName, target] = process.argv.slice(1);
    process.argv = [process.execPath, main, "run", functionName, readFileSync(0, "utf8"), "--deployment", target];
    require(main);
  `;
  const registry = {
    cloud,
    run: (fn, args) => {
      const reply = execFileSync(process.execPath, ["-e", cliFromStandardInput, cliPath, fn, deployment], {
        cwd: project, env, input: JSON.stringify(args), timeout: 240_000, maxBuffer: 4 * 1024 * 1024,
        encoding: "utf8", stdio: ["pipe", "pipe", "pipe"],
      });
      return JSON.parse(reply.trim() || "null");
    },
  };
  if (!allowUpload) return registry;
  if (existingR2) {
    return { ...registry, putObject: (_body, receipt) => ({ object: { ...receipt, storage: "r2" }, created: false }) };
  }
  const { AwsClient } = require("aws4fetch");
  const client = new AwsClient({ accessKeyId, secretAccessKey, sessionToken, service: "s3", region: "auto", retries: 0 });
  const origin = `https://${account}.r2.cloudflarestorage.com/${bucket}/corpus/v3/by-hash/`;
  return {
    ...registry,
    putObject: async (body, receipt, previouslyRegistered, contentType = "application/json") => {
      const url = origin + receipt.sha256 + ".json";
      const object = { ...receipt, storage: "r2" };
      if (previouslyRegistered) {
        const head = await client.fetch(url, {
          method: "HEAD", redirect: "error", signal: AbortSignal.timeout(10_000),
        });
        if (head.status === 200) {
          if (head.headers.get("Content-Length") !== String(receipt.byteSize)) {
            throw new StagingInputError("Private R2 object size differs from its receipt");
          }
          return { object, created: false };
        }
        // A scoped upload credential can allow PUT without allowing HEAD.
        if (head.status !== 404 && head.status !== 403) throw new StagingInputError("Private R2 object check failed");
      }
      const response = await client.fetch(url, {
        method: "PUT", body, redirect: "error", signal: AbortSignal.timeout(30_000),
        headers: { "If-None-Match": "*", "Content-Type": contentType },
        aws: { allHeaders: true },
      });
      await response.body?.cancel();
      if (!response.ok && response.status !== 412) throw new StagingInputError("Private R2 upload failed");
      return { object, created: response.ok };
    },
  };
}

async function upload(cloud, run, body, receipt, contentType = "application/json") {
  const url = new URL(await run("contentReleases:prepareSavedReferenceUpload", {}));
  if (url.origin !== cloud || url.pathname !== "/api/storage/upload" || url.username || url.password) {
    throw new StagingInputError("Upload URL is outside the selected Convex storage endpoint");
  }
  const response = await fetch(url, {
    method: "POST", body, headers: { "Content-Type": contentType },
    redirect: "error", signal: AbortSignal.timeout(30_000),
  });
  if (!response.ok) throw new StagingInputError("Convex storage upload failed");
  const { storageId } = await response.json();
  if (typeof storageId !== "string") throw new StagingInputError("Convex storage returned an invalid receipt");
  return { ...receipt, storageId };
}

function requireTarget(deployment, cloudURL, existingR2) {
  if (!!deployment !== !!cloudURL || existingR2 && !deployment) {
    throw new StagingInputError("Provide both --deployment and --cloud-url for hosted staging");
  }
}

async function readSearchIndex(directory) {
  const source = resolve(directory);
  const receipt = JSON.parse(await boundedFile(join(source, "receipt.json"), limits.index));
  const bytes = await boundedFile(join(source, "search.sqlite"), limits.search);
  if (receipt.searchSchemaVersion !== 1 || typeof receipt.manifestSHA256 !== "string" || !digest.test(receipt.manifestSHA256) ||
    receipt.byteSize !== bytes.length || sha256(bytes) !== receipt.indexSHA256 ||
    !bytes.subarray(0, 16).equals(Buffer.from("SQLite format 3\x00"))) {
    throw new StagingInputError("Search index does not match its exact edition receipt");
  }
  const chunks = [];
  const contents = new Map();
  for (let start = 0; start < bytes.length; start += limits.pack) {
    const block = bytes.subarray(start, start + limits.pack);
    const sha256Hex = sha256(block);
    chunks.push({ sha256: sha256Hex, byteSize: block.length });
    contents.set(sha256Hex, block);
  }
  const index = { searchSchemaVersion: 1, manifestSHA256: receipt.manifestSHA256,
    indexSHA256: receipt.indexSHA256, byteSize: bytes.length, chunks };
  return { index, contents };
}

async function verifySearchSource(manifest, index) {
  const verify = fileURLToPath(new URL("./verify_layered_search.py", import.meta.url));
  const expected = JSON.stringify({ manifestSHA256: index.manifestSHA256,
    indexSHA256: index.indexSHA256, byteSize: index.byteSize });
  await promisify(execFile)("python3", ["-B", verify, resolve(manifest), expected], { timeout: 180_000 });
}

async function stageSearch() {
  const { backend, "search-index": directory, "search-permission": permissionRef,
    "approve-search-manifest": approvalSource, deployment,
    "cloud-url": cloudURL, "existing-r2": existingR2 } = values;
  if (!backend || !directory || !!approvalSource !== !!permissionRef ||
    values.manifest || values.grant || values["arabic-release"] || values.review) {
    throw new StagingInputError("Provide --backend and --search-index. Approval also requires --approve-search-manifest and --search-permission.");
  }
  requireTarget(deployment, cloudURL, existingR2);
  const { index, contents } = await readSearchIndex(directory);
  const project = await realpath(backend);
  const require = createRequire(resolve(dirname(fileURLToPath(import.meta.url)), "../../backend/package.json"));
  const { cloud, run, putObject } = deployment
    ? await hostedRegistry(project, require, deployment, cloudURL, existingR2,
      "layeredSearchAdmin.js:stageIndex", !approvalSource)
    : await localRegistry(project, require);
  if (approvalSource) {
    if (existingR2) throw new StagingInputError("Search approval verifies local source bytes");
    const evidence = new URL(permissionRef);
    if (evidence.protocol !== "https:" || evidence.username || evidence.password || evidence.search ||
      permissionRef.length > 1024 || permissionRef !== permissionRef.trim()) {
      throw new StagingInputError("Search approval requires an HTTPS permission reference");
    }
    await verifySearchSource(approvalSource, index);
    await run("layeredContent:approveLayeredSearch", { index, permissionRef });
    process.stdout.write(JSON.stringify({ approved: true, manifestSHA256: index.manifestSHA256,
      indexSHA256: index.indexSHA256 }) + "\n");
    return;
  }
  await run("layeredContent:checkLayeredSearchApproval", { index });
  const existing = await run("layeredContentAdmin:reusableObjects", { digests: [...contents.keys()] });
  const known = new Map(existing.map(object => [object.sha256, object]));
  const objects = [];
  let uploadedObjects = 0;
  for (const [sha256Hex, block] of contents) {
    const reusable = known.get(sha256Hex);
    if (reusable && (!putObject || existingR2 || reusable.storage !== "r2")) continue;
    const chunk = { sha256: sha256Hex, byteSize: block.length };
    if (putObject) {
      const { object, created } = await putObject(block, chunk, reusable !== undefined, "application/octet-stream");
      objects.push(object);
      if (created) uploadedObjects += 1;
    } else {
      objects.push(await upload(cloud, run, block, chunk, "application/octet-stream"));
      uploadedObjects += 1;
    }
  }
  await run("layeredSearchAdmin:stageIndex", { index, objects });
  process.stdout.write(JSON.stringify({ manifestSHA256: index.manifestSHA256,
    indexSHA256: index.indexSHA256, uploadedObjects, chunks: index.chunks.length }) + "\n");
}

async function readLayerManifest(path) {
  const bytes = await boundedFile(path, limits.manifest);
  const manifestSHA256 = sha256(bytes);
  if (basename(path) !== manifestSHA256 + ".json") throw new StagingInputError("Manifest digest does not match filename");
  const manifest = JSON.parse(bytes);
  if (manifest.format !== "hadithly-offline-manifest" || manifest.schemaVersion !== 3 ||
    !["base", "pack"].includes(manifest.kind)) throw new StagingInputError("Expected a schema 3 layer manifest");
  return { manifest, manifestSHA256 };
}

function layerObjects(manifest) {
  const receipts = new Map();
  function add(value, limit) {
    if (typeof value?.sha256 !== "string" || !digest.test(value.sha256) ||
      !Number.isSafeInteger(value.byteSize) || value.byteSize < 1 ||
      value.byteSize > limit || receipts.has(value.sha256) && receipts.get(value.sha256).byteSize !== value.byteSize) {
      throw new StagingInputError("Invalid artifact receipt");
    }
    receipts.set(value.sha256, value);
  }
  const boundedInventory = rows => Array.isArray(rows) && rows.length >= 1 && rows.length <= 256;
  const outline = manifest.kind === "base" ? manifest.outline : manifest.translatedOutline;
  if (!boundedInventory(manifest.shards) ||
    (manifest.kind === "base" || outline !== undefined) && !boundedInventory(outline)) {
    throw new StagingInputError("Invalid layer shard inventory");
  }
  for (const shard of manifest.shards) {
    add(shard?.pack, limits.pack);
    add(shard?.index, limits.index);
  }
  for (const shard of outline ?? []) add(shard?.object, limits.outline);
  return receipts;
}

function readLocalObject(directory, receipt) {
  return boundedFile(join(directory, receipt.sha256 + ".json"), receipt.byteSize);
}

async function verifyLocalObject(directory, receipt) {
  const bytes = await readLocalObject(directory, receipt);
  if (bytes.length !== receipt.byteSize || sha256(bytes) !== receipt.sha256) {
    throw new StagingInputError("Object receipt mismatch");
  }
  return bytes;
}

async function migrateLocalR2(storage, directory, objects, search) {
  process.umask(0o077);
  const { privateLocalR2Directory } = await import("./local-layered-r2.mjs");
  const r2Persist = await privateLocalR2Directory(storage, { create: true }).catch(error => {
    if (error instanceof TypeError) throw new StagingInputError(error.message);
    throw error;
  });
  const { migrateLayeredObjects } = await import("./migrate-layered-r2.mjs");
  const { Miniflare } = createRequire(import.meta.url)("miniflare");
  const local = new Miniflare({
    cf: false, host: "127.0.0.1", r2Persist, r2Buckets: ["CONTENT"],
    modules: true, script: "export default { fetch() { return new Response(null, { status: 404 }); } }",
  });
  try {
    return await migrateLayeredObjects({
      objects: [...objects.values(), ...(search?.index.chunks ?? [])], bucket: await local.getR2Bucket("CONTENT"),
      read: receipt => search?.contents.get(receipt.sha256) ?? readLocalObject(directory, receipt),
    });
  } finally {
    await local.dispose();
  }
}

async function localR2() {
  const storage = values["local-r2"];
  const mode = storage === undefined ? "plan" : "local-r2";
  const allowed = [mode, "manifest", "object-dir"];
  if (mode === "local-r2" && !values["object-dir"]) allowed.push("search-index");
  if (!values.manifest || Object.keys(values).some(key => !allowed.includes(key))) {
    throw new StagingInputError(mode === "plan"
      ? "Use --plan with --manifest and optional --object-dir; planning never selects a deployment."
      : "Use --local-r2 with only --manifest and optional --object-dir or --search-index.");
  }
  if (storage !== undefined && !isAbsolute(storage)) {
    throw new StagingInputError("--local-r2 requires an absolute path.");
  }
  const path = resolve(values.manifest);
  const directory = values["object-dir"] ? resolve(values["object-dir"]) : dirname(path);
  const { manifest, manifestSHA256 } = await readLayerManifest(path);
  const objects = layerObjects(manifest);
  let bytes = 0;
  for (const receipt of objects.values()) {
    await verifyLocalObject(directory, receipt);
    bytes += receipt.byteSize;
  }
  const search = values["search-index"] === undefined ? null : await readSearchIndex(values["search-index"]);
  if (search) {
    if (search.index.manifestSHA256 !== manifestSHA256) throw new StagingInputError("Search edition mismatch");
    await verifySearchSource(path, search.index);
  }
  const result = storage === undefined ? {
    mode: "local-read-only", objectCount: objects.size, bytes,
    upperBoundNewR2Objects: objects.size, upperBoundNewR2ObjectBytes: bytes,
  } : { mode, ...await migrateLocalR2(resolve(storage), directory, objects, search) };
  process.stdout.write(JSON.stringify({
    ...result, manifestSHA256, kind: manifest.kind,
    includesSearchIndex: Boolean(search), includesPrivateReviewReceipt: false,
    hostedInventoryVerified: false, distributionPermissionVerified: false,
  }) + "\n");
}

async function stage() {
  const {
    backend, manifest: manifestPath, grant, "arabic-release": arabicReleaseId, review, deployment,
    "cloud-url": cloudURL, "existing-r2": existingR2,
  } = values;
  if (!backend || !manifestPath || !grant) throw new StagingInputError("Provide --backend, --manifest and --grant");
  const path = resolve(manifestPath);
  const { manifest, manifestSHA256 } = await readLayerManifest(path);
  const receipts = layerObjects(manifest);
  if (manifest.translatedOutline !== undefined &&
    (deployment || manifest.kind !== "pack" || manifest.locale !== "en" ||
      !Array.isArray(manifest.translatedOutline) || manifest.translatedOutline.length < 1 ||
      manifest.translatedOutline.length > 256)) {
    throw new StagingInputError("Translated outline staging is limited to an exact local English pack");
  }
  const terms = manifest.license?.terms;
  if (terms?.kind !== "verified" || !["permitsDisplay", "permitsOfflineDistribution", "permitsRedistribution"]
    .every(use => terms[use] === true)) throw new StagingInputError("Verified layer rights are required");
  if (manifest.kind === "pack" ? !arabicReleaseId || !review : arabicReleaseId || review) {
    throw new StagingInputError("Translation staging requires both --arabic-release and --review");
  }

  const project = await realpath(backend);
  const require = createRequire(resolve(dirname(fileURLToPath(import.meta.url)), "../../backend/package.json"));
  requireTarget(deployment, cloudURL, existingR2);
  const { cloud, run, putObject } = deployment
    ? await hostedRegistry(project, require, deployment, cloudURL, existingR2, "layeredContentAdmin.js:stageLayer")
    : await localRegistry(project, require);
  const admin = (method, args) => run("layeredContentAdmin:" + method, args);
  if (!await admin("checkStagingGrant", { manifest, manifestSHA256, grantId: grant })) {
    throw new StagingInputError("The approved grant does not authorize this exact manifest");
  }
  const staged = await admin("reusableObjects", { digests: [...receipts.keys()] });
  const known = new Map(staged.map(object => [object.sha256, object]));

  let reviewReceipt;
  let reviewUpload;
  if (review) {
    const data = await boundedFile(review, limits.review);
    const receipt = { sha256: sha256(data), byteSize: data.length };
    reviewReceipt = await admin("reusableReview", { manifestSHA256, ...receipt });
    if (!reviewReceipt) reviewUpload = { data, receipt };
  }
  const objects = [];
  let uploadedObjects = 0;
  for (const receipt of receipts.values()) {
    const existing = known.get(receipt.sha256);
    // R2 registry rows can outlive an object. A create-only PUT repairs a missing key on retry.
    if (existing && (!putObject || existingR2 || existing.storage !== "r2")) continue;
    const file = await verifyLocalObject(dirname(path), receipt);
    if (putObject) {
      const { object, created } = await putObject(file, receipt, existing !== undefined);
      objects.push(object);
      if (created) uploadedObjects += 1;
    } else {
      objects.push(await upload(cloud, run, file, receipt));
      uploadedObjects += 1;
    }
  }
  if (reviewUpload) reviewReceipt = await upload(cloud, run, reviewUpload.data, reviewUpload.receipt);
  const releaseId = await admin("stageLayer", { manifest, grantId: grant, objects,
    ...(arabicReleaseId ? { arabicReleaseId, reviewReceipt } : {}) });
  process.stdout.write(JSON.stringify({
    releaseId, manifestSHA256, uploadedObjects,
    ...(existingR2 ? { existingR2Objects: objects.length } : {}),
  }) + "\n");
}

try {
  if (values.plan || values["local-r2"] !== undefined) await localR2();
  else if (values["object-dir"]) throw new StagingInputError("--object-dir requires --plan or --local-r2.");
  else if (values["search-index"] || values["search-permission"] || values["approve-search-manifest"]) await stageSearch();
  else await stage();
} catch (error) {
  const fallback = values["local-r2"] !== undefined
    ? "Local R2 migration failed. Check Miniflare, private storage and the sealed artifacts."
    : values.plan
      ? "Local R2 plan failed. Check that the sealed manifest and all matching objects are readable."
      : "Schema 3 staging failed. Check the selected Convex operator log.";
  process.stderr.write((error instanceof StagingInputError ? error.message : fallback) + "\n");
  process.exitCode = 1;
}
