import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import test from "node:test";
import { createLayeredOrigin, withLayeredDelivery } from "./layered-r2-origin.mjs";

const config = { controlPlane: "https://test-123.eu-west-1.convex.site", arabicManifestSHA256: "a".repeat(64) };
const bytes = Buffer.alloc(448_839, "0123456789abcdef");
const sha256 = createHash("sha256").update(bytes).digest("hex");
const path = [config.arabicManifestSHA256, "b".repeat(64), sha256].join("/");
const url = "https://fixture.invalid/content/layered/" + path;
const token = "Bearer owner.test.token";
const etag = '"' + sha256 + '"';

function fixture(t, options = config) {
  const receipt = { sha256, byteSize: bytes.length, binary: false, authorizedUntil: Date.now() + 120_000 };
  const state = { receipt, object: bytes, allowed: true };
  const requests = [];
  t.mock.method(globalThis, "fetch", async (endpoint, init) => {
    requests.push({ endpoint: endpoint.href, init });
    if (state.failure) throw new Error("offline");
    if (state.redirect) return new Response(null, { status: 307, headers: { Location: "https://other.invalid/" } });
    return init.headers.Authorization === token && state.allowed
      ? Response.json(state.receipt) : new Response(null, { status: 404 });
  });
  const cache = {
    match: t.mock.fn(async key => {
      if (state.key === key.url) return state.cached.clone();
    }),
    async put(key, entry) {
      state.key = key.url;
      state.cached = entry;
    },
  };
  const origin = createLayeredOrigin(options, cache);
  const get = t.mock.fn(async key => {
    state.onRead?.();
    if (!state.object) return null;
    return { size: state.object.byteLength, body: new Response(state.object).body };
  });
  const pending = [];
  const call = async (headers = {}, method = "GET", target = url) => {
    const request = new Request(target, { method, headers: { Authorization: token, ...headers } });
    const response = await origin.fetch(request, { CONTENT: { get } }, { waitUntil: task => pending.push(task) });
    await Promise.all(pending);
    assert.match(response.headers.get("Cache-Control"), /private, no-store/);
    assert.equal(response.headers.get("Vary"), "Authorization");
    return response;
  };
  return { state, call, cache, get, requests };
}

test("one private read serves ten 1 KiB ranges with ten exact grant checks", async t => {
  const { call, requests, get, state } = fixture(t);
  for (let start = 0; start < 10_240; start += 1024) {
    const range = "bytes=" + start + "-" + (start + 1023);
    const response = await call({ Range: range, "If-Range": etag, "X-Hadithly-Local-QA": "private" });
    assert.equal(response.status, 206);
    assert.equal(response.headers.get("Content-Range"), `bytes ${start}-${start + 1023}/${bytes.length}`);
    assert.equal(response.headers.get("Content-Length"), "1024");
    assert.equal(response.headers.get("ETag"), etag);
    assert.deepEqual(Buffer.from(await response.arrayBuffer()), bytes.subarray(start, start + 1024));
  }
  assert.equal(requests.length, 10);
  for (const { endpoint, init } of requests) {
    assert.equal(endpoint, config.controlPlane + "/content/layered-access/" + path);
    assert.equal(init.method, "POST");
    assert.equal(init.redirect, "manual");
    assert.deepEqual(init.headers, { Authorization: token });
    assert.equal(init.body, undefined);
  }
  assert.equal(get.mock.callCount(), 1);
  assert.deepEqual(get.mock.calls[0].arguments, ["corpus/v3/by-hash/" + sha256 + ".json"]);
  assert.equal(state.cached.headers.get("Cache-Control"), "max-age=60");
  assert.equal((await call({}, "GET", state.key)).status, 404);
  assert.equal(requests.length, 10);
});

test("rechecks access before warm HEAD, 304, range and GET and refuses withdrawn or expired grants", async t => {
  const { state, call, cache, get, requests } = fixture(t);
  state.receipt.binary = true;
  const head = await call({}, "HEAD");
  assert.equal(head.status, 200);
  assert.equal(head.body, null);
  assert.equal(head.headers.get("Content-Length"), String(bytes.length));
  assert.equal(head.headers.get("Content-Type"), "application/octet-stream");
  const validators = { "If-None-Match": etag, Range: "bytes=bad" };
  const cached = await call(validators);
  assert.equal(cached.status, 304);
  assert.equal(cached.body, null);
  assert.equal((await call({ Authorization: "Bearer wrong.test.token" })).status, 404);
  state.allowed = false;
  for (const [headers, method] of [[{}, "GET"], [{}, "HEAD"], [validators, "GET"], [{ Range: "bytes=0-" }, "GET"]]) {
    const response = await call(headers, method);
    assert.equal(response.status, 404);
    assert.equal(response.body, null);
    assert.equal(response.headers.get("ETag"), null);
  }
  state.allowed = true;
  state.receipt.authorizedUntil = Date.now() - 1;
  assert.equal((await call()).status, 404);
  assert.equal(requests.length, 8);
  assert.equal(get.mock.callCount(), 1);
  assert.equal(cache.match.mock.callCount(), 2);
});

test("rejects malformed ranges before storage and ignores stale If-Range", async t => {
  const { call, get } = fixture(t);
  for (const range of ["bytes=3-1", "bytes=448839-", "bytes=1-2,3-5", "other"]) {
    const invalid = await call({ Range: range });
    assert.equal(invalid.status, 416);
    assert.equal(invalid.headers.get("Content-Range"), "bytes */448839");
  }
  assert.equal(get.mock.callCount(), 0);
  const full = await call({ Range: "bytes=1-5", "If-Range": '"previous"' });
  assert.equal(full.status, 200);
  assert.equal(full.headers.get("Content-Type"), "application/json");
  assert.deepEqual(Buffer.from(await full.arrayBuffer()), bytes);
  const tail = await call({ Range: "bytes=448838-999999" });
  assert.equal(tail.status, 206);
  assert.equal(tail.headers.get("Content-Range"), "bytes 448838-448838/448839");
});

test("refuses corrupt bytes before conditional or partial responses, even from cache", async t => {
  const { call, state, get } = fixture(t);
  const corrupt = Buffer.from(bytes);
  corrupt[corrupt.length - 1] ^= 1;
  for (const object of [null, bytes.subarray(1), corrupt]) {
    state.object = object;
    assert.equal((await call({ "If-None-Match": etag })).status, 404);
    assert.equal((await call({ Range: "bytes=0-1" })).status, 404);
  }
  assert.equal(state.cached, undefined);
  state.object = bytes;
  assert.equal((await call()).status, 200);
  state.cached = new Response(corrupt, { headers: { "Content-Length": String(bytes.length) } });
  assert.equal((await call({}, "HEAD")).status, 404);
  assert.equal((await call({ "If-None-Match": etag })).status, 404);
  assert.equal(get.mock.callCount(), 7);
});

test("dropped reads never enter the cache and a later retry reauthorizes", async t => {
  const { state, call, get, requests } = fixture(t);
  get.mock.mockImplementationOnce(async () => ({
    size: bytes.length,
    body: new ReadableStream({ pull(controller) { controller.error(new Error("dropped")); } }),
  }));
  assert.equal((await call()).status, 404);
  assert.equal(state.cached, undefined);
  assert.equal((await call()).status, 200);
  assert.equal(get.mock.callCount(), 2);
  assert.equal(requests.length, 2);
});

test("never consumes bytes beyond the receipt or stores an incomplete object", async t => {
  const { state, call, get } = fixture(t);
  const cancelled = t.mock.fn();
  get.mock.mockImplementationOnce(async () => ({
    size: bytes.length,
    body: new ReadableStream({
      pull(controller) { controller.enqueue(bytes); },
      cancel: cancelled,
    }),
  }));
  assert.equal((await call()).status, 404);
  assert.equal(cancelled.mock.callCount(), 1);
  get.mock.mockImplementationOnce(async () => ({
    size: bytes.length, body: new Response(bytes.subarray(1)).body,
  }));
  assert.equal((await call()).status, 404);
  assert.equal(state.cached, undefined);
});

test("a grant expiring during the R2 read returns no bytes", async t => {
  const { state, call } = fixture(t);
  state.onRead = () => t.mock.method(Date, "now", () => state.receipt.authorizedUntil);
  const response = await call();
  assert.equal(response.status, 404);
  assert.equal(response.body, null);
  assert.equal(state.cached, undefined);
});

test("a grant expiring during the cache lookup cannot return a conditional response", async t => {
  const { state, call, cache, get } = fixture(t);
  assert.equal((await call()).status, 200);
  cache.match.mock.mockImplementationOnce(async () => {
    t.mock.method(Date, "now", () => state.receipt.authorizedUntil);
    return state.cached.clone();
  });
  const response = await call({ "If-None-Match": etag });
  assert.equal(response.status, 404);
  assert.equal(response.headers.get("ETag"), null);
  assert.equal(get.mock.callCount(), 1);
});

test("pins a bare Convex site or explicit loopback and rejects untrusted requests", async t => {
  for (const controlPlane of ["http://test.convex.site", "https://test.convex.site.evil.invalid",
    "https://test.convex.site:444", "https://test.convex.site/path", "http://127.0.0.1:22", "http://10.0.0.1:3211"]) {
    assert.throws(() => createLayeredOrigin({ ...config, controlPlane }));
  }
  assert.throws(() => createLayeredOrigin({ ...config, arabicManifestSHA256: "unknown" }));
  const { call, requests } = fixture(t);
  for (const target of [url + "?token=x", url + "/", url.replace(sha256, "x"), url.replace("https:", "http:"),
    url.replace(config.arabicManifestSHA256, "c".repeat(64))]) {
    assert.equal((await call({}, "GET", target)).status, 404);
  }
  for (const authorization of ["", "Bearer a.b", "Bearer " + "a".repeat(8192) + ".b.c"]) {
    assert.equal((await call({ Authorization: authorization })).status, 404);
  }
  assert.equal((await call({}, "POST")).status, 404);
  assert.equal(requests.length, 0);
});

test("only a local control plane permits loopback HTTP", async t => {
  const { call, requests } = fixture(t, { ...config, controlPlane: "http://127.0.0.1:3211" });
  assert.equal((await call({}, "GET", url.replace("https://fixture.invalid", "http://127.0.0.1:8787"))).status, 200);
  assert.equal(requests[0].endpoint, "http://127.0.0.1:3211/content/layered-access/" + path);
  assert.equal((await call({}, "GET", url.replace("https://", "http://"))).status, 404);
});

test("refuses redirects, connection failures and invalid receipts before cache or storage", async t => {
  const { call, state, cache, get } = fixture(t);
  state.redirect = true;
  assert.equal((await call()).status, 404);
  state.redirect = false;
  state.failure = true;
  assert.equal((await call()).status, 404);
  state.failure = false;
  for (const patch of [{ byteSize: 0 }, { byteSize: 2_097_153 }, { sha256: "d".repeat(64) },
    { authorizedUntil: null }, { binary: "false" }, { extra: "x".repeat(1024) }]) {
    const saved = state.receipt;
    state.receipt = { ...saved, ...patch };
    assert.equal((await call()).status, 404);
    state.receipt = saved;
  }
  assert.equal(cache.match.mock.callCount(), 0);
  assert.equal(get.mock.callCount(), 0);
});

test("an opt-in layered route preserves existing routes and never falls through on denial", async () => {
  const origin = withLayeredDelivery({ fetch: () => new Response("existing") }, config);
  assert.equal(await (await origin.fetch(new Request("https://fixture.invalid/health"))).text(), "existing");
  assert.equal((await origin.fetch(new Request(url))).status, 404);
  assert.equal((await origin.fetch(new Request(url + "/wrong"))).status, 404);
  assert.equal((await origin.fetch(new Request("https://fixture.invalid/.hadithly-layered/object"))).status, 404);
});
