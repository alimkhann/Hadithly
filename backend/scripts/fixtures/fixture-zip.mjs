import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";

export const digest = value => createHash("sha256").update(value).digest("hex");
export const bytesReceipt = bytes => ({ sha256: digest(bytes), byteSize: bytes.length });

export async function importVerifiedFixtureZip(path, expected, importZip) {
  const actual = bytesReceipt(await readFile(path));
  assert(expected?.sha256 === actual.sha256 && expected?.byteSize === actual.byteSize,
    "Fixture archive changed after export; refusing import");
  return importZip(path);
}
