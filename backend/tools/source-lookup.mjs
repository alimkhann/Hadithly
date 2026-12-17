import { parseArgs } from "node:util";

const { values } = parseArgs({ options: { provider: { type: "string" }, bukhari: { type: "string" } } });
const { provider, bukhari } = values;
if (!/^[1-9]\d{0,3}$/.test(bukhari)) throw new Error("Expected a public Bukhari number");
const citation = `https://sunnah.com/bukhari:${bukhari}`;
const query = `site:sunnah.com/bukhari:${bukhari} Sahih al-Bukhari ${bukhari}`;
const providers = new Map([
  ["tavily", ["https://api.tavily.com/search", "TAVILY_API_KEY", { query, max_results: 1, search_depth: "basic", include_domains: ["sunnah.com"] }]],
  ["brave", [`https://api.search.brave.com/res/v1/web/search?count=1&q=${encodeURIComponent(query)}`, "BRAVE_API_KEY", null, "X-Subscription-Token"]],
  ["exa", ["https://api.exa.ai/search", "EXA_API_KEY", { query, type: "fast", numResults: 1, includeDomains: ["sunnah.com"] }, "x-api-key"]],
  ["firecrawl", ["https://api.firecrawl.dev/v2/search", "FIRECRAWL_API_KEY", { query, limit: 1 }]],
  ["ollama", ["https://ollama.com/api/web_search", "OLLAMA_API_KEY", { query, max_results: 1 }]],
]);
if (!providers.has(provider)) throw new Error("Choose one supported provider");
const [url, variable, body, header] = providers.get(provider);
const key = process.env[variable];
if (!key) throw new Error(`Missing ${variable}`);
const started = Date.now();
let outcome = "unavailable";
try {
  const response = await fetch(url, {
    method: body ? "POST" : "GET",
    headers: { "Content-Type": "application/json", [header ?? "Authorization"]: header ? key : `Bearer ${key}` },
    body: body ? JSON.stringify(body) : undefined,
    redirect: "error",
    signal: AbortSignal.timeout(10000),
  });
  if (response.ok) {
    const data = await response.json();
    const hits = data.web?.results ?? data.data?.web ?? data.results;
    if (Array.isArray(hits)) outcome = hits[0]?.url === citation ? "candidate" : "no exact URL";
  } else outcome = `HTTP ${response.status}`;
} catch {
  outcome = "unavailable";
}
console.log(JSON.stringify({ provider, outcome, durationMs: Date.now() - started }));
if (outcome === "unavailable" || outcome.startsWith("HTTP")) process.exitCode = 1;
