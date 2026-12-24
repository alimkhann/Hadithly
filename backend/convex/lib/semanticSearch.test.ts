import { expect, test } from "vitest";
import { selectMatch } from "./semanticSearch";

const first = { id: "a".repeat(64), score: 0.65 };
const second = { id: "b".repeat(64), score: 0.54 };

test("only a distinct strong leader yields a candidate for the authorized locator", () => {
  expect(selectMatch([first, second], "nawawi")).toBe("fawaz-" + first.id);
  for (const matches of [
    [first], [first, first], [second, first], [first, { ...second, score: 0.62 }],
    [{ ...first, score: 0.504 }, { ...second, score: 0.30 }],
    [{ ...first, id: "wrong" }, second], [first, { ...second, score: NaN }], null,
  ]) expect(selectMatch(matches, "nawawi")).toBeNull();
});
