"use client";

import { useEffect, useRef, useState } from "react";
import { messagingRequest } from "./messaging.client";
import { signalUnreadChats } from "../notifications/message-alerts.client";

export default function ChatMuteControl(props: { ownerId: string; conversationId: string }) {
  return <MuteSetting key={JSON.stringify([props.ownerId, props.conversationId])} {...props} />;
}

function MuteSetting({ ownerId, conversationId }: { ownerId: string; conversationId: string }) {
  const [muted, setMuted] = useState<boolean | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(false);
  const [retry, setRetry] = useState(0);
  const request = useRef<AbortController | null>(null);
  const writing = useRef(false);
  const path = `/api/messaging/conversations/${encodeURIComponent(conversationId)}/mute`;

  useEffect(() => {
    const controller = new AbortController();
    request.current = controller;
    void messagingRequest<{ muted: boolean }>(ownerId, path, { signal: controller.signal })
      .then(value => { if (!controller.signal.aborted) { setMuted(value.muted); setError(false); } })
      .catch(() => { if (!controller.signal.aborted) setError(true); });
    return () => { controller.abort(); request.current = null; writing.current = false; };
  }, [ownerId, path, retry]);

  async function toggle() {
    const controller = request.current;
    if (muted === null || !controller || writing.current) return;
    writing.current = true;
    setBusy(true);
    setError(false);
    try {
      const value = await messagingRequest<{ muted: boolean }>(ownerId, path, {
        method: "PUT", signal: controller.signal, body: JSON.stringify({ muted: !muted }),
      });
      if (!controller.signal.aborted) {
        setMuted(value.muted);
        signalUnreadChats(ownerId);
      }
    } catch {
      if (!controller.signal.aborted) { setError(true); setMuted(null); }
    } finally {
      if (!controller.signal.aborted) { writing.current = false; setBusy(false); }
    }
  }

  return <div>
    <button type="button" disabled={busy || muted === null} onClick={() => void toggle()}>
      {muted ? "Unmute this chat" : "Mute this chat"}
    </button>
    {muted === true ? <p role="status">This chat is muted for you.</p> : null}
    {error ? <>
      <p role="alert">Couldn’t confirm your chat setting.</p>
      <button type="button" onClick={() => { setError(false); setRetry(n => n + 1); }}>Reload chat setting</button>
    </> : null}
  </div>;
}
