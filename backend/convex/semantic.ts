import { v } from "convex/values";
import { internal } from "./_generated/api";
import { httpAction, internalMutation, internalQuery } from "./_generated/server";
import { authorizedMeaning, findPassage, nextMeaningRequest } from "./layeredContent";
import { dailyMaximum, meaningWorker, selectMatch, meaningIndex } from "./lib/semanticSearch";

const credentials = { manifestSHA256: v.string(), localQaKey: v.optional(v.string()) };

export const reserve = internalMutation({
  args: credentials,
  returns: v.boolean(),
  handler: async (ctx, { manifestSHA256, localQaKey }) => {
    if (!await authorizedMeaning(ctx, manifestSHA256, localQaKey)) return false;
    const { counter, day, requests } = await nextMeaningRequest(ctx);
    if (requests > dailyMaximum) return false;
    if (counter) await ctx.db.patch(counter._id, { day, requests });
    else await ctx.db.insert("semanticSearchUsage", { day, requests });
    return true;
  },
});

export const resolve = internalQuery({
  args: { ...credentials, canonicalId: v.string() },
  returns: v.union(v.null(), v.object({
    canonicalId: v.string(), number: v.number(), expiresAt: v.number(), manifestSHA256: v.string(),
  })),
  handler: async (ctx, { manifestSHA256, localQaKey, canonicalId }) => {
    const layer = await authorizedMeaning(ctx, manifestSHA256, localQaKey);
    if (!layer) return null;
    const location = await findPassage(ctx, layer.release, canonicalId);
    if (!location || layer.release.manifest.kind !== "base") return null;
    const shard = layer.release.manifest.shards[location.shard];
    if (!shard || location.row < 0 || location.row >= shard.count) return null;
    return {
      canonicalId, number: shard.firstPosition + location.row, manifestSHA256,
      expiresAt: Math.min(layer.access.expiresAt, Date.now() + 30_000),
    };
  },
});

export const searchMeaning = httpAction(async (ctx, request): Promise<Response> => {
  const headers = { "Cache-Control": "private, no-store", "Content-Type": "application/json" };
  const empty = () => new Response("null", { headers });
  const worker = meaningWorker();
  if (!worker || Number(request.headers.get("content-length")) > 2048) return empty();
  const { host, token } = worker;
  try {
    const input = await request.json();
    const manifestSHA256 = input?.manifestSHA256;
    const index = meaningIndex(manifestSHA256);
    if (!index || typeof input.query !== "string" ||
      !index.locales.some(locale => locale === input.locale)) return empty();
    const query = input.query.trim();
    if (!/\p{L}/u.test(query) || /[\p{N}:]/u.test(query) || new TextEncoder().encode(query).length > 512) return empty();
    if (index.name === "nawawi" && ["en", "ru", "es"].includes(input.locale)) {
      const alphabet = input.locale === "ru" ? /^[а-яё]+$/iu : /^\p{Script=Latin}+$/u;
      if (!alphabet.test(query.replace(/[^\p{L}]/gu, ""))) return empty();
    }
    const localQaKey = request.headers.get("X-Hadithly-Local-QA") ?? undefined;
    if (!await ctx.runMutation(internal.semantic.reserve, { manifestSHA256, localQaKey })) return empty();
    const response = await fetch(`https://${host}/`, {
      method: "POST", redirect: "error", body: query,
      headers: { Authorization: "Bearer " + token, "Content-Type": "text/plain", "User-Agent": "Hadithly", "X-Edition": index.name },
    });
    if (!response.ok) return empty();
    const canonicalId = selectMatch(await response.json(), index.name);
    if (!canonicalId) return empty();
    const hit = await ctx.runQuery(internal.semantic.resolve, { manifestSHA256, localQaKey, canonicalId });
    return new Response(JSON.stringify(hit), { headers });
  } catch {
    return empty();
  }
});
