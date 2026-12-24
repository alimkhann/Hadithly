import { v } from "convex/values";
import { internal } from "./_generated/api";
import { httpAction, internalMutation, internalQuery, type QueryCtx } from "./_generated/server";
import { findLayeredSearch, findPassage, readInstalledLayers } from "./layeredContent";
import { isLocalContentBackend } from "./lib/developmentContent";
import { selectMatch, semanticManifest } from "./lib/semanticSearch";

const credentials = { localQaKey: v.optional(v.string()) };

async function authorized(ctx: QueryCtx, key?: string) {
  if (!isLocalContentBackend(process.env.CONVEX_CLOUD_URL)) return null;
  const layers = await readInstalledLayers(ctx, key, semanticManifest);
  if (!layers) return null;
  const index = await findLayeredSearch(ctx, semanticManifest);
  if (!index?.stagedAt || index.withdrawnAt !== undefined || index.grantId !== layers.arabic.release.grantId) return null;
  return layers.arabic;
}

export const reserve = internalMutation({
  args: credentials,
  returns: v.boolean(),
  handler: async (ctx, { localQaKey }) => {
    if (!await authorized(ctx, localQaKey)) return false;
    const day = Math.floor(Date.now() / 86_400_000);
    const counter = await ctx.db.query("semanticSearchUsage").unique();
    const requests = counter?.day === day ? counter.requests + 1 : 1;
    if (requests > 250) return false;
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
  handler: async (ctx, { localQaKey, canonicalId }) => {
    const layer = await authorized(ctx, localQaKey);
    if (!layer) return null;
    const location = await findPassage(ctx, layer.release, canonicalId);
    if (!location || location.shard !== 0 || location.row < 0 || location.row >= 42) return null;
    return {
      canonicalId, number: location.row + 1, manifestSHA256: semanticManifest,
      expiresAt: Math.min(layer.access.expiresAt, Date.now() + 30_000),
    };
  },
});

export const searchMeaning = httpAction(async (ctx, request): Promise<Response> => {
  const headers = { "Cache-Control": "private, no-store", "Content-Type": "application/json" };
  const empty = () => new Response("null", { headers });
  const host = process.env.HADITHLY_MEANING_HOST;
  const token = process.env.HADITHLY_MEANING_TOKEN;
  if (!host || !/^had70-private-[a-z0-9-]+\.[a-z0-9-]+\.workers\.dev$/.test(host) || !token || Number(request.headers.get("content-length")) > 2048) {
    return empty();
  }
  try {
    const input = await request.json();
    if (input?.manifestSHA256 !== semanticManifest || typeof input.query !== "string" ||
      !["en", "ru", "es"].includes(input.locale)) return empty();
    const query = input.query.trim();
    if (!/\p{L}/u.test(query) || /[\p{N}:]/u.test(query) || new TextEncoder().encode(query).length > 512) return empty();
    const alphabet = input.locale === "ru" ? /^[а-яё]+$/iu : /^\p{Script=Latin}+$/u;
    if (!alphabet.test(query.replace(/[^\p{L}]/gu, ""))) return empty();
    const localQaKey = request.headers.get("X-Hadithly-Local-QA") ?? undefined;
    if (!await ctx.runMutation(internal.semantic.reserve, { localQaKey })) return empty();
    const response = await fetch(`https://${host}/`, {
      method: "POST", redirect: "error", body: query,
      headers: { Authorization: "Bearer " + token, "Content-Type": "text/plain", "User-Agent": "Hadithly" },
    });
    if (!response.ok) return empty();
    const canonicalId = selectMatch(await response.json());
    if (!canonicalId) return empty();
    const hit = await ctx.runQuery(internal.semantic.resolve, { localQaKey, canonicalId });
    return new Response(JSON.stringify(hit), { headers });
  } catch {
    return empty();
  }
});
