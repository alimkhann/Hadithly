import { internal } from "../_generated/api";
import { httpAction } from "../_generated/server";
import { LAYERED_ARTIFACT_PATH } from "./layeredRelease";
import { readLayeredR2 } from "./layeredR2";

export const deliverLayeredArtifact = httpAction(async (ctx, request) => {
  const headers = new Headers({ "Cache-Control": "private, no-store", "Vary": "Authorization" });
  const denied = () => new Response(null, { status: 404, headers });
  const path = new URL(request.url).pathname.slice(LAYERED_ARTIFACT_PATH.length);
  const match = /^([0-9a-f]{64})\/([0-9a-f]{64})\/([0-9a-f]{64})$/.exec(path);
  if (!match) return denied();
  const [, arabicManifestSHA256, layerManifestSHA256, sha256] = match;
  const artifact = await ctx.runQuery(internal.layeredContent.authorizeLayeredArtifact, {
    arabicManifestSHA256, layerManifestSHA256, sha256,
  });
  if (!artifact || artifact.authorizedUntil <= Date.now()) return denied();
  const fromR2 = "storage" in artifact ? await readLayeredR2(artifact) : null;
  const blob = "storageId" in artifact ? await ctx.storage.get(artifact.storageId) : fromR2 && new Blob([fromR2]);
  if (!blob || blob.size !== artifact.byteSize || artifact.authorizedUntil <= Date.now()) return denied();
  const etag = `"${sha256}"`;
  headers.set("ETag", etag);
  headers.set("Accept-Ranges", "bytes");
  headers.set("Content-Type", artifact.binary ? "application/octet-stream" : "application/json");
  if (request.headers.get("If-None-Match") === etag) return new Response(null, { status: 304, headers });
  const rangeHeader = request.headers.get("Range");
  if (rangeHeader && (!request.headers.has("If-Range") || request.headers.get("If-Range") === etag)) {
    const range = /^bytes=(\d{1,10})-(\d{0,10})$/.exec(rangeHeader);
    const start = range ? Number(range[1]) : NaN;
    const end = range?.[2] ? Math.min(Number(range[2]), blob.size - 1) : blob.size - 1;
    if (!Number.isFinite(start) || start > end) {
      headers.set("Content-Range", `bytes */${blob.size}`);
      return new Response(null, { status: 416, headers });
    }
    headers.set("Content-Range", `bytes ${start}-${end}/${blob.size}`);
    headers.set("Content-Length", String(end - start + 1));
    return new Response(blob.slice(start, end + 1), { status: 206, headers });
  }
  headers.set("Content-Length", String(blob.size));
  return new Response(blob, { status: 200, headers });
});
