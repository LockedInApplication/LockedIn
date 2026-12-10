import { renderToStaticMarkup } from "react-dom/server";
import { expect, test } from "vitest";
import DenLookbook, { DenColorSummary, matchingDenLook } from "./DenLookbook";
import type { DenSnapshot } from "./den-workshop-state";

const pink = { whole: "blush", accent: "pink", bed: "pearl", quilt: "lilac" };
const original = { whole: "original", accent: "original", bed: "original", quilt: "original" };
const catalog: DenSnapshot["catalog"] = {
  items: [],
  finishes: {
    blush: { label: "Blush", color: "#edabc7" },
    pink: { label: "Bubblegum", color: "#e363a7" },
    pearl: { label: "Pearl", color: "#f7e8db" },
    lilac: { label: "Lilac", color: "#bfa4e6" },
    original: { label: "Original", color: null },
  },
  looks: [{ id: "pink", label: "Pink Dream", colors: pink }],
};

test("a look is selected only if every surface, including the bed frame, matches", () => {
  expect(matchingDenLook(catalog.looks, { ...pink })?.id).toBe("pink");
  expect(matchingDenLook(catalog.looks, { ...pink, bed: "original" })).toBeUndefined();
  expect(matchingDenLook([], pink)).toBeUndefined();
});

test("the preset card indicates selection, with manual controls tucked into a disclosure", () => {
  const markup = renderToStaticMarkup(<DenLookbook catalog={catalog} colors={pink} sharedColors={original} onPreview={() => {}} />);
  expect(markup).toMatch(/aria-pressed="true"[^>]*>.*Pink Dream/);
  expect(markup).toContain("Fine-tune colors");
  expect(markup).toContain("<details");
  expect(markup).not.toMatch(/<details[^>]* open/);
  expect(markup).toContain("Bed frame");
});

test("the preview summary identifies a custom bed finish independently of the preset chips", () => {
  const markup = renderToStaticMarkup(<DenColorSummary catalog={catalog} colors={{ ...pink, bed: "pink" }} />);
  expect(markup).toContain("Custom colors");
  expect(markup).toContain("Bed frame: Bubblegum");
});
