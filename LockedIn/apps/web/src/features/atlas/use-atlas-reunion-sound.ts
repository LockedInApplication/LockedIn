"use client";

import { useEffect, useRef, useState } from "react";
import type { Pause } from "./atlas-pause.client";
import { playCeramicTaps, playReunionOnce, shouldPlayReunion } from "./atlas-pause-feedback";

export function useAtlasReunionSound(ownerId: string, pause: Pause | null) {
  const preference = "lockedin:atlas-pause-sound:" + ownerId;
  const [enabled, setEnabled] = useState(false);
  const context = useRef<AudioContext | null>(null);
  const previous = useRef<Pause | null>(null);
  const visibleSince = useRef(Number.POSITIVE_INFINITY);
  const local = useRef(false);
  const currentEnabled = useRef(false);
  const scope = useRef("");
  const alive = useRef(false);

  const unlock = () => {
    try {
      const ctx = context.current ??= new AudioContext();
      void ctx.resume().catch(() => {});
    } catch { /* Silent fallback. */ }
  };

  useEffect(() => {
    scope.current = ownerId;
    alive.current = true;
    previous.current = null;
    const readPreference = () => {
      try { currentEnabled.current = window.localStorage.getItem(preference) === "on"; }
      catch { currentEnabled.current = false; }
      setEnabled(currentEnabled.current);
    };
    const visibility = () => { visibleSince.current = document.hidden ? Number.POSITIVE_INFINITY : Date.now(); };
    const storageChange = (event: StorageEvent) => { if (event.key === preference || event.key === null) readPreference(); };
    readPreference();
    visibility();
    window.addEventListener("storage", storageChange);
    document.addEventListener("visibilitychange", visibility);
    return () => {
      alive.current = false;
      window.removeEventListener("storage", storageChange);
      document.removeEventListener("visibilitychange", visibility);
      const ctx = context.current;
      context.current = null;
      if (ctx) void ctx.close().catch(() => {});
    };
  }, [ownerId, preference]);

  useEffect(() => {
    const prior = previous.current;
    previous.current = pause;
    const clicked = local.current;
    if (pause?.status === "completed") local.current = false;
    if (!pause || !shouldPlayReunion(prior, pause, {
      optedIn: currentEnabled.current, visible: !document.hidden, visibleSince: visibleSince.current,
    })) return;
    const ctx = context.current;
    if (!ctx || ctx.state !== "running") return;
    try {
      const locks = navigator.locks;
      void playReunionOnce(ownerId, pause.id, {
        memory: window.localStorage, local: clicked,
        withLock: locks ? (key, fn) => locks.request(key, fn) : undefined,
      }, () => {
        if (alive.current && scope.current === ownerId && currentEnabled.current && !document.hidden &&
          prior && shouldPlayReunion(prior, pause, { optedIn: true, visible: true, visibleSince: visibleSince.current })) {
          playCeramicTaps(ctx);
        }
      });
    } catch { /* Private browsing may disable storage. */ }
  }, [pause, ownerId]);

  return {
    enabled,
    toggle: (value: boolean) => {
      currentEnabled.current = value;
      setEnabled(value);
      try { window.localStorage.setItem(preference, value ? "on" : "off"); } catch { /* Session only. */ }
      if (value) unlock();
    },
    markReadyGesture: (completes: boolean) => {
      local.current = completes;
      if (currentEnabled.current) unlock();
    },
  };
}
