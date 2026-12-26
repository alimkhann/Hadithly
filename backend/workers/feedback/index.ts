import { HOSTED_MEDIA_LIMIT, FeedbackError, feedbackFailure, feedbackReply, objectKey, parseFeedbackRequest, sha256, uuid } from "../../convex/lib/feedbackProtocol";

interface PrivateBucket {
  put(key: string, value: Uint8Array, options: { httpMetadata: { contentType: string }; customMetadata: Record<string, string> }): Promise<{ size: number } | null>;
  delete(keys: string[]): Promise<void>;
}
export interface FeedbackWorkerEnv {
  FEEDBACK_ENABLED?: string;
  FEEDBACK_CONVEX_ORIGIN?: string;
  FEEDBACK_WORKER_SECRET?: string;
  FEEDBACK_MEDIA?: PrivateBucket;
}
type Fetch = typeof fetch;
const allowedOrigin = /^https:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)?\.convex\.site$/;

export async function submitFeedback(request: Request, env: FeedbackWorkerEnv, fetcher: Fetch = fetch): Promise<Response> {
  try {
    const url = new URL(request.url);
    if (url.origin !== "https://feedback.hadithly.app" || url.pathname !== "/feedback/v1/report" || url.search || request.method !== "POST") return new Response(null, { status: 404 });
    if (env.FEEDBACK_ENABLED !== "1" || !env.FEEDBACK_CONVEX_ORIGIN || !allowedOrigin.test(env.FEEDBACK_CONVEX_ORIGIN) ||
      !env.FEEDBACK_WORKER_SECRET || !sha256.test(env.FEEDBACK_WORKER_SECRET) || !env.FEEDBACK_MEDIA) throw new FeedbackError(503, "unavailable");
    if (request.headers.has("origin") || request.headers.has("cookie") || request.headers.has("X-Hadithly-Local-QA"))
      throw new FeedbackError(401, "unauthorized");
    const auth = request.headers.get("authorization");
    if (auth !== null && !/^Bearer [A-Za-z0-9_.-]{1,8192}$/.test(auth)) throw new FeedbackError(401, "unauthorized");
    const payload = await parseFeedbackRequest(request, HOSTED_MEDIA_LIMIT);
    const control = async (command: string, body: object, forwardAuth = false) => {
      const headers: Record<string, string> = { "content-type": "application/json", "X-Hadithly-Feedback-Secret": env.FEEDBACK_WORKER_SECRET! };
      if (forwardAuth && auth !== null) headers.authorization = auth;
      return fetcher(env.FEEDBACK_CONVEX_ORIGIN + "/feedback/v1/control/" + command,
        { method: "POST", headers, body: JSON.stringify(body), redirect: "error", signal: AbortSignal.timeout(15_000) });
    };
    const reserve = await control("reserve", { metadata: payload.metadata, attachments: payload.attachments, fingerprint: payload.fingerprint }, true);
    if (!reserve.ok) {
      if (reserve.status === 422) {
        const rejection = await reserve.json().catch(() => null);
        if (rejection?.status === "rejected" && rejection.code === "reference_unavailable") {
          throw new FeedbackError(422, "reference_unavailable");
        }
        throw new FeedbackError(503, "unavailable");
      }
      const permitted: Record<number, ConstructorParameters<typeof FeedbackError>[1]> = { 400: "invalid", 401: "unauthorized", 409: "conflict", 429: "rate_limited" };
      throw new FeedbackError(permitted[reserve.status] ? reserve.status : 503, permitted[reserve.status] ?? "unavailable");
    }
    const result = await reserve.json() as { status?: string; reportId?: string; attemptId?: string };
    if (!result.reportId || !uuid.test(result.reportId)) throw new FeedbackError(503, "unavailable");
    if (result.status === "accepted") return feedbackReply(200, { status: "accepted", reportId: result.reportId });
    if (result.status !== "reserved" || !result.attemptId || !uuid.test(result.attemptId)) throw new FeedbackError(503, "unavailable");
    const attempt = { reportId: result.reportId, attemptId: result.attemptId, fingerprint: payload.fingerprint };
    const objects: { key: string; sha256: string; byteSize: number }[] = [];
    const startedKeys: string[] = [];
    let commitStarted = false;
    try {
      for (const [index, item] of payload.attachments.entries()) {
        const key = objectKey(attempt.reportId, attempt.attemptId, index);
        startedKeys.push(key);
        const stored = await env.FEEDBACK_MEDIA.put(key, payload.bytes[index], {
          httpMetadata: { contentType: "application/octet-stream" },
          customMetadata: { sha256: item.sha256, mimeType: item.mimeType },
        });
        if (!stored || stored.size !== item.byteSize) throw new FeedbackError(503, "unavailable");
        objects.push({ key, sha256: item.sha256, byteSize: item.byteSize });
      }
      commitStarted = true;
      const done = await control("commit", { ...attempt, objects });
      if (!done.ok) throw new FeedbackError(done.status === 409 ? 409 : 503, done.status === 409 ? "conflict" : "unavailable");
      const confirmed = await done.json() as { status?: string; reportId?: string };
      if (confirmed.status !== "accepted" || confirmed.reportId !== attempt.reportId) throw new FeedbackError(503, "unavailable");
      return feedbackReply(201, { status: "accepted", reportId: attempt.reportId });
    } catch (error) {
      const abandoned = await control("abandon", attempt).catch(() => null);
      const confirmedUncommitted = !commitStarted || abandoned?.ok;
      if (confirmedUncommitted && startedKeys.length) await env.FEEDBACK_MEDIA.delete(startedKeys).catch(() => undefined);
      return feedbackFailure(error);
    }
  } catch (error) { return feedbackFailure(error); }
}
export default { fetch: (request: Request, env: FeedbackWorkerEnv) => submitFeedback(request, env) };
