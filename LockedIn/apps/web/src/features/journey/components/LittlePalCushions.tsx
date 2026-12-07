"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { JourneyApiError, journeyRequest } from "../journey.client";
import styles from "./little-pal-room.module.scss";
import { initials } from "../journey.utils";

type Cushions = { yours: boolean; partner: boolean };

export function CushionMonogram({ name }: { name: string }) {
  const monogram = initials(name.trim().replace(/\s+/g, " "));
  return <svg className={styles.cushionMonogram} viewBox="0 0 56 32" aria-hidden="true">
    <text x="28" y="23" textAnchor="middle">{monogram}</text>
  </svg>;
}

export default function LittlePalCushions({ endpoint, ownerId, name, onExpired, cushionNames }: {
  endpoint: string; ownerId: string; name: string; onExpired: () => void; cushionNames: [string, string];
}) {
  const [cushions, setCushions] = useState<Cushions | null>(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [walking, setWalking] = useState(false);
  const previousTogether = useRef<boolean | null>(null);
  const request = useRef<((action?: "place" | "leave") => void) | null>(null);
  useEffect(() => {
    const controller = new AbortController();
    let running = false;
    let failedAccess = false;
    let queued: "place" | "leave" | undefined;
    const update = async (action?: "place" | "leave") => {
      if (failedAccess || controller.signal.aborted) return;
      if (running) { if (action) { queued = action; setBusy(true); } return; }
      running = true;
      if (action) setBusy(true);
      try {
        const value = await journeyRequest<Cushions>(`${endpoint}/cushions`, {
          ...(action ? { method: "POST", body: JSON.stringify({ action }) } : {}),
          headers: { "X-Together-Owner": ownerId }, signal: controller.signal, cache: "no-store",
        });
        if (!controller.signal.aborted) { setCushions(value); setError(""); }
      } catch (cause) {
        if (controller.signal.aborted) return;
        failedAccess = cause instanceof JourneyApiError && [401, 403, 404, 409].includes(cause.status);
        if (failedAccess) setCushions(null);
        if (cause instanceof JourneyApiError && cause.status === 401) onExpired();
        setError(cause instanceof Error ? cause.message : "Couldn’t check the cushions. Please try again.");
      } finally {
        running = false;
        if (action && !controller.signal.aborted) setBusy(false);
        const next = queued;
        queued = undefined;
        if (next && !failedAccess && !controller.signal.aborted) void update(next);
      }
    };
    request.current = update;
    void update();
    const poll = () => { if (!document.hidden) void update(); };
    const interval = window.setInterval(poll, 2500);
    document.addEventListener("visibilitychange", poll);
    return () => {
      request.current = null;
      controller.abort();
      window.clearInterval(interval);
      document.removeEventListener("visibilitychange", poll);
    };
  }, [endpoint, ownerId, onExpired]);
  const together = !!(cushions?.yours && cushions.partner);
  useLayoutEffect(() => {
    if (!cushions) { previousTogether.current = null; setWalking(false); return; }
    if (together && previousTogether.current === false && !window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      setWalking(true);
    } else if (!together) {
      setWalking(false);
    }
    previousTogether.current = together;
  }, [cushions, together]);
  return <section className={`${styles.panel} ${styles.cushionPanel}`} aria-labelledby="little-pal-cushions-title">
    <h2 id="little-pal-cushions-title">Sit with me</h2>
    <p>Place your cushion when you want quiet company. Your partner can place theirs when they’re ready.</p>
    <div className={styles.cushionScene} aria-hidden="true">
      <img src="/little-pal/empty.jpg" alt="" />
      {cushions?.yours ? <span className={styles.cushionYours}><CushionMonogram name={cushionNames[0]} /></span> : null}
      {cushions?.partner ? <span className={styles.cushionPartner}><CushionMonogram name={cushionNames[1]} /></span> : null}
      <span className={styles.cushionFoxPath} data-pose={walking && together ? "walking" : together ? "asleep" : "awake"}
        onAnimationEnd={event => { if (event.target === event.currentTarget) setWalking(false); }}>
        <span className={styles.cushionFoxPose} />
      </span>
    </div>
    <p role="status">{together ? walking ? `${name} is coming over to sit with you both.` : `${name} has settled in with you both.` : cushions?.yours ? "Your cushion is here. You can stay or leave quietly." : cushions?.partner ? "Your partner’s cushion is here." : cushions ? "Place a cushion to begin." : error ? "" : "Opening the den…"}</p>
    {error ? <p role="alert">{error}</p> : null}
    <div className={styles.cushionButtons}>
      {cushions?.yours ? <button type="button" disabled={busy} onClick={() => request.current?.("leave")}>Leave quietly</button>
        : <button type="button" className={styles.primary} disabled={busy || !cushions || !!error} onClick={() => request.current?.("place")}>Place your cushion</button>}
    </div>
    <small>Cushions clear after five minutes. Placing the first cushion sends your partner an in-app alert.</small>
  </section>;
}
