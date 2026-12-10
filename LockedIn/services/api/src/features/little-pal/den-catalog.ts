export const DEN_FINISHES = {
  original: { label: "Original", color: null }, sage: { label: "Sage", color: "#859674" },
  clay: { label: "Clay", color: "#bc715c" }, blue: { label: "Dusk blue", color: "#718ca9" },
  linen: { label: "Linen", color: "#d9c7a3" }, blush: { label: "Blush", color: "#edabc7" },
  pink: { label: "Bubblegum", color: "#e363a7" }, lilac: { label: "Lilac", color: "#bfa4e6" },
  mint: { label: "Mint", color: "#94c9b5" }, pearl: { label: "Pearl", color: "#f7e8db" },
  teal: { label: "Peacock", color: "#408d92" }, plum: { label: "Plum", color: "#7b557c" },
  honey: { label: "Honey", color: "#dda954" }, forest: { label: "Forest", color: "#466d56" },
  midnight: { label: "Midnight", color: "#4e557e" }, peach: { label: "Peach", color: "#e9a484" },
} as const;

export type DenColors = { whole: string; accent: string; bed: string; quilt: string };
export type DenPlacement = { itemId: string; x: number; y: number; finishId: string; spot?: string };
type Bounds = { minX: number; maxX: number; minY: number; maxY: number };
type Point = { x: number; y: number };
type Spot = Point & { id: string; label: string; scale: number };
type Item = { id: string; title: string; cost: number; origin: Point; starter?: true } & (
  { surface: "floor" | "wall"; bounds: Bounds } | { surface: "shelf"; spots: readonly Spot[] }
);
function item(id: string, title: string, cost: number, surface: "floor" | "wall", x: number, y: number, limits: readonly [number, number, number, number]): Item {
  const [minX, maxX, minY, maxY] = limits;
  return { id, title, cost, surface, origin: { x, y }, bounds: { minX, maxX, minY, maxY } };
}
const studioFloor = [335, 595, 369, 438] as const;

export const DEN_CATALOG = {
  finishes: DEN_FINISHES,
  looks: [
    { id: "pink", label: "Pink Dream", colors: { whole: "blush", accent: "pink", bed: "pearl", quilt: "lilac" } },
    { id: "woodland", label: "Woodland", colors: { whole: "sage", accent: "forest", bed: "honey", quilt: "mint" } },
    { id: "midnight", label: "Midnight Studio", colors: { whole: "midnight", accent: "plum", bed: "linen", quilt: "teal" } },
  ],
  items: [
    item("lamp", "Amber lamp", 18, "floor", 488, 396, [338, 584, 365, 438]),
    item("rug", "Braided rug", 12, "floor", 464, 436, [335, 620, 390, 438]),
    item("cushion", "Moss cushion", 0, "floor", 544, 396, [340, 585, 365, 438]),
    item("frame", "Memory frame", 8, "wall", 476, 244, [306, 530, 234, 286]),
    { id: "vase", title: "Wildflower vase", cost: 0, starter: true, surface: "shelf", origin: { x: 76, y: 173 },
      spots: [{ id: "table", label: "Side table", x: 76, y: 173, scale: 1 }, { id: "sill", label: "Windowsill", x: 786, y: 229, scale: .82 }] },
    item("vanity", "Rose vanity", 14, "floor", 468, 392, studioFloor),
    item("pouf", "Velvet pouf", 6, "floor", 532, 424, studioFloor),
    item("mirror", "Oval mirror", 8, "wall", 476, 244, [322, 520, 220, 290]),
    item("chair", "Scallop chair", 13, "floor", 372, 408, studioFloor),
    item("plant", "Potted plant", 5, "floor", 560, 392, studioFloor),
    item("shelf", "Pastel bookcase", 10, "floor", 416, 380, studioFloor),
  ] satisfies Item[],
};

export type DenCatalog = typeof DEN_CATALOG;
export const denItem = (id: string) => DEN_CATALOG.items.find(item => item.id === id);
export const denFinish = (id: string) => Object.hasOwn(DEN_FINISHES, id);
