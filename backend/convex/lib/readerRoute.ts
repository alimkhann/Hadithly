import { v } from "convex/values";
import { canonicalHadithIdentity, providerValidator, type HadithProviderName } from "./contentPolicy";

export const providerReaderTargetValidator = v.object({
  canonicalId: v.string(),
  reference: v.object({
    kind: v.literal("provider"),
    provider: providerValidator,
    collectionSlug: v.string(),
    providerHadithId: v.string(),
  }),
});

export function providerReaderTarget(source: {
  provider: HadithProviderName;
  collectionSlug: string;
  providerHadithId: string;
}) {
  const reference = {
    provider: source.provider,
    collectionSlug: source.collectionSlug,
    providerHadithId: source.providerHadithId,
  };
  return { canonicalId: canonicalHadithIdentity(reference).canonicalId, reference: { kind: "provider" as const, ...reference } };
}
