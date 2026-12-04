"use node";

import { createHash } from "node:crypto";
import { v } from "convex/values";
import { internal } from "./_generated/api";
import { internalAction } from "./_generated/server";
import { readLayeredR2 } from "./lib/layeredR2";
import { layeredSearchIndex, validateLayeredSearchIndex } from "./lib/layeredSearch";
import { registeredLayerObject } from "./lib/layeredRelease";

const sqliteHeader = Buffer.from("SQLite format 3\x00");

export const stageIndex = internalAction({
  args: { index: layeredSearchIndex, objects: v.array(registeredLayerObject) },
  returns: v.null(),
  handler: async (ctx, { index, objects }): Promise<null> => {
    validateLayeredSearchIndex(index);
    await ctx.runQuery(internal.layeredContent.checkLayeredSearchApproval, { index });
    const chunks = new Map(index.chunks.map(chunk => [chunk.sha256, chunk.byteSize]));
    const included = new Map(objects.map(object => [object.sha256, object]));
    if (objects.length > index.chunks.length || objects.length !== included.size || objects.some(object => chunks.get(object.sha256) !== object.byteSize)) {
      throw new Error("LAYERED_SEARCH_RECEIPT_MISMATCH");
    }
    const reused = await ctx.runQuery(internal.layeredContentAdmin.reusableObjects, {
      digests: [...chunks.keys()].filter(digest => !included.has(digest)),
    });
    for (const object of reused) included.set(object.sha256, object);
    const hasher = createHash("sha256");
    for (const [position, chunk] of index.chunks.entries()) {
      const object = included.get(chunk.sha256);
      if (!object || object.byteSize !== chunk.byteSize) throw new Error("LAYERED_SEARCH_CHUNK_UNAVAILABLE");
      const read = "storage" in object
        ? await readLayeredR2(chunk)
        : await ctx.storage.get(object.storageId).then(async blob =>
          blob?.size === chunk.byteSize ? new Uint8Array(await blob.arrayBuffer()) : null);
      if (!read || read.byteLength !== chunk.byteSize || createHash("sha256").update(read).digest("hex") !== chunk.sha256) {
        throw new Error("LAYERED_SEARCH_CHUNK_MISMATCH");
      }
      if (position === 0 && !sqliteHeader.equals(read.subarray(0, sqliteHeader.length))) {
        throw new Error("LAYERED_SEARCH_FORMAT_MISMATCH");
      }
      hasher.update(read);
    }
    if (hasher.digest("hex") !== index.indexSHA256) throw new Error("LAYERED_SEARCH_DIGEST_MISMATCH");
    await ctx.runMutation(internal.layeredContentAdmin.registerLayerObjects, { objects });
    await ctx.runMutation(internal.layeredContent.commitLayeredSearch, { index });
    return null;
  },
});
