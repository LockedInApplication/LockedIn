"use client";

import { useState } from "react";
import { denSurfaces, type DenColors, type DenSnapshot } from "./den-workshop-state";
import styles from "./den-workshop.module.scss";

type Catalog = DenSnapshot["catalog"];
const surfaces = Object.keys(denSurfaces) as (keyof DenColors)[];
const featuredSurfaces = ["whole", "accent", "quilt"] as const;

export function matchingDenLook(looks: Catalog["looks"], colors: DenColors) {
  return looks.find(look => surfaces.every(surface => look.colors[surface] === colors[surface]));
}

function PaintChip({ finish }: { finish: Catalog["finishes"][string] | undefined }) {
  return <span className={styles.colorChip} aria-hidden="true" style={{ backgroundColor: finish?.color ?? undefined }} />;
}

export function DenColorSummary({ catalog, colors }: { catalog: Catalog; colors: DenColors }) {
  const look = matchingDenLook(catalog.looks, colors);
  return <div className={styles.colorSummary}>
    <strong>{look?.label ?? (surfaces.every(surface => colors[surface] === "original") ? "Original colors" : "Custom colors")}</strong>
    <ul aria-label="Preview palette">
      {surfaces.map(surface => {
        const finish = catalog.finishes[colors[surface]];
        const label = finish?.label ?? colors[surface];
        return <li key={surface}><PaintChip finish={finish} />{surface === "bed" ? `${denSurfaces.bed}: ${label}` : label}</li>;
      })}
    </ul>
  </div>;
}

export default function DenLookbook({ catalog, colors, sharedColors, onPreview, onClear }: {
  catalog: Catalog; colors: DenColors; sharedColors: DenColors;
  onPreview: (colors: DenColors) => void; onClear?: () => void;
}) {
  const [surface, setSurface] = useState<keyof DenColors>("whole");
  const selected = matchingDenLook(catalog.looks, colors);
  const changed = surfaces.some(key => colors[key] !== sharedColors[key]);

  return <section className={styles.lookbook} aria-label="Room painter">
    {catalog.looks.length > 0 ? <div className={styles.looks} role="group" aria-label="Room looks">
      {catalog.looks.map(look => <button type="button" key={look.id} className={styles.look}
        aria-pressed={look.id === selected?.id} onClick={() => onPreview(look.colors)}>
        <span className={styles.lookSample} aria-hidden="true"
          style={{ backgroundColor: catalog.finishes[look.colors.whole]?.color ?? undefined }} />
        <span className={styles.lookInfo}>
          <span className={styles.lookTitle}>{look.label}</span>
          <span className={styles.lookPalette} aria-hidden="true">
            {featuredSurfaces.map(key => <PaintChip key={key} finish={catalog.finishes[look.colors[key]]} />)}
          </span>
        </span>
      </button>)}
    </div> : null}
    <div className={styles.lookbookTools}>
      <details className={styles.fineTune}>
        <summary>Fine-tune colors</summary>
        <div className={styles.controls}>
          <label>Surface <select value={surface} onChange={event => setSurface(event.target.value as keyof DenColors)}>
            {surfaces.map(key => <option key={key} value={key}>{denSurfaces[key]}</option>)}
          </select></label>
          {surface === "whole" ? <p className={styles.hint}>This sets both walls. Choose Accent wall to give it a different color.</p> : null}
          <div className={styles.swatches} role="group" aria-label="Paint color">
            {Object.entries(catalog.finishes).map(([id, finish]) =>
              <button type="button" aria-pressed={colors[surface] === id} key={id}
                onClick={() => onPreview({ ...colors, [surface]: id, ...(surface === "whole" ? { accent: id } : {}) })}>
                <PaintChip finish={finish} />{finish.label}
              </button>)}
          </div>
        </div>
      </details>
      {changed && onClear ? <button type="button" className={styles.textButton} onClick={onClear}>Clear color preview</button> : null}
    </div>
  </section>;
}
