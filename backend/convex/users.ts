import { scheduleExpiry } from "./subscriptions";
import { subscriptionAccess } from "./lib/revenueCat";
import { requireAccountNotDeleting, prepareAccountDeletion as prepareDeletion, authorizeAccountDeletion, markAccountDeleting } from "./lib/accountDeletion";
import { syncDeletionAuthorization, syncDeletionResult, type SyncDeletionResult } from "./lib/librarySyncPolicy";
import { requireLibraryBinding } from "./lib/librarySyncIdentity";
import { effectiveSavedMembership } from "./lib/savedMembership";
import { internalMutation, internalQuery, mutation, query } from "./_generated/server";
import { v } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import type { MutationCtx } from "./_generated/server";
import { isLocalContentBackend } from "./lib/developmentContent";
import { textDigest } from "./lib/evidenceReviewPolicy";
import { requireIdentity } from "./lib/identity";
import { deleteEvidenceForSubmission } from "./evidence";
import { deleteV2Report } from "./v2ReportReviews";
import { deleteContribution } from "./translations";
import {
  defaultReaderPreferences,
  legacyReaderPreferencesValidator,
  parseReaderPreferences,
  readerPreferencesValidator,
  type ReaderPreferences,
} from "./lib/preferences";


/**
 * Upserts the signed-in user from their Clerk identity. Called by the app
 * right after sign-in.
 *
 * F2 migration: the first call after this deploy seeds `readerPreferences`
 * with both locales from the legacy `preferredLanguage` value and marks the
 * row with `localesMigrated`. Once marked, the locales are never re-seeded,
 * so a later explicit choice (updateReaderPreferences) is never reset. After
 * the migration, incoming `preferredLanguage` from clients is ignored —
 * `readerPreferences` is the authoritative contract.
 *
 * `readerPreferences` follows last-write-wins by `updatedAt`, so a device
 * holding a newer explicit choice wins over a stale sync payload.
 */
export const ensureCurrentUser = mutation({
  args: {
    capability: v.optional(v.string()),
    preferredLanguage: v.optional(v.string()),
    readerPreferences: v.optional(v.union(readerPreferencesValidator, legacyReaderPreferencesValidator)),
  },
  handler: async (ctx, args) => {
    if (args.capability !== undefined) await requireLibraryBinding(ctx, args.capability);
    const identity = await requireIdentity(ctx);
    await requireAccountNotDeleting(ctx, identity.clerkId);
    const now = Date.now();
    const existing = await ctx.db
      .query("users")
      .withIndex("by_clerk_id", (q) => q.eq("clerkId", identity.clerkId))
      .unique();

    if (existing) {
      const shouldMigrateLocales = existing.localesMigrated !== true;
      const incomingPreferences = args.readerPreferences
        ? parseReaderPreferences({ ...args.readerPreferences,
            translationFont: ("translationFont" in args.readerPreferences ? args.readerPreferences.translationFont : undefined)
              ?? (existing.readerPreferences as ReaderPreferences | undefined)?.translationFont })
        : undefined;

      let readerPreferences = existing.readerPreferences as
        | ReaderPreferences
        | undefined;
      if (shouldMigrateLocales) {
        // A pre-F2 row's preferredLanguage is authoritative for its first
        // migration. Every fresh client has a default en/en object, so letting
        // that unmodified payload win here would erase the user's saved
        // translation language on a reinstall or second device.
        const seedLanguage =
          existing.preferredLanguage ?? args.preferredLanguage ?? "en";
        readerPreferences = defaultReaderPreferences(seedLanguage, now);
        // A real pre-sign-in choice has a local write timestamp; preserve it
        // without treating the initial default object as an explicit choice.
        if (incomingPreferences && incomingPreferences.updatedAt > 0) {
          readerPreferences = incomingPreferences;
        }
      } else if (
        incomingPreferences &&
        (readerPreferences === undefined ||
          readerPreferences.updatedAt <= incomingPreferences.updatedAt)
      ) {
        readerPreferences = incomingPreferences;
      }

      const access = subscriptionAccess(existing, now);
      await ctx.db.patch(existing._id, {
        subscriptionExpiryJob: await scheduleExpiry(ctx, existing, access?.until),
        entitlementExpiresAt: access?.until,
        email: existing.email ?? identity.email,
        displayName: existing.displayName ?? identity.name,
        avatarUrl: existing.avatarUrl ?? identity.pictureUrl,
        // Keep the legacy field coherent for pre-F2 readers during the
        // migration window; readerPreferences remains authoritative.
        preferredLanguage:
          readerPreferences?.translationLocale ?? existing.preferredLanguage,
        readerPreferences,
        localesMigrated: shouldMigrateLocales ? true : existing.localesMigrated,
        updatedAt: now,
      });
      return existing._id;
    }

    const readerPreferences = args.readerPreferences
      ? parseReaderPreferences(args.readerPreferences)
      : defaultReaderPreferences(args.preferredLanguage ?? "en", now);
    return await ctx.db.insert("users", {
      clerkId: identity.clerkId,
      email: identity.email,
      displayName: identity.name,
      avatarUrl: identity.pictureUrl,
      preferredLanguage: args.preferredLanguage ?? "en",
      readerPreferences,
      localesMigrated: true,
      subscriptionTier: "free",
      createdAt: now,
      updatedAt: now,
    });
  },
});

/**
 * Persists an explicit reader preference change (Settings, reader sheet).
 * Last-write-wins by `updatedAt` against the stored row. Rejects the
 * all-hidden visibility state in shared domain logic.
 */
export const updateReaderPreferences = mutation({
  args: {
    capability: v.optional(v.string()), readerPreferences: v.union(readerPreferencesValidator, legacyReaderPreferencesValidator) },
  handler: async (ctx, args) => {
    if (args.capability !== undefined) await requireLibraryBinding(ctx, args.capability);
    const identity = await requireIdentity(ctx);
    const now = Date.now();
    const existing = await ctx.db
      .query("users")
      .withIndex("by_clerk_id", (q) => q.eq("clerkId", identity.clerkId))
      .unique();
    if (!existing) {
      throw new Error(
        "NotFound: no Hadithly user exists for the signed-in identity",
      );
    }

    const stored = existing.readerPreferences as ReaderPreferences | undefined;
    const incoming = parseReaderPreferences({ ...args.readerPreferences,
      translationFont: ("translationFont" in args.readerPreferences ? args.readerPreferences.translationFont : undefined)
        ?? stored?.translationFont });
    if (stored !== undefined && stored.updatedAt > incoming.updatedAt) {
      return { applied: false as const };
    }

    await ctx.db.patch(existing._id, {
      preferredLanguage: incoming.translationLocale,
      readerPreferences: incoming,
      localesMigrated: true,
      updatedAt: now,
    });
    return { applied: true as const };
  },
});

/** One-shot read so clients can adopt the authoritative stored preferences. */
export const getCurrentUserPreferences = query({
  args: { capability: v.optional(v.string()) },
  handler: async (ctx, args) => {
    if (args.capability !== undefined) await requireLibraryBinding(ctx, args.capability);
    const identity = await requireIdentity(ctx);
    const user = await ctx.db
      .query("users")
      .withIndex("by_clerk_id", (q) => q.eq("clerkId", identity.clerkId))
      .unique();
    if (!user) return { readerPreferences: null, translationFontSupported: true };
    return {
      translationFontSupported: true,
      readerPreferences: user.readerPreferences
        ? parseReaderPreferences(user.readerPreferences)
        : null,
    };
  },
});

export const getCurrentUser = query({
  args: {},
  handler: async (ctx) => {
    const identity = await requireIdentity(ctx);
    const user = await ctx.db
      .query("users")
      .withIndex("by_clerk_id", (q) => q.eq("clerkId", identity.clerkId))
      .unique();
    if (!user) return null;
    const access = subscriptionAccess(user, Date.now());
    return { ...user, subscriptionExpiryJob: undefined, subscriptionTier: access ? user.subscriptionTier : "free" as const, entitlementExpiresAt: access?.until };
  },
});

/**
 * S1 portable export. Returns only the signed-in user's own data: account
 * summary, reader preferences, Saved folders/items joined to canonical hadith
 * identity, reading progress, legacy Saved rows, and the user's own
 * contribution drafts. Never includes push tokens, other users, audit rows,
 * or reports. Clients gate this behind an explicit user action plus device
 * reauthentication (biometric/passcode) before sharing the file.
 */
export const exportCurrentUserData = query({
  args: { capability: v.optional(v.string()) },
  handler: async (ctx, args) => {
    if (args.capability !== undefined) await requireLibraryBinding(ctx, args.capability);
    const identity = await requireIdentity(ctx);
    const generatedAt = Date.now();
    const user = await ctx.db
      .query("users")
      .withIndex("by_clerk_id", (q) => q.eq("clerkId", identity.clerkId))
      .unique();
    if (!user) {
      return {
        generatedAt,
        account: null,
        readerPreferences: null,
        notificationPreferences: null,
        savedFolders: [],
        savedItems: [],
        readingProgress: [],
        legacy: { bookmarks: [], favorites: [], notes: [] },
        submissions: [],
        evidenceItems: [],
        sharedTranslationReports: [],
        sync: { streams: [], retirements: [] },
      };
    }

    const [folders, items, progress, bookmarks, favorites, notes, submissions, evidenceItems] =
      await Promise.all([
        ctx.db.query("savedFolders").withIndex("by_user", (q) => q.eq("userId", user._id)).collect(),
        ctx.db.query("savedItems").withIndex("by_user", (q) => q.eq("userId", user._id)).collect(),
        ctx.db.query("readingProgress").withIndex("by_user_collection", (q) => q.eq("userId", user._id)).collect(),
        ctx.db.query("bookmarks").withIndex("by_user", (q) => q.eq("userId", user._id)).collect(),
        ctx.db.query("favorites").withIndex("by_user", (q) => q.eq("userId", user._id)).collect(),
        ctx.db.query("notes").withIndex("by_user_hadith", (q) => q.eq("userId", user._id)).collect(),
        ctx.db.query("communitySubmissions").withIndex("by_submitted_by", (q) => q.eq("submittedBy", user._id)).collect(),
        ctx.db.query("evidenceItems").withIndex("by_owner", (q) => q.eq("ownerUserId", user._id)).collect(),
      ]);

    const sharedTranslationReports = [];
    for await (const report of ctx.db.query("v2TranslationReports").withIndex("by_reporter_revision", q => q.eq("reporterUserId", user._id))) {
      if (report.expiresAt <= generatedAt) continue;
      const { collectionSlug, contentVersion, canonicalId, locale, originalRevision, revisionId, reason, createdAt } = report;
      sharedTranslationReports.push({ collectionSlug, contentVersion, canonicalId, locale, originalRevision, revisionId, reason, createdAt });
    }

    const syncStreams = await ctx.db.query("librarySyncStreams").withIndex("by_user", q => q.eq("userId", user._id)).collect();
    const syncRetirements = await ctx.db.query("librarySyncRetirements").withIndex("by_user", q => q.eq("userId", user._id)).collect();

    const hadithIds = new Set<string>();
    for (const row of [...items, ...bookmarks, ...favorites, ...notes]) {
      hadithIds.add(row.hadithId.toString());
    }
    for (const row of progress) {
      hadithIds.add(row.hadithId.toString());
    }
    const hadithDocs = await Promise.all(
      [...hadithIds].map(async (id) => {
        try {
          return await ctx.db.get(id as Id<"hadiths">);
        } catch {
          return null;
        }
      }),
    );
    const hadithById = new Map(
      hadithDocs
        .filter((doc): doc is NonNullable<typeof doc> => doc !== null)
        .map((doc) => [doc._id.toString(), doc] as const),
    );
    const hadithRef = (hadithId: Id<"hadiths">) => {
      const doc = hadithById.get(hadithId.toString());
      if (!doc) return { hadithId: hadithId.toString(), missing: true as const };
      return {
        hadithId: hadithId.toString(),
        canonicalId: doc.canonicalId ?? null,
        collectionSlug: doc.collectionSlug,
        providerHadithId: doc.providerHadithId,
        referenceDisplay: doc.referenceDisplay,
      };
    };

    return {
      generatedAt,
      account: {
        email: user.email ?? null,
        displayName: user.displayName ?? null,
        subscriptionTier: subscriptionAccess(user, generatedAt) ? user.subscriptionTier : "free",
        createdAt: user.createdAt,
      },
      sync: { streams: syncStreams.map(stream => ({ clientKey: stream.clientKey, closedThrough: stream.closedThrough, ...(stream.slot ? { slot: stream.slot } : {}) })),
        retirements: syncRetirements.map(row => ({ clientKey: row.clientKey, sequence: row.sequence })) },
      readerPreferences:
        (user.readerPreferences as ReaderPreferences | undefined) ?? null,
      notificationPreferences: user.dailyNotificationEnabled !== undefined && user.dailyNotificationTime !== undefined
        ? { enabled: user.dailyNotificationEnabled, dailyTime: user.dailyNotificationTime }
        : null,
      savedFolders: folders.map((folder) => ({
        name: folder.name,
        createdAt: folder.createdAt,
        updatedAt: folder.updatedAt,
      })),
      savedItems: await Promise.all(items.map(async (item) => {
        const effective = await effectiveSavedMembership(ctx, item);
        return {
        hadith: hadithRef(item.hadithId),
        bookmarkCreatedAt: item.bookmarkCreatedAt ?? null,
        favoriteCreatedAt: item.favoriteCreatedAt ?? null,
        noteContent: item.noteContent ?? null,
        noteUpdatedAt: item.noteUpdatedAt ?? null,
        folderName: folders.find(
          (folder) =>
            effective.folderId !== undefined && folder._id.toString() === effective.folderId.toString(),
        )?.name,
        updatedAt: Math.max(item.updatedAt, effective.at ?? 0),
      }; })),
      readingProgress: progress.map((row) => ({
        collectionSlug: row.collectionSlug,
        hadith: hadithRef(row.hadithId),
        position: (row.position as unknown as Record<string, unknown> | undefined) ?? null,
        updatedAt: row.updatedAt,
      })),
      legacy: {
        bookmarks: bookmarks.map((row) => ({
          hadith: hadithRef(row.hadithId),
          createdAt: row.createdAt,
        })),
        favorites: favorites.map((row) => ({
          hadith: hadithRef(row.hadithId),
          createdAt: row.createdAt,
        })),
        notes: notes.map((row) => ({
          hadith: hadithRef(row.hadithId),
          content: row.content,
          updatedAt: row.updatedAt,
        })),
      },
      submissions: submissions.map((row) => ({
        ...(row.v2Target ? { v2Target: row.v2Target } : {}),
        language: row.language,
        proposedContent: row.proposedContent,
        status: row.status,
        createdAt: row.createdAt,
      })),
      sharedTranslationReports,
      evidenceItems: evidenceItems.map((item) => ({
        submissionId: item.submissionId,
        kind: item.source.kind,
        state: item.state,
        sourceUrl: item.source.kind === "url" ? item.source.url : null,
        displayName: item.source.kind === "file" ? item.source.displayName : null,
        contentType: item.source.kind === "file" ? item.source.verifiedMime ?? item.source.declaredMime : null,
        size: item.source.kind === "file" ? item.source.size ?? null : null,
      })),
    };
  },
});

/** Returns a JWT-derived subject and opaque authorization without starting erasure. */
export const prepareAccountDeletion = mutation({ args: {}, returns: syncDeletionAuthorization, handler: prepareDeletion });

/**
 * Atomically marks the verified subject against recreation and erases its data.
 * A lost-response retry prepares a fresh authorization without bootstrapping a user.
 */
export const deleteCurrentUser = mutation({
  args: { authorization: v.string() },
  returns: syncDeletionResult,
  handler: async (ctx, args): Promise<SyncDeletionResult> => {
    const identity = await authorizeAccountDeletion(ctx, args.authorization);
    const user = await ctx.db
      .query("users")
      .withIndex("by_clerk_id", (q) => q.eq("clerkId", identity.clerkId))
      .unique();

    return { subject: identity.clerkId, deleted: await eraseCurrentAccount(ctx, user) };
  },
});

export const reconcileLocalRecoveryRecord = internalMutation({
  args: {
    kind: v.union(v.literal("revoke"), v.literal("erase")),
    userId: v.id("users"),
    subjectDigest: v.string(),
  },
  returns: v.union(v.literal("applied"), v.literal("already_erased")),
  handler: async (ctx, { kind, userId, subjectDigest }) => {
    if (!isLocalContentBackend(process.env.CONVEX_CLOUD_URL) ||
        process.env.HADITHLY_LOCAL_RECOVERY !== "isolated-fixture" ||
        !/^[0-9a-f]{64}$/.test(subjectDigest)) throw new Error("LOCAL_RECOVERY_DISABLED");

    const user = await ctx.db.get(userId);
    if (!user) {
      const marker = await ctx.db.query("accountDeletionMarkers")
        .withIndex("by_subject", q => q.eq("subjectDigest", subjectDigest)).unique();
      if (!marker) throw new Error("RECOVERY_OWNER_NOT_FOUND");
      return "already_erased";
    }
    if (await textDigest(user.clerkId) !== subjectDigest) throw new Error("RECOVERY_OWNER_MISMATCH");
    if (kind === "erase") {
      await markAccountDeleting(ctx, subjectDigest);
      await eraseCurrentAccount(ctx, user);
      return "applied";
    }
    if (user.subscriptionTier !== "free" || user.subscriptionPurchases?.length ||
        user.entitlementExpiresAt !== undefined || user.subscriptionExpiryJob) {
      await ctx.db.patch(userId, {
        subscriptionTier: "free", subscriptionPurchases: [],
        entitlementExpiresAt: undefined, subscriptionExpiryJob: await scheduleExpiry(ctx, user),
        subscriptionRefreshRevision: (user.subscriptionRefreshRevision ?? 0) + 1,
      });
    }
    return "applied";
  },
});

async function eraseCurrentAccount(ctx: MutationCtx, user: Doc<"users"> | null) {
  if (user) {
    const [
      bookmarks,
      favorites,
      notes,
      savedItems,
      savedFolders,
      readingProgress,
      pushTokens,
      submissions,
      contributedTranslations,
      generatedTranslations,
      reports,
      auditRows,
    ] = await Promise.all([
      ctx.db.query("bookmarks").withIndex("by_user", (q) => q.eq("userId", user._id)).collect(),
      ctx.db.query("favorites").withIndex("by_user", (q) => q.eq("userId", user._id)).collect(),
      ctx.db.query("notes").withIndex("by_user_hadith", (q) => q.eq("userId", user._id)).collect(),
      ctx.db.query("savedItems").withIndex("by_user", (q) => q.eq("userId", user._id)).collect(),
      ctx.db.query("savedFolders").withIndex("by_user", (q) => q.eq("userId", user._id)).collect(),
      ctx.db.query("readingProgress").withIndex("by_user_collection", (q) => q.eq("userId", user._id)).collect(),
      ctx.db.query("pushTokens").withIndex("by_user", (q) => q.eq("userId", user._id)).collect(),
      ctx.db.query("communitySubmissions").withIndex("by_submitted_by", (q) => q.eq("submittedBy", user._id)).collect(),
      ctx.db.query("translations").withIndex("by_contributor_user", (q) => q.eq("contributorUserId", user._id)).collect(),
      ctx.db.query("translations").withIndex("by_generated_user", (q) => q.eq("generatedByUserId", user._id)).collect(),
      ctx.db.query("translationReports").withIndex("by_reporter", (q) => q.eq("reporterUserId", user._id)).collect(),
      ctx.db.query("adminAuditLog").withIndex("by_actor", (q) => q.eq("actorUserId", user._id)).collect(),
    ]);

    for (const table of ["librarySyncBindings", "librarySyncStreams", "librarySyncRetirements", "librarySyncMarks", "librarySyncFolderKeys", "librarySyncVersions"] as const) {
      const rows = await ctx.db.query(table).withIndex("by_user", q => q.eq("userId", user._id)).collect();
      for (const row of rows) await ctx.db.delete(row._id);
    }

    for (const translation of contributedTranslations) await deleteContribution(ctx, translation);
    for (const submission of submissions) {
      await deleteEvidenceForSubmission(ctx, submission._id);
    }

    for (const row of [
      ...bookmarks,
      ...favorites,
      ...notes,
      ...savedItems,
      ...savedFolders,
      ...readingProgress,
      ...pushTokens,
      ...submissions,
      ...reports,
    ]) {
      await ctx.db.delete(row._id);
    }

    for await (const report of ctx.db.query("v2TranslationReports").withIndex("by_reporter_revision", q => q.eq("reporterUserId", user._id))) {
      await deleteV2Report(ctx, report);
    }

    const contributedIds = new Set(contributedTranslations.map((row) => row._id.toString()));
    for (const translation of generatedTranslations) {
      if (!contributedIds.has(translation._id.toString())) {
        await ctx.db.patch(translation._id, { generatedByUserId: undefined });
      }
    }
    for (const auditRow of auditRows) {
      await ctx.db.patch(auditRow._id, { actorUserId: undefined });
    }
    for (const row of await ctx.db.query("evidenceAuditActors").withIndex("by_user", q => q.eq("userId", user._id)).collect()) await ctx.db.delete(row._id);
    for (const row of await ctx.db.query("aiUsageCharges").withIndex("by_user_time", q => q.eq("userId", user._id)).collect()) await ctx.db.delete(row._id);
    // Keep the global lease and immutable success facts. A late completion can
    // still cache public content, but cannot charge a deleted/recreated account.
    for await (const row of ctx.db.query("aiGenerationJobs").withIndex("by_user_status", q => q.eq("userId", user._id))) await ctx.db.patch(row._id, {
      userId: undefined,
      ...(row.v2 ? { v2: { ...row.v2, result: undefined,
        ...("schemaVersion" in row.v2 ? { accountDigest: undefined } : {}) } } : {}),
    });
    for (const row of await ctx.db.query("generationChallenges").withIndex("by_user_time", q => q.eq("userId", user._id)).collect()) await ctx.db.delete(row._id);
    for (const row of await ctx.db.query("generationCredentials").withIndex("by_user", q => q.eq("userId", user._id)).collect()) await ctx.db.delete(row._id);
    for (const row of await ctx.db.query("subscriptionWebhookTargets").withIndex("by_user", q => q.eq("userId", user._id)).collect()) await ctx.db.delete(row._id);
    for (const row of await ctx.db.query("aiRateLimits").withIndex("by_user", q => q.eq("userId", user._id)).collect()) await ctx.db.delete(row._id);
    for (const kind of ["submission", "report", "appeal"] as const) {
      const rows = await ctx.db.query("evidenceRequestEvents").withIndex("by_user_kind_time", q => q.eq("userId", user._id).eq("kind", kind)).collect();
      for (const row of rows) await ctx.db.delete(row._id);
    }
    await ctx.scheduler.runAfter(0, internal.evidenceCases.reassessPublished, { paginationOpts: { cursor: null, numItems: 25 } });
    for (const submission of submissions) {
      const rows = await ctx.db.query("evidenceReviewSpendEvents").withIndex("by_submission_time", q => q.eq("submissionId", submission._id)).collect();
      for (const row of rows) await ctx.db.delete(row._id);
    }

    await scheduleExpiry(ctx, user);
    await ctx.db.delete(user._id);
    await ctx.scheduler.runAfter(0, internal.librarySync.eraseFolderManifestOwner, { userId: user._id });
    await ctx.scheduler.runAfter(0, internal.layeredTranslation.eraseProcessingOwner, { userId: user._id });
    return true;
  }
  return false;
}

/** Bounded retention for unused preparation grants; erasure deny markers are retained. */
export const pruneExpiredDeletionAuthorizations = internalMutation({
  args: {},
  handler: async (ctx): Promise<{ deleted: number }> => {
    const rows = await ctx.db.query("accountDeletionAuthorizations").withIndex("by_expiry", q => q.lte("validUntil", Date.now())).take(100);
    for (const row of rows) await ctx.db.delete(row._id);
    if (rows.length === 100) await ctx.scheduler.runAfter(0, internal.users.pruneExpiredDeletionAuthorizations, {});
    return { deleted: rows.length };
  },
});

/** Internal: resolve a user row by Clerk id. Safe to call from actions
 * (no auth context needed) — used by AI/webhook flows. */
export const getByClerkId = internalQuery({
  args: { clerkId: v.string() },
  handler: async (ctx, args) =>
    await ctx.db
      .query("users")
      .withIndex("by_clerk_id", (q) => q.eq("clerkId", args.clerkId))
      .unique(),
});
