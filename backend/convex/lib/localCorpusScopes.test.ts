import { expect, test } from "vitest";
import { parseLocalManifestDigests, parseLocalQaGrants } from "./localCorpusScopes";

test("local scope segments retain exact identities and fail closed on invalid or ambiguous entries", () => {
  const first = "a".repeat(64);
  const second = "b".repeat(64);
  expect(parseLocalManifestDigests(first, second)).toEqual(new Set([first, second]));
  expect(parseLocalManifestDigests(first, undefined)?.has("c".repeat(64))).toBe(false);
  for (const malformed of ["", second + ",", second.toUpperCase(), first, second + " ", "a".repeat(8193)]) {
    expect(parseLocalManifestDigests(first, malformed)).toBeNull();
  }
  expect(parseLocalManifestDigests(undefined, undefined)).toBeNull();
  expect(parseLocalQaGrants("first:grant1", "second:grant2")).toEqual(new Map([["grant1", "first"], ["grant2", "second"]]));
  for (const malformed of ["", "second:grant2,", "second:grant1", "second:grant2:extra", "second:grant 2", "malformed"]) {
    expect(parseLocalQaGrants("first:grant1", malformed)).toBeNull();
  }
  const oversized = Array.from({ length: 513 }, (_, i) => "a:" + i).join(",");
  expect(parseLocalQaGrants(oversized, undefined)).toBeNull();
});
