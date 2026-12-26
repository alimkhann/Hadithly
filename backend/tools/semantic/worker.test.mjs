import { strict as assert } from "node:assert";
import { test } from "vitest";
import worker from "./worker.mjs";

const ACCESS = "fixture";
const submit = (env, token = ACCESS, edition = "nawawi") => worker.fetch(new Request("https://example.invalid", {
  method: "POST", headers: { "X-Edition": edition, Authorization: "Bearer " + token }, body: "my search",
}), { ...env, ACCESS });

test("the bearer protects both bindings and queries only pass vectors to the index", async () => {
  let calls = 0;
  const vector = Array(1024).fill(0.02);
  const env = {
    AI: {
      async run(model, input) {
        calls++;
        assert.equal(model, "@cf/baai/bge-m3");
        assert.deepEqual(input, { text: ["my search"] });
        return { data: [vector] };
      },
    },
    INDEX: {
      async query(value, options) {
        calls++;
        assert.equal(value, vector);
        assert.deepEqual(options, { topK: 5, returnValues: false });
        return { matches: [{ id: "a", score: 0.75, metadata: { omitted: true } }] };
      },
    },
  };
  assert.equal((await submit(env, "wrong")).status, 404);
  assert.equal((await submit(env, ACCESS, "malik")).status, 404);
  assert.equal((await submit(env, ACCESS, "unknown")).status, 404);
  assert.equal(calls, 0);
  const response = await submit(env);
  assert.equal(response.headers.get("cache-control"), "no-store");
  assert.deepEqual(await response.json(), [{ id: "a", score: 0.75 }]);
  assert.equal(calls, 2);
  assert.equal((await submit({ ...env, INDEX: null, MALIK: env.INDEX }, ACCESS, "malik")).status, 200);
  assert.equal(calls, 4);
  // Previous owner-local backend did not send an edition header.
  const legacy = await worker.fetch(new Request("https://example.invalid", {
    method: "POST", headers: { Authorization: "Bearer " + ACCESS }, body: "my search",
  }), { ...env, ACCESS });
  assert.equal(legacy.status, 200);
  assert.equal(calls, 6);
});

test("quota errors and incomplete embeddings never return candidates or echo the input", async () => {
  const unavailable = await submit({ INDEX: {}, AI: { run() { throw new Error("my search"); } } });
  assert.equal(unavailable.status, 503);
  assert.equal(await unavailable.text(), "");
  const invalid = await submit({ INDEX: {}, AI: { run() { return { data: [[1]] }; } } });
  assert.equal(invalid.status, 502);
});

test("hosted requests require actual bound Worker version and Vectorize mutation before and after retrieval", async () => {
  const version = "aaaabbbb-1111-2222-3333-ccccdddd0000";
  const mutation = "bbbbcccc-0000-1111-2222-ddddeeee0000";
  const revision = "d".repeat(64);
  const receipt = "e".repeat(64);
  let currentMutation = mutation;
  let embeds = 0, reads = 0, queries = 0;
  const env = {
    ACCESS, CF_VERSION_METADATA: { id: version },
    HADITHLY_MEANING_BINDINGS: JSON.stringify({ nawawi: {
      model: "@cf/baai/bge-m3", modelRevision: revision, vectorMutation: mutation, vectorCount: 42,
    } }),
    AI: { async run() { embeds++; return { data: [Array(1024).fill(0.02)] }; } },
    INDEX: {
      async describe() { reads++; return { dimensions: 1024, vectorCount: 42, processedUpToMutation: currentMutation }; },
      async query() { queries++; return { matches: [{ id: "a", score: 0.75 }] }; },
    },
  };
  const binding = {
    "X-Meaning-Receipt": receipt, "X-Meaning-Worker-Version": version,
    "X-Meaning-Vector-Mutation": mutation, "X-Meaning-Vector-Count": "42", "X-Meaning-Model-Revision": revision,
  };
  const request = (method = "POST", overrides = {}) => worker.fetch(new Request("https://example.invalid", {
    method, headers: { Authorization: "Bearer " + ACCESS, "X-Edition": "nawawi", ...binding, ...overrides },
    ...(method === "POST" ? { body: "my search" } : {}),
  }), env);
  assert.equal((await submit(env)).status, 404);
  assert.equal((await request("POST", { "X-Meaning-Worker-Version": mutation })).status, 404);
  assert.equal((await request("POST", { "X-Meaning-Model-Revision": "f".repeat(64) })).status, 404);
  currentMutation = version;
  assert.equal((await request("HEAD")).status, 409);
  assert.equal(embeds, 0);
  assert.equal(queries, 0);
  currentMutation = mutation;
  const preflight = await request("HEAD");
  assert.equal(preflight.status, 204);
  for (const [key, value] of Object.entries(binding)) assert.equal(preflight.headers.get(key), value);
  assert.equal(embeds, 0);
  assert.equal(queries, 0);
  const accepted = await request();
  assert.equal(accepted.status, 200);
  for (const [key, value] of Object.entries(binding)) assert.equal(accepted.headers.get(key), value);
  assert.deepEqual(await accepted.json(), [{ id: "a", score: 0.75 }]);
  assert.equal(embeds, 1);
  assert.equal(queries, 1);
  assert.equal(reads, 4);
  env.INDEX.query = async () => {
    currentMutation = version;
    return { matches: [{ id: "a", score: 0.75 }] };
  };
  assert.equal((await request()).status, 409);
});
