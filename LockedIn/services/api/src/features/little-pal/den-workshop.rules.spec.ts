import { describe, expect, it } from "vitest";
import { DEN_CATALOG, type DenPlacement } from "./den-catalog.js";
import { applyDenCommand, createDefaultDen, resolveDenPlacement } from "./den-workshop.rules.js";

const room = () => createDefaultDen();
const vanity: DenPlacement = { itemId: "vanity", x: 416, y: 404, finishId: "pink" };
const act = (state: ReturnType<typeof room>, command: Parameters<typeof applyDenCommand>[1], actor = "a") =>
  applyDenCommand(state, command, actor, "quote");

describe("den workshop rules", () => {
  it("starts with original colors, the vase, and enough tokens for the catalog", () => {
    expect(room()).toMatchObject({ revision: 0, tokens: 100, colors: { whole: "original", accent: "original", bed: "original", quilt: "original" },
      items: [{ itemId: "vase", spot: "table", x: 76, y: 173, finishId: "original" }], proposal: null });
    expect(DEN_CATALOG.items).toHaveLength(11);
    expect(new Set(DEN_CATALOG.items.map(item => item.id)).size).toBe(11);
    expect(DEN_CATALOG.items.reduce((sum, item) => sum + item.cost, 0)).toBe(94);
  });

  it("rejects impossible positions and preserves named snaps", () => {
    expect(resolveDenPlacement({ itemId: "vase", spot: "sill", x: 786, y: 229, finishId: "pink" })).not.toBeNull();
    expect(resolveDenPlacement({ itemId: "vase", spot: "sill", x: 76, y: 173, finishId: "pink" })).toBeNull();
    expect(resolveDenPlacement({ itemId: "frame", x: 480, y: 380, finishId: "pearl" })).toBeNull();
    expect(resolveDenPlacement({ ...vanity, finishId: "unknown" })).toBeNull();
    expect(resolveDenPlacement({ ...vanity, x: NaN })).toBeNull();
    expect(resolveDenPlacement({ ...vanity, itemId: "unknown" })).toBeNull();
  });

  it("freezes quoted placement and debits only a partner's exact approval", () => {
    const original = room();
    const proposed = act(original, { action: "proposePurchase", revision: 0, placement: vanity });
    expect(proposed.ok).toBe(true);
    if (!proposed.ok) throw Error("proposal failed");
    expect(proposed.state.tokens).toBe(100);
    expect(proposed.state.items).toEqual(original.items);
    expect(act(proposed.state, { action: "approve", revision: 1, proposalId: "quote" }).ok).toBe(false);
    const approved = act(proposed.state, { action: "approve", revision: 1, proposalId: "quote" }, "b");
    expect(approved.ok).toBe(true);
    if (!approved.ok) throw Error("approval failed");
    expect(approved.state).toMatchObject({ tokens: 86, revision: 2, proposal: null, items: [...original.items, vanity] });
    expect(act(approved.state, { action: "approve", revision: 2, proposalId: "quote" }, "b").ok).toBe(false);
    expect(act(approved.state, { action: "proposePurchase", revision: 2, placement: vanity }).ok).toBe(false);
  });

  it("places free items and saves owned moves without charging", () => {
    const cushion = { itemId: "cushion", x: 544, y: 396, finishId: "blue" };
    const placed = act(room(), { action: "placeFree", revision: 0, placement: cushion });
    if (!placed.ok) throw Error("placement failed");
    const moved = act(placed.state, { action: "editItem", revision: 1, placement: { ...cushion, x: 420 } });
    expect(moved.ok && moved.state).toMatchObject({ tokens: 100, revision: 2, items: expect.arrayContaining([{ ...cushion, x: 420 }]) });
    expect(act(placed.state, { action: "editItem", revision: 0, placement: cushion }).ok).toBe(false);
  });

  it("rejects a price that is no longer in the catalog without blocking withdrawal", () => {
    const state = room();
    state.proposal = { id: "quote", proposerId: "a", kind: "purchase", placement: vanity, quotedCost: 15 };
    expect(act(state, { action: "approve", revision: 0, proposalId: "quote" }, "b")).toEqual({ ok: false, kind: "conflict" });
    expect(state.tokens).toBe(100);
    expect(act(state, { action: "withdraw", revision: 0, proposalId: "quote" }).ok).toBe(true);
  });

  it("allows only the partner to decline and only the proposer to withdraw", () => {
    const colors = { whole: "blush", accent: "pink", bed: "pearl", quilt: "lilac" };
    const proposed = act(room(), { action: "proposePaint", revision: 0, colors });
    if (!proposed.ok) throw Error("paint proposal failed");
    expect(proposed.state.colors).toEqual(room().colors);
    expect(act(proposed.state, { action: "decline", revision: 1, proposalId: "quote" }).ok).toBe(false);
    expect(act(proposed.state, { action: "withdraw", revision: 1, proposalId: "quote" }, "b").ok).toBe(false);
    const declined = act(proposed.state, { action: "decline", revision: 1, proposalId: "quote" }, "b");
    expect(declined.ok && declined.state).toMatchObject({ colors: room().colors, proposal: null });
    const approved = act(proposed.state, { action: "approve", revision: 1, proposalId: "quote" }, "b");
    expect(approved.ok && approved.state).toMatchObject({ colors, proposal: null });
  });
});
