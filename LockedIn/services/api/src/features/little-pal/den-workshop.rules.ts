import { DEN_CATALOG, denFinish, denItem, type DenColors, type DenPlacement } from "./den-catalog.js";

type Paint = { kind: "paint"; colors: DenColors };
type Purchase = { kind: "purchase"; placement: DenPlacement; quotedCost: number };
export type DenProposal = (Paint | Purchase) & { id: string; proposerId: string };
export type DenState = { colors: DenColors; items: DenPlacement[]; tokens: number; revision: number; proposal: DenProposal | null };
export type DenCommand = (
  | { action: "proposePaint"; colors: DenColors }
  | { action: "editItem" | "placeFree" | "proposePurchase"; placement: DenPlacement }
  | { action: "approve" | "decline" | "withdraw"; proposalId: string }
) & { revision: number };
export type DenResult = { ok: true; state: DenState } | { ok: false; kind: "invalid" | "conflict" };
const invalid = { ok: false, kind: "invalid" } as const;
const conflict = { ok: false, kind: "conflict" } as const;
const samePosition = (a: DenPlacement, b: DenPlacement) =>
  a.itemId === b.itemId && a.x === b.x && a.y === b.y && a.spot === b.spot && a.finishId === b.finishId;

export function resolveDenPlacement(input: DenPlacement): DenPlacement | null {
  const item = denItem(input.itemId);
  if (!item || !denFinish(input.finishId) || !Number.isInteger(input.x) || !Number.isInteger(input.y)) return null;
  if (item.surface === "shelf") {
    const spot = item.spots.find(spot => spot.id === input.spot);
    return spot && spot.x === input.x && spot.y === input.y ? { ...input } : null;
  }
  const { minX, maxX, minY, maxY } = item.bounds;
  return input.spot === undefined && input.x >= minX && input.x <= maxX && input.y >= minY && input.y <= maxY ? { ...input } : null;
}

export function createDefaultDen(): DenState {
  return { revision: 0, tokens: 100, colors: { whole: "original", accent: "original", bed: "original", quilt: "original" },
    items: DEN_CATALOG.items.flatMap(item => item.starter && item.surface === "shelf"
      ? [{ itemId: item.id, ...item.origin, spot: item.spots[0].id, finishId: "original" }] : []), proposal: null };
}

export function applyDenCommand(state: DenState, command: DenCommand, actorId: string, newProposalId: string): DenResult {
  if (command.revision !== state.revision || state.revision >= 2_000_000_000) return conflict;
  const next = (patch: Partial<Omit<DenState, "revision">>): DenResult =>
    ({ ok: true, state: { ...state, ...patch, revision: state.revision + 1 } });
  const held = state.proposal;
  switch (command.action) {
    case "editItem":
    case "placeFree":
    case "proposePurchase": {
      const placement = resolveDenPlacement(command.placement);
      if (!placement) return invalid;
      const owned = state.items.find(item => item.itemId === placement.itemId);
      if (command.action === "editItem") {
        if (!owned) return conflict;
        if (samePosition(owned, placement)) return invalid;
        return next({ items: state.items.map(item => item.itemId === placement.itemId ? placement : item) });
      }
      if (owned) return conflict;
      const item = denItem(placement.itemId)!;
      if (command.action === "placeFree") return item.cost === 0
        ? next({ items: [...state.items, placement] }) : invalid;
      if (held || item.cost > state.tokens) return conflict;
      if (item.cost === 0) return invalid;
      return next({ proposal: { id: newProposalId, proposerId: actorId, kind: "purchase", placement, quotedCost: item.cost } });
    }
    case "proposePaint": {
      if (held) return conflict;
      const { whole, accent, bed, quilt } = command.colors;
      const colors = { whole, accent, bed, quilt };
      if (!Object.values(colors).every(denFinish) || Object.entries(colors).every(([key, value]) => state.colors[key as keyof DenColors] === value)) return invalid;
      return next({ proposal: { id: newProposalId, proposerId: actorId, kind: "paint", colors } });
    }
    case "approve":
    case "decline":
    case "withdraw": {
      if (!held || held.id !== command.proposalId || (held.proposerId === actorId) !== (command.action === "withdraw")) return conflict;
      if (command.action !== "approve") return next({ proposal: null });
      if (held.kind === "paint") return Object.values(held.colors).every(denFinish)
        ? next({ colors: { ...held.colors }, proposal: null }) : conflict;
      const placement = resolveDenPlacement(held.placement);
      if (!placement || denItem(placement.itemId)?.cost !== held.quotedCost || held.quotedCost <= 0 || held.quotedCost > state.tokens ||
        state.items.some(item => item.itemId === placement.itemId)) return conflict;
      return next({ items: [...state.items, placement], tokens: state.tokens - held.quotedCost, proposal: null });
    }
  }
}
