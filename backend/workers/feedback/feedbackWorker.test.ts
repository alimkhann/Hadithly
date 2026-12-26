import { readFileSync } from "node:fs";
import { expect, test, vi } from "vitest";
import { submitFeedback, type FeedbackWorkerEnv } from "./index";
import { validMedia, type Attachment } from "../../convex/lib/feedbackProtocol";

function request() {
  const bytes = Uint8Array.from(readFileSync(new URL("./testdata/synthetic.png", import.meta.url)));
  const form = new FormData();
  form.set("metadata", JSON.stringify({ version: 1, requestId: crypto.randomUUID(), installId: crypto.randomUUID(), platform: "android",
    appVersion: "0.1.1", text: "Synthetic report", consent: true, attachments: [{ kind: "image", mimeType: "image/png", byteSize: bytes.length }] }));
  form.set("attachment0", new Blob([bytes], { type: "image/png" }), "image.png");
  return new Request("https://feedback.hadithly.app/feedback/v1/report", { method: "POST", body: form,
    headers: { authorization: "Bearer synthetic.jwt.value" } });
}
const reportId = "11111111-1111-4111-8111-111111111111", attemptId = "22222222-2222-4222-8222-222222222222";
function env() {
  return { FEEDBACK_ENABLED: "1", FEEDBACK_CONVEX_ORIGIN: "https://fixture.convex.site", FEEDBACK_WORKER_SECRET: "b".repeat(64),
    FEEDBACK_MEDIA: { put: vi.fn(async (_key: string, value: Uint8Array) => ({ size: value.length })), delete: vi.fn(async (_keys: string[]) => {}) } };
}
test("actual PNG, JPEG and nonfragmented MP4/MOV fixtures pass; overlong and truncated video fail", () => {
  for (const [name, mimeType, kind] of [["synthetic.png", "image/png", "image"], ["synthetic.jpg", "image/jpeg", "image"],
    ["synthetic.mp4", "video/mp4", "video"], ["synthetic-audio.mp4", "video/mp4", "video"], ["synthetic.mov", "video/quicktime", "video"]] as const) {
    const bytes = Uint8Array.from(readFileSync(new URL("./testdata/" + name, import.meta.url)));
    expect(validMedia({ kind, mimeType, byteSize: bytes.length } as Attachment, bytes), name).toBe(true);
    expect(validMedia({ kind, mimeType, byteSize: bytes.length - 1 } as Attachment, bytes.subarray(0, bytes.length - 1)), name).toBe(false);
  }
  const long = Uint8Array.from(readFileSync(new URL("./testdata/too-long.mp4", import.meta.url)));
  expect(validMedia({ kind: "video", mimeType: "video/mp4", byteSize: long.length }, long)).toBe(false);
});
test("Worker stores media directly in private R2 with only small verified metadata sent to Convex; accepted retries avoid upload", async () => {
  const e = env(); const fetcher = vi.fn(async (url: string, init?: RequestInit) => {
    expect(url).toMatch(/^https:\/\/fixture\.convex\.site\/feedback\/v1\/control\//);
    expect(typeof init?.body).toBe("string"); expect((init?.body as string).length).toBeLessThan(16_384);
    const body = JSON.parse(init!.body as string);
    if (url.endsWith("/reserve")) {
      expect((init!.headers as Record<string, string>).authorization).toBe("Bearer synthetic.jwt.value");
      expect(body.attachments[0].sha256).toMatch(/^[a-f0-9]{64}$/); expect(body).not.toHaveProperty("bytes");
      return Response.json({ status: "reserved", reportId, attemptId });
    }
    expect(body.objects).toHaveLength(1);
    expect((init!.headers as Record<string, string>).authorization).toBeUndefined();
    return Response.json({ status: "accepted", reportId });
  });
  const result = await submitFeedback(request(), e, fetcher as unknown as typeof fetch);
  expect(result.status).toBe(201); expect(await result.json()).toEqual({ status: "accepted", reportId });
  expect(e.FEEDBACK_MEDIA.put).toHaveBeenCalledTimes(1); expect(e.FEEDBACK_MEDIA.delete).not.toHaveBeenCalled();
  const replay = vi.fn(async () => Response.json({ status: "accepted", reportId }));
  expect((await submitFeedback(request(), e, replay as typeof fetch)).status).toBe(200);
  expect(e.FEEDBACK_MEDIA.put).toHaveBeenCalledTimes(1);
});
test("Worker failed uploads abandon and delete exact private keys; ambiguous commit never deletes accepted media", async () => {
  const e = env(); e.FEEDBACK_MEDIA.put.mockRejectedValueOnce(new Error("mock failure"));
  const reserveThenAbandon = vi.fn(async (url: string) => url.endsWith("/reserve") ?
    Response.json({ status: "reserved", reportId, attemptId }) : Response.json({ status: "abandoned" }));
  expect((await submitFeedback(request(), e, reserveThenAbandon as unknown as typeof fetch)).status).toBe(503);
  expect(e.FEEDBACK_MEDIA.delete).toHaveBeenCalledTimes(1);
  const f = env();
  const ambiguous = vi.fn(async (url: string) => {
    if (url.endsWith("/reserve")) return Response.json({ status: "reserved", reportId, attemptId });
    throw new Error("ambiguous network outcome");
  });
  expect((await submitFeedback(request(), f, ambiguous as unknown as typeof fetch)).status).toBe(503);
  expect(f.FEEDBACK_MEDIA.delete).not.toHaveBeenCalled();
  expect((await submitFeedback(request(), {} as FeedbackWorkerEnv, ambiguous as unknown as typeof fetch)).status).toBe(503);
  expect((await submitFeedback(new Request("https://other.example/feedback/v1/report", { method: "POST" }), f, ambiguous as unknown as typeof fetch)).status).toBe(404);
});

test("general feedback forwards only normalized typed text, never writes a media object, and rejects hidden media", async () => {
  const e = env();
  const generalRequest = (attach: boolean) => {
    const form = new FormData();
    form.set("metadata", JSON.stringify({ version: 1, requestId: crypto.randomUUID(), installId: crypto.randomUUID(), platform: "android",
      appVersion: "0.1.1", kind: "general", subject: "  Suggestion ", text: "  Better reader  ", consent: true, attachments: [] }));
    if (attach) form.set("attachment0", new Blob([new Uint8Array([1, 2, 3])], { type: "image/png" }), "image.png");
    return new Request("https://feedback.hadithly.app/feedback/v1/report", { method: "POST", body: form });
  };
  const fetcher = vi.fn(async (url: string, init?: RequestInit) => {
    const body = JSON.parse(init!.body as string);
    if (url.endsWith("/reserve")) {
      expect(body.metadata).toMatchObject({ kind: "general", subject: "Suggestion", text: "Better reader", attachments: [], consent: true });
      expect(body.attachments).toEqual([]);
      return Response.json({ status: "reserved", reportId, attemptId });
    }
    expect(body.objects).toEqual([]);
    return Response.json({ status: "accepted", reportId });
  });
  expect((await submitFeedback(generalRequest(false), e, fetcher as unknown as typeof fetch)).status).toBe(201);
  expect(fetcher).toHaveBeenCalledTimes(2);
  expect(e.FEEDBACK_MEDIA.put).not.toHaveBeenCalled();
  expect((await submitFeedback(generalRequest(true), e, fetcher as unknown as typeof fetch)).status).toBe(400);
  expect(fetcher).toHaveBeenCalledTimes(2);
});

test("translation report forwards only typed canonical locator, fingerprint and text without R2 media", async () => {
  const e = env();
  const translation = { kind: "manual", collection: "Bukhari", reference: "1", language: "ru" };
  const make = (context: object) => {
    const form = new FormData();
    form.set("metadata", JSON.stringify({ version: 1, requestId: crypto.randomUUID(), installId: crypto.randomUUID(), platform: "ios",
      appVersion: "0.1.1", kind: "translation", translation: context, text: "Check this wording", consent: true, attachments: [] }));
    return new Request("https://feedback.hadithly.app/feedback/v1/report", { method: "POST", body: form });
  };
  const fetcher = vi.fn(async (url: string, init?: RequestInit) => {
    const body = JSON.parse(init!.body as string);
    if (url.endsWith("/reserve")) {
      expect(body.metadata).toMatchObject({ kind: "translation", translation, text: "Check this wording", consent: true });
      expect(body.fingerprint).toMatch(/^[a-f0-9]{64}$/);
      expect(body.attachments).toEqual([]);
      return Response.json({ status: "reserved", reportId, attemptId });
    }
    expect(body.objects).toEqual([]);
    return Response.json({ status: "accepted", reportId });
  });
  expect((await submitFeedback(make(translation), e, fetcher as unknown as typeof fetch)).status).toBe(201);
  expect((await submitFeedback(make({ ...translation, sourceText: "forged" }), e, fetcher as unknown as typeof fetch)).status).toBe(400);
  const localOnly = make(translation);
  localOnly.headers.set("X-Hadithly-Local-QA", "a".repeat(64));
  expect((await submitFeedback(localOnly, e, fetcher as unknown as typeof fetch)).status).toBe(401);
  const exactDenied = vi.fn(async () => Response.json({ status: "rejected", code: "reference_unavailable" }, { status: 422 }));
  const denied = await submitFeedback(make(translation), e, exactDenied as unknown as typeof fetch);
  expect(denied.status).toBe(422);
  expect(await denied.json()).toEqual({ status: "rejected", code: "reference_unavailable" });
  const unknownDenied = vi.fn(async () => Response.json({ status: "rejected", code: "other" }, { status: 422 }));
  expect((await submitFeedback(make(translation), e, unknownDenied as unknown as typeof fetch)).status).toBe(503);
  expect(fetcher).toHaveBeenCalledTimes(2);
  expect(e.FEEDBACK_MEDIA.put).not.toHaveBeenCalled();
});
