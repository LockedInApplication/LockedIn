export type DenPoint = { x: number; y: number };
export type DenColors = { whole: string; accent: string; bed: string; quilt: string };
export type DenPlacement = DenPoint & { itemId: string; finishId: string; spot?: string };
export type DenItem = { id: string; title: string; cost: number; origin: DenPoint } & (
  { surface: "floor" | "wall"; bounds: { minX: number; maxX: number; minY: number; maxY: number } } |
  { surface: "shelf"; spots: (DenPoint & { id: string; label: string; scale: number })[] }
);
export type DenProposal = { id: string; yours: boolean } &
  ({ kind: "purchase"; placement: DenPlacement; quotedCost: number } | { kind: "paint"; colors: DenColors });
export type DenSnapshot = { revision: number; tokens: number; colors: DenColors; items: DenPlacement[]; proposal: DenProposal | null;
  catalog: { items: DenItem[]; finishes: Record<string, { label: string; color: string | null }>;
    looks: { id: string; label: string; colors: DenColors }[] } };
export type DenCommand = { revision: number } &
  ({ action: "editItem" | "placeFree" | "proposePurchase"; placement: DenPlacement } |
   { action: "proposePaint"; colors: DenColors } |
   { action: "approve" | "decline" | "withdraw"; proposalId: string });
export type KeyedDenSnapshot = { key: string; snapshot: DenSnapshot };
export type DenFeedback = { kind: "issue" | "notice"; message: string };

export async function recoverDenConflict(reload: () => Promise<boolean>, signal: AbortSignal, report: (feedback: DenFeedback) => void) {
  if (await reload() && !signal.aborted) {
    report({ kind: "notice", message: "The den changed since you opened it. Review the updated room before trying again." });
  }
}
export const denSurfaces = { whole: "Walls", accent: "Accent wall", bed: "Bed frame", quilt: "Quilt" } as const;
export const denSceneSize = { width: 960, height: 480 } as const;

export function canCommitDenDrag(start: { revision: number; itemId: string }, revision: number, itemId?: string) {
  return start.revision === revision && start.itemId === itemId;
}

export function denProposalDetails(quote: DenProposal, catalog: DenSnapshot["catalog"]): [string, string][] {
  const finish = (id: string) => catalog.finishes[id]?.label ?? id;
  if (quote.kind === "paint") {
    return (Object.keys(denSurfaces) as (keyof DenColors)[]).map(key => [denSurfaces[key], finish(quote.colors[key])]);
  }
  const { itemId, spot, x, y, finishId } = quote.placement;
  const item = catalog.items.find(entry => entry.id === itemId);
  const position = item?.surface === "shelf" ? item.spots.find(entry => entry.id === spot)?.label : null;
  return [["Finish", finish(finishId)], ["Placement", position ??
    `${Math.round(x / denSceneSize.width * 100)}% from the left, ${Math.round(y / denSceneSize.height * 100)}% from the top`]];
}

export function newerDenSnapshot(current: KeyedDenSnapshot | null, activeKey: string, incoming: KeyedDenSnapshot) {
  const visible = current?.key === activeKey ? current : null;
  if (incoming.key !== activeKey || (visible && visible.snapshot.revision > incoming.snapshot.revision)) return visible;
  return incoming;
}

export function denPreview(room: DenSnapshot, paint: DenColors | null, placement: DenPlacement | null, review: boolean) {
  const quote = review ? room.proposal : null;
  const item = review ? quote?.kind === "purchase" ? quote.placement : null : placement;
  return {
    colors: review ? quote?.kind === "paint" ? quote.colors : room.colors : paint ?? room.colors,
    items: item ? [...room.items.filter(placed => placed.itemId !== item.itemId), item] : room.items,
  };
}

export function moveDenDraft(item: DenItem, draft: DenPlacement, point: DenPoint): DenPlacement {
  if (item.surface === "shelf") {
    const distance = (spot: DenPoint) => (spot.x - point.x) ** 2 + (spot.y - point.y) ** 2;
    const spot = item.spots.reduce<(typeof item.spots)[number] | null>(
      (best, next) => !best || distance(next) < distance(best) ? next : best, null);
    return spot ? { ...draft, x: spot.x, y: spot.y, spot: spot.id } : draft;
  }
  const snap = (n: number, min: number, max: number) => Math.max(min, Math.min(max, Math.round(n / 4) * 4));
  const { minX, maxX, minY, maxY } = item.bounds;
  return { itemId: draft.itemId, finishId: draft.finishId, x: snap(point.x, minX, maxX), y: snap(point.y, minY, maxY) };
}

export function startDenDraft(item: DenItem): DenPlacement {
  const draft = { itemId: item.id, ...item.origin, finishId: "original" };
  return item.surface === "shelf" ? moveDenDraft(item, draft, item.origin) : draft;
}

export function equalDenPlacement(a: DenPlacement, b: DenPlacement) {
  return a.itemId === b.itemId && a.x === b.x && a.y === b.y && a.spot === b.spot && a.finishId === b.finishId;
}
