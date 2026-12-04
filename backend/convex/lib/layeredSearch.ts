import { v, type Infer } from "convex/values";
import { artifactReceipt, LAYERED_LIMITS } from "./layeredContentContract";
import { SHA256 } from "./layeredRelease";

export const SEARCH_BLOCK_BYTES = LAYERED_LIMITS.packBytes;
const maxSearchBytes = 32 * 1024 * 1024;
export const layeredSearchIndex = v.object({
  searchSchemaVersion: v.literal(1),
  manifestSHA256: v.string(),
  indexSHA256: v.string(),
  byteSize: v.number(),
  chunks: v.array(artifactReceipt),
});
export type LayeredSearchIndex = Infer<typeof layeredSearchIndex>;

export function validateLayeredSearchIndex(index: LayeredSearchIndex) {
  const { byteSize, chunks, indexSHA256, manifestSHA256 } = index;
  if (!SHA256.test(manifestSHA256) || !SHA256.test(indexSHA256) ||
    !Number.isSafeInteger(byteSize) || byteSize < 4096 || byteSize > maxSearchBytes ||
    chunks.length !== Math.ceil(byteSize / SEARCH_BLOCK_BYTES) ||
    chunks.some((chunk, i) => !SHA256.test(chunk.sha256) ||
      chunk.byteSize !== Math.min(SEARCH_BLOCK_BYTES, byteSize - i * SEARCH_BLOCK_BYTES))) {
    throw new Error("INVALID_LAYERED_SEARCH_INDEX");
  }
}

export function requireSearchPermissionRef(ref: string) {
  try {
    if (ref.length <= 1024 && ref === ref.trim()) {
      const parsed = new URL(ref);
      if (parsed.protocol === "https:" && !parsed.username && !parsed.password && !parsed.search) return;
    }
  } catch {
    // Invalid URLs cannot bind a publisher permission receipt.
  }
  throw new Error("LAYERED_SEARCH_PERMISSION_REQUIRED");
}
