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
