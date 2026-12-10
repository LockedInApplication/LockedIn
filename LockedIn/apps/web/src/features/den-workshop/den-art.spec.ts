import { existsSync } from "node:fs";
import sharp from "sharp";
import { describe, expect, it } from "vitest";
import { DEN_CATALOG } from "../../../../../services/api/src/features/little-pal/den-catalog";
import { DEN_ART, DEN_ART_FILES, DEN_PAINT_MASKS, DEN_WALL_CUTOUTS } from "./den-art";

describe("den workshop art", () => {
  it("paints exposed plaster around the shelf and window without tinting wood or glass", async () => {
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="1774" height="887">
      <mask id="plaster">
        <path fill="white" fill-rule="evenodd" d="${DEN_PAINT_MASKS.whole}"/>
        ${DEN_WALL_CUTOUTS.map(path => `<path fill="black" d="${path}"/>`).join("")}
      </mask>
      <rect width="1774" height="887" fill="white" mask="url(#plaster)"/>
    </svg>`;
    const { data, info } = await sharp(Buffer.from(svg)).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
    const alpha = (x: number, y: number) => data[(y * info.width + x) * info.channels + 3];
    const plaster = [[120, 200], [895, 195], [1040, 190], [1120, 475], [1761, 170], [370, 555], [970, 550]];
    const protectedArt = [[602, 200], [1400, 192], [1723, 290], [1500, 433], [680, 596],
      [175, 381], [1390, 556], [840, 700], [980, 95], [220, 315]];
    expect(plaster.map(([x, y]) => alpha(x, y))).toEqual(plaster.map(() => 255));
    expect(protectedArt.map(([x, y]) => alpha(x, y))).toEqual(protectedArt.map(() => 0));
  });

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
