export const DEN_ART_DIR = "/little-pal/den-workshop/";
export const DEN_ART_FILES = {
  room: "cabin-without-vase.webp", fox: "fox.webp", props: "props.webp",
  vase: "wildflower-vase.webp", studio: "studio-furniture.webp",
} as const;
type Rect = readonly [number, number, number, number];
export type DenArt = {
  asset: "props" | "vase" | "studio"; crop: Rect; size: readonly [number, number];
  colorRegion?: Rect; keepRegion?: Rect; light?: true;
};
function studio(w: number, h: number, col: number, row: number, keepRegion?: Rect): DenArt {
  return { asset: "studio", size: [w, h], crop: [col * 320, row * 400, w * 2, h * 2], keepRegion };
}
export const DEN_ART: Readonly<Partial<Record<string, DenArt>>> = {
  lamp: { asset: "props", crop: [181, 3, 119, 314], size: [86, 251], colorRegion: [0, 0, 1, .27], light: true },
  rug: { asset: "props", crop: [488, 92, 465, 153], size: [304, 81] },
  cushion: { asset: "props", crop: [31, 362, 419, 250], size: [122, 56] },
  frame: { asset: "props", crop: [524, 324, 393, 300], size: [121, 83], keepRegion: [.16, .26, .69, .51] },
  vase: { asset: "vase", crop: [0, 0, 240, 292], size: [141, 171], colorRegion: [0, .65, 1, .35] },
  vanity: studio(143, 114, 0, 0), pouf: studio(103, 70, 1, 0),
  mirror: studio(84, 106, 2, 0, [.19, .18, .62, .64]), chair: studio(145, 143, 0, 1),
  plant: studio(108, 171, 1, 1, [0, 0, 1, .65]), shelf: studio(134, 120, 2, 1, [.17, .21, .66, .58]),
};

export const DEN_PAINT_MASKS = {
  whole: "M465 0H1055L1049 115L1035 228L1022 354L1021 495H1000V568L451 573L454 503L441 487L446 451L461 441L451 421L466 399L447 379L468 356L452 321L467 293L448 262L460 242L451 220L468 184L455 154Z M471 16H864V231H806L801 278L763 282L764 240H470Z M916 66H1012V153H916Z",
  accent: "M831 244H1033L1022 354L1021 495H1000V568H831Z",
  bed: "M1127 510Q1129 499 1146 493L1178 487L1183 653L1667 662L1677 539Q1680 516 1738 486L1754 488L1746 654Q1744 673 1720 680L1165 663L1127 661Z M1184 550Q1270 605 1400 628L1638 655L1666 652L1672 565L1674 517Q1643 518 1602 532L1200 529Z",
  quilt: "M1183 555Q1191 538 1230 523Q1242 497 1272 482Q1290 459 1334 453Q1388 440 1435 453Q1473 452 1515 475Q1556 450 1599 447Q1633 438 1667 451Q1702 448 1723 467L1687 512L1668 568Q1634 610 1585 628L1540 652Q1483 657 1414 639Q1363 625 1320 624Q1254 614 1208 587Z",
} as const;
