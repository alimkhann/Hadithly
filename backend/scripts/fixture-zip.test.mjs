import { mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { expect, test, vi } from "vitest";
import { bytesReceipt, importVerifiedFixtureZip } from "./fixtures/fixture-zip.mjs";

const zipBytes = Buffer.from("504b0506000000000000000000000000000000000000", "hex");

async function withFixture(t) {
  const root = await mkdtemp(join(tmpdir(), "had39-zip-fixture-"));
  const path = join(root, "snapshot.zip");
  t.onTestFinished(() => rm(root, { recursive: true, force: true }));
  await writeFile(path, zipBytes);
  return { path, receipt: bytesReceipt(await readFile(path)) };
}

test("the exact exported bytes permit one fixture import", async t => {
  const { path, receipt } = await withFixture(t);
  const importZip = vi.fn(() => "fixture imported");
  expect(await importVerifiedFixtureZip(path, receipt, importZip)).toBe("fixture imported");
  expect(importZip).toHaveBeenCalledExactlyOnceWith(path);
});

for (const [name, corrupt] of [
  ["same-size modification", bytes => {
    const changed = Buffer.from(bytes);
    changed[4] ^= 1;
    return changed;
  }],
  ["truncation", bytes => bytes.subarray(0, -1)],
]) {
  test(name + " stops before fixture import", async t => {
    const { path, receipt } = await withFixture(t);
    await writeFile(path, corrupt(zipBytes));
    const importZip = vi.fn();
    await expect(importVerifiedFixtureZip(path, receipt, importZip)).rejects.toThrow(/fixture archive changed after export/i);
    expect(importZip).not.toHaveBeenCalled();
  });
}
