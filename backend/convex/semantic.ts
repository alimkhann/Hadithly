import { v } from "convex/values";
import { api, internal } from "./_generated/api";
import { httpAction, internalMutation, internalQuery } from "./_generated/server";
import { authorizedMeaning, findPassage, nextMeaningRequest } from "./layeredContent";
import { dailyMaximum, meaningWorker, selectMatch, meaningIndex, type MeaningWorkerBinding } from "./lib/semanticSearch";

const credentials = { manifestSHA256: v.string(), locale: v.string(), localQaKey: v.optional(v.string()) };

const bindingValidator = v.object({
  workerVersion: v.string(), vectorMutation: v.string(), vectorCount: v.number(), modelRevision: v.string(),
});

export const reserve = internalMutation({
  args: credentials,
  returns: v.union(v.null(), v.object({ meaningReceipt: v.string(), workerHost: v.string(), binding: v.union(v.null(), bindingValidator) })),
  handler: async (ctx, { manifestSHA256, localQaKey, locale }) => {
    const approval = await authorizedMeaning(ctx, manifestSHA256, localQaKey);
    if (!approval?.locales.includes(locale)) return null;
    const { counter, day, requests } = await nextMeaningRequest(ctx);
    if (requests > dailyMaximum) return null;
    if (counter) await ctx.db.patch(counter._id, { day, requests });
    else await ctx.db.insert("semanticSearchUsage", { day, requests });
    return { meaningReceipt: approval.meaningReceipt, binding: approval.binding, workerHost: approval.workerHost };
  },
});

export const resolve = internalQuery({
  args: { ...credentials, canonicalId: v.string(), meaningReceipt: v.string() },
  returns: v.union(v.null(), v.object({
    canonicalId: v.string(), number: v.number(), expiresAt: v.number(), manifestSHA256: v.string(), meaningReceipt: v.string(),
  })),
  handler: async (ctx, { manifestSHA256, localQaKey, canonicalId, locale, meaningReceipt }) => {
    const approval = await authorizedMeaning(ctx, manifestSHA256, localQaKey);
    if (approval?.meaningReceipt !== meaningReceipt || !approval.locales.includes(locale)) return null;
    const { layer } = approval;
    const location = await findPassage(ctx, layer.release, canonicalId);
    if (!location || layer.release.manifest.kind !== "base") return null;
    const shard = layer.release.manifest.shards[location.shard];
    if (!shard || location.row < 0 || location.row >= shard.count) return null;
    return {
      canonicalId, number: shard.firstPosition + location.row, manifestSHA256, meaningReceipt,
      expiresAt: Math.min(layer.access.expiresAt, approval.expiresAt, Date.now() + 30_000),
    };
  },
});

async function boundedJson(message: Request | Response) {
  if (!message.body || Number(message.headers.get("content-length")) > 2048) throw new Error("Invalid meaning payload");
  const reader = message.body.getReader();
  const bytes = new Uint8Array(2048);
  let size = 0;
  try {
    for (;;) {
      const chunk = await reader.read();
      if (chunk.done) break;
      if (size + chunk.value.length > bytes.length) {
        await reader.cancel();
        throw new Error("Invalid meaning payload");
      }
      bytes.set(chunk.value, size);
      size += chunk.value.length;
    }
  } finally {
    reader.releaseLock();
  }
  return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes.subarray(0, size)));
}

function bindingHeaders(binding: MeaningWorkerBinding, meaningReceipt: string): Record<string, string> {
  return {
    "X-Meaning-Receipt": meaningReceipt, "X-Meaning-Worker-Version": binding.workerVersion,
    "X-Meaning-Vector-Mutation": binding.vectorMutation, "X-Meaning-Vector-Count": String(binding.vectorCount),
    "X-Meaning-Model-Revision": binding.modelRevision,
  };
}

function sameBinding(response: Response, expected: Record<string, string>): boolean {
  return Object.entries(expected).every(([name, value]) => response.headers.get(name) === value);
}

export const searchMeaning = httpAction(async (ctx, request): Promise<Response> => {
  const headers = { "Cache-Control": "private, no-store", "Content-Type": "application/json" };
  const empty = () => new Response("null", { headers });
  const worker = meaningWorker();
  if (!worker || Number(request.headers.get("content-length")) > 2048) return empty();
  const { host, token } = worker;
  try {
    const input = await boundedJson(request);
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
    const reservation = await ctx.runMutation(internal.semantic.reserve, { manifestSHA256, localQaKey, locale: input.locale });
    if (!reservation || reservation.workerHost !== host) return empty();
    const expected = reservation.binding ? bindingHeaders(reservation.binding, reservation.meaningReceipt) : {};
    const workerHeaders = { Authorization: "Bearer " + token, "User-Agent": "Hadithly", "X-Edition": index.name, ...expected };
    if (reservation.binding) {
      const preflight = await fetch(`https://${host}/`, {
        method: "HEAD", redirect: "error", signal: AbortSignal.timeout(2000), headers: workerHeaders,
      });
      if (!preflight.ok || !sameBinding(preflight, expected) || !await ctx.runQuery(api.layeredContent.validateMeaningAccess, {
        schemaVersion: 3, arabicManifestSHA256: manifestSHA256, locale: input.locale,
        meaningReceipt: reservation.meaningReceipt, localQaKey,
      })) return empty();
    }
    const response = await fetch(`https://${host}/`, {
      method: "POST", redirect: "error", signal: AbortSignal.timeout(5000), body: query,
      headers: { ...workerHeaders, "Content-Type": "text/plain" },
    });
    if (!response.ok || !sameBinding(response, expected)) return empty();
    const canonicalId = selectMatch(await boundedJson(response), index.name);
    if (!canonicalId) return empty();
    const hit = await ctx.runQuery(internal.semantic.resolve, { manifestSHA256, localQaKey, canonicalId, locale: input.locale, meaningReceipt: reservation.meaningReceipt });
    return new Response(JSON.stringify(hit), { headers });
  } catch {
    return empty();
  }
});
