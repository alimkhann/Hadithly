const MODEL = "@cf/baai/bge-m3";
const digest = /^[a-f0-9]{64}$/;
const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/;

function approvedBinding(request, env, edition) {
  const expected = {
    receipt: request.headers.get("X-Meaning-Receipt"),
    workerVersion: request.headers.get("X-Meaning-Worker-Version"),
    vectorMutation: request.headers.get("X-Meaning-Vector-Mutation"),
    vectorCount: Number(request.headers.get("X-Meaning-Vector-Count")),
    modelRevision: request.headers.get("X-Meaning-Model-Revision"),
  };
  if (!env.HADITHLY_MEANING_BINDINGS) {
    return Object.values(expected).every(value => value === null || value === 0) ? { legacy: true } : null;
  }
  const configured = JSON.parse(env.HADITHLY_MEANING_BINDINGS)?.[edition];
  if (!configured || !digest.test(expected.receipt) || !uuid.test(expected.workerVersion) ||
    expected.workerVersion !== env.CF_VERSION_METADATA?.id ||
    !uuid.test(expected.vectorMutation) || expected.vectorMutation !== configured.vectorMutation ||
    expected.vectorCount !== (edition === "nawawi" ? 42 : 1903) || expected.vectorCount !== configured.vectorCount ||
    !digest.test(expected.modelRevision) || expected.modelRevision !== configured.modelRevision ||
    configured.model !== MODEL) return null;
  return expected;
}

async function currentIndex(index, binding) {
  const info = await index.describe();
  return info.dimensions === 1024 && info.vectorCount === binding.vectorCount &&
    info.processedUpToMutation === binding.vectorMutation;
}

export default {
  async fetch(request, env) {
    const headers = { "Cache-Control": "no-store" };
    if (!["POST", "HEAD"].includes(request.method) || !env.ACCESS || request.headers.get("Authorization") !== "Bearer " + env.ACCESS) {
      return new Response(null, { status: 404, headers });
    }
    const edition = request.headers.get("X-Edition") ?? "nawawi";
    const index = edition === "nawawi" ? env.INDEX : edition === "malik" ? env.MALIK : null;
    if (!index) return new Response(null, { status: 404, headers });
    try {
      const binding = approvedBinding(request, env, edition);
      if (!binding || binding.legacy && request.method !== "POST") return new Response(null, { status: 404, headers });
      if (!binding.legacy) {
        if (!await currentIndex(index, binding)) return new Response(null, { status: 409, headers });
        Object.assign(headers, {
          "X-Meaning-Receipt": binding.receipt, "X-Meaning-Worker-Version": binding.workerVersion,
          "X-Meaning-Vector-Mutation": binding.vectorMutation, "X-Meaning-Vector-Count": String(binding.vectorCount),
          "X-Meaning-Model-Revision": binding.modelRevision,
        });
        if (request.method === "HEAD") return new Response(null, { status: 204, headers });
      }
      const query = await request.text();
      if (!query.trim() || new TextEncoder().encode(query).length > 512) {
        return new Response(null, { status: 400, headers });
      }
      const result = await env.AI.run(MODEL, { text: [query] });
      const vector = result.data[0];
      if (result.data.length !== 1 || vector.length !== 1024 || !vector.every(Number.isFinite)) {
        return new Response(null, { status: 502, headers });
      }
      const { matches } = await index.query(vector, { topK: 5, returnValues: false });
      if (!binding.legacy && !await currentIndex(index, binding)) return new Response(null, { status: 409, headers });
      return Response.json(matches.map(({ id, score }) => ({ id, score })), { headers });
    } catch {
      return new Response(null, { status: 503, headers });
    }
  },
};
