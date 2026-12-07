"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { JourneyApiError } from "../journey/journey.client";
import { getAtlasPause, type PauseIntent, type PauseSnapshot } from "./atlas-pause.client";

export type AtlasPauseController = {
  snapshot: PauseSnapshot | null; pending: boolean; error: string;
  submit: (intent: PauseIntent) => Promise<boolean>; refresh: () => void;
};

export function useAtlasPause({ relationshipId, ownerId, enabled, revisionSignal, onExpired }: {
  relationshipId: string | undefined; ownerId: string | undefined; enabled: boolean; revisionSignal: number; onExpired: () => void;
}): AtlasPauseController {
  const key = enabled && relationshipId && ownerId ? JSON.stringify([relationshipId, ownerId]) : null;
  const [state, setState] = useState<{ key: string; snapshot: PauseSnapshot | null; pending: boolean; error: string } | null>(null);
  const runtime = useRef<{ refresh: () => void; submit: AtlasPauseController["submit"] } | null>(null);
  const refresh = useCallback(() => runtime.current?.refresh(), []);
  const submit = useCallback((intent: PauseIntent) => runtime.current?.submit(intent) ?? Promise.resolve(false), []);

  useEffect(() => {
    if (!key || !relationshipId || !ownerId) return;
    const controller = new AbortController();
    let snapshot: PauseSnapshot | null = null;
    let reading = false, saving = false, generation = 0, failedAccess = false;
    const emit = (error = "") => {
      if (!controller.signal.aborted) setState({ key, snapshot, pending: saving, error });
    };
    const denied = (cause: unknown) => {
      if (!(cause instanceof JourneyApiError) || (cause.status !== 401 && cause.status !== 404 && cause.status !== 403)) return;
      failedAccess = true;
      snapshot = null;
      if (cause.status === 401) onExpired();
    };
    const refetch = async () => {
      if (reading || saving || failedAccess || controller.signal.aborted) return;
      reading = true;
      const version = generation;
      try {
        const next = await getAtlasPause(relationshipId, ownerId, controller.signal);
        if (version === generation && !controller.signal.aborted) { snapshot = next; emit(); }
      } catch (cause) {
        if (version === generation && !controller.signal.aborted) {
          denied(cause);
          if (!snapshot) emit("Couldn’t load the shared pause.");
        }
      } finally { reading = false; }
    };
    runtime.current = { refresh: () => void refetch(), submit: async intent => {
      if (!snapshot?.eligible || saving || failedAccess || controller.signal.aborted) return false;
      saving = true;
      generation++;
      emit();
      let error = "", conflict = false;
      try {
        const next = await getAtlasPause(relationshipId, ownerId, controller.signal, { ...intent, revision: snapshot.revision });
        if (controller.signal.aborted) return false;
        snapshot = next;
        return true;
      } catch (cause) {
        if (!controller.signal.aborted) {
          denied(cause);
          conflict = cause instanceof JourneyApiError && cause.status === 409;
          error = cause instanceof Error ? cause.message : "Couldn’t update the pause. Try again.";
        }
        return false;
      } finally {
        saving = false;
        emit(error);
        if (conflict && !controller.signal.aborted) {
          try {
            const version = generation;
            const latest = await getAtlasPause(relationshipId, ownerId, controller.signal);
            if (version === generation && !controller.signal.aborted) { snapshot = latest; emit(error); }
          } catch { /* Foreground polling can retry. */ }
        }
      }
    } };
    void refetch();
    const poll = () => { if (!document.hidden) void refetch(); };
    const interval = window.setInterval(poll, 8000);
    document.addEventListener("visibilitychange", poll);
    return () => {
      controller.abort();
      window.clearInterval(interval);
      document.removeEventListener("visibilitychange", poll);
      runtime.current = null;
    };
  }, [key, relationshipId, ownerId, onExpired]);
  useEffect(() => refresh(), [refresh, revisionSignal]);

  return { snapshot: key && state?.key === key ? state.snapshot : null,
    pending: !!key && state?.key === key && state.pending,
    error: key && state?.key === key ? state.error : "", submit, refresh };
}
