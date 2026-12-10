"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { JourneyApiError, journeyRequest } from "@/features/journey/journey.client";
import { newerDenSnapshot, recoverDenConflict, type DenCommand, type DenFeedback, type DenSnapshot, type KeyedDenSnapshot } from "./den-workshop-state";

export function useDenWorkshop(endpoint: string, ownerId: string, onExpired: () => void) {
  const key = JSON.stringify([ownerId, endpoint]);
  const [saved, setSaved] = useState<KeyedDenSnapshot | null>(null);
  const [feedback, setFeedback] = useState<(DenFeedback & { key: string }) | null>(null);
  const visible = feedback?.key === key ? feedback : null;
  const issue = visible?.kind === "issue" ? visible.message : null;
  const [busy, setBusy] = useState(false);
  const read = useRef<AbortController | null>(null);
  const write = useRef<AbortController | null>(null);
  const path = endpoint + "/den-workshop";
  const install = useCallback((snapshot: DenSnapshot) => {
    setSaved(current => newerDenSnapshot(current, key, { key, snapshot }));
  }, [key]);
  const handle = useCallback((error: unknown) => {
    if (error instanceof JourneyApiError && [401, 403, 404, 409].includes(error.status) && error.code !== "DEN_CHANGED") {
      setSaved(null);
      setFeedback({ key, kind: "issue", message: "The workshop isn’t available in this space right now." });
      if (error.status === 401) onExpired();
    } else {
      setFeedback({ key, kind: "issue", message: "Couldn’t confirm the latest room. Refresh before saving another change." });
    }
  }, [key, onExpired]);

  const refresh = useCallback(async (recoveringWrite?: AbortController) => {
    if (write.current && write.current !== recoveringWrite) return false;
    read.current?.abort();
    const request = new AbortController();
    read.current = request;
    try {
      const snapshot = await journeyRequest<DenSnapshot>(path, { headers: { "X-Together-Owner": ownerId }, signal: request.signal, cache: "no-store" });
      if (request.signal.aborted) return false;
      install(snapshot);
      setFeedback(current => current?.kind === "notice" ? current : null);
      return true;
    } catch (error) {
      if (!request.signal.aborted) handle(error);
      return false;
    } finally {
      if (read.current === request) read.current = null;
    }
  }, [handle, install, ownerId, path]);

  useEffect(() => {
    void refresh();
    const whenVisible = () => { if (!document.hidden && !read.current) void refresh(); };
    const timer = window.setInterval(whenVisible, 12_000);
    document.addEventListener("visibilitychange", whenVisible);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", whenVisible);
      read.current?.abort();
      write.current?.abort();
      read.current = write.current = null;
    };
  }, [refresh]);

  async function save(command: DenCommand): Promise<DenSnapshot | null> {
    if (write.current || issue) return null;
    read.current?.abort();
    const request = new AbortController();
    write.current = request;
    setFeedback(null);
    setBusy(true);
    try {
      const snapshot = await journeyRequest<DenSnapshot>(path, { method: "POST", headers: { "X-Together-Owner": ownerId },
        body: JSON.stringify(command), signal: request.signal });
      if (request.signal.aborted) return null;
      install(snapshot);
      return snapshot;
    } catch (error) {
      if (request.signal.aborted) return null;
      const conflict = error instanceof JourneyApiError && error.code === "DEN_CHANGED";
      if (conflict) {
        await recoverDenConflict(() => refresh(request), request.signal, next => setFeedback({ ...next, key }));
      } else if (error instanceof JourneyApiError && error.status === 400) {
        setFeedback({ key, kind: "issue", message: "That change couldn’t be saved. Refresh and try adjusting your preview." });
      } else handle(error);
      return null;
    } finally {
      if (write.current === request) write.current = null;
      if (!request.signal.aborted) setBusy(false);
    }
  }
  return { room: saved?.key === key ? saved.snapshot : null, issue,
    notice: visible?.kind === "notice" ? visible.message : null, busy, refresh: () => refresh(), save };
}
