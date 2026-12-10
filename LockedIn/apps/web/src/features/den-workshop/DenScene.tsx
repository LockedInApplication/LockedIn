"use client";

import { useEffect, useRef, useState, type PointerEvent } from "react";
import { DEN_ART, DEN_ART_DIR, DEN_ART_FILES, DEN_PAINT_MASKS, DEN_WALL_CUTOUTS } from "./den-art";
import { canCommitDenDrag, denSceneSize, moveDenDraft, type DenColors, type DenItem, type DenPlacement, type DenPoint, type DenSnapshot } from "./den-workshop-state";
import styles from "./den-workshop.module.scss";

type Images = Record<keyof typeof DEN_ART_FILES, HTMLImageElement>;
type SceneProps = {
  colors: DenColors; items: DenPlacement[]; catalog: DenSnapshot["catalog"]; label: string;
  revision: number; editing: DenPlacement | null; onPlace: (placement: DenPlacement) => void;
  widePreview?: boolean;
};
const { width, height } = denSceneSize;

function rectFor(item: DenItem, placed: DenPlacement) {
  const art = DEN_ART[item.id];
  if (!art) return null;
  const scale = item.surface === "shelf" ? item.spots.find(spot => spot.id === placed.spot)?.scale ?? 1
    : item.surface === "wall" ? 1 : .91 + (placed.y - 365) / 310;
  const [w, h] = art.size.map(side => side * scale);
  return { x: placed.x - w / 2, y: placed.y - h, w, h, art };
}

function paint(ctx: CanvasRenderingContext2D, color: string | null | undefined, area: keyof DenColors, excludeAccent = false) {
  if (!color) return;
  ctx.save();
  ctx.scale(width / 1774, height / 887);
  ctx.clip(new Path2D(DEN_PAINT_MASKS[area]), "evenodd");
  if (area === "whole" || area === "accent") {
    for (const cutout of DEN_WALL_CUTOUTS) ctx.clip(new Path2D("M0 0H1774V887H0Z " + cutout), "evenodd");
  }
  if (excludeAccent) ctx.clip(new Path2D("M0 0H1774V887H0Z " + DEN_PAINT_MASKS.accent), "evenodd");
  ctx.globalCompositeOperation = "color";
  ctx.globalAlpha = .78;
  ctx.fillStyle = color;
  ctx.fillRect(0, 0, 1774, 887);
  ctx.globalCompositeOperation = "screen";
  ctx.globalAlpha = .19;
  ctx.fillRect(0, 0, 1774, 887);
  ctx.restore();
}

function renderDen(ctx: CanvasRenderingContext2D, images: Images, scratch: HTMLCanvasElement, { colors, items, catalog }: SceneProps) {
  ctx.clearRect(0, 0, width, height);
  ctx.drawImage(images.room, 0, 0, width, height);
  paint(ctx, catalog.finishes[colors.whole]?.color, "whole", colors.whole !== colors.accent);
  if (colors.whole !== colors.accent) paint(ctx, catalog.finishes[colors.accent]?.color, "accent");
  paint(ctx, catalog.finishes[colors.bed]?.color, "bed");
  paint(ctx, catalog.finishes[colors.quilt]?.color, "quilt");
  const sorted = items.flatMap(placed => {
    const item = catalog.items.find(item => item.id === placed.itemId);
    const rect = item && rectFor(item, placed);
    return item && rect ? [{ item, placed, ...rect }] : [];
  }).sort((a, b) => (a.item.surface === "wall" ? 0 : a.placed.y) - (b.item.surface === "wall" ? 0 : b.placed.y));
  for (const { placed, x, y, w, h, art } of sorted) {
    if (art.light) {
      const glow = ctx.createRadialGradient(x + w / 2, y + 40, 5, x + w / 2, y + 40, 145);
      glow.addColorStop(0, "rgba(255,183,96,.38)");
      glow.addColorStop(1, "rgba(255,182,92,0)");
      ctx.fillStyle = glow;
      ctx.fillRect(x - 125, y - 110, 340, 300);
    }
    const img = images[art.asset];
    const color = catalog.finishes[placed.finishId]?.color;
    const [sx, sy, sw, sh] = art.crop;
    if (!color) { ctx.drawImage(img, sx, sy, sw, sh, x, y, w, h); continue; }
    scratch.width = sw;
    scratch.height = sh;
    const tint = scratch.getContext("2d");
    if (!tint) continue;
    tint.drawImage(img, sx, sy, sw, sh, 0, 0, sw, sh);
    tint.globalCompositeOperation = "color";
    tint.fillStyle = color;
    const [rx, ry, rw, rh] = art.colorRegion ?? [0, 0, 1, 1];
    tint.fillRect(rx * sw, ry * sh, rw * sw, rh * sh);
    tint.globalCompositeOperation = "destination-in";
    tint.drawImage(img, sx, sy, sw, sh, 0, 0, sw, sh);
    if (art.keepRegion) {
      const [kx, ky, kw, kh] = art.keepRegion.map((n, i) => Math.round(n * (i % 2 ? sh : sw)));
      tint.globalCompositeOperation = "source-over";
      tint.drawImage(img, sx + kx, sy + ky, kw, kh, kx, ky, kw, kh);
    }
    ctx.drawImage(scratch, x, y, w, h);
  }
  ctx.drawImage(images.fox, 140, 276, 178, 120);
}

export default function DenScene(props: SceneProps) {
  const canvas = useRef<HTMLCanvasElement>(null);
  const drag = useRef<{ id: number; revision: number; itemId: string; offset: DenPoint; next: DenPlacement; moved: boolean } | null>(null);
  const [images, setImages] = useState<Images | null>(null);
  const [artError, setArtError] = useState(false);
  const [floating, setFloating] = useState<{ revision: number; itemId: string; placement: DenPlacement } | null>(null);
  const selected = props.catalog.items.find(item => item.id === props.editing?.itemId);
  useEffect(() => {
    let active = true;
    void Promise.all(Object.entries(DEN_ART_FILES).map(async ([key, name]) => {
      const img = new window.Image();
      img.src = DEN_ART_DIR + name;
      await img.decode();
      return [key, img] as const;
    })).then(entries => { if (active) setImages(Object.fromEntries(entries) as Images); })
      .catch(() => { if (active) setArtError(true); });
    return () => { active = false; };
  }, []);
  const scratch = useRef<HTMLCanvasElement | null>(null);
  useEffect(() => {
    const ctx = canvas.current?.getContext("2d");
    if (!ctx || !images) return;
    scratch.current ??= document.createElement("canvas");
    const moving = floating && canCommitDenDrag(floating, props.revision, props.editing?.itemId) ? floating.placement : null;
    const items = moving ? [...props.items.filter(item => item.itemId !== moving.itemId), moving] : props.items;
    renderDen(ctx, images, scratch.current, { ...props, items });
  }, [props, images, floating]);

  function point(event: PointerEvent<HTMLCanvasElement>) {
    const rect = event.currentTarget.getBoundingClientRect();
    return { x: (event.clientX - rect.left) * width / rect.width, y: (event.clientY - rect.top) * height / rect.height };
  }
  function begin(event: PointerEvent<HTMLCanvasElement>) {
    if (!selected || !props.editing || event.button !== 0 || drag.current || !images) return;
    const p = point(event), rect = rectFor(selected, props.editing);
    const hit = rect && p.x >= rect.x - 12 && p.x <= rect.x + rect.w + 12 && p.y >= rect.y - 12 && p.y <= rect.y + rect.h + 12;
    if (!hit) return;
    drag.current = { id: event.pointerId, revision: props.revision, itemId: selected.id,
      offset: { x: props.editing.x - p.x, y: props.editing.y - p.y }, next: props.editing, moved: false };
    event.currentTarget.setPointerCapture(event.pointerId);
  }
  function move(event: PointerEvent<HTMLCanvasElement>) {
    const active = drag.current;
    if (!active || active.id !== event.pointerId || !selected || !props.editing ||
      !canCommitDenDrag(active, props.revision, selected.id)) return;
    const p = point(event), at = { x: p.x + active.offset.x, y: p.y + active.offset.y };
    active.moved = true;
    active.next = moveDenDraft(selected, props.editing, at);
    setFloating({ revision: active.revision, itemId: active.itemId, placement: selected.surface === "shelf"
      ? { ...active.next, x: Math.max(40, Math.min(920, at.x)), y: Math.max(95, Math.min(470, at.y)) } : active.next });
  }
  function finish(event: PointerEvent<HTMLCanvasElement>, commit: boolean) {
    const active = drag.current;
    if (active?.id !== event.pointerId) return;
    drag.current = null;
    setFloating(null);
    if (commit && active.moved && canCommitDenDrag(active, props.revision, props.editing?.itemId)) props.onPlace(active.next);
  }
  return <figure className={styles.scene} data-wide-preview={props.widePreview || undefined}>
    <canvas ref={canvas} width={width} height={height} role="img"
      aria-label="Illustrated fox den. Use the furniture placement buttons to move an item without dragging."
      className={props.editing && images ? styles.placing : undefined}
      onPointerDown={begin} onPointerMove={move} onPointerUp={event => finish(event, true)}
      onPointerCancel={event => finish(event, false)} onLostPointerCapture={event => finish(event, false)} />
    <figcaption>{artError ? "Room art couldn’t load. The editor controls are still available." : props.label}</figcaption>
  </figure>;
}
