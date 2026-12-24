import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";

const edition = process.argv[3] ?? "nawawi";
assert(edition === "malik" || edition === "nawawi");
const { digest, packs, index, count } = edition === "malik" ? {
  digest: "653769abcf01d4717904256a1c1c19ee291a427b44df10dde89e807cb66100a9",
  packs: [
    "e7c5b439d5ff4eb5fd7acd3ceae1aad8dbf12f0cba5fb89912c80302242f32c6",
    "e63fecab94e3873ac024ad1d535bd10dd92851966a753692132501429fb75147",
    "e5023216017ab25b27afe8c66026740311719455cc7750bc6598fc4011f84727",
    "d2a4e731c920501cfc503ba1591403470daf52395df5f938480546d32cf685a2",
  ],
  index: "had70-samt-653769ab-bge",
  count: 1903,
} : {
  digest: "0e74c1d617a6ebeeb5b03dc33346b5ccdca620e33417cb8f64198a685cc37ef7",
  packs: ["302d764d76a39a90d9aca8fe9006111eb83d21703936d6d153818e2df1cde10a"],
  index: "had70-nawawi-302d764d-bge",
  count: 42,
};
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
    row.access.expiresAt > Date.now() && row.locale === "ar"), "No current search grant");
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

const rows = [];
for (const pack of packs) {
  await authorized();
  const response = await fetch(`http://127.0.0.1:${port + 1}/content/layered/${digest}/${digest}/${pack}`, {
    redirect: "error", headers: key ? { "X-Hadithly-Local-QA": key } : {},
  });
  assert(response.ok);
  const bytes = new Uint8Array(await response.arrayBuffer());
  assert.equal(createHash("sha256").update(bytes).digest("hex"), pack);
  rows.push(...JSON.parse(new TextDecoder().decode(bytes)));
}
assert.equal(rows.length, count);
const topics = edition === "nawawi"
  ? JSON.parse(await readFile(new URL("../../../testdata/nawawi-discovery.json", import.meta.url)))
  : null;
if (topics) assert.equal(topics.length, count);
const documents = rows.map(({ sourceRecordId, canonicalId, text }, i) => {
  if (!topics) {
    assert.equal(sourceRecordId, canonicalId);
    assert.match(canonicalId, /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/);
    assert(text.trim());
    return { id: canonicalId, text };
  }
  assert.equal(sourceRecordId, String(i + 1));
  assert.match(canonicalId, /^fawaz-[a-f0-9]{64}$/);
  return { id: canonicalId.slice(6), text: topics[i].text + " " + topics[i].title };
});
assert.equal(new Set(documents.map(row => row.id)).size, count);

for (let offset = 0; offset < count; offset += 10) {
  const batch = documents.slice(offset, offset + 10);
  const text = batch.map(row => row.text);
  await authorized();
  const { data } = await provider("/ai/run/@cf/baai/bge-m3", JSON.stringify({ text }), "application/json");
  assert.equal(data.length, batch.length);
  const vectors = data.map((values, i) => {
    assert(Array.isArray(values) && values.length === 1024 && values.every(Number.isFinite));
    return JSON.stringify({ id: batch[i].id, values });
  });
  await authorized();
  const receipt = await provider("/vectorize/v2/indexes/" + index + "/upsert", vectors.join("\n") + "\n", "application/x-ndjson");
  assert(receipt.mutationId);
  console.log("Queued", offset + vectors.length, "of", count, receipt.mutationId);
}
