import { existsSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { DEN_CATALOG } from "../../../../../services/api/src/features/little-pal/den-catalog";
import { DEN_ART, DEN_ART_FILES } from "./den-art";

describe("den workshop art", () => {
  it("ships a scene and a valid sprite entry for each supported item", () => {
    expect(Object.keys(DEN_ART).sort()).toEqual(DEN_CATALOG.items.map(item => item.id).sort());
    for (const item of DEN_CATALOG.items) {
      const art = DEN_ART[item.id];
      expect(art?.crop[2]).toBeGreaterThan(0);
      expect(art?.crop[3]).toBeGreaterThan(0);
    }
    for (const asset of Object.values(DEN_ART_FILES)) {
      expect(existsSync(new URL(`../../../public/little-pal/den-workshop/${asset}`, import.meta.url))).toBe(true);
    }
  });
});
