const artifactPath = /^\/content\/layered\/([a-f0-9]{64})\/([a-f0-9]{64})\/([a-f0-9]{64})$/;
const privateHeaders = {
  "Cache-Control": "private, no-store, no-transform",
  "Vary": "Authorization",
  "X-Content-Type-Options": "nosniff",
};

function denied() {
  return new Response(null, { status: 404, headers: privateHeaders });
}

async function boundedRead(body, limit) {
  const reader = body.getReader();
  const bytes = new Uint8Array(limit);
  let offset = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) return bytes.subarray(0, offset);
      if (value.byteLength > limit - offset) {
        await reader.cancel();
        return null;
      }
      bytes.set(value, offset);
      offset += value.byteLength;
    }
  } finally {
    reader.releaseLock();
  }
}

async function authorize(controlPlane, path, sha256, authorization) {
  const endpoint = new URL("/content/layered-access/" + path, controlPlane);
  const response = await fetch(endpoint, {
    method: "POST", headers: { Authorization: authorization },
    redirect: "manual", signal: AbortSignal.timeout(3000),
  });
  if (response.status !== 200 || response.redirected || !response.body) {
    await response.body?.cancel();
    return null;
  }
  const body = await boundedRead(response.body, 1024);
  if (!body) return null;
  const receipt = JSON.parse(new TextDecoder().decode(body));
  if (receipt?.sha256 !== sha256 || typeof receipt.binary !== "boolean" ||
    !Number.isSafeInteger(receipt.byteSize) || receipt.byteSize < 1 || receipt.byteSize > 2_097_152 ||
    !Number.isSafeInteger(receipt.authorizedUntil) || receipt.authorizedUntil <= Date.now()) return null;
  return receipt;
}

function requestedRange(value, size) {
  const match = /^bytes=(\d{1,10})-(\d{0,10})$/.exec(value);
  if (!match) return null;
  const start = Number(match[1]);
  const end = match[2] ? Math.min(Number(match[2]), size - 1) : size - 1;
  return start <= end ? { start, end } : null;
}

async function verifiedBytes(source, { byteSize, sha256 }) {
  if (!source?.body || source.size !== byteSize) {
    await source?.body?.cancel();
    return null;
  }
  const bytes = await boundedRead(source.body, byteSize);
  if (bytes?.byteLength !== byteSize) return null;
  const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
  const digest = Array.from(hash, value => value.toString(16).padStart(2, "0")).join("");
  return digest === sha256 ? bytes : null;
}

async function readArtifact(url, receipt, bucket, cache, context) {
  const key = new Request(new URL("/.hadithly-layered/" + receipt.sha256, url.origin));
  const hit = await cache?.match(key);
  if (hit) {
    return verifiedBytes({ size: Number(hit.headers.get("Content-Length")), body: hit.body }, receipt);
  }
  if (receipt.authorizedUntil <= Date.now()) return null;
  const stored = await bucket.get("corpus/v3/by-hash/" + receipt.sha256 + ".json");
  const bytes = await verifiedBytes(stored, receipt);
  const ttl = Math.min(60, Math.floor((receipt.authorizedUntil - Date.now()) / 1000));
  if (bytes && cache && ttl > 0) {
    const entry = new Response(bytes, { headers: {
      "Content-Length": String(bytes.byteLength), "Cache-Control": "max-age=" + ttl,
    } });
    context.waitUntil(cache.put(key, entry));
  }
  return bytes;
}

export function createLayeredOrigin({ controlPlane, arabicManifestSHA256 }, cache) {
  const site = new URL(controlPlane);
  const local = site.protocol === "http:" && site.hostname === "127.0.0.1" && Number(site.port) >= 1024;
  const hosted = site.protocol === "https:" && !site.port && /^[a-z0-9-]+(?:\.[a-z0-9-]+)?\.convex\.site$/.test(site.hostname);
  if (site.origin !== controlPlane || !(local || hosted) || !/^[a-f0-9]{64}$/.test(arabicManifestSHA256)) {
    throw new Error("Invalid layered origin configuration");
  }
  return {
    async fetch(request, env, context) {
      const url = new URL(request.url);
      const match = artifactPath.exec(url.pathname);
      const authorization = request.headers.get("Authorization");
      if (request.method !== "GET" && request.method !== "HEAD" ||
        url.protocol !== "https:" && !(local && url.protocol === "http:" && url.hostname === "127.0.0.1") ||
        url.href !== url.origin + url.pathname || !match || match[1] !== arabicManifestSHA256 ||
        !authorization || authorization.length > 8192 || !/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/.test(authorization)) {
        return denied();
      }
      try {
        const [, arabic, layer, sha256] = match;
        const receipt = await authorize(site, [arabic, layer, sha256].join("/"), sha256, authorization);
        if (!receipt) return denied();
        const etag = '"' + sha256 + '"';
        const headers = new Headers({
          ...privateHeaders, ETag: etag, "Accept-Ranges": "bytes",
          "Content-Type": receipt.binary ? "application/octet-stream" : "application/json",
        });
        const notModified = request.headers.get("If-None-Match") === etag;
        const range = request.headers.get("Range");
        const ifRange = request.headers.get("If-Range");
        let selected;
        if (!notModified && range && (ifRange === null || ifRange === etag)) {
          selected = requestedRange(range, receipt.byteSize);
          if (!selected) {
            headers.set("Content-Range", "bytes */" + receipt.byteSize);
            return new Response(null, { status: 416, headers });
          }
        }
        const bytes = await readArtifact(url, receipt, env.CONTENT, cache, context);
        if (!bytes || receipt.authorizedUntil <= Date.now()) return denied();
        if (notModified) return new Response(null, { status: 304, headers });
        if (selected) headers.set("Content-Range", `bytes ${selected.start}-${selected.end}/${receipt.byteSize}`);
        const body = selected ? bytes.subarray(selected.start, selected.end + 1) : bytes;
        headers.set("Content-Length", String(body.byteLength));
        return new Response(request.method === "HEAD" ? null : body, {
          status: selected ? 206 : 200, headers, encodeBody: "manual",
        });
      } catch {
        return denied();
      }
    },
  };
}

export function withLayeredDelivery(existing, config) {
  const privateCache = () => caches.open("hadithly-layered-private");
  const layered = createLayeredOrigin(config, {
    match: async key => (await privateCache()).match(key),
    put: async (key, entry) => (await privateCache()).put(key, entry),
  });
  return {
    fetch(request, env, context) {
      const path = new URL(request.url).pathname;
      if (path.startsWith("/.hadithly-layered/")) return denied();
      return path.startsWith("/content/layered/") ? layered.fetch(request, env, context) : existing.fetch(request, env, context);
    },
  };
}
