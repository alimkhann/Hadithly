import { internal } from "../_generated/api";
import { httpAction } from "../_generated/server";
import { isLocalContentBackend } from "./developmentContent";
import { LAYERED_ARTIFACT_PATH } from "./layeredRelease";
import { layeredR2Available, readLayeredR2 } from "./layeredR2";

export const LAYERED_ACCESS_PATH = "/content/layered-access/";
const privateHeaders = { "Cache-Control": "private, no-store", "Vary": "Authorization, X-Hadithly-Local-QA" };
const denied = () => new Response(null, { status: 404, headers: privateHeaders });

function artifactAddress(url: URL, prefix: string) {
  const match = /^([0-9a-f]{64})\/([0-9a-f]{64})\/([0-9a-f]{64})$/.exec(url.pathname.slice(prefix.length));
  if (!match) return null;
  const [, arabicManifestSHA256, layerManifestSHA256, sha256] = match;
  return { arabicManifestSHA256, layerManifestSHA256, sha256 };
}

export const authorizeLayeredDelivery = httpAction(async (ctx, request) => {
  const url = new URL(request.url);
  const address = artifactAddress(url, LAYERED_ACCESS_PATH);
  if (!address || url.search || request.headers.has("X-Hadithly-Local-QA") ||
    address.arabicManifestSHA256 !== process.env.HADITHLY_LAYERED_EDGE_ARABIC_SHA256 ||
    !(await ctx.auth.getUserIdentity())?.subject) return denied();
  const artifact = await ctx.runQuery(internal.layeredContent.authorizeLayeredArtifact, { ...address, requireAccount: true });
  if (!artifact || artifact.authorizedUntil <= Date.now()) return denied();
  if (!isLocalContentBackend(process.env.CONVEX_CLOUD_URL) &&
    (!("storage" in artifact) || process.env.HADITHLY_LAYERED_R2_ENABLED !== "true")) return denied();
  const { sha256, byteSize, authorizedUntil, binary } = artifact;
  return Response.json({ sha256, byteSize, authorizedUntil, binary: binary === true }, { headers: privateHeaders });
});

export const deliverLayeredArtifact = httpAction(async (ctx, request) => {
  const address = artifactAddress(new URL(request.url), LAYERED_ARTIFACT_PATH);
  if (!address) return denied();
  const { sha256 } = address;
  const artifact = await ctx.runQuery(internal.layeredContent.authorizeLayeredArtifact, {
    ...address,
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
