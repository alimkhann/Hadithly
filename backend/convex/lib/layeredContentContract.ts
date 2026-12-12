import { v, type GenericValidator, type Infer } from "convex/values";
import { licenseRecordDescriptorValidator } from "./contentLicense";
import { normalizedGradeValidator } from "./contentPolicy";
import { OFFLINE_MANIFEST_FORMAT } from "./offlineManifestContract";

export const LAYERED_CONTENT_VERSION = 3;

export const LAYERED_LIMITS = {
  manifestBytes: 128 * 1024,
  shardsPerLayer: 256,
  rowsPerShard: 512,
  indexBytes: 128 * 1024,
  packBytes: 2 * 1024 * 1024,
  recordBytes: 256_000,
  outlineBytes: 256 * 1024,
} as const;

export const artifactReceipt = v.object({
  sha256: v.string(),
  byteSize: v.number(),
});
export const editionRevision = v.object({
  editionId: v.string(),
  publisher: v.string(),
  sourceUrl: v.string(),
  revision: v.string(),
  snapshotSHA256: v.string(),
});

const shardFields = {
  volumeId: v.string(),
  count: v.number(),
  index: artifactReceipt,
  pack: artifactReceipt,
};
const arabicShard = v.object({ ...shardFields, firstPosition: v.number() });
const translationShard = v.object({
  ...shardFields,
  arabicIndexSHA256: v.string(),
});
const outlineShard = v.object({
  volumeId: v.string(),
  count: v.number(),
  object: artifactReceipt,
});

const translatedOutlineShard = v.object({
  ...outlineShard.fields,
  arabicOutlineSHA256: v.string(),
});

const manifestFields = {
  format: v.literal(OFFLINE_MANIFEST_FORMAT),
  schemaVersion: v.literal(LAYERED_CONTENT_VERSION),
  collectionId: v.string(),
  collectionName: v.string(),
  edition: editionRevision,
  locale: v.string(),
  minAppVersion: v.string(),
  passageCount: v.number(),
  license: licenseRecordDescriptorValidator,
};
export const layerManifestValidator = v.union(
  v.object({
    ...manifestFields,
    kind: v.literal("base"),
    passageOrder: v.optional(v.literal("source")),
    outline: v.array(outlineShard),
    shards: v.array(arabicShard),
  }),
  v.object({
    ...manifestFields,
    kind: v.literal("pack"),
    arabicContentSHA256: v.string(),
    translatedOutline: v.optional(v.array(translatedOutlineShard)),
    shards: v.array(translationShard),
  }),
);

const headingFields = { id: v.string(), title: v.string() };
export const outlineRows = v.array(
  v.union(
    v.object({ ...headingFields, kind: v.literal("volume") }),
    v.object({ ...headingFields, kind: v.literal("book") }),
    v.object({
      ...headingFields,
      kind: v.literal("chapter"),
      bookId: v.string(),
    }),
  ),
);

export const translatedOutlineRows = v.array(v.object({ headingId: v.string(), title: v.string() }));

const publisherDetails = v.object({
  title: v.string(),
  explanation: v.string(),
  gradeLabel: v.string(),
  attribution: v.string(),
  hints: v.optional(v.string()),
  wordMeanings: v.optional(v.string()),
  reference: v.optional(v.string()),
  sourceUrl: v.optional(v.string()),
  sourceOrder: v.optional(v.number()),
  arabicRevision: v.optional(v.number()),
  normalizedTitle: v.optional(v.string()),
  normalizedText: v.optional(v.string()),
  normalizedExplanation: v.optional(v.string()),
  sourceCurrentFlag: v.optional(v.number()),
  categories: v.array(v.object({
    id: v.number(),
    title: v.string(),
    parentId: v.optional(v.number()),
    order: v.optional(v.number()),
  })),
});

const passageFields = {
  canonicalId: v.string(),
  sourceRecordId: v.string(),
  text: v.string(),
  printedNumbers: v.array(v.object({ scheme: v.string(), label: v.string() })),
  publisherDetails: v.optional(publisherDetails),
};
export const arabicRows = v.array(
  v.object({
    ...passageFields,
    bookId: v.string(),
    chapterId: v.optional(v.string()),
    grades: v.array(
      v.object({
        grade: normalizedGradeValidator,
        label: v.string(),
        authority: v.string(),
        sourceUrl: v.string(),
      }),
    ),
  }),
);
export const translationRows = v.array(v.object(passageFields));
export const indexRows = v.array(
  v.object({
    canonicalId: v.string(),
    offset: v.number(),
    byteSize: v.number(),
    sha256: v.string(),
  }),
);

export type PassageValidator = typeof arabicRows | typeof translationRows;

export type ArtifactReceipt = Infer<typeof artifactReceipt>;
export type LayerManifest = Infer<typeof layerManifestValidator>;
export type ArabicManifest = Extract<LayerManifest, { kind: "base" }>;
export type TranslationManifest = Extract<LayerManifest, { kind: "pack" }>;
export type OutlineRow = Infer<typeof outlineRows>[number];
export type ArabicRow = Infer<typeof arabicRows>[number];
export type TranslationRow = Infer<typeof translationRows>[number];

// Convex uses these validators at function boundaries. Static objects need the
// same closed shape independently of a Convex invocation.
export function assertWireShape<V extends GenericValidator>(
  value: unknown,
  validator: V,
  name: string,
): asserts value is Infer<V> {
  if (!matchesWireShape(value, validator)) throw new Error(`Invalid ${name} shape`);
}

function matchesWireShape(value: unknown, rule: GenericValidator): boolean {
  switch (rule.kind) {
    case "literal":
      return value === rule.value;
    case "string":
      return typeof value === "string" && !/[\uD800-\uDFFF]/u.test(value);
    case "boolean":
      return typeof value === "boolean";
    case "float64":
      return typeof value === "number" && Number.isFinite(value);
    case "array":
      return (
        Array.isArray(value) && Array.from(value).every((item) => matchesWireShape(item, rule.element))
      );
    case "object": {
      if (!value || typeof value !== "object" || Array.isArray(value)) return false;
      const object = value as Record<string, unknown>;
      return (
        Object.keys(object).every((key) => Object.hasOwn(rule.fields, key)) &&
        Object.entries(rule.fields).every(([key, field]) =>
          Object.hasOwn(object, key)
            ? matchesWireShape(object[key], field)
            : field.isOptional === "optional",
        )
      );
    }
    case "union":
      return rule.members.some((item) => matchesWireShape(value, item));
    default:
      throw new Error("Unsupported static corpus validator");
  }
}
