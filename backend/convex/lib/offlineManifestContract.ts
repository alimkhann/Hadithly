import { v } from "convex/values";
import type { Infer } from "convex/values";

import { licenseRecordDescriptorValidator } from "./contentLicense";

export const OFFLINE_DUMP_SCHEMA_VERSION = 1;
export const OFFLINE_MANIFEST_FORMAT = "hadithly-offline-manifest";

/** Manifest shape returned to clients (storage id stays server-side). */
export const offlineManifestViewValidator = v.object({
  format: v.literal(OFFLINE_MANIFEST_FORMAT),
  schemaVersion: v.literal(OFFLINE_DUMP_SCHEMA_VERSION),
  kind: v.union(v.literal("base"), v.literal("pack")),
  collectionSlug: v.string(),
  locale: v.optional(v.string()),
  contentVersion: v.string(),
  baseContentVersion: v.optional(v.string()),
  byteSize: v.number(),
  sha256: v.string(),
  minAppVersion: v.string(),
  generatedAt: v.number(),
  license: licenseRecordDescriptorValidator,
  compatiblePacks: v.array(v.string()),
  downloadUrl: v.string(),
});

export type OfflineManifestView = Infer<typeof offlineManifestViewValidator>;
