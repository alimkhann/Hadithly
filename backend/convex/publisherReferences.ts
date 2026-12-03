import { v } from "convex/values";
import { internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { internalAction, internalMutation } from "./_generated/server";
import { findDevelopmentReference, isDevelopmentReference } from "./lib/developmentContent";

const collectionSlug = "hadeethenc-pilot";
const batchSize = 128;
const maxIndexBytes = 2_097_152;
const maxIndexEntries = 4_096;
const member = v.object({ number: v.string(), canonicalId: v.string() });
type Member = { number: string; canonicalId: string };

const digestPattern = /^[0-9a-f]{64}$/;

function approvedIndex() {
  const setting = process.env.HADITHLY_PUBLISHER_REFERENCE_PLAN;
  if (!setting || setting.length > 4096) throw new Error("PUBLISHER_REFERENCE_SEED_DISABLED");
  const plan: unknown = JSON.parse(setting);
  if (typeof plan !== "object" || plan === null || !("indexSHA256" in plan) ||
    typeof plan.indexSHA256 !== "string" || !digestPattern.test(plan.indexSHA256) ||
    !("batchSHA256s" in plan) || !Array.isArray(plan.batchSHA256s) || !plan.batchSHA256s.length ||
    plan.batchSHA256s.length > maxIndexEntries / batchSize ||
    !plan.batchSHA256s.every((digest: unknown) => typeof digest === "string" && digestPattern.test(digest))) {
    throw new Error("PUBLISHER_REFERENCE_SEED_DISABLED");
  }
  return { indexSHA256: plan.indexSHA256, batchSHA256s: plan.batchSHA256s };
}

async function sha256(bytes: ArrayBuffer | Uint8Array<ArrayBuffer>) {
  const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
  return Array.from(hash, byte => byte.toString(16).padStart(2, "0")).join("");
}

async function batchDigest(members: Member[]) {
  return await sha256(new TextEncoder().encode(JSON.stringify(members)));
}

function readMembers(value: unknown): Member[] {
  if (!Array.isArray(value) || !value.length || value.length > maxIndexEntries) {
    throw new Error("PUBLISHER_REFERENCE_INDEX_INVALID");
  }
  const members = value.map((entry: unknown) => {
    if (typeof entry !== "object" || entry === null || !("number" in entry) ||
      !("canonicalId" in entry) || typeof entry.number !== "string" || typeof entry.canonicalId !== "string" ||
      !isDevelopmentReference(entry.number, entry.canonicalId)) {
      throw new Error("PUBLISHER_REFERENCE_INDEX_INVALID");
    }
    return { number: entry.number, canonicalId: entry.canonicalId };
  });
  if (new Set(members.map(row => row.number)).size !== members.length ||
    new Set(members.map(row => row.canonicalId)).size !== members.length) {
    throw new Error("PUBLISHER_REFERENCE_INDEX_INVALID");
  }
  return members;
}

export const prepare = internalAction({
  args: { indexStorageId: v.id("_storage") },
  returns: v.array(v.id("hadiths")),
  handler: async (ctx, { indexStorageId }): Promise<Id<"hadiths">[]> => {
    const approved = approvedIndex();
    const blob = await ctx.storage.get(indexStorageId);
    if (!blob || !blob.size || blob.size > maxIndexBytes) throw new Error("PUBLISHER_REFERENCE_INDEX_INVALID");
    const bytes = await blob.arrayBuffer();
    const indexSHA256 = await sha256(bytes);
    if (indexSHA256 !== approved.indexSHA256) throw new Error("PUBLISHER_REFERENCE_INDEX_DIGEST");
    const text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    const members = readMembers(JSON.parse(text));
    const batches = Array.from({ length: Math.ceil(members.length / batchSize) }, (_, index) =>
      members.slice(index * batchSize, (index + 1) * batchSize));
    const digests = await Promise.all(batches.map(batchDigest));
    if (digests.length !== approved.batchSHA256s.length ||
      digests.some((digest, index) => digest !== approved.batchSHA256s[index])) {
      throw new Error("PUBLISHER_REFERENCE_INDEX_BATCH");
    }
    const ids: Id<"hadiths">[] = [];
    for (const [batchIndex, members] of batches.entries()) {
      ids.push(...await ctx.runMutation(internal.publisherReferences.prepareBatch, { indexSHA256, batchIndex, members }));
    }
    return ids;
  },
});

export const prepareBatch = internalMutation({
  args: { indexSHA256: v.string(), batchIndex: v.number(), members: v.array(member) },
  returns: v.array(v.id("hadiths")),
  handler: async (ctx, { indexSHA256, batchIndex, members }) => {
    const approved = approvedIndex();
    if (indexSHA256 !== approved.indexSHA256) throw new Error("PUBLISHER_REFERENCE_SEED_DISABLED");
    if (!Number.isInteger(batchIndex) || batchIndex < 0 || batchIndex >= approved.batchSHA256s.length ||
      members.length > batchSize) throw new Error("PUBLISHER_REFERENCE_INDEX_INVALID");
    const entries = readMembers(members);
    if (await batchDigest(entries) !== approved.batchSHA256s[batchIndex]) {
      throw new Error("PUBLISHER_REFERENCE_INDEX_BATCH");
    }
    return await Promise.all(entries.map(async ({ number, canonicalId }) => {
      const current = await findDevelopmentReference(ctx, collectionSlug, number);
      if (current) {
        if (current.canonicalId !== canonicalId) throw new Error("PUBLISHER_REFERENCE_IDENTITY_CONFLICT");
        return current._id;
      }
      const conflict = await ctx.db.query("hadiths").withIndex("by_canonical_id", q =>
        q.eq("canonicalId", canonicalId)).first();
      if (conflict) throw new Error("PUBLISHER_REFERENCE_IDENTITY_CONFLICT");
      return await ctx.db.insert("hadiths", {
        provider: "local_dump", canonicalId, providerHadithId: number, collectionSlug,
        collectionName: "HadeethEnc · Curated encyclopedia", volumeId: "1",
        arabicText: "", referenceDisplay: `HadeethEnc.com #${number}`, createdAt: Date.now(),
      });
    }));
  },
});
