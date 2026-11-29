import { v } from "convex/values";
import type { Infer } from "convex/values";

export const licenseTermsValidator = v.union(
  v.object({ kind: v.literal("unverified") }),
  v.object({
    kind: v.literal("verified"),
    licenseName: v.string(),
    licenseUrl: v.string(),
    permitsDisplay: v.boolean(),
    permitsRedistribution: v.boolean(),
    permitsOfflineDistribution: v.boolean(),
    verifiedAt: v.number(),
  }),
);

export const licenseRecordDescriptorValidator = v.object({
  sourceKey: v.string(),
  sourceName: v.string(),
  sourceUrl: v.string(),
  terms: licenseTermsValidator,
});

export type LicenseRecordDescriptor = Infer<
  typeof licenseRecordDescriptorValidator
>;
