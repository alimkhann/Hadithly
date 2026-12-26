import { internal } from "../_generated/api";
import { httpAction } from "../_generated/server";
import { LAYERED_ARTIFACT_PATH, LAYERED_EDGE_ACCESS_PATH, layeredHostedAccountOnly } from "./layeredRelease";
import { layeredR2Available, readLayeredR2 } from "./layeredR2";

export const deliverLayeredArtifact = httpAction(async (ctx, request) => {
  const privateHeaders = { "Cache-Control": "private, no-store", "Vary": "Authorization, X-Hadithly-Local-QA" };
  const denied = () => new Response(null, { status: 404, headers: privateHeaders });
  const path = new URL(request.url).pathname.slice(LAYERED_ARTIFACT_PATH.length);
  const match = /^([0-9a-f]{64})\/([0-9a-f]{64})\/([0-9a-f]{64})$/.exec(path);
  if (!match) return denied();
  const [, arabicManifestSHA256, layerManifestSHA256, sha256] = match;
  const artifact = await ctx.runQuery(internal.layeredContent.authorizeLayeredArtifact, {
    arabicManifestSHA256, layerManifestSHA256, sha256,
    localQaKey: request.headers.get("X-Hadithly-Local-QA") ?? undefined,
  });
  if (!artifact || artifact.authorizedUntil <= Date.now()) return denied();
  const headers = new Headers(privateHeaders);
  const etag = `"${sha256}"`;
  headers.set("ETag", etag);
  headers.set("Accept-Ranges", "bytes");
  headers.set("Content-Type", artifact.binary ? "application/octet-stream" : "application/json");
  const notModified = request.headers.get("If-None-Match") === etag;
  const rangeHeader = request.headers.get("Range");
  const ifRange = request.headers.get("If-Range");
  let selected: { start: number; end: number } | undefined;
  if (!notModified && rangeHeader && (ifRange === null || ifRange === etag)) {
    const range = /^bytes=(\d{1,10})-(\d{0,10})$/.exec(rangeHeader);
    const start = range ? Number(range[1]) : NaN;
    const end = range?.[2] ? Math.min(Number(range[2]), artifact.byteSize - 1) : artifact.byteSize - 1;
    if (!Number.isFinite(start) || start > end) {
      if ("storage" in artifact && !layeredR2Available()) return denied();
      headers.set("Content-Range", `bytes */${artifact.byteSize}`);
      return new Response(null, { status: 416, headers });
    }
    selected = { start, end };
  }
  const fromR2 = "storage" in artifact ? await readLayeredR2(artifact) : null;
  const blob = "storageId" in artifact ? await ctx.storage.get(artifact.storageId) : fromR2 && new Blob([fromR2]);
  if (!blob || blob.size !== artifact.byteSize || artifact.authorizedUntil <= Date.now()) return denied();
  if (notModified) return new Response(null, { status: 304, headers });
  if (selected) {
    const { start, end } = selected;
    headers.set("Content-Range", `bytes ${start}-${end}/${blob.size}`);
    headers.set("Content-Length", String(end - start + 1));
    return new Response(blob.slice(start, end + 1), { status: 206, headers });
  }
  headers.set("Content-Length", String(blob.size));
  return new Response(blob, { status: 200, headers });
});

// A private edge request still uses the current account grant, not a cached or
// transferable capability. This route never reads the underlying object body.
export const authorizeLayeredEdgeArtifact = httpAction(async (ctx, request) => {
  const headers = { "Cache-Control": "private, no-store", "Vary": "Authorization" };
  const denied = () => new Response(null, { status: 404, headers });
  const deployment = process.env.CONVEX_CLOUD_URL;
  const enabledDeployment = deployment === "https://festive-cobra-664.eu-west-1.convex.cloud" ||
    (deployment === "https://giddy-ox-648.eu-west-1.convex.cloud" &&
      process.env.HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED === "true");
  if (process.env.HADITHLY_LAYERED_EDGE_ENABLED !== "true" || !layeredHostedAccountOnly() || !enabledDeployment ||
      process.env.HADITHLY_LAYERED_R2_ENABLED !== "true" || request.headers.has("X-Hadithly-Local-QA")) return denied();
  const url = new URL(request.url);
  const match = /^([0-9a-f]{64})\/([0-9a-f]{64})\/([0-9a-f]{64})$/.exec(
    url.pathname.slice(LAYERED_EDGE_ACCESS_PATH.length));
  if (!match || url.search || !await ctx.auth.getUserIdentity()) return denied();
  const [, arabicManifestSHA256, layerManifestSHA256, sha256] = match;
  const artifact = await ctx.runQuery(internal.layeredContent.authorizeLayeredArtifact, {
    arabicManifestSHA256, layerManifestSHA256, sha256,
  });
  if (!artifact || !("storage" in artifact) || artifact.storage !== "r2" ||
      artifact.sha256 !== sha256 || artifact.authorizedUntil <= Date.now()) return denied();
  return new Response(null, { status: 204, headers: {
    ...headers, "X-Hadithly-Artifact-SHA256": artifact.sha256,
    "X-Hadithly-Artifact-Bytes": String(artifact.byteSize),
    "X-Hadithly-Artifact-Until": String(artifact.authorizedUntil),
    "X-Hadithly-Artifact-Type": artifact.binary ? "application/octet-stream" : "application/json",
  } });
});
