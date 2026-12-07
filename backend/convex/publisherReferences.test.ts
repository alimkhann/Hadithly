/// <reference types="vite/client" />

import { createHash } from "node:crypto";
import { convexTest } from "convex-test";
import { afterEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import schema from "./schema";

const modules = import.meta.glob("./**/*.ts");
const env = "HADITHLY_PUBLISHER_REFERENCE_PLAN";
const indexEntry = { number: "1751", canonicalId: "7fffad46-0f3b-4b48-a5df-a2dfe734cf9b" };
const secondEntry = { number: "4303", canonicalId: "98b6b607-66fb-4548-b2d5-905fa0d4e6dc" };

async function putIndex(deployment: ReturnType<typeof fixture>, value: unknown) {
  const bytes = JSON.stringify(value);
  const sha256 = createHash("sha256").update(bytes).digest("hex");
  const indexStorageId = await deployment.run(ctx => ctx.storage.store(new Blob([bytes])));
  return { indexStorageId, sha256 };
}

const fixture = () => convexTest(schema, modules);
function allow(indexSHA256: string, rows: { number: string; canonicalId: string }[]) {
  const batchSHA256s = [createHash("sha256").update(JSON.stringify(rows)).digest("hex")];
  vi.stubEnv(env, JSON.stringify({ indexSHA256, batchSHA256s }));
}
afterEach(() => vi.unstubAllEnvs());

describe("operator provisioning of publisher Saved references", () => {
  test("requires the deployment's exact approved decoded index", async () => {
    const deployment = fixture();
    const { indexStorageId } = await putIndex(deployment, [indexEntry]);
    vi.stubEnv(env, undefined);
    const prepare = () => deployment.action(internal.publisherReferences.prepare, { indexStorageId });
    await expect(prepare()).rejects.toThrow("PUBLISHER_REFERENCE_SEED_DISABLED");
    allow("0".repeat(64), [indexEntry]);
    await expect(prepare()).rejects.toThrow("PUBLISHER_REFERENCE_INDEX_DIGEST");
    expect(await deployment.run(ctx => ctx.db.query("hadiths").take(1))).toEqual([]);
  });

  test("returns existing target IDs in index order by exact publisher reference on retry", async () => {
    const deployment = fixture();
    const { indexStorageId, sha256 } = await putIndex(deployment, [secondEntry, indexEntry]);
    allow(sha256, [secondEntry, indexEntry]);
    const prepare = () => deployment.action(internal.publisherReferences.prepare, { indexStorageId });
    const first = await prepare();
    expect(await prepare()).toEqual(first);
    expect(await deployment.run(ctx => Promise.all(first.map(id => ctx.db.get("hadiths", id)))))
      .toEqual([secondEntry, indexEntry].map(row => expect.objectContaining({
        provider: "local_dump", collectionSlug: "hadeethenc-pilot", providerHadithId: row.number,
        canonicalId: row.canonicalId, arabicText: "",
      })));
  });

  test("rejects a direct batch that differs from the approved membership", async () => {
    const deployment = fixture();
    const indexSHA256 = "a".repeat(64);
    allow(indexSHA256, [indexEntry]);
    await expect(deployment.mutation(internal.publisherReferences.prepareBatch, {
      indexSHA256, batchIndex: 0, members: [secondEntry],
    })).rejects.toThrow("PUBLISHER_REFERENCE_INDEX_BATCH");
    expect(await deployment.run(ctx => ctx.db.query("hadiths").take(1))).toEqual([]);
  });

  test("keeps newly provisioned anchors off the hosted guest exact-link path", async () => {
    const deployment = fixture();
    vi.stubEnv("CONVEX_CLOUD_URL", "https://hadithly-preview.convex.cloud");
    const { indexStorageId, sha256 } = await putIndex(deployment, [indexEntry]);
    allow(sha256, [indexEntry]);
    await deployment.action(internal.publisherReferences.prepare, { indexStorageId });
    const address = { collectionSlug: "hadeethenc-pilot", providerHadithId: "1751" };
    expect(await deployment.query(api.hadiths.resolveCanonicalLink, address)).toEqual({
      status: "not_found", route: address,
    });
  });

  test("refuses duplicate IDs and mismatched known HadeethEnc identities", async () => {
    const deployment = fixture();
    for (const rows of [[indexEntry, indexEntry], [{ ...indexEntry, canonicalId: secondEntry.canonicalId }]]) {
      const { indexStorageId, sha256 } = await putIndex(deployment, rows);
      allow(sha256, rows);
      await expect(deployment.action(internal.publisherReferences.prepare, { indexStorageId }))
        .rejects.toThrow("PUBLISHER_REFERENCE_INDEX_INVALID");
    }
    expect(await deployment.run(ctx => ctx.db.query("hadiths").take(1))).toEqual([]);
  });
});
