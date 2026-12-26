import { v, type Infer } from "convex/values";
import type { Doc, Id } from "../_generated/dataModel";
import type { MutationCtx, QueryCtx } from "../_generated/server";
import { LAYERED_LIMITS } from "./layeredContentContract";

export const publisherMembership = v.object({ basePassageCount: v.number(), bits: v.bytes() });
type Membership = Infer<typeof publisherMembership>;
const maxPassages = LAYERED_LIMITS.shardsPerLayer * LAYERED_LIMITS.rowsPerShard;
const nibbleBits = [0, 1, 1, 2, 1, 2, 2, 3, 1, 2, 2, 3, 2, 3, 3, 4];

function countBits(bytes: Uint8Array) {
  let count = 0;
  for (const value of bytes) count += nibbleBits[value & 15] + nibbleBits[value >>> 4];
  return count;
}

function validMembership(membership: Membership, count: number) {
  const total = membership.basePassageCount;
  if (!Number.isSafeInteger(total) || total < 1 || total > maxPassages ||
    membership.bits.byteLength !== Math.ceil(total / 8)) return false;
  const bytes = new Uint8Array(membership.bits);
  const remainder = total % 8;
  return (!remainder || bytes[bytes.length - 1] >>> remainder === 0) && countBits(bytes) === count;
}

function coverageFor(ctx: QueryCtx, releaseId: Id<"layeredContentReleases">) {
  return ctx.db.query("layeredPublisherCoverage").withIndex("by_release", q => q.eq("releaseId", releaseId)).unique();
}

/** Internal-only: the staging action derives the bitmap from verified publisher and Arabic artifacts. */
export async function recordPublisherMembership(ctx: MutationCtx, releaseId: Id<"layeredContentReleases">,
  release: Pick<Doc<"layeredContentReleases">, "manifest" | "arabicContentSHA256">, membership?: Membership) {
  if (!membership) return; // Old staged releases have no projection until verified restaging.
  if (release.manifest.kind !== "pack" || !validMembership(membership, release.manifest.passageCount)) {
    throw new Error("INVALID_PUBLISHER_MEMBERSHIP");
  }
  const existing = await coverageFor(ctx, releaseId);
  if (!existing) {
    await ctx.db.insert("layeredPublisherCoverage", { releaseId, arabicContentSHA256: release.arabicContentSHA256, ...membership });
    return;
  }
  const bytes = new Uint8Array(membership.bits);
  const previous = new Uint8Array(existing.bits);
  if (existing.arabicContentSHA256 !== release.arabicContentSHA256 ||
    existing.basePassageCount !== membership.basePassageCount || previous.length !== bytes.length ||
    !bytes.every((byte, index) => byte === previous[index])) {
    throw new Error("IMMUTABLE_PUBLISHER_MEMBERSHIP");
  }
}

/** Call only with the locale's already authorized visible publisher releases (at most three). */
export async function exactPublisherUnion(ctx: QueryCtx, base: Doc<"layeredContentReleases">,
  releases: readonly Doc<"layeredContentReleases">[]): Promise<number | undefined> {
  const total = base.manifest.passageCount;
  if (base.manifest.kind !== "base" || !Number.isSafeInteger(total) || total < 1 || total > maxPassages ||
    releases.length > 3 ||
    releases.some(release => release.manifest.kind !== "pack" || release.arabicContentSHA256 !== base.arabicContentSHA256 ||
      release.manifest.locale !== releases[0].manifest.locale ||
      release.manifest.collectionId !== base.manifest.collectionId || release.manifest.passageCount < 1 ||
      release.manifest.passageCount > total || !Number.isSafeInteger(release.manifest.passageCount))) return undefined;
  if (releases.length <= 1) return releases[0]?.manifest.passageCount ?? 0;
  if (releases.some(release => release.manifest.passageCount === total)) return total;
  const memberships = await Promise.all(releases.map(release => coverageFor(ctx, release._id)));
  const union = new Uint8Array(Math.ceil(total / 8));
  for (const [index, row] of memberships.entries()) {
    if (!row || row.arabicContentSHA256 !== base.arabicContentSHA256 || row.basePassageCount !== total ||
      !validMembership(row, releases[index].manifest.passageCount)) return undefined;
    new Uint8Array(row.bits).forEach((byte, offset) => { union[offset] |= byte; });
  }
  return countBits(union);
}
