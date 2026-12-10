"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { JourneyApiError, journeyRequest } from "@/features/journey/journey.client";
import { newerDenSnapshot, type DenCommand, type DenSnapshot, type KeyedDenSnapshot } from "./den-workshop-state";

export function useDenWorkshop(endpoint: string, ownerId: string, onExpired: () => void) {
  const key = JSON.stringify([ownerId, endpoint]);
  const [saved, setSaved] = useState<KeyedDenSnapshot | null>(null);
  const [issue, setIssue] = useState<{ key: string; message: string } | null>(null);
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
      setIssue({ key, message: "The workshop isn’t available in this space right now." });
      if (error.status === 401) onExpired();
    } else {
      setIssue({ key, message: "Couldn’t confirm the latest room. Refresh before saving another change." });
    }
  }, [key, onExpired]);

  const refresh = useCallback(async () => {
    if (write.current) return false;
    read.current?.abort();
    const request = new AbortController();
    read.current = request;
    try {
      const snapshot = await journeyRequest<DenSnapshot>(path, { headers: { "X-Together-Owner": ownerId }, signal: request.signal, cache: "no-store" });
      if (request.signal.aborted) return false;
      install(snapshot);
      setIssue(null);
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
    if (write.current || issue?.key === key) return null;
    read.current?.abort();
    const request = new AbortController();
    write.current = request;
    setBusy(true);
    try {
      const snapshot = await journeyRequest<DenSnapshot>(path, { method: "POST", headers: { "X-Together-Owner": ownerId },
        body: JSON.stringify(command), signal: request.signal });
      if (request.signal.aborted) return null;
      install(snapshot);
      setIssue(null);
      return snapshot;
    } catch (error) {
      if (request.signal.aborted) return null;
      const conflict = error instanceof JourneyApiError && error.code === "DEN_CHANGED";
      if (conflict) {
        write.current = null;
        const refreshed = await refresh();
        if (refreshed && !request.signal.aborted) setIssue({ key, message: "Your partner changed the den. Review the fresh room, then refresh to continue." });
      } else if (error instanceof JourneyApiError && error.status === 400) {
        setIssue({ key, message: "That change couldn’t be saved. Refresh and try adjusting your preview." });
      } else handle(error);
      return null;
    } finally {
      if (write.current === request) write.current = null;
      if (!request.signal.aborted) setBusy(false);
    }
  }
  return { room: saved?.key === key ? saved.snapshot : null, issue: issue?.key === key ? issue.message : null, busy, refresh, save };
}
