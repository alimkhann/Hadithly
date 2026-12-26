import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { fixture, passes, reviewClaim } from "../test/evidenceFixtures";
import { api, internal } from "./_generated/api";

beforeEach(() => vi.useFakeTimers());
afterEach(() => { vi.useRealTimers(); vi.unstubAllGlobals(); vi.unstubAllEnvs(); });

test("loaded publication watch reads each direct revision once and preserves deadlines", async () => {
  vi.setSystemTime(new Date("2026-10-13T10:00:00.000Z"));
  const f = await fixture();
  const grantId = f.grantId;
  if (!grantId) throw new Error("Missing fixture grant");
  const expiry = Date.now() + 1_000_000;
  await f.t.run(ctx => ctx.db.patch(grantId, { grant: { ...f.grant, expiresAt: expiry } }));
  const claim = await reviewClaim(f);
  expect(await f.t.mutation(internal.evidenceReview.finish, {
    submissionId: f.draft.submissionId, token: claim.token, passes: passes(claim.packet),
  })).toBe(true);
  const translation = await f.t.query(api.translations.getDefaultForProviderRef, {
    provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "1", language: "en",
  });
  if (!translation) throw new Error("Missing published fixture");
  const row = await f.t.run(ctx => ctx.db.get(translation._id));
  const revisionId = row?.evidencePublicationId;
  if (!revisionId) throw new Error("Missing direct fixture revision");
  const officialId = await f.t.run(ctx => ctx.db.insert("translations", {
    hadithId: f.hadithId, language: "ru", content: "Synthetic official text",
    source: "official", sourceLabel: "Fixture", status: "live", isDefault: true,
    groundingUsed: false, createdAt: Date.now(), updatedAt: Date.now(),
  }));

  const runtime = Reflect.get(globalThis, "Convex") as { asyncSyscall: (operation: string, args: string) => Promise<string> };
  const calls = vi.spyOn(runtime, "asyncSyscall");
  const watch = async (available: boolean, validUntil: number) => {
    calls.mockClear();
    expect(await f.t.query(api.translations.watchPublications, {
      translationIds: [translation._id, officialId, translation._id],
    })).toEqual([
      { translationId: translation._id, available, validUntil },
      { translationId: officialId, available: true, validUntil: null },
    ]);
    return calls.mock.calls.filter(([operation, args]) => operation === "1.0/get" &&
      (JSON.parse(args) as { id: string }).id === revisionId).length;
  };

  try {
    const available = await watch(true, expiry);
    await f.t.run(ctx => ctx.db.patch(grantId, { grant: { ...f.grant, expiresAt: expiry, revokedAt: Date.now() } }));
    const revoked = await watch(false, expiry);
    await f.t.run(ctx => ctx.db.patch(translation._id, { status: "archived" }));
    const archived = await watch(false, expiry);
    await f.t.run(async ctx => {
      await ctx.db.patch(translation._id, { status: "live" });
      await ctx.db.delete(revisionId);
    });
    const missing = await watch(false, 0);
    expect({ available, revoked, archived, missing }).toEqual({ available: 1, revoked: 1, archived: 1, missing: 1 });
  } finally { calls.mockRestore(); }
});
