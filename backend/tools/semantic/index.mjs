import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";

const digest = "0e74c1d617a6ebeeb5b03dc33346b5ccdca620e33417cb8f64198a685cc37ef7";
const pack = "302d764d76a39a90d9aca8fe9006111eb83d21703936d6d153818e2df1cde10a";
const index = "had70-nawawi-302d764d-bge";
const { CLOUDFLARE_ACCOUNT_ID: account, CLOUDFLARE_API_TOKEN: token, HADITHLY_LOCAL_QA_KEY: key } = process.env;
const port = Number(process.argv[2]);
assert(Number.isInteger(port) && port > 1024 && port < 65535);
assert(account && /^[a-f0-9]{32}$/.test(account) && token);
const cloud = "http://127.0.0.1:" + port;

async function authorized() {
  const response = await fetch(cloud + "/api/query", {
    method: "POST", redirect: "error", headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      path: "layeredContent:getLayeredSearchIndexes", format: "json",
      args: { schemaVersion: 3, localQaKey: key, arabicManifestSHA256: digest, locale: "ar" },
    }),
  });
  const { status, value } = await response.json();
  assert(response.ok && status === "success" && value.some(row =>
    row.index.manifestSHA256 === digest && row.access.manifestSHA256 === digest &&
    row.access.expiresAt > Date.now() && row.locale === "ar"), "No current Nawawi search grant");
}

async function provider(path, body, type) {
  const response = await fetch(`https://api.cloudflare.com/client/v4/accounts/${account}${path}`, {
    method: "POST", redirect: "error", headers: { Authorization: "Bearer " + token, "Content-Type": type }, body,
  });
  assert(response.ok, "Cloudflare rejected the request");
  const { success, result } = await response.json();
  assert(success);
  return result;
}

await authorized();
const response = await fetch(`http://127.0.0.1:${port + 1}/content/layered/${digest}/${digest}/${pack}`, {
  redirect: "error", headers: key ? { "X-Hadithly-Local-QA": key } : {},
});
assert(response.ok);
const bytes = new Uint8Array(await response.arrayBuffer());
assert.equal(createHash("sha256").update(bytes).digest("hex"), pack);
const rows = JSON.parse(new TextDecoder().decode(bytes));
const topics = JSON.parse(await readFile(new URL("../../../testdata/nawawi-discovery.json", import.meta.url)));
assert.equal(rows.length, 42);
assert.equal(topics.length, rows.length);
const ids = rows.map(({ sourceRecordId, canonicalId }, i) => {
  assert.equal(sourceRecordId, String(i + 1));
  assert.match(canonicalId, /^fawaz-[a-f0-9]{64}$/);
  return canonicalId.slice(6);
});
assert.equal(new Set(ids).size, rows.length);
const text = topics.map(topic => topic.text + " " + topic.title);
await authorized();
const { data } = await provider("/ai/run/@cf/baai/bge-m3", JSON.stringify({ text }), "application/json");
assert.equal(data.length, rows.length);
const vectors = data.map((values, i) => {
  assert(Array.isArray(values) && values.length === 1024 && values.every(Number.isFinite));
  return JSON.stringify({ id: ids[i], values });
});
await authorized();
const receipt = await provider("/vectorize/v2/indexes/" + index + "/upsert", vectors.join("\n") + "\n", "application/x-ndjson");
assert(receipt.mutationId);
console.log("Queued", vectors.length, "vectors", receipt.mutationId);
