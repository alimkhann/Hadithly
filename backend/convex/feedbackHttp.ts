import { httpAction, type ActionCtx } from "./_generated/server";
import { internal } from "./_generated/api";
import { isLocalContentBackend } from "./lib/developmentContent";
import { HOSTED_MEDIA_LIMIT, LOCAL_MEDIA_LIMIT, LOCAL_MEDIA_STORAGE_TYPE, MAX_METADATA_BYTES, FeedbackError,
  feedbackFailure, feedbackFingerprint, feedbackReply, hashBytes, parseFeedbackRequest, parseMetadata, readBoundedBytes, sha256, uuid,
  type FeedbackMetadata, type VerifiedAttachment } from "./lib/feedbackProtocol";

function err(status: number, code: ConstructorParameters<typeof FeedbackError>[1]): never { throw new FeedbackError(status, code); }
const encode = (text: string) => new TextEncoder().encode(text);
const record = (v: unknown): v is Record<string, unknown> => typeof v === "object" && v !== null && !Array.isArray(v);
const exactKeys = (v: object, names: string) => Object.keys(v).sort().join(",") === names;

async function sameSecret(expected: string | undefined, provided: string | null): Promise<boolean> {
  if (!expected || !provided || !sha256.test(provided) || !sha256.test(expected)) return false;
  const [a, b] = await Promise.all([hashBytes(encode(expected)), hashBytes(encode(provided))]);
  let mismatch = 0;
  for (let i = 0; i < a.length; i++) mismatch |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return mismatch === 0;
}
function nativeOnly(request: Request) {
  if (request.headers.has("origin") || request.headers.has("cookie")) err(401, "unauthorized");
}
function localEnabled() {
  return process.env.FEEDBACK_LOCAL_ENABLED === "1" && isLocalContentBackend(process.env.CONVEX_CLOUD_URL) &&
    process.env.HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY !== "true";
}
function hostedEnabled() {
  return process.env.FEEDBACK_HOSTED_ENABLED === "1" &&
    /^https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)?\.convex\.cloud$/.test(process.env.CONVEX_CLOUD_URL ?? "");
}
async function verifiedIdentity(ctx: ActionCtx, request: Request) {
  const identity = await ctx.auth.getUserIdentity();
  if (request.headers.has("authorization") && (!identity || !identity.tokenIdentifier || !identity.subject)) err(401, "unauthorized");
  return identity;
}
async function reserve(ctx: ActionCtx, request: Request, m: FeedbackMetadata, attachments: VerifiedAttachment[], fingerprint: string,
  transport: "local" | "r2", localQaVerified = false) {
  const identity = await verifiedIdentity(ctx, request);
  const guest = !identity;
  const ownerDigest = await hashBytes(encode(identity ? "account:" + identity.tokenIdentifier : "install:" + m.installId));
  const result = await ctx.runMutation(internal.feedback.reserve, {
    ownerDigest, guest, accountSubjectDigest: identity ? await hashBytes(encode(identity.subject)) : undefined, requestId: m.requestId, reportId: crypto.randomUUID(), attemptId: crypto.randomUUID(),
    fingerprint, platform: m.platform, appVersion: m.appVersion, text: m.text, attachments, transport,
    ...(localQaVerified && transport === "local" && m.kind === "translation" && m.translation.kind === "layered" ? { localQaVerified: true } : {}),
    ...(m.kind === "general" ? { kind: m.kind, subject: m.subject }
      : m.kind === "translation" ? { kind: m.kind, translation: m.translation } : {}),
  });
  if (result.status === "conflict") err(409, "conflict");
  if (result.status === "limited") err(429, "rate_limited");
  if (result.status === "denied") err(401, "unauthorized");
  if (result.status === "reference_unavailable") err(422, "reference_unavailable");
  return result;
}

export const submitLocalFeedback = httpAction(async (ctx, request) => {
  try {
    nativeOnly(request);
    if (!localEnabled()) err(503, "unavailable");
    const identity = await verifiedIdentity(ctx, request);
    const key = request.headers.get("X-Hadithly-Local-QA");
    const localQaVerified = !!key && sha256.test(key) &&
      await sameSecret(process.env.HADITHLY_LOCAL_QA_KEY_SHA256, await hashBytes(encode(key)));
    if (!identity && !localQaVerified) err(401, "unauthorized");
    const payload = await parseFeedbackRequest(request, LOCAL_MEDIA_LIMIT);
    const result = await reserve(ctx, request, payload.metadata, payload.attachments, payload.fingerprint, "local", localQaVerified);
    if (result.status === "accepted") return feedbackReply(200, result);
    if (result.status !== "reserved") err(503, "unavailable");
    const attempt = { reportId: result.reportId, attemptId: result.attemptId, fingerprint: payload.fingerprint };
    try {
      for (const [index, bytes] of payload.bytes.entries()) {
        const storageId = await ctx.storage.store(new Blob([Uint8Array.from(bytes)], { type: LOCAL_MEDIA_STORAGE_TYPE }));
        const recorded = await ctx.runMutation(internal.feedback.recordLocalMedia, { ...attempt, index, storageId });
        if (!recorded) { await ctx.storage.delete(storageId); err(503, "unavailable"); }
      }
      if (!await ctx.runMutation(internal.feedback.commit, { ...attempt, objects: [] })) err(409, "conflict");
      return feedbackReply(201, { status: "accepted", reportId: attempt.reportId });
    } catch (error) {
      await ctx.runMutation(internal.feedback.abandon, attempt).catch(() => undefined);
      return feedbackFailure(error);
    }
  } catch (error) { return feedbackFailure(error); }
});

async function controlInput(request: Request): Promise<unknown> {
  nativeOnly(request);
  if (!hostedEnabled()) err(503, "unavailable");
  if (request.headers.has("X-Hadithly-Local-QA") ||
    !await sameSecret(process.env.FEEDBACK_WORKER_SECRET, request.headers.get("X-Hadithly-Feedback-Secret"))) err(401, "unauthorized");
  if (request.headers.get("content-type") !== "application/json") err(400, "invalid");
  const bytes = await readBoundedBytes(request, MAX_METADATA_BYTES + 4096);
  try { return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes)); }
  catch { return err(400, "invalid"); }
}

export const reserveHostedFeedback = httpAction(async (ctx, request) => {
  try {
    const raw = await controlInput(request);
    if (!record(raw) || !exactKeys(raw, "attachments,fingerprint,metadata") || typeof raw.fingerprint !== "string" ||
      !sha256.test(raw.fingerprint) || !Array.isArray(raw.attachments)) err(400, "invalid");
    const metadata = parseMetadata(raw.metadata, HOSTED_MEDIA_LIMIT);
    const supplied = raw.attachments;
    if (supplied.length !== metadata.attachments.length) err(400, "invalid");
    const attachments: VerifiedAttachment[] = metadata.attachments.map((expected, i) => {
      const item = supplied[i] as unknown;
      if (!record(item) || !exactKeys(item, "byteSize,kind,mimeType,sha256") || item.kind !== expected.kind ||
        item.mimeType !== expected.mimeType || item.byteSize !== expected.byteSize || typeof item.sha256 !== "string" || !sha256.test(item.sha256))
        return err(400, "invalid");
      return { ...expected, sha256: item.sha256 };
    });
    const fingerprint = await feedbackFingerprint(metadata, attachments);
    if (fingerprint !== raw.fingerprint) err(400, "invalid");
    return feedbackReply(200, await reserve(ctx, request, metadata, attachments, fingerprint, "r2"));
  } catch (error) { return feedbackFailure(error); }
});

function attemptFields(value: unknown, keys: string) {
  if (!record(value) || !exactKeys(value, keys) || typeof value.reportId !== "string" || !uuid.test(value.reportId) ||
    typeof value.attemptId !== "string" || !uuid.test(value.attemptId) || typeof value.fingerprint !== "string" ||
    !sha256.test(value.fingerprint)) return err(400, "invalid");
  return { reportId: value.reportId, attemptId: value.attemptId, fingerprint: value.fingerprint };
}

export const commitHostedFeedback = httpAction(async (ctx, request) => {
  try {
    const raw = await controlInput(request);
    const fields = attemptFields(raw, "attemptId,fingerprint,objects,reportId");
    if (!record(raw) || !Array.isArray(raw.objects) || raw.objects.length > 4) err(400, "invalid");
    const objects = raw.objects.map((item: unknown) => {
      if (!record(item) || !exactKeys(item, "byteSize,key,sha256") || typeof item.key !== "string" || item.key.length > 150 ||
        typeof item.sha256 !== "string" || !sha256.test(item.sha256) || typeof item.byteSize !== "number" ||
        !Number.isSafeInteger(item.byteSize) || item.byteSize < 1) return err(400, "invalid");
      return { key: item.key, sha256: item.sha256, byteSize: item.byteSize };
    });
    if (!await ctx.runMutation(internal.feedback.commit, { ...fields, objects })) err(409, "conflict");
    return feedbackReply(200, { status: "accepted", reportId: fields.reportId });
  } catch (error) { return feedbackFailure(error); }
});

export const abandonHostedFeedback = httpAction(async (ctx, request) => {
  try {
    const fields = attemptFields(await controlInput(request), "attemptId,fingerprint,reportId");
    const abandoned = await ctx.runMutation(internal.feedback.abandon, fields);
    return feedbackReply(abandoned ? 200 : 409, { status: abandoned ? "abandoned" : "rejected", code: abandoned ? undefined : "conflict" });
  } catch (error) { return feedbackFailure(error); }
});
