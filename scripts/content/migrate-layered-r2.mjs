import { createHash } from "node:crypto";

function verify(bytes, { sha256, byteSize }) {
  if (!(bytes instanceof Uint8Array) || bytes.byteLength !== byteSize ||
    createHash("sha256").update(bytes).digest("hex") !== sha256) {
    throw new Error("Layered object does not match its receipt");
  }
}

export async function migrateLayeredObjects({ objects, read, bucket }) {
  const receipts = new Map();
  for (const { sha256, byteSize } of objects) {
    if (typeof sha256 !== "string" || !/^[0-9a-f]{64}$/.test(sha256) ||
      !Number.isSafeInteger(byteSize) || byteSize < 1 || byteSize > 2_097_152 ||
      (receipts.has(sha256) && receipts.get(sha256).byteSize !== byteSize)) {
      throw new Error("Invalid layered object receipt");
    }
    receipts.set(sha256, { sha256, byteSize });
  }
  if (!receipts.size) throw new Error("No layered objects to migrate");
  let created = 0;
  let bytes = 0;
  for (const receipt of receipts.values()) {
    const key = `corpus/v3/by-hash/${receipt.sha256}.json`;
    let stored = await bucket.get(key);
    if (!stored) {
      const source = await read(receipt);
      verify(source, receipt);
      if (await bucket.put(key, source, { onlyIf: { etagDoesNotMatch: "*" }, sha256: receipt.sha256 })) created++;
      stored = await bucket.get(key);
    }
    if (!stored || stored.size !== receipt.byteSize) throw new Error("Missing or incorrect R2 object size");
    verify(new Uint8Array(await stored.arrayBuffer()), receipt);
    bytes += receipt.byteSize;
  }
  return { objects: receipts.size, bytes, created, reused: receipts.size - created };
}
