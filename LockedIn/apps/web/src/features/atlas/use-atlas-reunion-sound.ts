"use client";

import { useEffect, useRef, useState } from "react";
import type { Pause } from "./atlas-pause.client";
import { playCeramicTaps, playReunionOnce, shouldPlayReunion } from "./atlas-pause-feedback";

export function useAtlasReunionSound(ownerId: string, pause: Pause | null, localCompletionId?: string | null) {
  const preference = "lockedin:atlas-pause-sound:" + ownerId;
  const [enabled, setEnabled] = useState(false);
  const context = useRef<AudioContext | null>(null);
  const previous = useRef<{ pause: Pause; observedAt: number } | null>(null);
  const visibilityEpoch = useRef(0);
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
    const resetObservation = () => { visibilityEpoch.current++; previous.current = null; };
    const storageChange = (event: StorageEvent) => { if (event.key === preference || event.key === null) readPreference(); };
    readPreference();
    window.addEventListener("storage", storageChange);
    window.addEventListener("offline", resetObservation);
    window.addEventListener("pageshow", resetObservation);
    document.addEventListener("visibilitychange", resetObservation);
    return () => {
      alive.current = false;
      window.removeEventListener("storage", storageChange);
      window.removeEventListener("offline", resetObservation);
      window.removeEventListener("pageshow", resetObservation);
      document.removeEventListener("visibilitychange", resetObservation);
      const ctx = context.current;
      context.current = null;
      if (ctx) void ctx.close().catch(() => {});
    };
  }, [ownerId, preference]);

  useEffect(() => {
    const prior = previous.current;
    const observedAt = Date.now(), epoch = visibilityEpoch.current;
    previous.current = pause && !document.hidden ? { pause, observedAt } : null;
    if (!pause || !prior || !shouldPlayReunion(prior.pause, pause, {
      optedIn: currentEnabled.current, visible: !document.hidden, observationGapMs: observedAt - prior.observedAt,
    })) return;
    const ctx = context.current;
    if (!ctx || ctx.state !== "running") return;
    try {
      const locks = navigator.locks;
      void playReunionOnce(ownerId, pause.id, {
        memory: window.localStorage, localCompletionId,
        withLock: locks ? (key, fn) => locks.request(key, fn) : undefined,
      }, () => {
        if (alive.current && scope.current === ownerId && currentEnabled.current && !document.hidden &&
          visibilityEpoch.current === epoch) {
          playCeramicTaps(ctx);
        }
      });
    } catch { /* Private browsing may disable storage. */ }
  }, [pause, ownerId, localCompletionId]);

  return {
    enabled,
    toggle: (value: boolean) => {
      currentEnabled.current = value;
      setEnabled(value);
      try { window.localStorage.setItem(preference, value ? "on" : "off"); } catch { /* Session only. */ }
      if (value) unlock();
    },
    markReadyGesture: () => {
      if (currentEnabled.current) unlock();
    },
  };
}
