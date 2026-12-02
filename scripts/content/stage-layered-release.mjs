#!/usr/bin/env node
import { createHash } from "node:crypto";
import { readFile, realpath, stat } from "node:fs/promises";
import { createRequire } from "node:module";
import { basename, dirname, join, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

const { values } = parseArgs({ options: {
  backend: { type: "string" },
  manifest: { type: "string" },
  grant: { type: "string" },
  "arabic-release": { type: "string" },
  review: { type: "string" },
} });
const digest = /^[a-f0-9]{64}$/;
const limits = { manifest: 131_072, pack: 2_097_152, index: 131_072, outline: 262_144, review: 8_388_608 };
const sha256 = bytes => createHash("sha256").update(bytes).digest("hex");
class StagingInputError extends Error {}

async function boundedFile(path, limit) {
  const info = await stat(path);
  if (!info.isFile() || info.size <= 0 || info.size > limit) throw new StagingInputError("File outside artifact bounds");
  const bytes = await readFile(path);
  if (bytes.length !== info.size) throw new StagingInputError("File changed during staging");
  return bytes;
}

async function stage() {
  const { backend, manifest: manifestPath, grant, "arabic-release": arabicReleaseId, review } = values;
  if (!backend || !manifestPath || !grant) throw new StagingInputError("Provide --backend, --manifest and --grant");
  const path = resolve(manifestPath);
  const bytes = await boundedFile(path, limits.manifest);
  const manifestSHA256 = sha256(bytes);
  if (basename(path) !== manifestSHA256 + ".json") throw new StagingInputError("Manifest digest does not match filename");
  const manifest = JSON.parse(bytes);
  if (manifest.format !== "hadithly-offline-manifest" || manifest.schemaVersion !== 3 ||
    !["base", "pack"].includes(manifest.kind)) throw new StagingInputError("Expected a schema 3 layer manifest");
  const terms = manifest.license?.terms;
  if (terms?.kind !== "verified" || !["permitsDisplay", "permitsOfflineDistribution", "permitsRedistribution"]
    .every(use => terms[use] === true)) throw new StagingInputError("Verified layer rights are required");
  if (manifest.kind === "pack" ? !arabicReleaseId || !review : arabicReleaseId || review) {
    throw new StagingInputError("Translation staging requires both --arabic-release and --review");
  }

  const project = await realpath(backend);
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
  const require = createRequire(resolve(dirname(fileURLToPath(import.meta.url)), "../../backend/package.json"));
  const { ConvexHttpClient } = require("convex/browser");
  const operator = new ConvexHttpClient(cloud, {
    logger: false,
    fetch: (url, options) => fetch(url, { ...options, redirect: "error", signal: AbortSignal.timeout(180_000) }),
  });
  operator.setAdminAuth(config.adminKey);
  const run = (method, args) => operator.function(method, undefined, args);
  const admin = (method, args) => run("layeredContentAdmin:" + method, args);
  if (!await admin("checkStagingGrant", { manifest, manifestSHA256, grantId: grant })) {
    throw new StagingInputError("The approved grant does not authorize this exact manifest");
  }
  const receipts = new Map();
  function add(value, limit) {
    if (!digest.test(value?.sha256) || !Number.isSafeInteger(value?.byteSize) || value.byteSize < 1 ||
      value.byteSize > limit || receipts.has(value.sha256) && receipts.get(value.sha256).byteSize !== value.byteSize) {
      throw new StagingInputError("Invalid artifact receipt");
    }
    receipts.set(value.sha256, value);
  }
  if (!Array.isArray(manifest.shards) || manifest.shards.length > 256 ||
    manifest.kind === "base" && (!Array.isArray(manifest.outline) || manifest.outline.length > 256)) {
    throw new StagingInputError("Invalid layer shard inventory");
  }
  for (const shard of manifest.shards) {
    add(shard.pack, limits.pack);
    add(shard.index, limits.index);
  }
  if (manifest.kind === "base") for (const shard of manifest.outline) add(shard.object, limits.outline);
  const staged = await admin("reusableObjects", { digests: [...receipts.keys()] });
  const known = new Set(staged.map(object => object.sha256));

  async function upload(body, receipt) {
    const url = new URL(await run("contentReleases:prepareSavedReferenceUpload", {}));
    if (url.origin !== cloud || url.pathname !== "/api/storage/upload" || url.username || url.password) {
      throw new StagingInputError("Upload URL is outside the selected local storage endpoint");
    }
    const response = await fetch(url, {
      method: "POST", body, headers: { "Content-Type": "application/json" },
      redirect: "error", signal: AbortSignal.timeout(30_000),
    });
    if (!response.ok) throw new StagingInputError("Local storage upload failed");
    const { storageId } = await response.json();
    if (typeof storageId !== "string") throw new StagingInputError("Local storage returned an invalid receipt");
    return { ...receipt, storageId };
  }

  let reviewReceipt;
  let reviewUpload;
  if (review) {
    const data = await boundedFile(review, limits.review);
    const receipt = { sha256: sha256(data), byteSize: data.length };
    reviewReceipt = await admin("reusableReview", { manifestSHA256, ...receipt });
    if (!reviewReceipt) reviewUpload = { data, receipt };
  }
  const objects = [];
  for (const receipt of receipts.values()) {
    if (known.has(receipt.sha256)) continue;
    const file = await boundedFile(join(dirname(path), receipt.sha256 + ".json"), receipt.byteSize);
    if (file.length !== receipt.byteSize || sha256(file) !== receipt.sha256) throw new StagingInputError("Object receipt mismatch");
    objects.push(await upload(file, receipt));
  }
  if (reviewUpload) reviewReceipt = await upload(reviewUpload.data, reviewUpload.receipt);
  const releaseId = await admin("stageLayer", { manifest, grantId: grant, objects,
    ...(arabicReleaseId ? { arabicReleaseId, reviewReceipt } : {}) });
  process.stdout.write(JSON.stringify({ releaseId, manifestSHA256, uploadedObjects: objects.length }) + "\n");
}

try {
  await stage();
} catch (error) {
  process.stderr.write((error instanceof StagingInputError
    ? error.message : "Schema 3 local staging failed. Check the local Convex operator log.") + "\n");
  process.exitCode = 1;
}
