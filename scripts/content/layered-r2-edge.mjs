const edgePath = "/content/layered/";
const accessPath = "/content/layered-access/";
const privateHeaders = { "Cache-Control": "private, no-store, no-transform", "Vary": "Authorization", "X-Content-Type-Options": "nosniff" };
const unavailable = (status = 404) => new Response(null, { status, headers: privateHeaders });
const digestPattern = /^[0-9a-f]{64}$/;

function approvedPair(controlPlane, edgeOrigin, productionEnabled) {
  return controlPlane === "https://festive-cobra-664.eu-west-1.convex.site" &&
      edgeOrigin === "https://content-dev.hadithly.app" ||
    productionEnabled === true &&
      controlPlane === "https://giddy-ox-648.eu-west-1.convex.site" &&
      edgeOrigin === "https://content.hadithly.app";
}

function validObject(object, sha256, byteSize) {
  if (!object || object.key !== `corpus/v3/by-hash/${sha256}.json` || object.size !== byteSize ||
      !object.checksums?.sha256 || object.httpMetadata?.contentEncoding && object.httpMetadata.contentEncoding !== "identity") return false;
  const checksum = Array.from(new Uint8Array(object.checksums.sha256), byte => byte.toString(16).padStart(2, "0")).join("");
  return checksum === sha256;
}

/** No public cache, R2 URL, signing key or transferable download capability. */
export function createLayeredReleaseOrigin({ enabled, controlPlane, edgeOrigin, productionEnabled = false }) {
  const approved = approvedPair(controlPlane, edgeOrigin, productionEnabled);
  return {
    async fetch(request, env) {
      const url = new URL(request.url);
      if (enabled !== true || !approved || url.origin !== edgeOrigin || url.search ||
          !["GET", "HEAD"].includes(request.method) || !url.pathname.startsWith(edgePath)) return unavailable();
      const parts = url.pathname.slice(edgePath.length).split("/");
      const authorization = request.headers.get("Authorization");
      if (parts.length !== 3 || !parts.every(value => digestPattern.test(value)) ||
          !authorization || authorization.length > 8192 || !/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/.test(authorization) ||
          request.headers.has("X-Hadithly-Local-QA")) return unavailable();
      const sha256 = parts[2];
      try {
        const receipt = await fetch(new URL(accessPath + parts.join("/"), controlPlane), {
          headers: { Authorization: authorization, "Cache-Control": "no-store" },
          redirect: "error", signal: AbortSignal.timeout(3000),
        });
        if (receipt.status !== 204 || receipt.headers.get("X-Hadithly-Artifact-SHA256") !== sha256) return unavailable();
        const size = Number(receipt.headers.get("X-Hadithly-Artifact-Bytes"));
        const until = Number(receipt.headers.get("X-Hadithly-Artifact-Until"));
        const type = receipt.headers.get("X-Hadithly-Artifact-Type");
        if (!Number.isSafeInteger(size) || size <= 0 || size > 2 * 1024 * 1024 ||
            !Number.isSafeInteger(until) || until <= Date.now() || !["application/json", "application/octet-stream"].includes(type)) return unavailable();
        const key = `corpus/v3/by-hash/${sha256}.json`;
        const etag = `"${sha256}"`;
        const headers = new Headers({ ...privateHeaders, "Content-Type": type, "Accept-Ranges": "bytes", ETag: etag });
        const notModified = request.headers.get("If-None-Match")?.split(",").some(tag => {
          const value = tag.trim();
          return value === "*" || value === etag || value === `W/${etag}`;
        });
        const range = request.headers.get("Range");
        const ifRange = request.headers.get("If-Range");
        let selected;
        let invalidRange = false;
        if (!notModified && request.method === "GET" && range && (!ifRange || ifRange === etag)) {
          const match = /^bytes=(\d{1,10})-(\d{0,10})$/.exec(range);
          const start = match ? Number(match[1]) : NaN;
          const end = match?.[2] ? Math.min(Number(match[2]), size - 1) : size - 1;
          if (!Number.isSafeInteger(start) || start > end) invalidRange = true;
          else selected = { offset: start, length: end - start + 1 };
        }
        const metadataOnly = request.method === "HEAD" || notModified || invalidRange;
        const object = metadataOnly ? await env.CONTENT.head(key) : await env.CONTENT.get(key, selected ? { range: selected } : undefined);
        // The R2-validated full SHA-256 is required even for a range or 304.
        // Legacy objects lacking checksums are not served by this edge route.
        if (!validObject(object, sha256, size) || until <= Date.now()) {
          await object?.body?.cancel();
          return unavailable();
        }
        if (notModified) return new Response(null, { status: 304, headers });
        if (invalidRange) {
          headers.set("Content-Range", `bytes */${size}`);
          return new Response(null, { status: 416, headers });
        }
        if (request.method === "HEAD") {
          headers.set("Content-Length", String(size));
          return new Response(null, { status: 200, headers });
        }
        if (!object.body || selected && (object.range?.offset !== selected.offset || object.range?.length !== selected.length)) {
          await object.body?.cancel();
          return unavailable();
        }
        headers.set("Content-Length", String(selected?.length ?? size));
        if (selected) headers.set("Content-Range", `bytes ${selected.offset}-${selected.offset + selected.length - 1}/${size}`);
        return new Response(object.body, { status: selected ? 206 : 200, headers, encodeBody: "manual" });
      } catch { return unavailable(); }
    },
  };
}

export default {
  fetch(request, env) {
    return createLayeredReleaseOrigin({
      enabled: env.HADITHLY_LAYERED_EDGE_ENABLED === "true",
      productionEnabled: env.HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED === "true",
      controlPlane: env.CONVEX_SITE_ORIGIN, edgeOrigin: env.EDGE_ORIGIN,
    }).fetch(request, env);
  },
};
