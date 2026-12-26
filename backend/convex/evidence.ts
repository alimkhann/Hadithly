import { paginationOptsValidator } from "convex/server";
import { v } from "convex/values";
import { internal } from "./_generated/api";
import { internalMutation, internalQuery, mutation, query } from "./_generated/server";
import type { Doc, Id } from "./_generated/dataModel";
import type { MutationCtx, QueryCtx } from "./_generated/server";
import { requireIdentity } from "./lib/identity";
import { MAX_EVIDENCE_BYTES } from "./lib/evidencePolicy";
import { admitEvidenceRequest } from "./lib/evidenceAdmission";
import { appealAllowed } from "./lib/evidenceCasePolicy";
import { appendEvidenceAudit, automatedActor } from "./lib/evidenceAudit";
import { deleteContribution } from "./translations";
import { currentSharedRevision } from "./v2Translations";
import { MAX_SHARED_TRANSLATION_BYTES, v2SharedRevisionTarget, type V2SharedRevisionTarget } from "./lib/v2Translation";

const DAY = 24 * 60 * 60 * 1000;
export const DRAFT_EXPIRY_MS = 7 * DAY;
export const PROCESSING_EXPIRY_MS = 30 * DAY;
const fileMime = v.union(v.literal("image/jpeg"), v.literal("image/png"), v.literal("image/webp"), v.literal("application/pdf"));
const descriptor = v.union(
  v.object({ kind: v.literal("url"), clientItemKey: v.string(), url: v.string() }),
  v.object({ kind: v.literal("file"), clientItemKey: v.string(), declaredMime: fileMime, declaredSize: v.number(), declaredSha256: v.string(), displayName: v.string() }),
);

function normalizedUrl(raw: string): string {
  if (raw.length > 2048) throw new Error("Evidence URL is too long");
  let url: URL;
  try { url = new URL(raw.trim()); } catch { throw new Error("Evidence must be an HTTPS URL"); }
  if (url.protocol !== "https:" || !url.hostname || url.username || url.password) {
    throw new Error("Evidence must be an HTTPS URL without credentials");
  }
  url.hash = "";
  return url.href;
}

function displayName(raw: string): string {
  const name = raw.split(/[\\/]/).at(-1)?.trim() ?? "";
  if (!name || name.length > 100 || /[\x00-\x1f\x7f]/.test(name)) throw new Error("Invalid evidence filename");
  return name;
}

export function storageHashMatches(stored: string, declaredHex: string): boolean {
  if (/^[a-f0-9]{64}$/.test(stored)) return stored === declaredHex;
  try {
    const decoded = atob(stored);
    if (decoded.length !== 32) return false;
    const hex = [...decoded].map(character => character.charCodeAt(0).toString(16).padStart(2, "0")).join("");
    return hex === declaredHex;
  } catch { return false; }
}

async function currentUser(ctx: QueryCtx | MutationCtx) {
  const identity = await requireIdentity(ctx);
  const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", identity.clerkId)).unique();
  if (!user) throw new Error("Sign in is required to submit evidence");
  return user;
}

async function resolveHadith(ctx: QueryCtx | MutationCtx, target: string): Promise<Doc<"hadiths"> | null> {
  const directId = ctx.db.normalizeId("hadiths", target);
  if (directId) return await ctx.db.get(directId);
  const indexed = await ctx.db.query("hadiths")
    .withIndex("by_canonical_id", q => q.eq("canonicalId", target)).unique();
  if (indexed) return indexed;
  const [provider, collectionSlug, providerHadithId, extra] = target.split(":");
  if (extra !== undefined || !collectionSlug || !providerHadithId ||
      (provider !== "sunnah_now" && provider !== "sunnah_com" && provider !== "local_dump")) return null;
  return await ctx.db.query("hadiths")
    .withIndex("by_provider_ref", q => q.eq("provider", provider)
      .eq("collectionSlug", collectionSlug).eq("providerHadithId", providerHadithId))
    .unique();
}

async function requireMatchingReplacement(ctx: QueryCtx | MutationCtx, replacementId: Id<"translations"> | undefined, hadithId: Id<"hadiths"> | undefined, language: string) {
  if (replacementId === undefined) return;
  const replacement = await ctx.db.get(replacementId);
  if (!replacement || replacement.hadithId !== hadithId || replacement.language !== language) throw new Error("Replacement translation does not match");
}

async function ownDraft(ctx: QueryCtx | MutationCtx, submissionId: Id<"communitySubmissions">) {
  const user = await currentUser(ctx);
  const submission = await ctx.db.get(submissionId);
  if (!submission || submission.submittedBy !== user._id) throw new Error("Evidence draft not found");
  return { user, submission };
}

function sameV2Passage(a: V2SharedRevisionTarget, b: V2SharedRevisionTarget): boolean {
  return a.collectionSlug === b.collectionSlug && a.contentVersion === b.contentVersion &&
    a.canonicalId === b.canonicalId && a.locale === b.locale && a.originalRevision === b.originalRevision;
}

function sameV2Target(a: V2SharedRevisionTarget, b: V2SharedRevisionTarget): boolean {
  return a.revisionId === b.revisionId && sameV2Passage(a, b);
}

async function requireCurrentV2Target(ctx: QueryCtx, target: V2SharedRevisionTarget) {
  if (!await currentSharedRevision(ctx, target)) throw new Error("V2_TRANSLATION_REVISION_CHANGED");
}

function snapshot(submission: { _id: Id<"communitySubmissions">; status: string; proposedContent: string; expiresAt?: number }, items: Array<{ _id: Id<"evidenceItems">; clientItemKey: string; state: string; retryable?: boolean; source: { kind: string; url?: string; displayName?: string; declaredMime?: string; declaredSize?: number; size?: number } }>) {
  return {
    submissionId: submission._id,
    status: submission.status === "v2_evidence_ready" ? "evidence_ready" : submission.status,
    proposedContent: submission.proposedContent,
    expiresAt: submission.expiresAt ?? null,
    items: items.map(item => ({ itemId: item._id, clientItemKey: item.clientItemKey, kind: item.source.kind, state: item.state, retryable: item.state === "failed" && item.retryable === true, url: item.source.url ?? null, displayName: item.source.displayName ?? null, declaredMime: item.source.declaredMime ?? null, declaredSize: item.source.declaredSize ?? null, size: item.source.size ?? null })),
  };
}

export const createEvidenceDraft = mutation({
  args: {
    hadithInternalId: v.optional(v.string()), v2Target: v.optional(v2SharedRevisionTarget),
    expectedSubject: v.optional(v.string()), language: v.string(), proposedContent: v.string(),
    replacesTranslationId: v.optional(v.id("translations")),
    legacySubmissionId: v.optional(v.id("communitySubmissions")),
    draftKey: v.string(), items: v.array(descriptor),
  },
  handler: async (ctx, args) => {
    const user = await currentUser(ctx);
    const now = Date.now();
    const { v2Target, hadithInternalId } = args;
    if (v2Target) {
      if (hadithInternalId !== undefined || args.legacySubmissionId || args.replacesTranslationId ||
        args.language !== v2Target.locale) throw new Error("INVALID_V2_CORRECTION_TARGET");
      if (args.expectedSubject !== user.clerkId) throw new Error("V2_CORRECTION_ACCOUNT_CHANGED");
    } else {
      if (hadithInternalId === undefined) throw new Error("Unknown hadith");
      if (args.expectedSubject !== undefined && args.expectedSubject !== user.clerkId) throw new Error("EVIDENCE_DRAFT_ACCOUNT_CHANGED");
    }
    if (!/^[A-Za-z0-9_-]{8,100}$/.test(args.draftKey)) throw new Error("Invalid draft key");
    const existing = await ctx.db.query("communitySubmissions").withIndex("by_submitter_draft_key", q => q.eq("submittedBy", user._id).eq("draftKey", args.draftKey)).unique();
    if (existing) {
      if (v2Target) {
        if (!existing.v2Target || !sameV2Target(existing.v2Target, v2Target)) throw new Error("Draft key belongs to another translation");
      } else {
        const hadith = hadithInternalId === undefined ? null : await resolveHadith(ctx, hadithInternalId);
        const isLegacyRetry = existing.legacyStatus !== undefined && args.legacySubmissionId === existing._id;
        if (existing.v2Target || !hadith || existing.hadithId !== hadith._id || existing.language !== args.language.trim() ||
          (args.legacySubmissionId !== undefined && !isLegacyRetry) ||
          (!isLegacyRetry && existing.replacesTranslationId !== args.replacesTranslationId)) {
          throw new Error("Draft key belongs to another translation");
        }
        if (isLegacyRetry) await requireMatchingReplacement(ctx, args.replacesTranslationId, hadith._id, existing.language);
      }
      const items = await ctx.db.query("evidenceItems").withIndex("by_submission", q => q.eq("submissionId", existing._id)).collect();
      return snapshot(existing, items);
    }
    await admitEvidenceRequest(ctx, user._id, "submission");
    if (!args.legacySubmissionId) {
      const recent = await ctx.db.query("communitySubmissions")
        .withIndex("by_submitter_created", q => q.eq("submittedBy", user._id).gte("createdAt", now - DAY))
        .take(5);
      if (recent.length >= 5) throw new Error("Daily evidence submission limit reached");
    }
    if (args.items.length < 1 || args.items.length > 3) throw new Error("One to three evidence items are required");
    if (new Set(args.items.map(item => item.clientItemKey)).size !== args.items.length || args.items.some(item => !/^[A-Za-z0-9_-]{8,100}$/.test(item.clientItemKey))) throw new Error("Evidence item keys must be unique");
    const content = args.proposedContent.trim();
    if (!content || [...content].length > 10_000 ||
      v2Target && new TextEncoder().encode(content).byteLength > MAX_SHARED_TRANSLATION_BYTES) {
      throw new Error("Invalid translation length");
    }
    const hadith = hadithInternalId === undefined ? null : await resolveHadith(ctx, hadithInternalId);
    const hadithId = hadith?._id;
    if (v2Target) await requireCurrentV2Target(ctx, v2Target);
    else if (!hadithId) throw new Error("Unknown hadith");
    const language = args.language.trim();
    if (!/^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$/.test(language)) throw new Error("Invalid language");
    await requireMatchingReplacement(ctx, args.replacesTranslationId, hadithId, language);
    const normalized = args.items.map(item => item.kind === "url"
      ? { ...item, url: normalizedUrl(item.url) }
      : { ...item, displayName: displayName(item.displayName) });
    for (const item of normalized) {
      if (item.kind === "file" && (!Number.isInteger(item.declaredSize) || item.declaredSize < 1 || item.declaredSize > MAX_EVIDENCE_BYTES)) throw new Error("Evidence file exceeds the 10 MB limit");
      if (item.kind === "file" && !/^[a-f0-9]{64}$/.test(item.declaredSha256)) throw new Error("Invalid evidence file checksum");
    }
    const urls = normalized.filter(item => item.kind === "url").map(item => item.url);
    if (new Set(urls).size !== urls.length) throw new Error("Duplicate evidence URL");
    let submissionId: Id<"communitySubmissions">;
    if (args.legacySubmissionId) {
      const { submission } = await ownDraft(ctx, args.legacySubmissionId);
      if (submission.hadithId !== hadithId || submission.language !== language || submission.status !== "legacy_evidence_missing") throw new Error("Legacy proposal cannot be upgraded");
      submissionId = submission._id;
      await ctx.db.patch(submissionId, { proposedContent: content, status: "draft", draftKey: args.draftKey, expiresAt: now + DRAFT_EXPIRY_MS,
        legacyStatus: submission.legacyStatus ?? submission.status });
    } else {
      submissionId = await ctx.db.insert("communitySubmissions", { hadithId, v2Target, language, submittedBy: user._id, proposedContent: content, replacesTranslationId: args.replacesTranslationId, status: "draft", draftKey: args.draftKey, expiresAt: now + DRAFT_EXPIRY_MS, createdAt: now });
    }
    const items = [];
    for (const item of normalized) {
      const source = item.kind === "url"
        ? { kind: "url" as const, url: item.url }
        : { kind: "file" as const, declaredMime: item.declaredMime, declaredSize: item.declaredSize, declaredSha256: item.declaredSha256, displayName: item.displayName };
      const state = item.kind === "url" ? "pending_safe_fetch" as const : "reserved" as const;
      const itemId = await ctx.db.insert("evidenceItems", { submissionId, ownerUserId: user._id, clientItemKey: item.clientItemKey, source, state, uploadAttempts: 0, createdAt: now, updatedAt: now });
      items.push({ _id: itemId, clientItemKey: item.clientItemKey, state, source });
    }
    return snapshot({ _id: submissionId, status: "draft", proposedContent: content, expiresAt: now + DRAFT_EXPIRY_MS }, items);
  },
});

async function projectOwnDraft(ctx: QueryCtx, submission: Doc<"communitySubmissions">) {
    const items = await ctx.db.query("evidenceItems").withIndex("by_submission", q => q.eq("submissionId", submission._id)).collect();
    const provenance = await ctx.db.query("evidenceProvenance").withIndex("by_submission", q => q.eq("submissionId", submission._id)).collect();
    const appeal = await ctx.db.query("evidenceAppeals").withIndex("by_submission", q => q.eq("submissionId", submission._id)).first();
    const available = appealAllowed(submission.status, submission.expiresAt, !!appeal && appeal.status !== "not_requested", Date.now()) &&
      (!submission.v2Target || !!await currentSharedRevision(ctx, submission.v2Target));
    return { ...snapshot(submission, items), citations: provenance.flatMap(row => row.status === "verified" && row.citation ? [row.citation] : []),
      appeal: { available, deadline: submission.expiresAt ?? null, status: appeal?.status ?? "not_requested" } };
}
export const getOwnEvidenceDraft = query({
  args: { submissionId: v.id("communitySubmissions") },
  handler: async (ctx, args) => {
    const user = await currentUser(ctx), submission = await ctx.db.get(args.submissionId);
    if (!submission) return { submissionId: args.submissionId, status: "expired", proposedContent: "", expiresAt: null, items: [], citations: [], appeal: { available: false, deadline: null, status: "not_requested" } };
    if (submission.submittedBy !== user._id) throw new Error("Evidence draft not found");
    return projectOwnDraft(ctx, submission);
  },
});

export const getOwnEvidenceForTarget = query({
  args: { hadithInternalId: v.optional(v.string()), v2Target: v.optional(v2SharedRevisionTarget), language: v.string() },
  handler: async (ctx, args) => {
    const user = await currentUser(ctx);
    const target = args.v2Target;
    if (target) {
      if (args.hadithInternalId !== undefined || args.language !== target.locale) return null;
      const rows = await ctx.db.query("communitySubmissions").withIndex("by_owner_v2_revision", q =>
        q.eq("submittedBy", user._id).eq("v2Target.revisionId", target.revisionId),
      ).order("desc").take(10);
      const submission = rows.find(row => row.v2Target && sameV2Target(row.v2Target, target) &&
        row.status !== "draft" && row.status !== "expired" && (row.expiresAt ?? Number.MAX_SAFE_INTEGER) > Date.now());
      if (submission) return projectOwnDraft(ctx, submission);
      const revision = await ctx.db.get("v2TranslationRevisions", target.revisionId);
      const grant = revision ? await ctx.db.get("v2TranslationSharingGrants", revision.grantId) : null;
      const acceptedId = grant?.correction?.publicationId ? grant.correction.submissionId : undefined;
      const accepted = acceptedId ? await ctx.db.get("communitySubmissions", acceptedId) : null;
      if (accepted?.submittedBy === user._id && accepted.status === "approved" && accepted.v2Target &&
        sameV2Passage(accepted.v2Target, target)) return projectOwnDraft(ctx, accepted);
      return null;
    }
    const hadith = args.hadithInternalId === undefined ? null : await resolveHadith(ctx, args.hadithInternalId);
    if (!hadith) return null;
    const rows = await ctx.db.query("communitySubmissions").withIndex("by_owner_target", q => q.eq("submittedBy", user._id).eq("hadithId", hadith._id).eq("language", args.language)).order("desc").take(10);
    const submission = rows.find(row => !["expired", "draft", "legacy_evidence_missing"].includes(row.status));
    return submission ? projectOwnDraft(ctx, submission) : null;
  },
});

export const getOwnLegacyProposal = query({
  args: { hadithInternalId: v.string(), language: v.string() },
  handler: async (ctx, args) => {
    const user = await currentUser(ctx);
    const hadith = await resolveHadith(ctx, args.hadithInternalId);
    if (!hadith) return null;
    const proposals = ctx.db.query("communitySubmissions")
      .withIndex("by_owner_target", q => q.eq("submittedBy", user._id).eq("hadithId", hadith._id).eq("language", args.language))
      .order("desc");
    let firstAtLatestTime: Doc<"communitySubmissions"> | null = null;
    for await (const proposal of proposals) {
      if (firstAtLatestTime && proposal.createdAt < firstAtLatestTime.createdAt) break;
      if (proposal.status === "legacy_evidence_missing") firstAtLatestTime = proposal;
    }
    return firstAtLatestTime ? { submissionId: firstAtLatestTime._id, proposedContent: firstAtLatestTime.proposedContent } : null;
  },
});

export const replaceEvidenceSlot = mutation({
  args: { submissionId: v.id("communitySubmissions"), itemId: v.id("evidenceItems"), descriptor },
  handler: async (ctx, args) => {
    const { submission } = await ownDraft(ctx, args.submissionId);
    if (submission.status !== "draft" || (submission.expiresAt ?? 0) <= Date.now()) throw new Error("Evidence draft is closed");
    const item = await ctx.db.get(args.itemId);
    if (!item || item.submissionId !== submission._id) throw new Error("Evidence item not found");
    if (item.source.kind === "file" && item.source.storageId) await ctx.storage.delete(item.source.storageId);
    const source = args.descriptor.kind === "url"
      ? { kind: "url" as const, url: normalizedUrl(args.descriptor.url) }
      : { kind: "file" as const, declaredMime: args.descriptor.declaredMime, declaredSize: args.descriptor.declaredSize, declaredSha256: args.descriptor.declaredSha256, displayName: displayName(args.descriptor.displayName) };
    if (source.kind === "file" && (!Number.isInteger(source.declaredSize) || source.declaredSize < 1 || source.declaredSize > MAX_EVIDENCE_BYTES)) throw new Error("Evidence file exceeds the 10 MB limit");
    if (source.kind === "file" && !/^[a-f0-9]{64}$/.test(source.declaredSha256)) throw new Error("Invalid evidence file checksum");
    await ctx.db.patch(item._id, { source, state: source.kind === "url" ? "pending_safe_fetch" : "reserved", processingAttempts: 0, processingLease: undefined, retryable: undefined, updatedAt: Date.now() });
    return true;
  },
});

export const finalizeEvidenceDraft = mutation({
  args: { submissionId: v.id("communitySubmissions"), contributionConsentVersion: v.optional(v.literal("e3-contribution-v1")) },
  handler: async (ctx, args) => {
    const { submission } = await ownDraft(ctx, args.submissionId);
    if (submission.status === "awaiting_processing") return { status: "awaiting_processing" as const };
    if (submission.status !== "draft" || (submission.expiresAt ?? 0) <= Date.now()) throw new Error("Evidence draft is closed");
    if (submission.v2Target) {
      if (!args.contributionConsentVersion) throw new Error("Contribution consent is required");
      await requireCurrentV2Target(ctx, submission.v2Target);
    }
    const items = await ctx.db.query("evidenceItems").withIndex("by_submission", q => q.eq("submissionId", submission._id)).collect();
    if (items.length < 1 || items.length > 3 || items.some(item => item.state !== "quarantined_unscanned" && item.state !== "pending_safe_fetch")) throw new Error("All evidence must finish uploading");
    const identities = items.map(item => item.source.kind === "url" ? `url:${item.source.url}` : `file:${item.source.sha256 ?? ""}`);
    if (new Set(identities).size !== identities.length) throw new Error("Duplicate evidence");
    await ctx.db.patch(submission._id, { status: "awaiting_processing", contributionConsentVersion: args.contributionConsentVersion, expiresAt: Date.now() + PROCESSING_EXPIRY_MS });
    for (const item of items) {
      await ctx.db.patch(item._id, { processingQueued: true });
    }
    await ctx.scheduler.runAfter(0, internal.evidenceProcessing.dispatchPending, {});
    return { status: "awaiting_processing" as const };
  },
});

export async function deleteEvidenceForSubmission(ctx: MutationCtx, submissionId: Id<"communitySubmissions">) {
  const revisions = await ctx.db.query("evidencePublicationRevisions").withIndex("by_submission", q => q.eq("submissionId", submissionId)).collect();
  for (const revision of revisions) {
    if (!revision.translationId) continue;
    const translation = await ctx.db.get(revision.translationId);
    if (translation) await deleteContribution(ctx, translation);
    const reports = await ctx.db.query("translationReports").withIndex("by_translation", q => q.eq("translationId", revision.translationId!)).collect();
    for (const report of reports) await ctx.db.delete(report._id);
  }
  const cases = await ctx.db.query("evidenceCases").withIndex("by_submission", q => q.eq("target.submissionId", submissionId)).collect();
  for (const row of cases) {
    const reports = await ctx.db.query("translationReports").withIndex("by_case", q => q.eq("caseId", row._id)).collect();
    for (const report of reports) await ctx.db.delete(report._id);
    await ctx.db.delete(row._id);
  }
  const submission = await ctx.db.get(submissionId);
  if (submission?.v2Target) {
    const grants = ctx.db.query("v2TranslationSharingGrants").withIndex("by_correction_approval", q =>
      q.eq("correction.submissionId", submissionId),
    );
    for await (const grant of grants) {
      const revision = await ctx.db.query("v2TranslationRevisions").withIndex("by_grant", q =>
        q.eq("grantId", grant._id),
      ).unique();
      if (revision) {
        const head = await ctx.db.query("v2TranslationHeads").withIndex("by_original_and_locale", q =>
          q.eq("originalKey", revision.originalKey).eq("locale", revision.locale),
        ).unique();
        if (head?.revisionId === revision._id) await ctx.db.delete("v2TranslationHeads", head._id);
        await ctx.db.delete("v2TranslationRevisions", revision._id);
      }
      await ctx.db.insert("retiredTranslationApprovals", { approvalReceipt: grant.approvalReceipt });
      await ctx.db.delete("v2TranslationSharingGrants", grant._id);
    }
  }
  if (submission?.auditReceipt) await appendEvidenceAudit(ctx, { receipt: submission.auditReceipt, actor: automatedActor, reason: "withdrawal", before: submission.status, after: "deleted", models: [] });
  for (const table of ["evidenceProvenance", "evidenceLicenseAssessments", "evidenceReviewPasses", "evidencePublicationRevisions", "evidenceReviewJobs", "evidenceDeletionStates", "evidenceAbuseEvents", "evidencePermissionGrants", "evidenceSourceDependencies", "evidenceAppeals"] as const) {
    const rows = await ctx.db.query(table).withIndex("by_submission", q => q.eq("submissionId", submissionId)).collect();
    for (const row of rows) await ctx.db.delete(row._id);
  }
  const extractions = await ctx.db.query("evidenceExtractions").withIndex("by_submission", q => q.eq("submissionId", submissionId)).collect();
  for (const extraction of extractions) {
    if (extraction.sourceStorageId) await ctx.storage.delete(extraction.sourceStorageId);
    await ctx.db.delete(extraction._id);
  }
  const items = await ctx.db.query("evidenceItems").withIndex("by_submission", q => q.eq("submissionId", submissionId)).collect();
  for (const item of items) {
    if (item.source.kind === "file") {
      if (item.source.storageId) await ctx.storage.delete(item.source.storageId);
      else if (item.state === "reserved") {
        await ctx.db.insert("evidenceUploadTombstones", {
          declaredMime: item.source.declaredMime,
          declaredSize: item.source.declaredSize,
          declaredSha256: item.source.declaredSha256,
          slotCreatedAt: item.createdAt,
          expiresAt: Date.now() + 3 * DAY,
        });
      }
    }
    await ctx.db.delete(item._id);
  }
}

export const deleteEvidenceDraft = mutation({
  args: { submissionId: v.id("communitySubmissions") },
  handler: async (ctx, args) => {
    const user = await currentUser(ctx), submission = await ctx.db.get(args.submissionId);
    if (!submission) return true;
    if (submission.submittedBy !== user._id) throw new Error("Evidence draft not found");
    const withdrawableV2 = submission.v2Target && submission.status === "approved";
    if (!withdrawableV2 && !["draft", "awaiting_processing", "evidence_ready", "v2_evidence_ready", "processing_failed", "infected", "expired", "under_review", "review_unavailable", "held", "needs_admin", "rejected", "revoked"].includes(submission.status)) throw new Error("Evidence submission cannot be deleted here");
    await deleteEvidenceForSubmission(ctx, submission._id);
    await ctx.db.delete(submission._id);
    return true;
  },
});

export const authorizeUpload = internalQuery({
  args: { clerkId: v.string(), submissionId: v.string(), itemId: v.string() },
  handler: async (ctx, args) => {
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", args.clerkId)).unique();
    const submissionId = ctx.db.normalizeId("communitySubmissions", args.submissionId);
    const itemId = ctx.db.normalizeId("evidenceItems", args.itemId);
    if (!user || !submissionId || !itemId) throw new Error("Evidence upload not found");
    const submission = await ctx.db.get(submissionId);
    const item = await ctx.db.get(itemId);
    if (!submission || !item || submission.submittedBy !== user._id || item.submissionId !== submissionId || submission.status !== "draft" || (submission.expiresAt ?? 0) <= Date.now() || item.source.kind !== "file") throw new Error("Evidence upload not found");
    if (submission.v2Target) await requireCurrentV2Target(ctx, submission.v2Target);
    if (item.state !== "quarantined_unscanned" && item.uploadAttempts >= 5) throw new Error("Evidence upload retry limit reached");
    return { declaredMime: item.source.declaredMime, declaredSize: item.source.declaredSize, declaredSha256: item.source.declaredSha256, state: item.state };
  },
});

export const bindUpload = internalMutation({
  args: { clerkId: v.string(), submissionId: v.string(), itemId: v.string(), storageId: v.id("_storage") },
  handler: async (ctx, args) => {
    const user = await ctx.db.query("users").withIndex("by_clerk_id", q => q.eq("clerkId", args.clerkId)).unique();
    const submissionId = ctx.db.normalizeId("communitySubmissions", args.submissionId);
    const itemId = ctx.db.normalizeId("evidenceItems", args.itemId);
    if (!user || !submissionId || !itemId) throw new Error("Evidence upload not found");
    const submission = await ctx.db.get(submissionId);
    const item = await ctx.db.get(itemId);
    if (!submission || !item || submission.submittedBy !== user._id || item.submissionId !== submissionId || submission.status !== "draft" || (submission.expiresAt ?? 0) <= Date.now() || item.state !== "reserved" || item.source.kind !== "file") throw new Error("Evidence upload is no longer available");
    if (submission.v2Target) await requireCurrentV2Target(ctx, submission.v2Target);
    await ctx.db.patch(itemId, { state: "validating", source: { ...item.source, storageId: args.storageId }, uploadAttempts: item.uploadAttempts + 1, updatedAt: Date.now() });
  },
});

export const completeUpload = internalMutation({
  args: { itemId: v.string(), storageId: v.id("_storage"), verifiedMime: v.string(), sha256: v.string(), size: v.number(), width: v.optional(v.number()), height: v.optional(v.number()), pageCount: v.optional(v.number()) },
  handler: async (ctx, args) => {
    const normalizedId = ctx.db.normalizeId("evidenceItems", args.itemId);
    if (!normalizedId) throw new Error("Evidence item not found");
    const item = await ctx.db.get(normalizedId);
    if (!item || item.state !== "validating" || item.source.kind !== "file" || item.source.storageId !== args.storageId) throw new Error("Evidence upload is no longer available");
    const siblings = await ctx.db.query("evidenceItems").withIndex("by_submission", q => q.eq("submissionId", item.submissionId)).collect();
    if (siblings.some(other => other._id !== item._id && other.source.kind === "file" && other.source.sha256 === args.sha256)) throw new Error("Duplicate evidence file");
    await ctx.db.patch(item._id, { state: "quarantined_unscanned", source: { ...item.source, verifiedMime: args.verifiedMime, sha256: args.sha256, size: args.size, width: args.width, height: args.height, pageCount: args.pageCount }, updatedAt: Date.now() });
  },
});

export const failUpload = internalMutation({
  args: { itemId: v.string(), storageId: v.id("_storage") },
  handler: async (ctx, args) => {
    const normalizedId = ctx.db.normalizeId("evidenceItems", args.itemId);
    if (!normalizedId) return;
    const item = await ctx.db.get(normalizedId);
    if (!item || item.source.kind !== "file" || item.source.storageId !== args.storageId) return;
    await ctx.storage.delete(args.storageId);
    await ctx.db.patch(item._id, { state: "invalid", source: { kind: "file", declaredMime: item.source.declaredMime, declaredSize: item.source.declaredSize, declaredSha256: item.source.declaredSha256, displayName: item.source.displayName }, updatedAt: Date.now() });
  },
});

export const expireEvidence = internalMutation({
  args: {},
  handler: async ctx => {
    let expired = 0;
    let remaining = false;
    for (const status of ["draft", "awaiting_processing", "evidence_ready", "v2_evidence_ready", "processing_failed", "infected", "under_review", "review_unavailable", "held", "needs_admin", "rejected", "revoked"] as const) {
      const rows = await ctx.db.query("communitySubmissions").withIndex("by_status_expiry", q => q.eq("status", status).lte("expiresAt", Date.now())).take(25);
      remaining = remaining || rows.length === 25;
      for (const row of rows) {
        await deleteEvidenceForSubmission(ctx, row._id);
        await ctx.db.delete(row._id);
        expired += 1;
      }
    }
    const oldExpired = await ctx.db.query("communitySubmissions").withIndex("by_status", q => q.eq("status", "expired")).take(25);
    for (const row of oldExpired) { await deleteEvidenceForSubmission(ctx, row._id); await ctx.db.delete(row._id); }
    remaining = remaining || oldExpired.length === 25;
    if (remaining) await ctx.scheduler.runAfter(0, internal.evidence.expireEvidence, {});
    return expired;
  },
});

/** Covers a crash after storage.store but before the slot records its ID. */
export const sweepStorageOrphans = internalMutation({
  args: { nowMs: v.optional(v.number()) },
  handler: async (ctx, args) => {
    const now = args.nowMs ?? Date.now();
    const state = await ctx.db.query("evidenceCleanupCursor").withIndex("by_name", q => q.eq("name", "storage_orphans")).unique();
    const page = await ctx.db.system.query("_storage").paginate({ numItems: 50, cursor: state?.cursor ?? null });
    let deleted = 0;
    for (const file of page.page) {
      if (now - file._creationTime < 2 * 60 * 60 * 1000) continue;
      if (file.contentType === "application/x-hadithly-feedback-media") {
        const reference = await ctx.db.query("feedbackLocalMedia").withIndex("by_storage", q => q.eq("storageId", file._id)).first();
        if (!reference) { await ctx.storage.delete(file._id); deleted++; }
        continue;
      }
      if (file.contentType === "application/x-hadithly-evidence-source") {
        const reference = await ctx.db.query("evidenceExtractions").withIndex("by_source_storage", q => q.eq("sourceStorageId", file._id)).first();
        if (!reference) { await ctx.storage.delete(file._id); deleted++; }
        continue;
      }
      const [evidenceRef, offlineRef] = await Promise.all([
        ctx.db.query("evidenceItems").withIndex("by_storage_id", q => q.eq("source.storageId", file._id)).first(),
        ctx.db.query("offlineArtifacts").withIndex("by_storage_id", q => q.eq("storageId", file._id)).first(),
      ]);
      if (evidenceRef || offlineRef) continue;
      if (file.contentType && !["image/jpeg", "image/png", "image/webp", "application/pdf"].includes(file.contentType)) continue;
      const possibleSlots = await ctx.db.query("evidenceItems")
        .withIndex("by_reserved_size", q => q.eq("state", "reserved").eq("source.declaredSize", file.size))
        .take(20);
      const belongsToEvidence = possibleSlots.some(slot => slot.source.kind === "file" &&
        (!file.contentType || slot.source.declaredMime === file.contentType) && slot.createdAt <= file._creationTime &&
        file._creationTime - slot.createdAt < DRAFT_EXPIRY_MS && storageHashMatches(file.sha256, slot.source.declaredSha256));
      const tombstones = await ctx.db.query("evidenceUploadTombstones")
        .withIndex("by_size", q => q.eq("declaredSize", file.size)).take(20);
      const belongsToDeletedEvidence = tombstones.some(row => row.expiresAt > now &&
        (!file.contentType || row.declaredMime === file.contentType) &&
        row.slotCreatedAt <= file._creationTime && file._creationTime - row.slotCreatedAt < DRAFT_EXPIRY_MS && storageHashMatches(file.sha256, row.declaredSha256));
      if (!belongsToEvidence && !belongsToDeletedEvidence) continue;
      await ctx.storage.delete(file._id);
      deleted += 1;
    }
    const oldTombstones = await ctx.db.query("evidenceUploadTombstones")
      .withIndex("by_expiry", q => q.lt("expiresAt", now)).take(25);
    for (const tombstone of oldTombstones) await ctx.db.delete(tombstone._id);
    const cursor = page.isDone ? undefined : page.continueCursor;
    if (state) await ctx.db.patch(state._id, { cursor, updatedAt: now });
    else await ctx.db.insert("evidenceCleanupCursor", { name: "storage_orphans", cursor, updatedAt: now });
    return { scanned: page.page.length, deleted, isDone: page.isDone };
  },
});

export const migrateLegacySubmissions = internalMutation({
  args: { paginationOpts: paginationOptsValidator },
  handler: async (ctx, args) => {
    const result = await ctx.db.query("communitySubmissions").paginate(args.paginationOpts);
    let migrated = 0;
    for (const row of result.page) {
      if (row.draftKey || row.legacyStatus) continue;
      await ctx.db.patch(row._id, { legacyStatus: row.status, ...(row.status === "approved" ? {} : { status: "legacy_evidence_missing" as const }) });
      migrated += 1;
    }
    return { migrated, continueCursor: result.continueCursor, isDone: result.isDone };
  },
});

export const countLiveCommunityTranslations = internalQuery({
  args: {},
  handler: async ctx => {
    const rows = await ctx.db.query("translations").withIndex("by_source_status", q => q.eq("source", "community").eq("status", "live")).collect();
    return rows.length;
  },
});

/** Flags historical public community text without changing its visibility. */
export const markLegacyCommunityTranslations = internalMutation({
  args: { paginationOpts: paginationOptsValidator },
  handler: async (ctx, args) => {
    const page = await ctx.db.query("translations").withIndex("by_source_status", q => q.eq("source", "community").eq("status", "live")).paginate(args.paginationOpts);
    let flagged = 0;
    for (const row of page.page) {
      if (row.legacyEvidenceMissing === true) continue;
      await ctx.db.patch(row._id, { legacyEvidenceMissing: true });
      flagged += 1;
    }
    return { flagged, continueCursor: page.continueCursor, isDone: page.isDone };
  },
});
