"use client";

import Image from "next/image";
import { useLayoutEffect, useRef } from "react";
import { drawBridgeWalkers } from "./atlas-bridge-art";
import { planBridgeMotion, WALK_DURATION_MS, type BridgePause } from "./atlas-bridge-motion";
import styles from "./atlas-pause.module.scss";

export default function AtlasPauseBridge({ id, status }: BridgePause) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const previous = useRef<BridgePause | null>(null);
  const position = useRef(0);

  useLayoutEffect(() => {
    const canvas = canvasRef.current;
    const ink = canvas?.getContext("2d");
    if (!ink) return;
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)");
    const motionAllowed = () => !reduced.matches && document.visibilityState === "visible";
    const current = { id, status };
    const { distance: target, walk } = planBridgeMotion(previous.current, current, motionAllowed());
    previous.current = current;
    let frame = 0;
    const start = position.current;
    const travel = Math.abs(target - start);
    const headingOut = target === 1;

    function draw(distance: number, stride = 0, swing = 0) {
      position.current = distance;
      if (ink) drawBridgeWalkers(ink, distance, headingOut, stride, swing);
    }
    function settle() {
      cancelAnimationFrame(frame);
      draw(target);
    }
    function stopIfNeeded() {
      if (!motionAllowed()) settle();
    }

    if (walk && travel > .001) {
      const started = performance.now();
      const duration = WALK_DURATION_MS * travel;
      function tick(now: number) {
        const t = Math.min(1, Math.max(0, (now - started) / duration));
        const progress = t * t * (3 - 2 * t);
        draw(start + (target - start) * progress,
          progress * travel * Math.PI * 18, Math.min(1, t * 8, (1 - t) * 8));
        if (t < 1) frame = requestAnimationFrame(tick);
      }
      draw(start);
      frame = requestAnimationFrame(tick);
    } else {
      settle();
    }
    reduced.addEventListener("change", stopIfNeeded);
    document.addEventListener("visibilitychange", stopIfNeeded);
    return () => {
      cancelAnimationFrame(frame);
      reduced.removeEventListener("change", stopIfNeeded);
      document.removeEventListener("visibilitychange", stopIfNeeded);
    };
  }, [id, status]);

  return <div className={styles.bridge} aria-hidden="true">
    <Image src="/atlas/field-bridge.webp" alt="" width={1450} height={483} unoptimized />
    <canvas ref={canvasRef} width={1086} height={362} />
  </div>;
}
