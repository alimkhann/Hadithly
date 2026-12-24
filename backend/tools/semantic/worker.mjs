export default {
  async fetch(request, env) {
    const headers = { "Cache-Control": "no-store" };
    if (request.method !== "POST" || !env.ACCESS || request.headers.get("Authorization") !== "Bearer " + env.ACCESS) {
      return new Response(null, { status: 404, headers });
    }
    const edition = request.headers.get("X-Edition") ?? "nawawi";
    const index = edition === "nawawi" ? env.INDEX : edition === "malik" ? env.MALIK : null;
    if (!index) return new Response(null, { status: 404, headers });
    try {
      const query = await request.text();
      if (!query.trim() || new TextEncoder().encode(query).length > 512) {
        return new Response(null, { status: 400, headers });
      }
      const result = await env.AI.run("@cf/baai/bge-m3", { text: [query] });
      const vector = result.data[0];
      if (result.data.length !== 1 || vector.length !== 1024 || !vector.every(Number.isFinite)) {
        return new Response(null, { status: 502, headers });
      }
      const { matches } = await index.query(vector, { topK: 5, returnValues: false });
      return Response.json(matches.map(({ id, score }) => ({ id, score })), { headers });
    } catch {
      return new Response(null, { status: 503, headers });
    }
  },
};
