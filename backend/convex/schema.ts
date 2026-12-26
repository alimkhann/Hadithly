import { readerVolumeLayoutFields } from "./lib/legacyReaderVolume";
import { collectionOutlineStorage } from "./lib/outlineStorage";
import { syncStreamSlot } from "./lib/librarySyncPolicy";
import { purchaseAccess } from "./lib/revenueCat";
import { defineSchema, defineTable } from "convex/server";
import { v } from "convex/values";
import {
  authenticityClaimValidator,
  providerValidator,
} from "./lib/contentPolicy";
import { licenseTermsValidator } from "./lib/contentLicense";
import { contentReleaseFields, offlineReleaseGrantScope } from "./lib/contentRelease";
import { layeredArtifactAuthorityFields, layeredArtifactBucketFields, layeredGrantScope, layeredHeadingSummary, layeredReleaseFields, passageLocation, registeredLayerObject } from "./lib/layeredRelease";
import { layeredSearchIndex } from "./lib/layeredSearch";
import { corpusAddress, reviewedCrosswalk } from "./lib/layeredContentReferences";
import { v2GenerationJob } from "./lib/v2Generation";
import { approvedTranslationScope, comparisonAuthorization, comparisonEdition, comparisonReviewVerdict, derivedTranslationKind, translationSource, v2SharedRevisionTarget } from "./lib/v2Translation";
import { legacyReaderPreferencesValidator, readerPreferencesValidator } from "./lib/preferences";
import { readingPositionValidator } from "./lib/readingPositions";
import { permissionGrant, publicCitation, reviewPass, sourcePolicy } from "./lib/evidenceReviewPolicy";
import { caseReason, caseState } from "./lib/evidenceCasePolicy";
import { supportFields, noticeKind } from "./lib/supportPolicy";
import { firstReadingSource } from "./lib/firstReadingPolicy";
import { generationFailureReason, generationReferenceBinding } from "./lib/generationPolicy";
import { feedbackFields } from "./lib/feedbackPolicy";

const authenticityGrade = v.union(
  v.literal("sahih"),
  v.literal("hasan"),
  v.literal("daif"),
  v.literal("mawdu"),
  v.literal("mixed"),
  v.literal("unknown"),
);

const folderMaterialization = v.union(v.object({ kind: v.literal("pending"), cursor: v.union(v.string(), v.null()), step: v.number() }), v.object({ kind: v.literal("done") }));
const folderRestoreCounts = { restored: v.number(), superseded: v.number(), missing: v.number() };
export default defineSchema({
  accountDeletionMarkers: defineTable({ subjectDigest: v.string(), requestedAt: v.number() }).index("by_subject", ["subjectDigest"]),
  accountDeletionAuthorizations: defineTable({ subjectDigest: v.string(), digest: v.string(), validUntil: v.number() })
    .index("by_subject", ["subjectDigest"]).index("by_digest", ["digest"]).index("by_expiry", ["validUntil"]),
  languageRequestReceipts: defineTable({ code: v.string(), digest: v.string(), expiresAt: v.number() })
    .index("by_code_digest", ["code", "digest"]).index("by_expiry", ["expiresAt"]),
  languageRequestOnboardingReceipts: defineTable({ code: v.string(), digest: v.string(), expiresAt: v.number() })
    .index("by_digest", ["digest"]).index("by_expiry", ["expiresAt"]),
  languageRequestDemand: defineTable({
    code: v.string(), requests: v.number(), day: v.string(), daily: v.number(), lastRequestedAt: v.number(),
  }).index("by_code", ["code"]).index("by_requests", ["requests"]),
  languageRequestBudget: defineTable({ key: v.literal("global"), day: v.string(), month: v.string(),
    daily: v.number(), monthly: v.number(), onboardingDaily: v.optional(v.number()), onboardingMonthly: v.optional(v.number()),
  }).index("by_key", ["key"]),
  feedbackReports: defineTable(feedbackFields)
    .index("by_owner_request", ["ownerDigest", "requestId"]).index("by_report", ["reportId"])
    .index("by_expiry", ["expiresAt"]),
  feedbackLocalMedia: defineTable({ reportId: v.string(), attemptId: v.string(), index: v.number(), storageId: v.id("_storage") })
    .index("by_report_attempt", ["reportId", "attemptId"]).index("by_storage", ["storageId"]),
  feedbackRates: defineTable({ ownerDigest: v.string(), day: v.string(), count: v.number(), expiresAt: v.number() })
    .index("by_owner_day", ["ownerDigest", "day"]).index("by_expiry", ["expiresAt"]),
  feedbackBudgets: defineTable({ day: v.string(), total: v.number(), guests: v.number(), totalBytes: v.number(), guestBytes: v.number(), expiresAt: v.number() })
    .index("by_day", ["day"]).index("by_expiry", ["expiresAt"]),
  supportRequests: defineTable({ ...supportFields, expiresAt: v.number() })
    .index("by_reference", ["requestId"]).index("by_expiry", ["expiresAt"]),
  supportRates: defineTable({ emailHash: v.string(), count: v.number(), expiresAt: v.number() })
    .index("by_hash", ["emailHash"]).index("by_expiry", ["expiresAt"]),
  operationsState: defineTable({ day: v.string(), month: v.string(), minute: v.number(), ingressMinute: v.number(), ingressDaily: v.number(),
    supportDaily: v.number(), supportMonthly: v.number(), mailDaily: v.number(), mailMonthly: v.number(), suppressed: v.boolean() }),
  operationsMail: defineTable({ kind: noticeKind, reference: v.string(), expiresAt: v.number(), providerId: v.optional(v.string()),
    state: v.union(v.literal("queued"), v.literal("attempted"), v.literal("sent"), v.literal("delivered"), v.literal("bounced"), v.literal("complained")) })
    .index("by_kind_reference", ["kind", "reference"]).index("by_provider", ["providerId"]).index("by_state", ["state"]).index("by_expiry", ["expiresAt"]),
  reviewMonthlyBudgets: defineTable({
    month: v.string(), attempts: v.number(), v2ReservedMicroUsd: v.optional(v.number()),
  }).index("by_month", ["month"]),
  analyticsReceipts: defineTable({ batchId: v.string(), expiresAt: v.number() })
    .index("by_batch", ["batchId"]).index("by_expiry", ["expiresAt"]),
  analyticsBuckets: defineTable({ day: v.string(), platform: v.union(v.literal("ios"), v.literal("android")),
    summaries: v.number(), counters: v.array(v.object({ metric: v.string(), count: v.number() })),
    exported: v.boolean(), exportId: v.optional(v.string()), attempts: v.optional(v.number()),
    nextAttemptAt: v.optional(v.number()), expiresAt: v.number() })
    .index("by_day_platform", ["day", "platform"]).index("by_pending", ["exported", "day"]).index("by_expiry", ["expiresAt"]),
  analyticsState: defineTable({ day: v.string(), month: v.string(), admittedDaily: v.number(),
    admittedMonthly: v.number(), exportedMonthly: v.number(), lastExportAt: v.number(), exportFailures: v.number(),
    rejectedMonthly: v.optional(v.number()) }),
  diagnosticsState: defineTable({
    month: v.string(), reports: v.number(), webReports: v.number(), failures: v.number(), windowStart: v.number(),
    lastFailureAt: v.number(), lastReportAt: v.number(), lastWebReportAt: v.number(), heartbeatAt: v.number(), alertTestUntil: v.number(),
  }),
  // Signed-in users only. Guest mode is device-local and never touches Convex.
  users: defineTable({
    clerkId: v.string(),
    email: v.optional(v.string()),
    displayName: v.optional(v.string()),
    avatarUrl: v.optional(v.string()),
    preferredLanguage: v.string(),
    dailyNotificationEnabled: v.optional(v.boolean()),
    dailyNotificationTime: v.optional(v.string()),
    // F2 reader preference contracts. Optional until every signed-in row has
    // been seeded by ensureCurrentUser; preferredLanguage stays as the legacy
    // dual-write field during the migration window.
    readerPreferences: v.optional(v.union(readerPreferencesValidator, legacyReaderPreferencesValidator)),
    // Set once when readerPreferences is first seeded from preferredLanguage.
    // After it is true, ensureCurrentUser never re-seeds the locales, so a
    // later explicit choice is never reset.
    localesMigrated: v.optional(v.boolean()),
    subscriptionTier: v.union(
      v.literal("free"),
      v.literal("trial"),
      v.literal("pro"),
    ),
    revenueCatAppUserId: v.optional(v.string()),
    entitlementProductId: v.optional(v.string()),
    entitlementExpiresAt: v.optional(v.number()),
    revenueCatEventTimestamp: v.optional(v.number()),
    entitlementUpdatedAt: v.optional(v.number()),
    subscriptionPurchases: v.optional(v.array(purchaseAccess)),
    subscriptionRefreshRevision: v.optional(v.number()),
    subscriptionSnapshotAt: v.optional(v.number()),
    subscriptionExpiryJob: v.optional(v.id("_scheduled_functions")),
    subscriptionOwnershipConflict: v.optional(v.boolean()),
    // Read-only legacy fields until the bounded Q1 migration erases them.
    aiGenerationsThisMonth: v.optional(v.number()),
    aiGenerationLimit: v.optional(v.number()),
    // Assigned only through the Convex dashboard/internal admin bootstrap.
    // Admin access is never inferred from client-supplied data.
    isAdmin: v.optional(v.boolean()),
    createdAt: v.number(),
    updatedAt: v.number(),
  }).index("by_clerk_id", ["clerkId"]),

  subscriptionWebhookReceipts: defineTable({ eventId: v.string(), createdAt: v.number(), queuedAt: v.optional(v.number()), state: v.union(v.literal("queued"), v.literal("completed"), v.literal("failed")) }).index("by_event", ["eventId"]).index("by_time", ["createdAt"]).index("by_state", ["state", "createdAt"]).index("by_queue", ["state", "queuedAt"]),

  subscriptionWebhookTargets: defineTable({ receiptId: v.id("subscriptionWebhookReceipts"), userId: v.id("users"), deny: v.boolean(), ownershipConflict: v.boolean() })
    .index("by_receipt", ["receiptId"]).index("by_user", ["userId"]),

  aiGenerationJobs: defineTable({
    referenceBindings: v.optional(v.array(generationReferenceBinding)),
    generationKey: v.string(), sourceDigest: v.string(), hadithId: v.optional(v.id("hadiths")), language: v.string(),
    v2FlightKey: v.optional(v.string()), v2: v.optional(v2GenerationJob),
    userId: v.optional(v.id("users")), origin: v.union(v.literal("user"), v.literal("service")),
    status: v.union(v.literal("pending"), v.literal("completed"), v.literal("failed")),
    attempt: v.number(), expiresAt: v.number(), createdAt: v.number(),
    translationId: v.optional(v.id("translations")),
  }).index("by_key", ["generationKey"]).index("by_user_status", ["userId", "status"])
    .index("by_user_status_expiry", ["userId", "status", "expiresAt"])
    .index("by_status_expiry", ["status", "expiresAt"])
    .index("by_v2_flight", ["v2FlightKey", "status", "expiresAt"]),
  // Immutable success fact. Keep account identity and translation text in their own rows.
  aiUsageEvents: defineTable({ generationKey: v.string(), translationId: v.optional(v.id("translations")),
    v2JobId: v.optional(v.id("aiGenerationJobs")), createdAt: v.number() })
    .index("by_key", ["generationKey"]),
  aiUsageCharges: defineTable({ userId: v.id("users"), eventId: v.id("aiUsageEvents"), createdAt: v.number() })
    .index("by_user_time", ["userId", "createdAt"]),
  aiCostEvents: defineTable({ jobId: v.id("aiGenerationJobs"), attempt: v.number(), model: v.string(),
    pricingVersion: v.string(), inputTokens: v.number(), outputTokens: v.number(), thinkingTokens: v.number(),
    estimatedMicroUsd: v.number(), tokenUsageKnown: v.boolean(), durationMs: v.number(),
    outcome: v.union(v.literal("published"), v.literal("private"), v.literal("cached"), v.literal("failed"), v.literal("stale")),
    groundingUsed: v.boolean(), failureReason: v.optional(generationFailureReason), createdAt: v.number(),
  }).index("by_job_attempt", ["jobId", "attempt"]).index("by_time", ["createdAt"]),
  aiTranslationProviderHealth: defineTable({
    model: v.string(), consecutiveFailures: v.number(), openUntil: v.number(),
    probe: v.optional(v.object({ jobId: v.id("aiGenerationJobs"), attempt: v.number(), expiresAt: v.number() })),
  }).index("by_model", ["model"]),
  aiRateLimits: defineTable({ key: v.string(), userId: v.optional(v.id("users")), startedAt: v.number(), count: v.number() })
    .index("by_key", ["key"]).index("by_user", ["userId"]),
  aiSpendBudgets: defineTable({ monthKey: v.string(), committedMicroUsd: v.number(), freeCommittedMicroUsd: v.optional(v.number()) }).index("by_month", ["monthKey"]),
  aiSpendReservations: defineTable({ jobId: v.id("aiGenerationJobs"), attempt: v.number(), monthKey: v.string(),
    reservedMicroUsd: v.number(), freePool: v.optional(v.boolean()), settled: v.boolean() }).index("by_job_attempt", ["jobId", "attempt"]),
  generationChallenges: defineTable({ userId: v.id("users"), hadithId: v.optional(v.id("hadiths")), language: v.string(),
    generationKey: v.string(), nonce: v.string(), createdAt: v.number(), expiresAt: v.number(),
  }).index("by_user_time", ["userId", "createdAt"]),
  generationCredentials: defineTable({ userId: v.id("users"), keyId: v.string(), publicKey: v.string(), signCount: v.number(),
    environment: v.optional(v.union(v.literal("development"), v.literal("production"))),
  })
    .index("by_key", ["keyId"]).index("by_user", ["userId"]),
  collectionCounts: defineTable({ collectionSlug: v.string(), totalHadiths: v.number(), indexedAt: v.number() })
    .index("by_collection", ["collectionSlug"]),

  // Cached Sunnah.now books (the seven collections).
  collections: defineTable({
    slug: v.string(),
    collection: v.string(),
    name: v.string(),
    sortOrder: v.optional(v.number()),
  }).index("by_slug", ["slug"]),

  // Legacy rows remain valid when packing does not reduce their complete stored size.
  collectionOutlines: defineTable(collectionOutlineStorage).index("by_collection_slug", ["collectionSlug"]),
  collectionOutlineRefreshes: defineTable({
    collectionSlug: v.string(),
    jobId: v.id("_scheduled_functions"),
    retryAfter: v.number(),
  }).index("by_collection", ["collectionSlug"]),

  licenseRecords: defineTable({
    sourceKey: v.string(),
    sourceName: v.string(),
    sourceUrl: v.string(),
    terms: licenseTermsValidator,
    createdAt: v.number(),
    updatedAt: v.number(),
  }).index("by_source_key", ["sourceKey"]),

  hadiths: defineTable({
    provider: providerValidator,
    // Optional only while the F1 backfill crosses existing deployments.
    // Every new provider write includes both fields.
    canonicalId: v.optional(v.string()),
    providerHadithId: v.string(),
    collectionSlug: v.string(),
    bookId: v.optional(v.string()),
    chapterId: v.optional(v.string()),
    volumeId: v.optional(v.string()),
    arabicText: v.string(),
    englishText: v.optional(v.string()),
    narrator: v.optional(v.string()),
    // R6 round 3: Arabic narrator line from the provider's Arabic language
    // map. Optional so rows cached before this field existed keep working.
    narratorAr: v.optional(v.string()),
    referenceDisplay: v.string(),
    collectionName: v.string(),
    bookName: v.optional(v.string()),
    chapterName: v.optional(v.string()),
    authenticity: v.optional(authenticityClaimValidator),
    licenseRecordId: v.optional(v.id("licenseRecords")),
    // Legacy F1 migration inputs. New writes remove these fields.
    authenticityGrade: v.optional(authenticityGrade),
    authenticityAppliesTo: v.optional(
      v.union(
        v.literal("hadith"),
        v.literal("collection"),
        v.literal("none"),
      ),
    ),
    authenticitySource: v.optional(v.string()),
    authenticityConfidence: v.optional(
      v.union(
        v.literal("source_provided"),
        v.literal("manual_mapping"),
        v.literal("unavailable"),
      ),
    ),
    createdAt: v.number(),
    sourceUpdatedAt: v.optional(v.number()),
  })
    .index("by_canonical_id", ["canonicalId"])
    .index("by_provider_ref", ["provider", "collectionSlug", "providerHadithId"])
    .index("by_collection", ["provider", "collectionSlug"])
    .index("by_collection_volume", ["provider", "collectionSlug", "volumeId"])
    .searchIndex("search_english", {
      searchField: "englishText",
      filterFields: ["collectionSlug"],
    }),

  legacyReaderVolumeLayouts: defineTable(readerVolumeLayoutFields)
    .index("by_collection_and_volume", ["collectionSlug", "volumeId"]),

  dailySelections: defineTable({
    localDate: v.string(),
    timezone: v.string(),
    hadithId: v.id("hadiths"),
    createdAt: v.number(),
  }).index("by_local_date_timezone", ["localDate", "timezone"]),

  firstReadingBlockedTexts: defineTable({
    locale: v.string(), canonicalId: v.string(), contentSha256: v.string(),
    reason: v.union(v.literal("meaning_reversal"), v.literal("unsuitable_standalone")), createdAt: v.number(),
  }).index("by_exact_text", ["locale", "canonicalId", "contentSha256"]),

  firstReadingSlots: defineTable({
    locale: v.string(),
    rank: v.union(v.literal(0), v.literal(1), v.literal(2)),
    hadithId: v.id("hadiths"),
    source: firstReadingSource,
    contentDigest: v.string(),
    updatedAt: v.number(),
  }).index("by_locale_rank", ["locale", "rank"]),

  translations: defineTable({
    hadithId: v.id("hadiths"),
    generationKey: v.optional(v.string()),
    sourceDigest: v.optional(v.string()),
    language: v.string(),
    content: v.string(),
    source: v.union(
      v.literal("official"),
      v.literal("gemini_ai"),
      v.literal("community"),
    ),
    sourceLabel: v.string(),
    aiModel: v.optional(v.string()),
    aiPromptVersion: v.optional(v.string()),
    generatedByUserId: v.optional(v.id("users")),
    status: v.union(
      v.literal("live"),
      v.literal("pending"),
      v.literal("archived"),
      v.literal("rejected"),
    ),
    isDefault: v.boolean(),
    confidence: v.optional(v.number()),
    riskFlags: v.optional(v.array(v.string())),
    groundingUsed: v.boolean(),
    groundingSourceCount: v.optional(v.number()),
    generationReferences: v.optional(v.array(generationReferenceBinding)),
    citations: v.optional(
      v.array(
        v.object({
          url: v.string(),
          title: v.optional(v.string()),
          domain: v.optional(v.string()),
        }),
      ),
    ),
    sourceReferenceUrl: v.optional(v.string()),
    contributorUserId: v.optional(v.id("users")),
    contributorDisplayName: v.optional(v.string()),
    legacyEvidenceMissing: v.optional(v.boolean()),
    evidencePublicationId: v.optional(v.id("evidencePublicationRevisions")),
    createdAt: v.number(),
    updatedAt: v.number(),
    approvedAt: v.optional(v.number()),
  })
    .index("by_hadith_language_default", ["hadithId", "language", "isDefault"])
    // O1 pack generation: all live defaults for one language, then filtered
    // to the target collection by hadith join in the generation action.
    .index("by_language_status_default", ["language", "status", "isDefault"])
    .index("by_generated_user", ["generatedByUserId"])
    .index("by_contributor_user", ["contributorUserId"])
    .index("by_source_status", ["source", "status"])
    .index("by_publication", ["evidencePublicationId"])
    .searchIndex("search_content", {
      searchField: "content",
      filterFields: ["language", "status"],
    }),

  // Community publication belongs to the deterministic evidence gate.
  communitySubmissions: defineTable({
    hadithId: v.optional(v.id("hadiths")),
    v2Target: v.optional(v2SharedRevisionTarget),
    language: v.string(),
    submittedBy: v.id("users"),
    proposedContent: v.string(),
    replacesTranslationId: v.optional(v.id("translations")),
    aiReview: v.optional(v.object({
      model: v.string(),
      score: v.number(),
      riskFlags: v.array(v.string()),
      missingMeaning: v.optional(v.array(v.string())),
      addedMeaning: v.optional(v.array(v.string())),
      glossaryIssues: v.optional(v.array(v.string())),
      recommendation: v.union(
        v.literal("approve"),
        v.literal("admin_review"),
        v.literal("reject"),
      ),
    })),
    status: v.union(
      v.literal("pending"),
      v.literal("approved"),
      v.literal("rejected"),
      v.literal("needs_admin"),
      v.literal("draft"),
      v.literal("awaiting_processing"),
      v.literal("evidence_ready"),
      v.literal("v2_evidence_ready"),
      v.literal("under_review"),
      v.literal("review_unavailable"),
      v.literal("held"),
      v.literal("processing_failed"),
      v.literal("infected"),
      v.literal("legacy_evidence_missing"),
      v.literal("expired"),
      v.literal("revoked"),
    ),
    draftKey: v.optional(v.string()),
    expiresAt: v.optional(v.number()),
    legacyStatus: v.optional(v.string()),
    createdAt: v.number(),
    reviewedAt: v.optional(v.number()),
    contributionConsentVersion: v.optional(v.string()),
    firstRejectedAt: v.optional(v.number()),
    auditReceipt: v.optional(v.string()),
    recheckAttempts: v.optional(v.number()),
  })
    .index("by_status", ["status"])
    .index("by_submitted_by", ["submittedBy"])
    .index("by_submitter_draft_key", ["submittedBy", "draftKey"])
    .index("by_submitter_created", ["submittedBy", "createdAt"])
    .index("by_owner_target", ["submittedBy", "hadithId", "language", "createdAt"])
    .index("by_owner_v2_revision", ["submittedBy", "v2Target.revisionId", "createdAt"])
    .index("by_status_expiry", ["status", "expiresAt"]),

  evidenceItems: defineTable({
    submissionId: v.id("communitySubmissions"),
    ownerUserId: v.id("users"),
    clientItemKey: v.string(),
    source: v.union(
      v.object({ kind: v.literal("url"), url: v.string() }),
      v.object({
        kind: v.literal("file"),
        declaredMime: v.string(),
        declaredSize: v.number(),
        declaredSha256: v.string(),
        displayName: v.string(),
        storageId: v.optional(v.id("_storage")),
        verifiedMime: v.optional(v.string()),
        sha256: v.optional(v.string()),
        size: v.optional(v.number()),
        width: v.optional(v.number()),
        height: v.optional(v.number()),
        pageCount: v.optional(v.number()),
      }),
    ),
    state: v.union(
      v.literal("reserved"),
      v.literal("validating"),
      v.literal("quarantined_unscanned"),
      v.literal("pending_safe_fetch"),
      v.literal("processing"),
      v.literal("ready"),
      v.literal("failed"),
      v.literal("infected"),
      v.literal("invalid"),
      v.literal("expired"),
    ),
    uploadAttempts: v.number(),
    processingAttempts: v.optional(v.number()),
    processingQueued: v.optional(v.boolean()),
    processingLease: v.optional(v.object({ token: v.string(), deadline: v.number() })),
    retryable: v.optional(v.boolean()),
    createdAt: v.number(),
    updatedAt: v.number(),
  })
    .index("by_submission", ["submissionId"])
    .index("by_owner", ["ownerUserId"])
    .index("by_storage_id", ["source.storageId"])
    .index("by_processing_deadline", ["state", "processingLease.deadline"])
    .index("by_processing_queue", ["processingQueued", "createdAt"])
    .index("by_retryable", ["state", "retryable"])
    .index("by_reserved_size", ["state", "source.declaredSize"]),

  evidenceExtractions: defineTable({
    submissionId: v.id("communitySubmissions"),
    evidenceItemId: v.id("evidenceItems"),
    trust: v.literal("untrusted"),
    mime: v.string(),
    sha256: v.string(),
    finalUrl: v.optional(v.string()),
    sourceStorageId: v.optional(v.id("_storage")),
    accessChain: v.optional(v.array(v.string())),
    text: v.string(),
    spans: v.array(v.object({
      start: v.number(), end: v.number(),
      source: v.union(
        v.object({ kind: v.literal("html_chars"), start: v.number(), end: v.number() }),
        v.object({ kind: v.literal("page_box"), page: v.number(), x: v.number(), y: v.number(), width: v.number(), height: v.number() }),
      ),
    })),
    createdAt: v.number(),
  }).index("by_item", ["evidenceItemId"]).index("by_submission", ["submissionId"]).index("by_source_storage", ["sourceStorageId"]),

  evidenceWorkerLease: defineTable({
    name: v.union(v.literal("processor"), v.literal("reviewer")),
    token: v.string(),
    deadline: v.number(),
  }).index("by_name", ["name"]),

  evidenceCleanupCursor: defineTable({
    name: v.literal("storage_orphans"),
    cursor: v.optional(v.string()),
    updatedAt: v.number(),
  }).index("by_name", ["name"]),

  evidenceUploadTombstones: defineTable({
    declaredMime: v.string(),
    declaredSize: v.number(),
    declaredSha256: v.string(),
    slotCreatedAt: v.number(),
    expiresAt: v.number(),
  })
    .index("by_size", ["declaredSize"])
    .index("by_expiry", ["expiresAt"]),

  evidencePermissionGrants: defineTable({ grant: permissionGrant, submissionId: v.optional(v.id("communitySubmissions")), createdAt: v.number() })
    .index("by_artifact", ["grant.artifactSha256"]).index("by_submission", ["submissionId"])
    .index("by_scope", ["grant.artifactSha256", "grant.textSha256", "grant.canonicalId", "grant.sourceKind", "grant.sourceUrl", "submissionId", "grant.language"]),
  evidenceSourcePolicies: defineTable({ policy: sourcePolicy }).index("by_origin_kind", ["policy.origin", "policy.sourceKind"]).index("by_assessment", ["policy.assessment.kind"]).index("by_kind", ["policy.sourceKind"]),
  evidenceSourceDependencies: defineTable({ submissionId: v.id("communitySubmissions"), origin: v.string() })
    .index("by_origin", ["origin"]).index("by_submission", ["submissionId"]),
  evidenceReviewJobs: defineTable({
    submissionId: v.id("communitySubmissions"), token: v.string(), deadline: v.number(), snapshotSha256: v.string(),
    status: v.union(v.literal("running"), v.literal("complete"), v.literal("failed")),
    policyVersion: v.string(), reasons: v.array(v.string()), createdAt: v.number(),
    caseId: v.optional(v.id("evidenceCases")),
    v2GrantId: v.optional(v.id("v2TranslationSharingGrants")),
    v2AuthorizedAt: v.optional(v.number()),
  }).index("by_submission", ["submissionId"]).index("by_status_deadline", ["status", "deadline"]),
  evidenceProvenance: defineTable({ submissionId: v.id("communitySubmissions"), evidenceItemId: v.id("evidenceItems"),
    status: v.union(v.literal("unassessed"), v.literal("verified"), v.literal("unresolved")),
    artifactSha256: v.optional(v.string()), textSha256: v.optional(v.string()), canonicalId: v.optional(v.string()), language: v.optional(v.string()),
    citation: v.optional(publicCitation), grantId: v.optional(v.id("evidencePermissionGrants")), createdAt: v.number(),
  }).index("by_submission", ["submissionId"]),
  evidenceLicenseAssessments: defineTable({ submissionId: v.id("communitySubmissions"), evidenceItemId: v.id("evidenceItems"),
    status: v.union(v.literal("unassessed"), v.literal("affirmative"), v.literal("ambiguous"), v.literal("denied")),
    grantId: v.optional(v.id("evidencePermissionGrants")), createdAt: v.number(),
  }).index("by_submission", ["submissionId"]),
  evidenceReviewPasses: defineTable({ submissionId: v.id("communitySubmissions"), status: v.union(v.literal("not_started"), v.literal("complete")),
    snapshotSha256: v.optional(v.string()), policyVersion: v.optional(v.string()), result: v.optional(reviewPass), createdAt: v.number(),
  }).index("by_submission", ["submissionId"]),
  evidencePublicationRevisions: defineTable({ submissionId: v.id("communitySubmissions"), status: v.union(v.literal("not_published"), v.literal("published"), v.literal("revoked")),
    translationId: v.optional(v.id("translations")), sharingGrantId: v.optional(v.id("v2TranslationSharingGrants")), snapshotSha256: v.optional(v.string()), policyVersion: v.optional(v.string()),
    citations: v.optional(v.array(publicCitation)),
    permissions: v.optional(v.array(v.object({ licenseName: v.string(), permissionUrl: v.string(), attribution: v.string(), offline: v.boolean() }))),
    outputSha256: v.optional(v.string()),
    previousDefaultIds: v.optional(v.array(v.id("translations"))),
    comparisonPublicationIds: v.optional(v.array(v.id("evidencePublicationRevisions"))),
    scanBindings: v.optional(v.array(v.object({ itemId: v.id("evidenceItems"), storageId: v.id("_storage"), sha256: v.string() }))),
    accessDependencies: v.optional(v.array(v.object({ origin: v.string(), path: v.string(), sourceKind: v.union(v.literal("sunnah_com"), v.literal("evidence")) }))),
    permissionDependencies: v.optional(v.array(v.union(
      v.object({ kind: v.literal("grant"), id: v.id("evidencePermissionGrants"), snapshot: permissionGrant, use: v.optional(v.literal("comparison")) }),
      v.object({ kind: v.literal("policy"), id: v.id("evidenceSourcePolicies"), snapshot: sourcePolicy, use: v.optional(v.literal("comparison")) }),
    ))),
    createdAt: v.number(),
  }).index("by_submission", ["submissionId"]).index("by_status", ["status"]),
  evidenceAppeals: defineTable({ submissionId: v.id("communitySubmissions"), ownerUserId: v.id("users"), status: v.union(v.literal("not_requested"), v.literal("processing"), v.literal("published"), v.literal("private")), reason: v.optional(v.string()), expiresAt: v.optional(v.number()), createdAt: v.number() }).index("by_owner", ["ownerUserId"]).index("by_submission", ["submissionId"]),
  evidenceCases: defineTable({
    kind: v.union(v.literal("exception"), v.literal("report"), v.literal("appeal"), v.literal("audit"), v.literal("recheck"), v.literal("incident")),
    target: v.union(
      v.object({ kind: v.literal("submission"), submissionId: v.id("communitySubmissions") }),
      v.object({ kind: v.literal("translation"), translationId: v.id("translations") }),
      v.object({ kind: v.literal("v2_report"), ...v2SharedRevisionTarget.fields }),
    ),
    state: caseState, attempts: v.number(), receipt: v.string(), reason: caseReason,
    context: v.optional(v.string()), expiresAt: v.number(), createdAt: v.number(),
  }).index("by_submission", ["target.submissionId"]).index("by_translation", ["target.translationId"])
    .index("by_due", ["state.kind", "state.dueAt"]).index("by_kind", ["kind"]).index("by_expiry", ["expiresAt"])
    .index("by_report_binding", ["target.revisionId", "target.contentVersion", "target.collectionSlug", "target.canonicalId", "target.locale", "target.originalRevision"]),
  evidenceRequestEvents: defineTable({ userId: v.id("users"), kind: v.union(v.literal("submission"), v.literal("report"), v.literal("appeal")), createdAt: v.number() })
    .index("by_user_kind_time", ["userId", "kind", "createdAt"]).index("by_time", ["createdAt"]),
  evidenceAuditActors: defineTable({ userId: v.id("users"), key: v.string() }).index("by_user", ["userId"]),
  evidenceReviewSpendEvents: defineTable({ submissionId: v.id("communitySubmissions"), createdAt: v.number() })
    .index("by_submission_time", ["submissionId", "createdAt"]).index("by_time", ["createdAt"]),
  evidenceReviewGlobalSpendEvents: defineTable({ createdAt: v.number() }).index("by_time", ["createdAt"]),
  evidenceAuditFacts: defineTable({
    receipt: v.string(), actor: v.union(v.object({ kind: v.literal("automated") }), v.object({ kind: v.literal("operator"), verified: v.literal(true), key: v.string() })),
    reason: caseReason, before: v.string(), after: v.string(), policyVersion: v.string(), publicationPolicyVersion: v.string(),
    models: v.array(v.object({ model: v.string(), revision: v.string() })), createdAt: v.number(),
  }).index("by_receipt", ["receipt"]).index("by_time", ["createdAt"]),
  evidenceAbuseEvents: defineTable({ submissionId: v.id("communitySubmissions"), ownerUserId: v.id("users"), status: v.union(v.literal("none"), v.literal("blocked")), createdAt: v.number() }).index("by_owner", ["ownerUserId"]).index("by_submission", ["submissionId"]),
  evidenceDeletionStates: defineTable({ submissionId: v.id("communitySubmissions"), status: v.union(v.literal("active"), v.literal("deleted")), createdAt: v.number() }).index("by_submission", ["submissionId"]),

  librarySyncBindings: defineTable({ userId: v.id("users"), protocol: v.optional(v.literal("manifest_v2")), savedCursorKey: v.optional(v.string()), digest: v.string(), expiresAt: v.number(), createdAt: v.number() })
    .index("by_digest", ["digest"]).index("by_user", ["userId"]),
  librarySyncStreams: defineTable({ userId: v.id("users"), clientKey: v.string(), closedThrough: v.number(), slot: v.optional(syncStreamSlot) })
    .index("by_user_client", ["userId", "clientKey"]).index("by_user", ["userId"]),
  librarySyncRetirements: defineTable({ userId: v.id("users"), clientKey: v.string(), sequence: v.number() })
    .index("by_user_client_sequence", ["userId", "clientKey", "sequence"]).index("by_user_client", ["userId", "clientKey"]).index("by_user", ["userId"]),
  librarySyncVersions: defineTable({ userId: v.id("users"), kind: v.union(v.literal("saved"), v.literal("position")), version: v.number() })
    .index("by_user_kind", ["userId", "kind"]).index("by_user", ["userId"]),
  librarySyncMarks: defineTable({ userId: v.id("users"), key: v.string(), operationId: v.string(), commandKind: v.string(), at: v.number(), detail: v.union(v.object({ kind: v.literal("write") }), v.object({ kind: v.literal("folder_deletion"), hadithIds: v.array(v.id("hadiths")) }), v.object({ kind: v.literal("folder_manifest"), manifestId: v.id("savedFolderManifests") })) })
    .index("by_user_key", ["userId", "key"]).index("by_user_operation", ["userId", "operationId"]).index("by_user", ["userId"]),
  librarySyncFolderKeys: defineTable({ userId: v.id("users"), key: v.string(), folderId: v.id("savedFolders") })
    .index("by_user_key", ["userId", "key"]).index("by_user", ["userId"]),

  bookmarks: defineTable({
    userId: v.id("users"),
    hadithId: v.id("hadiths"),
    scrollOffset: v.optional(v.number()),
    createdAt: v.number(),
  }).index("by_user", ["userId"]).index("by_user_hadith", ["userId", "hadithId"]),

  favorites: defineTable({
    userId: v.id("users"),
    hadithId: v.id("hadiths"),
    createdAt: v.number(),
  }).index("by_user", ["userId"]).index("by_user_hadith", ["userId", "hadithId"]),

  notes: defineTable({
    userId: v.id("users"),
    hadithId: v.id("hadiths"),
    content: v.string(),
    createdAt: v.number(),
    updatedAt: v.number(),
  }).index("by_user_hadith", ["userId", "hadithId"]),

  // H3's canonical private Saved representation. Legacy bookmark, favorite,
  // and note tables remain during the dual-read rollout for already-shipped
  // clients; this table is the single record new clients mutate and render.
  savedFolderManifests: defineTable({
    userId: v.id("users"), folderId: v.id("savedFolders"), operationId: v.string(), requestedAt: v.number(),
    generation: v.string(), createdAt: v.number(), updatedAt: v.number(), expiresAt: v.number(),
    heldBy: v.optional(v.object({ streamId: v.id("librarySyncStreams"), sequence: v.number(), digest: v.string() })),
    restoreHeldBy: v.optional(v.object({ streamId: v.id("librarySyncStreams"), sequence: v.number(), digest: v.string() })),
    captured: v.object({ epoch: v.number(), updatedAt: v.number(), name: v.string(), createdAt: v.number() }),
    state: v.union(
      v.object({ kind: v.literal("scanning"), cursor: v.union(v.string(), v.null()), count: v.number(), step: v.number() }),
      v.object({ kind: v.literal("prepared"), count: v.number() }),
      v.object({ kind: v.literal("deleted"), count: v.number() }),
      v.object({ kind: v.literal("restoring"), count: v.number(), operationId: v.string(), at: v.number(), cursor: v.union(v.string(), v.null()), step: v.number(),
        destination: v.union(v.object({ kind: v.literal("new") }), v.object({ kind: v.literal("existing"), id: v.id("savedFolders") })), ...folderRestoreCounts }),
      v.object({ kind: v.literal("restored"), count: v.number(), operationId: v.string(), at: v.number(), destinationId: v.id("savedFolders"), normalization: folderMaterialization, ...folderRestoreCounts }),
      v.object({ kind: v.literal("expiring"), count: v.number(), cursor: v.union(v.string(), v.null()), step: v.number(), releaseFolderId: v.union(v.id("savedFolders"), v.null()) }),
      v.object({ kind: v.literal("abandoned"), count: v.number(), reason: v.union(v.literal("changed"), v.literal("missing_folder"), v.literal("expired")) }),
      v.object({ kind: v.literal("purging"), count: v.number(), reason: v.union(v.literal("changed"), v.literal("missing_folder"), v.literal("expired")) }),
    ),
  }).index("by_user_operation", ["userId", "operationId"])
    .index("by_user_folder_state", ["userId", "folderId", "state.kind"])
    .index("by_user_state", ["userId", "state.kind"])
    .index("by_state_updated", ["state.kind", "updatedAt"])
    .index("by_normalization_updated", ["state.normalization.kind", "updatedAt"])
    .index("by_expiry", ["expiresAt"]).index("by_user", ["userId"]),
  savedFolderManifestMembers: defineTable({
    userId: v.id("users"), manifestId: v.id("savedFolderManifests"), ordinal: v.number(),
    itemId: v.id("savedItems"), hadithId: v.id("hadiths"), membershipAt: v.optional(v.number()),
    disposition: v.optional(v.union(v.literal("restored"), v.literal("superseded"), v.literal("missing"))),
  }).index("by_user_manifest_ordinal", ["userId", "manifestId", "ordinal"])
    .index("by_manifest", ["manifestId"]).index("by_user", ["userId"]),

  savedFolders: defineTable({
    userId: v.id("users"),
    name: v.string(),
    normalizedName: v.string(),
    createdAt: v.number(),
    updatedAt: v.number(),
    // Optional for existing rows. Zero is the pre-tracking baseline; a folder
    // scan may commit only against the same epoch it captured before paging.
    membershipEpoch: v.optional(v.number()),
    transition: v.optional(v.id("savedFolderManifests")),
  })
    .index("by_user", ["userId"])
    .index("by_user_normalized_name", ["userId", "normalizedName"]),

  savedItems: defineTable({
    userId: v.id("users"),
    hadithId: v.id("hadiths"),
    bookmarkCreatedAt: v.optional(v.number()),
    favoriteCreatedAt: v.optional(v.number()),
    noteContent: v.optional(v.string()),
    noteCreatedAt: v.optional(v.number()),
    noteUpdatedAt: v.optional(v.number()),
    folderId: v.optional(v.id("savedFolders")),
    // Changes to a placement get their own clock. It lets folder undo restore
    // only the memberships removed by that delete, without overwriting a
    // later move from another device.
    folderUpdatedAt: v.optional(v.number()),
    folderStage: v.optional(v.object({ manifestId: v.id("savedFolderManifests"), memberId: v.id("savedFolderManifestMembers"), generation: v.string(), restoreId: v.string() })),
    createdAt: v.number(),
    updatedAt: v.number(),
  })
    .index("by_user", ["userId"])
    .index("by_user_hadith", ["userId", "hadithId"])
    .index("by_folder", ["folderId"])
    .index("by_user_folder_updated", ["userId", "folderId", "folderUpdatedAt"]),

  readingProgress: defineTable({
    userId: v.id("users"),
    collectionSlug: v.string(),
    // R1 semantic position. Legacy fields remain as a derived projection
    // until deployed clients and the production backfill have crossed R1.
    position: v.optional(readingPositionValidator),
    bookId: v.optional(v.string()),
    hadithId: v.id("hadiths"),
    scrollOffset: v.optional(v.number()),
    updatedAt: v.number(),
  }).index("by_user_collection", ["userId", "collectionSlug"]),

  pushTokens: defineTable({
    userId: v.id("users"),
    token: v.string(),
    platform: v.union(v.literal("ios"), v.literal("android")),
    dailyTime: v.optional(v.string()),
    // N1: IANA timezone of the device (e.g. "Asia/Almaty"). Fixed offsets
    // cannot survive DST or zone changes, so scheduling uses this field.
    // tzOffsetMinutes stays as a read-only legacy fallback for one release.
    timezone: v.optional(v.string()),
    // UTC - local minutes at registration time (legacy, pre-N1). Kept so
    // old clients keep validating; the cron no longer reads it.
    tzOffsetMinutes: v.optional(v.number()),
    // Per-device locales: the notification body is materialized in the
    // translation locale; the title stays language-neutral.
    uiLocale: v.optional(v.string()),
    translationLocale: v.optional(v.string()),
    // 15-minute delivery bucket floored from dailyTime ("08:07" → "08:00").
    // The cron scans indexed buckets instead of the whole table.
    deliveryBucket: v.optional(v.string()),
    enabled: v.boolean(),
    preferenceOrigin: v.optional(v.union(v.literal("default"), v.literal("chosen"))),
    // Local date (YYYY-MM-DD in the token's IANA zone) of the last daily
    // push actually sent, guarding the 15-minute cron against double sends.
    lastSentDate: v.optional(v.string()),
    // Bounded transient-retry state for one local date.
    consecutiveFailures: v.optional(v.number()),
    lastFailureDate: v.optional(v.string()),
    nextRetryAt: v.optional(v.number()),
    // Last provider error, observable forops without exposing the token.
    lastError: v.optional(v.string()),
    // Refreshed on every registration upload; tokens unseen for
    // STALE_TOKEN_DAYS are purged as probably-uninstalled.
    lastSeenAt: v.optional(v.number()),
    updatedAt: v.number(),
  })
    .index("by_user", ["userId"])
    .index("by_user_updated_at", ["userId", "updatedAt"])
    .index("by_user_preference_origin_updated_at", ["userId", "preferenceOrigin", "updatedAt"])
    .index("by_token", ["token"])
    .index("by_enabled_bucket", ["enabled", "deliveryBucket"]),

  translationReports: defineTable({
    translationId: v.id("translations"),
    reporterUserId: v.optional(v.id("users")),
    reason: v.string(),
    status: v.union(
      v.literal("open"),
      v.literal("reviewed"),
      v.literal("dismissed"),
    ),
    createdAt: v.number(),
    expiresAt: v.optional(v.number()),
    caseId: v.optional(v.id("evidenceCases")),
  })
    .index("by_status", ["status"])
    .index("by_reporter", ["reporterUserId"])
    .index("by_reporter_target", ["reporterUserId", "translationId"])
    .index("by_translation", ["translationId"])
    .index("by_case", ["caseId"])
    .index("by_expiry", ["expiresAt"]),

  languageCoverage: defineTable({
    language: v.string(),
    collectionSlug: v.optional(v.string()),
    totalHadiths: v.number(),
    officialCount: v.number(),
    aiCachedCount: v.number(),
    communityApprovedCount: v.number(),
    missingCount: v.number(),
    updatedAt: v.number(),
  }).index("by_language_collection", ["language", "collectionSlug"]),

  adminAuditLog: defineTable({
    actorUserId: v.optional(v.id("users")),
    action: v.string(),
    targetType: v.string(),
    targetId: v.string(),
    metadata: v.optional(v.any()),
    createdAt: v.number(),
  })
    .index("by_target", ["targetType", "targetId"])
    .index("by_actor", ["actorUserId"]),

  // O1 versioned offline artifacts. Each row authorizes one immutable,
  // checksummed dump or translation pack in Convex storage. Clients fetch
  // the manifest (plus a download URL) and validate bytes before
  // activating; O2 owns download, activation, and rollback.
  contentReleaseGrants: defineTable({
    licenseId: v.id("licenseRecords"),
    scope: v.union(offlineReleaseGrantScope, layeredGrantScope),
    revokedAt: v.optional(v.number()),
  }),
  contentReleases: defineTable({
    ...contentReleaseFields,
    renewedFromGrantId: v.optional(v.id("contentReleaseGrants")),
    publishedAt: v.optional(v.number()),
    withdrawnAt: v.optional(v.number()),
    expiredAt: v.optional(v.number()),
  }).index("by_collection_version", ["collectionSlug", "contentVersion"]),
  contentReleasePointers: defineTable({
    collectionSlug: v.string(),
    releaseId: v.optional(v.id("contentReleases")),
    active: v.boolean(),
    visibleTo: v.optional(v.string()),
    layeredActive: v.optional(v.boolean()),
    layeredVisibleTo: v.optional(v.string()),
    layeredArabicReleaseId: v.optional(v.id("layeredContentReleases")),
  }).index("by_collection", ["collectionSlug"])
    .index("by_active_collection", ["active", "collectionSlug"])
    .index("by_audience_collection", ["active", "visibleTo", "collectionSlug"])
    .index("by_layered_active_collection", ["layeredActive", "collectionSlug"])
    .index("by_layered_audience_collection", ["layeredActive", "layeredVisibleTo", "collectionSlug"]),

  contentReleaseAccountPointers: defineTable({
    collectionSlug: v.string(),
    releaseId: v.id("contentReleases"),
    tokenIdentifier: v.string(),
  }).index("by_collection", ["collectionSlug"])
    .index("by_account_collection", ["tokenIdentifier", "collectionSlug"]),

  layeredContentReleases: defineTable({
    ...layeredReleaseFields,
    publishedAt: v.optional(v.number()),
    withdrawnAt: v.optional(v.number()),
    expiredAt: v.optional(v.number()),
  }).index("by_manifest", ["manifestSHA256"]),
  layeredInvitationApprovals: defineTable({
    manifestSHA256: v.string(), anchorGrantId: v.id("contentReleaseGrants"),
    permissionRef: v.string(), approvalRevision: v.string(), generation: v.number(),
    expiresAt: v.number(), revokedAt: v.optional(v.number()),
  }).index("by_manifest", ["manifestSHA256"]),
  layeredReaderAccess: defineTable({
    manifestSHA256: v.string(), tokenIdentifier: v.string(), accountDigest: v.optional(v.string()),
    grantId: v.id("contentReleaseGrants"), anchorGrantId: v.id("contentReleaseGrants"), approvalGeneration: v.number(),
  }).index("by_manifest_reader", ["manifestSHA256", "tokenIdentifier"])
    .index("by_manifest_account_digest", ["manifestSHA256", "accountDigest"]),
  layeredReaderCatalog: defineTable({
    tokenIdentifier: v.string(), collectionId: v.string(),
    releaseId: v.id("layeredContentReleases"),
  }).index("by_reader_collection", ["tokenIdentifier", "collectionId"]),
  layeredContentLocales: defineTable({
    collectionId: v.string(),
    arabicContentSHA256: v.string(),
    locale: v.string(),
    releaseId: v.optional(v.id("layeredContentReleases")),
    translatedOutlineReleaseId: v.optional(v.id("layeredContentReleases")),
    readingAlternativeIds: v.optional(v.array(v.id("layeredContentReleases"))),
  }).index("by_collection_arabic_locale", ["collectionId", "arabicContentSHA256", "locale"]),
  semanticSearchUsage: defineTable({ day: v.number(), requests: v.number() }),
  layeredContentSearchIndexes: defineTable({
    index: layeredSearchIndex, grantId: v.id("contentReleaseGrants"), permissionRef: v.string(),
    stagedAt: v.optional(v.number()), withdrawnAt: v.optional(v.number()),
  })
    .index("by_manifest", ["index.manifestSHA256"]),
  layeredContentObjects: defineTable(registeredLayerObject)
    .index("by_sha256", ["sha256"]),
  layeredArtifactAuthorities: defineTable(layeredArtifactAuthorityFields)
    .index("by_manifest", ["manifestSHA256"])
    .index("by_release", ["releaseId"]),
  layeredArtifactBuckets: defineTable(layeredArtifactBucketFields)
    .index("by_release_bucket", ["releaseId", "bucket"]),
  // A verified publisher's canonical membership is not part of the hot release doc.
  layeredPublisherCoverage: defineTable({
    releaseId: v.id("layeredContentReleases"), arabicContentSHA256: v.string(),
    basePassageCount: v.number(), bits: v.bytes(),
  }).index("by_release", ["releaseId"]),
  layeredContentLocations: defineTable({
    locatorSHA256: v.string(),
    bucket: v.number(),
    records: v.array(passageLocation),
  }).index("by_locator_bucket", ["locatorSHA256", "bucket"]),
  layeredContentOutline: defineTable({
    arabicContentSHA256: v.string(),
    outlineShard: v.number(),
    headings: v.array(layeredHeadingSummary),
  }).index("by_arabic_outline", ["arabicContentSHA256", "outlineShard"]),
  layeredContentAliases: defineTable({
    address: corpusAddress,
    addressKey: v.string(),
    collectionId: v.string(),
    canonicalId: v.string(),
    reviewRef: v.string(),
  }).index("by_address", ["addressKey"])
    .index("by_collection_kind", ["collectionId", "address.kind"])
    .index("by_passage_kind", ["collectionId", "canonicalId", "address.kind"]),
  layeredContentCrosswalks: defineTable({
    decision: reviewedCrosswalk,
    sha256: v.string(),
  }).index("by_sha256", ["sha256"]),

  v2TranslationSources: defineTable({
    releaseId: v.union(v.id("contentReleases"), v.id("layeredContentReleases")),
    ...translationSource.fields,
  }).index("by_release_and_canonical", ["releaseId", "canonicalId"]),
  v2TranslationComparisonReviews: defineTable({
    sourceId: v.id("v2TranslationSources"),
    originalRevision: v.string(),
    ...comparisonEdition.fields,
    verdict: comparisonReviewVerdict,
    decisionReceipt: v.string(),
    expiresAt: v.number(),
  }).index("by_exact_pair", ["sourceId", "locale", "snapshotSHA256", "textSHA256"])
    .index("by_decision_receipt", ["decisionReceipt"]),
  v2TranslationProcessingPolicies: defineTable({
    sourceId: v.id("v2TranslationSources"),
    locale: v.string(),
    processorModel: v.string(),
    audience: v.literal("signed_in_readers"),
    deliveryGrantId: v.id("contentReleaseGrants"),
    termsReceipt: v.string(),
    expiresAt: v.number(),
    revokedAt: v.optional(v.number()),
    explanationRevision: v.optional(v.string()),
    explanationProfile: v.optional(v.literal("publisher-explanation-v1")),
    publisherDigests: v.array(v.string()),
  }).index("by_source_locale_model_profile", ["sourceId", "locale", "processorModel", "explanationProfile"])
    .index("by_source_locale_receipt", ["sourceId", "locale", "termsReceipt"]),
  v2TranslationProcessingGrants: defineTable({
    sourceId: v.id("v2TranslationSources"),
    locale: v.string(),
    processorModel: v.string(),
    termsReceipt: v.string(),
    permitsPrivateDisplay: v.literal(true),
    comparison: v.optional(comparisonAuthorization),
    expiresAt: v.number(),
    revokedAt: v.optional(v.number()),
    explanationRevision: v.optional(v.string()),
    explanationProfile: v.optional(v.literal("publisher-explanation-v1")),
    layeredAccount: v.optional(v.string()),
    layeredOwnerId: v.optional(v.id("users")),
    publisherDigests: v.optional(v.array(v.string())),
    processingPolicyId: v.optional(v.id("v2TranslationProcessingPolicies")),
    layeredDeliveryGrantId: v.optional(v.id("contentReleaseGrants")),
  }).index("by_source_locale_model", ["sourceId", "locale", "processorModel"])
    .index("by_source_account_locale_model", ["sourceId", "layeredAccount", "locale", "processorModel", "explanationProfile"])
    .index("by_source_account_locale_receipt", ["sourceId", "layeredAccount", "locale", "termsReceipt"])
    .index("by_layered_owner", ["layeredOwnerId"]),
  retiredTranslationApprovals: defineTable({
    approvalReceipt: v.string(),
  }).index("by_approval_receipt", ["approvalReceipt"]),
  v2TranslationSharingGrants: defineTable({
    ...approvedTranslationScope.fields,
    correction: v.optional(v.object({
      submissionId: v.id("communitySubmissions"),
      packetSHA256: v.string(),
      publicationId: v.optional(v.id("evidencePublicationRevisions")),
      reviewDueAt: v.optional(v.number()),
      reviewAttempts: v.optional(v.number()),
    })),
    approvalReceipt: v.string(),
    expiresAt: v.number(),
    revokedAt: v.optional(v.number()),
    expiredAt: v.optional(v.number()),
  }).index("by_correction_approval", ["correction.submissionId", "approvalReceipt"])
    .index("by_approval_receipt", ["approvalReceipt"])
    .index("by_correction_review_due", ["correction.reviewDueAt"]),
  v2TranslationRevisions: defineTable({
    originalKey: v.string(),
    locale: v.string(),
    kind: derivedTranslationKind,
    content: v.string(),
    grantId: v.id("v2TranslationSharingGrants"),
    approvedAt: v.number(),
  }).index("by_grant", ["grantId"]),
  v2TranslationHeads: defineTable({
    originalKey: v.string(),
    locale: v.string(),
    revisionId: v.id("v2TranslationRevisions"),
  }).index("by_original_and_locale", ["originalKey", "locale"]),

  v2TranslationReports: defineTable({
    reporterUserId: v.id("users"),
    ...v2SharedRevisionTarget.fields,
    caseId: v.optional(v.id("evidenceCases")),
    reason: v.string(),
    createdAt: v.number(),
    expiresAt: v.number(),
  }).index("by_reporter_revision", ["reporterUserId", "revisionId", "contentVersion", "collectionSlug", "canonicalId", "locale", "originalRevision"])
    .index("by_case_and_expiry", ["caseId", "expiresAt"]).index("by_expiry", ["expiresAt"])
    .index("by_binding_and_expiry", ["revisionId", "contentVersion", "collectionSlug", "canonicalId", "locale", "originalRevision", "expiresAt"]),

  v2TranslationOfflineOverlays: defineTable({
    releaseId: v.id("contentReleases"),
    locale: v.string(),
    members: v.array(v.object({ canonicalId: v.string(), revisionId: v.id("v2TranslationRevisions") })),
    approvalReceipt: v.string(),
    version: v.string(),
    offlineAccessUntil: v.number(),
    revokedAt: v.optional(v.number()),
    expiredAt: v.optional(v.number()),
  }).index("by_release_locale", ["releaseId", "locale"]).index("by_approval_receipt", ["approvalReceipt"]),

  offlineArtifacts: defineTable({
    kind: v.union(v.literal("base"), v.literal("pack")),
    collectionSlug: v.string(),
    locale: v.optional(v.string()),
    schemaVersion: v.number(),
    contentVersion: v.string(),
    baseContentVersion: v.optional(v.string()),
    storageId: v.id("_storage"),
    sha256: v.string(),
    byteSize: v.number(),
    minAppVersion: v.string(),
    generatedAt: v.number(),
    licenseRecordId: v.id("licenseRecords"),
    compatiblePacks: v.array(v.string()),
    createdAt: v.number(),
    updatedAt: v.number(),
  }).index("by_kind_collection", ["kind", "collectionSlug"])
    .index("by_storage_id", ["storageId"])
    .index("by_kind_collection_schema_generated_at", ["kind", "collectionSlug", "schemaVersion", "generatedAt"]),
});
