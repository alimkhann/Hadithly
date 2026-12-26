import { v } from "convex/values";
import { MIB, type VerifiedAttachment } from "./feedbackProtocol";
export const feedbackMime = v.union(v.literal("image/png"), v.literal("image/jpeg"), v.literal("video/mp4"), v.literal("video/quicktime"));
export const feedbackAttachment = v.object({ kind: v.union(v.literal("image"), v.literal("video")), mimeType: feedbackMime, byteSize: v.number(), sha256: v.string() });
export const generalFeedbackFields = { kind: v.optional(v.literal("general")), subject: v.optional(v.string()) };
export const feedbackFields = { ...generalFeedbackFields, requestId: v.string(), reportId: v.string(), ownerDigest: v.string(), accountSubjectDigest: v.optional(v.string()), fingerprint: v.string(),
  platform: v.union(v.literal("ios"), v.literal("android")), appVersion: v.string(), text: v.string(), consent: v.literal(true),
  attachments: v.array(feedbackAttachment), transport: v.union(v.literal("local"), v.literal("r2")),
  state: v.union(v.literal("pending"), v.literal("accepted"), v.literal("failed")),
  attemptId: v.string(), attempts: v.number(), leaseUntil: v.number(), expiresAt: v.number() };
export const reservationResult = v.union(
  v.object({ status: v.literal("reserved"), reportId: v.string(), attemptId: v.string() }),
  v.object({ status: v.literal("accepted"), reportId: v.string() }),
  v.object({ status: v.literal("conflict") }),
  v.object({ status: v.literal("limited") }),
  v.object({ status: v.literal("denied") }),
);
export const limits = { accountReports: 5, guestReports: 2, totalReports: 60, guestTotal: 15,
  globalBytes: 300 * MIB, guestBytes: 50 * MIB, attempts: 3, lease: 10 * 60_000,
  pendingLifetime: 24 * 60 * 60_000, retention: 30 * 24 * 60 * 60_000 };
export const mediaBytes = (attachments: Pick<VerifiedAttachment, "byteSize">[]) => attachments.reduce((n, a) => n + a.byteSize, 0);
