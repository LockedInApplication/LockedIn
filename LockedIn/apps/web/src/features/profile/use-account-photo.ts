"use client";

import { createContext, useContext, useEffect, useRef, useState } from "react";
import { prepareAccountPhoto, requestAccountPhoto } from "./account-photo.client";

export const AccountPhotoContext = createContext<ReturnType<typeof useAccountPhoto> | null>(null);
export const useMemberAccountPhoto = () => useContext(AccountPhotoContext);

export function useAccountPhoto(userId: string) {
  const [photo, setPhoto] = useState<{ owner: string; blob: Blob | null }>();
  const [preview, setPreview] = useState<{ blob: Blob; url: string }>();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const lifetime = useRef<AbortController | null>(null);
  const writing = useRef(false);
  const blob = photo?.owner === userId ? photo.blob : null;

  useEffect(() => {
    const controller = new AbortController();
    lifetime.current = controller;
    writing.current = false;
    setBusy(false);
    setError("");
    void requestAccountPhoto(userId, "GET", undefined, controller.signal).then(value => {
      if (!controller.signal.aborted) setPhoto({ owner: userId, blob: value });
    }).catch(cause => {
      if (!controller.signal.aborted) setError(cause instanceof Error ? cause.message : "Could not load your account photo.");
    });
    return () => controller.abort();
  }, [userId, attempt]);

  useEffect(() => {
    if (!blob) return;
    const url = URL.createObjectURL(blob);
    setPreview({ blob, url });
    return () => URL.revokeObjectURL(url);
  }, [blob]);

  async function update(file?: File) {
    const signal = lifetime.current?.signal;
    if (!signal || signal.aborted || writing.current || photo?.owner !== userId) return false;
    writing.current = true;
    setBusy(true);
    setError("");
    try {
      const jpeg = file ? await prepareAccountPhoto(file) : undefined;
      if (signal.aborted) return false;
      const value = await requestAccountPhoto(userId, file ? "PUT" : "DELETE", jpeg, signal);
      if (signal.aborted) return false;
      setPhoto({ owner: userId, blob: value });
      return true;
    } catch (cause) {
      if (!signal.aborted) setError(cause instanceof Error ? cause.message : "Could not update your account photo.");
      return false;
    } finally {
      if (!signal.aborted) { writing.current = false; setBusy(false); }
    }
  }

  return { url: blob && preview?.blob === blob ? preview.url : undefined, hasPhoto: !!blob,
    ready: photo?.owner === userId, busy, error, update, retry: () => setAttempt(value => value + 1) };
}
