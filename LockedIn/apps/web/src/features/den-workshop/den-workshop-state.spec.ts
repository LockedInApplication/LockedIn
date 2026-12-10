import { describe, expect, it } from "vitest";
import { canCommitDenDrag, denPreview, denProposalDetails, moveDenDraft, newerDenSnapshot, type DenSnapshot } from "./den-workshop-state";

const original = { whole: "original", accent: "original", bed: "original", quilt: "original" };
const staged = { ...original, whole: "pink" };
const vase = { itemId: "vase", x: 76, y: 173, spot: "table", finishId: "original" };
const vanity = { itemId: "vanity", x: 416, y: 404, finishId: "pink" };
const saved: DenSnapshot = { revision: 1, colors: original, items: [vase], tokens: 100, proposal: null,
  catalog: { finishes: { original: { label: "Original", color: null } }, looks: [], items: [
    { id: "vase", title: "Vase", cost: 0, origin: { x: 76, y: 173 }, surface: "shelf", spots: [
      { id: "table", label: "Side table", x: 76, y: 173, scale: 1 }, { id: "sill", label: "Windowsill", x: 786, y: 229, scale: .82 },
    ] },
  ] } };

describe("den editor state", () => {
  it("drops drags when another revision arrives or another item is selected", () => {
    const start = { revision: 1, itemId: "vase" };
    expect(canCommitDenDrag(start, 1, "vase")).toBe(true);
    expect(canCommitDenDrag(start, 2, "vase")).toBe(false);
    expect(canCommitDenDrag(start, 1, "vanity")).toBe(false);
  });
  it("describes the proposed colors and exact furniture finish and spot without the art", () => {
    const catalog = saved.catalog;
    expect(denProposalDetails({ id: "quote", yours: false, kind: "paint", colors: original }, catalog)).toEqual([
      ["Walls", "Original"], ["Accent wall", "Original"], ["Bed frame", "Original"], ["Quilt", "Original"],
    ]);
    expect(denProposalDetails({ id: "quote", yours: false, kind: "purchase", placement: vase, quotedCost: 1 }, catalog))
      .toEqual([["Finish", "Original"], ["Placement", "Side table"]]);
  });
  it("excludes private paint and item drafts from a purchase preview", () => {
    const quote: DenSnapshot = { ...saved, proposal: { id: "quote", kind: "purchase", yours: false, placement: vanity, quotedCost: 14 } };
    expect(denPreview(quote, staged, { ...vase, finishId: "blue" }, true)).toEqual({ colors: original, items: [vase, vanity] });
  });
  it("excludes item drafts from a paint proposal", () => {
    const quote: DenSnapshot = { ...saved, proposal: { id: "quote", kind: "paint", yours: true, colors: staged } };
    expect(denPreview(quote, original, vanity, true)).toEqual({ colors: staged, items: [vase] });
  });
  it("keeps a newer server snapshot and ignores a stale account or space response", () => {
    const a = { key: "owner-a/room", snapshot: { ...saved, revision: 5 } };
    expect(newerDenSnapshot(a, a.key, { key: a.key, snapshot: saved })).toBe(a);
    expect(newerDenSnapshot(null, "owner-b/room", a)).toBeNull();
    expect(newerDenSnapshot(null, a.key, a)).toBe(a);
  });
  it("uses the catalog snap rather than a hard-coded target", () => {
    expect(moveDenDraft(saved.catalog.items[0], vase, { x: 700, y: 223 })).toEqual({
      itemId: "vase", x: 786, y: 229, spot: "sill", finishId: "original",
    });
  });
});
