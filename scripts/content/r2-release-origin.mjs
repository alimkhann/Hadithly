function unavailable() {
  return new Response(null, { status: 404, headers: { "Cache-Control": "no-store" } });
}

function requestedRange(value, length) {
  const match = /^bytes=(\d+)-(\d*)$/.exec(value);
  if (!match) return null;
  const offset = Number(match[1]);
  const end = match[2] ? Math.min(Number(match[2]), length - 1) : length - 1;
  if (!Number.isSafeInteger(offset) || !Number.isSafeInteger(end) || offset > end) return null;
  return { offset, length: end - offset + 1 };
}

function matchesEtag(value, etag) {
  return value?.split(",").some(tag => {
    const normalized = tag.trim();
    return normalized === "*" || normalized === etag || normalized === `W/${etag}`;
  });
}

function objectHeaders(object) {
  const headers = new Headers({
    "Content-Type": "application/json",
    "Content-Length": String(object.wireBytes),
    "Cache-Control": "no-store, no-transform",
    "X-Content-Type-Options": "nosniff",
    ETag: `"${object.decodedSHA256}"`,
  });
  if (object.gzip) headers.set("Content-Encoding", "gzip");
  else headers.set("Accept-Ranges", "bytes");
  return headers;
}

function fullResponse(body, headers) {
  // R2 stores the exact wire representation. Cloudflare must avoid recompression.
  return new Response(body, { headers, encodeBody: "manual" });
}

async function readObject(request, url, object, bucket, cache, context, expiresAt) {
  const headers = objectHeaders(object);
  const etag = headers.get("ETag");
  const range = request.headers.get("Range");
  const ifRange = request.headers.get("If-Range");
  const conditional = matchesEtag(request.headers.get("If-None-Match"), etag);
  if (conditional || request.method === "HEAD") {
    const stored = await bucket.head(object.r2Key);
    if (stored?.size !== object.wireBytes) return unavailable();
    if (conditional) {
      headers.delete("Content-Length");
      return new Response(null, { status: 304, headers });
    }
    return fullResponse(null, headers);
  }

  if (!object.gzip && range && (!ifRange || ifRange === etag)) {
    const selected = requestedRange(range, object.wireBytes);
    if (!selected) {
      headers.delete("Content-Length");
      headers.set("Content-Range", `bytes */${object.wireBytes}`);
      return new Response(null, { status: 416, headers });
    }
    const stored = await bucket.get(object.r2Key, { range: selected });
    if (stored?.size !== object.wireBytes || !stored.body) return unavailable();
    headers.set("Content-Length", String(selected.length));
    headers.set("Content-Range", `bytes ${selected.offset}-${selected.offset + selected.length - 1}/${object.wireBytes}`);
    return new Response(stored.body, { status: 206, headers, encodeBody: "manual" });
  }

  // Cache small encoded objects behind the live allowlist. Stream the full pack
  // straight from R2, without cloning or accumulating its body in Worker memory.
  const cacheKey = new Request(`${url.origin}/${object.r2Key}?wire=1`);
  if (object.gzip && cache) {
    const hit = await cache.match(cacheKey);
    if (hit?.headers.get("Content-Length") === String(object.wireBytes)) {
      headers.set("X-Hadithly-Cache", "HIT");
      return fullResponse(hit.body, headers);
    }
  }
  const stored = await bucket.get(object.r2Key);
  if (stored?.size !== object.wireBytes || !stored.body) return unavailable();
  if (object.gzip && cache) {
    const ttl = Math.min(60, Math.floor((expiresAt - Date.now()) / 1000));
    if (ttl > 0) {
      const [client, edge] = stored.body.tee();
      context.waitUntil(cache.put(cacheKey, new Response(edge, {
        headers: { "Content-Length": String(object.wireBytes), "Cache-Control": `public, max-age=${ttl}` },
      })));
      headers.set("X-Hadithly-Cache", "MISS");
      return fullResponse(client, headers);
    }
  }
  headers.set("X-Hadithly-Cache", "BYPASS");
  return fullResponse(stored.body, headers);
}

function releaseOrigin({ objects, expiresAt }, cache, authorize) {
  const keys = Object.keys(objects);
  const valid = Number.isSafeInteger(expiresAt) && keys.every(key => {
    const object = objects[key];
    return /^(index|chunk|pack)-[0-9a-f]{64}\.json$/.test(key)
      && key.endsWith(`-${object.decodedSHA256}.json`)
      && typeof object.r2Key === "string" && object.r2Key.endsWith(`/${key}`)
      && Number.isSafeInteger(object.wireBytes) && object.wireBytes > 0
      && object.gzip === !key.startsWith("pack-")
      && object.wireBytes <= (object.gzip ? 2_097_152 : 96_000_000);
  });

  return {
    async fetch(request, env, context) {
      const url = new URL(request.url);
      const enabled = valid && keys.length > 0 && Date.now() < expiresAt;
      if (url.pathname === "/health" && request.method === "GET" && !url.search) {
        return Response.json({ status: "ok", servingContent: enabled && !authorize }, {
          headers: { "Cache-Control": "no-store" },
        });
      }
      if (!enabled || url.search || (request.method !== "GET" && request.method !== "HEAD")) return unavailable();
      const key = url.pathname.slice(1);
      if (!Object.hasOwn(objects, key)) return unavailable();
      if (authorize && (url.protocol !== "https:" || !await authorize(request) || Date.now() >= expiresAt)) {
        return unavailable();
      }
      return readObject(request, url, objects[key], env.CONTENT, cache, context, expiresAt);
    },
  };
}

export function createReleaseOrigin(config, cache) {
  return releaseOrigin(config, cache);
}

export function createProtectedReleaseOrigin(config) {
  const { controlPlane, collectionSlug, contentVersion } = config;
  const url = new URL(controlPlane);
  if (url.origin !== controlPlane || url.protocol !== "https:" || url.port ||
    !/^[a-z0-9-]+(?:\.[a-z0-9-]+)?\.convex\.site$/.test(url.hostname) ||
    !/^[a-z][a-z0-9-]{1,31}$/.test(collectionSlug) || !/^od2:[0-9a-f]{64}$/.test(contentVersion)) {
    throw new Error("Invalid protected release configuration");
  }
  // Constrain the callback to the release's Convex site. A failed check must
  // stop the request before any R2 read, including conditional ones.
  const endpoint = new URL("/content/v2/access", url);
  const body = JSON.stringify({ collectionSlug, contentVersion });
  return releaseOrigin(config, undefined, async request => {
    const authorization = request.headers.get("Authorization");
    if (!authorization || authorization.length > 8192 || !/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/.test(authorization)) {
      return false;
    }
    try {
      const response = await fetch(endpoint, {
        method: "POST", body, headers: { Authorization: authorization, "Content-Type": "application/json" },
        redirect: "manual", signal: AbortSignal.timeout(3000),
      });
      return response.status === 204;
    } catch {
      return false;
    }
  });
}
