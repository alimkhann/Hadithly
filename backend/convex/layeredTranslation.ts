import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import { action, internalAction, internalMutation, internalQuery, type ActionCtx, type QueryCtx } from "./_generated/server";
import { findPointer } from "./contentReleases";
import { findLayer, findLayeredLocale, findLayerObject, findPassage } from "./layeredContent";
import { optionalIdentity } from "./lib/identity";
import { GENERATION_MODEL } from "./lib/generationPolicy";
import { readVerifiedJSON } from "./lib/layeredContent";
import { type ArtifactReceipt } from "./lib/layeredContentContract";
import { CORPUS_ID, layeredContentEnabled, layeredGrant, registeredLayerObject, SHA256 } from "./lib/layeredRelease";
import { readLayeredR2 } from "./lib/layeredR2";
import { layeredGenerationTarget, supportsV2GenerationLocale, type LayeredGenerationTarget } from "./lib/v2Generation";
import { exactTranslationLocale, translationTextDigest } from "./lib/v2Translation";
import { sourceFor } from "./v2Translations";

const artifactArgs = { target: layeredGenerationTarget, account: v.string() };
const publisherLayer = v.object({ digest: v.string(), indexes: v.array(registeredLayerObject) });
const artifacts = v.object({
  index: registeredLayerObject,
  pack: registeredLayerObject,
  row: v.number(),
  publishers: v.array(publisherLayer),
});
type Artifact = Infer<typeof registeredLayerObject>;

async function authorizedLayer(ctx: QueryCtx, release: Doc<"layeredContentReleases"> | null, account: string, now: number) {
  if (release?.publishedAt === undefined) return null;
  const grant = await layeredGrant(ctx, release, now);
  return grant && (grant.audience.kind === "public" || grant.audience.tokenIdentifier === account) ? grant : null;
}

async function sourceBinding(ctx: QueryCtx, target: LayeredGenerationTarget, account: string) {
  if (!account || !layeredContentEnabled() || !SHA256.test(target.arabicManifestSHA256) ||
    !CORPUS_ID.test(target.canonicalId) || !CORPUS_ID.test(target.collectionId) ||
    !target.editionId || target.editionId.length > 256 || !exactTranslationLocale(target.locale) || target.locale === "ar") {
    return { state: "source_missing" } as const;
  }
  const release = await findLayer(ctx, target.arabicManifestSHA256);
  if (!release || release.manifest.kind !== "base" || release.manifest.collectionId !== target.collectionId ||
    release.manifest.edition.editionId !== target.editionId) return { state: "source_missing" } as const;
  const now = Date.now();
  const delivery = await authorizedLayer(ctx, release, account, now);
  if (!delivery) return { state: "source_missing" } as const;
  const pointer = await findPointer(ctx, target.collectionId);
  if (pointer?.layeredArabicReleaseId !== release._id) return { state: "source_changed" } as const;
  const location = await findPassage(ctx, release, target.canonicalId);
  const shard = location && release.manifest.shards[location.shard];
  if (!location || !shard || location.row < 0 || location.row >= shard.count) return { state: "source_missing" } as const;
  const locale = await findLayeredLocale(ctx, target.collectionId, release.arabicContentSHA256, target.locale);
  const ids = [locale?.releaseId, locale?.translatedOutlineReleaseId, ...(locale?.readingAlternativeIds ?? []).slice(0, 2)];
  const publishers = [];
  for (const id of new Set(ids)) {
    if (!id) continue;
    const pack = await ctx.db.get("layeredContentReleases", id);
    if (pack?.manifest.kind !== "pack" || pack.manifest.collectionId !== target.collectionId ||
      pack.manifest.locale !== target.locale || pack.arabicContentSHA256 !== release.arabicContentSHA256) continue;
    const grant = await authorizedLayer(ctx, pack, account, now);
    if (!grant || pack.manifest.translatedOutline &&
      (delivery.audience.kind !== "account" || grant.audience.kind !== "account")) continue;
    const shards = pack.manifest.shards.filter(item => item.arabicIndexSHA256 === shard.index.sha256);
    if (shards.length) publishers.push({ digest: pack.manifestSHA256, shards });
  }
  publishers.sort((left, right) => left.digest.localeCompare(right.digest));
  return { state: "bound", release, delivery, location, shard, publishers } as const;
}

export const sourceArtifacts = internalQuery({
  args: artifactArgs,
  returns: v.union(artifacts, v.null()),
  handler: async (ctx, { target, account }) => {
    const binding = await sourceBinding(ctx, target, account);
    if (binding.state !== "bound") return null;
    const object = async (receipt: ArtifactReceipt) => {
      const value = await findLayerObject(ctx, receipt.sha256);
      if (!value || value.byteSize !== receipt.byteSize) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
      return "storageId" in value
        ? { sha256: value.sha256, byteSize: value.byteSize, storageId: value.storageId }
        : { sha256: value.sha256, byteSize: value.byteSize, storage: value.storage };
    };
    return {
      index: await object(binding.shard.index), pack: await object(binding.shard.pack), row: binding.location.row,
      publishers: await Promise.all(binding.publishers.map(async ({ digest, shards }) => ({
        digest, indexes: await Promise.all(shards.map(({ index }) => object(index))),
      }))),
    };
  },
});

function record(value: unknown): Record<string, unknown> | null {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? Object.fromEntries(Object.entries(value)) : null;
}

async function verifiedSource(ctx: ActionCtx, target: LayeredGenerationTarget, account: string): Promise<{
  arabicText: string; publisher: boolean; publisherDigests: string[];
}> {
  const receipts = await ctx.runQuery(internal.layeredTranslation.sourceArtifacts, { target, account });
  if (!receipts) throw new Error("AI_SOURCE_UNAVAILABLE");
  const json = (artifact: Artifact) => readVerifiedJSON(artifact, async () => {
    if ("storage" in artifact) {
      const bytes = await readLayeredR2(artifact);
      if (bytes) return bytes;
    } else {
      const blob = await ctx.storage.get(artifact.storageId);
      if (blob?.size === artifact.byteSize) return new Uint8Array(await blob.arrayBuffer());
    }
    throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
  });
  const [index, pack] = await Promise.all([json(receipts.index), json(receipts.pack)]);
  const indexRow = Array.isArray(index) ? record(index[receipts.row]) : null;
  const passage = Array.isArray(pack) ? record(pack[receipts.row]) : null;
  if (indexRow?.canonicalId !== target.canonicalId || passage?.canonicalId !== target.canonicalId ||
    typeof passage.text !== "string" || !passage.text.trim()) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
  let publisher = false;
  for (const layer of receipts.publishers) {
    for (const artifact of layer.indexes) {
      const rows = await json(artifact);
      if (!Array.isArray(rows)) throw new Error("AI_SOURCE_ARTIFACT_UNAVAILABLE");
      publisher ||= rows.some(row => record(row)?.canonicalId === target.canonicalId);
    }
  }
  return { arabicText: passage.text, publisher, publisherDigests: receipts.publishers.map(({ digest }) => digest) };
}

const sameDigests = (a: readonly string[], b: readonly string[]) =>
  a.length === b.length && a.every((value, index) => value === b[index]);

export const approveProcessing = internalAction({
  args: { ...artifactArgs, termsReceipt: v.string(), expiresAt: v.number() },
  returns: v.id("v2TranslationProcessingGrants"),
  handler: async (ctx, { target, account, termsReceipt, expiresAt }): Promise<Id<"v2TranslationProcessingGrants">> => {
    if (!SHA256.test(termsReceipt) || !supportsV2GenerationLocale(target.locale)) throw new Error("AI_PROCESSING_DENIED");
    const source = await verifiedSource(ctx, target, account);
    if (source.publisher) throw new Error("AI_PUBLISHER_AVAILABLE");
    return await ctx.runMutation(internal.layeredTranslation.recordApproval, {
      target, account, termsReceipt, expiresAt, publisherDigests: source.publisherDigests,
      originalRevision: await translationTextDigest(source.arabicText),
    });
  },
});

export const recordApproval = internalMutation({
  args: { ...artifactArgs, termsReceipt: v.string(), expiresAt: v.number(),
    publisherDigests: v.array(v.string()), originalRevision: v.string() },
  returns: v.id("v2TranslationProcessingGrants"),
  handler: async (ctx, { target, account, termsReceipt, expiresAt, publisherDigests, originalRevision }) => {
    const binding = await sourceBinding(ctx, target, account);
    if (binding.state !== "bound" || !sameDigests(publisherDigests, binding.publishers.map(row => row.digest)) ||
      !Number.isSafeInteger(expiresAt) || expiresAt <= Date.now() || expiresAt > binding.delivery.expiresAt ||
      !SHA256.test(termsReceipt) || !SHA256.test(originalRevision) || !supportsV2GenerationLocale(target.locale)) {
      throw new Error("AI_PROCESSING_DENIED");
    }
    const { release } = binding;
    const prior = await sourceFor(ctx, release._id, target.canonicalId);
    const originalKey = await translationTextDigest(JSON.stringify([
      3, release.manifest.collectionId, release.manifest.edition.editionId,
      release.manifestSHA256, target.canonicalId, originalRevision,
    ]));
    if (prior && (prior.originalKey !== originalKey || prior.originalRevision !== originalRevision)) {
      throw new Error("AI_SOURCE_CHANGED");
    }
    const sourceId = prior?._id ?? await ctx.db.insert("v2TranslationSources", {
      releaseId: release._id, canonicalId: target.canonicalId, originalKey, originalRevision,
      passageNumber: "", publishedLocales: [],
    });
    const existing = await latestLayeredGrant(ctx, sourceId, account, target.locale);
    if (existing && existing.revokedAt === undefined && existing.termsReceipt === termsReceipt &&
      existing.expiresAt === expiresAt && sameDigests(existing.publisherDigests ?? [], publisherDigests)) return existing._id;
    return ctx.db.insert("v2TranslationProcessingGrants", {
      sourceId, locale: target.locale, processorModel: GENERATION_MODEL, termsReceipt, permitsPrivateDisplay: true,
      expiresAt, layeredAccount: account, publisherDigests,
    });
  },
});

function latestLayeredGrant(ctx: QueryCtx, sourceId: Id<"v2TranslationSources">, account: string, locale: string) {
  return ctx.db.query("v2TranslationProcessingGrants").withIndex("by_source_account_locale_model", q =>
    q.eq("sourceId", sourceId).eq("layeredAccount", account).eq("locale", locale).eq("processorModel", GENERATION_MODEL),
  ).order("desc").first();
}

export async function layeredProcessingContext(ctx: QueryCtx, target: LayeredGenerationTarget, account: string) {
  const binding = await sourceBinding(ctx, target, account);
  if (binding.state !== "bound") return binding;
  const source = await sourceFor(ctx, binding.release._id, target.canonicalId);
  const grant = source && await latestLayeredGrant(ctx, source._id, account, target.locale);
  if (!source || !grant || grant.revokedAt !== undefined || grant.expiresAt <= Date.now() ||
    !grant.publisherDigests || !sameDigests(grant.publisherDigests, binding.publishers.map(row => row.digest))) {
    return { state: "processing_denied" } as const;
  }
  return { state: "ready", grant: {
    grantId: grant._id, originalKey: source.originalKey, originalRevision: source.originalRevision,
    expiresAt: Math.min(grant.expiresAt, binding.delivery.expiresAt),
  } } as const;
}

export const processingContext = internalQuery({
  args: artifactArgs,
  handler: (ctx, { target, account }) => layeredProcessingContext(ctx, target, account),
});

export const readForProcessing = internalAction({
  args: { ...artifactArgs, grantId: v.id("v2TranslationProcessingGrants") },
  returns: v.object({ arabicText: v.string() }),
  handler: async (ctx, { target, account, grantId }): Promise<{ arabicText: string }> => {
    const before = await ctx.runQuery(internal.layeredTranslation.processingContext, { target, account });
    if (before.state !== "ready" || before.grant.grantId !== grantId) throw new Error("AI_PROCESSING_DENIED");
    const source = await verifiedSource(ctx, target, account);
    const after = await ctx.runQuery(internal.layeredTranslation.processingContext, { target, account });
    if (source.publisher || after.state !== "ready" || after.grant.grantId !== grantId ||
      after.grant.originalRevision !== await translationTextDigest(source.arabicText)) throw new Error("AI_SOURCE_CHANGED");
    return { arabicText: source.arabicText };
  },
});

export const inspectPublisher = action({
  args: { target: layeredGenerationTarget, expectedSubject: v.string() },
  returns: v.union(v.literal("publisher"), v.literal("publisher_missing"), v.literal("source_missing"),
    v.literal("source_changed"), v.literal("sign_in_required"), v.literal("temporary_failure")),
  handler: async (ctx, { target, expectedSubject }): Promise<
    "publisher" | "publisher_missing" | "source_missing" | "source_changed" | "sign_in_required" | "temporary_failure"
  > => {
    const identity = await optionalIdentity(ctx);
    if (!identity || identity.clerkId !== expectedSubject) return "sign_in_required";
    const { tokenIdentifier: account } = identity;
    const before = await ctx.runQuery(internal.layeredTranslation.processingContext, { target, account });
    if (before.state === "source_missing" || before.state === "source_changed") return before.state;
    try {
      const source = await verifiedSource(ctx, target, account);
      const after = await ctx.runQuery(internal.layeredTranslation.sourceArtifacts, { target, account });
      if (!after || !sameDigests(source.publisherDigests, after.publishers.map(layer => layer.digest))) {
        return "source_changed";
      }
      return source.publisher ? "publisher" : "publisher_missing";
    } catch {
      return "temporary_failure";
    }
  },
});
