"use client";

import { useEffect, useRef, useState } from "react";
import styles from "@/app/journey/journey.module.scss";
import { ChatSession } from "../messaging/chat-state";
import ChatMuteControl from "../messaging/ChatMuteControl";

const message = "I need some space right now.";

export default function AtlasSpaceActions({ ownerId, conversationId }: { ownerId: string; conversationId: string | null }) {
  const [status, setStatus] = useState<"idle" | "preview" | "sending" | "sent" | "error">("idle");
  const session = useRef<ChatSession | null>(null);
  const sending = useRef(false);
  useEffect(() => {
    if (!conversationId) return;
    const current = new ChatSession(ownerId, conversationId);
    session.current = current;
    return () => { current.close(); session.current = null; };
  }, [ownerId, conversationId]);

  async function send() {
    const current = session.current;
    if (!current || sending.current || (status !== "preview" && status !== "error")) return;
    sending.current = true;
    setStatus("sending");
    try {
      await current.send(message);
      if (!current.controller.signal.aborted) setStatus("sent");
    } catch {
      if (!current.controller.signal.aborted) setStatus("error");
    } finally {
      sending.current = false;
    }
  }

  return <section className={styles.atlasFieldNote} aria-labelledby="atlas-space-title">
    <span className={styles.atlasStageLabel}>Space</span>
    <h2 id="atlas-space-title">Take a pause</h2>
    {conversationId ? <>
      <p>Messages still come through. Your partner won’t be notified if you mute this chat.</p>
      <div className={styles.atlasFieldActions}><ChatMuteControl ownerId={ownerId} conversationId={conversationId} /></div>
      {status === "idle" ? <div className={styles.atlasFieldActions}>
        <button type="button" onClick={() => setStatus("preview")}>Tell my partner I need space</button>
      </div> : status === "sent" ? <p role="status">Message sent in Together chat.</p> : <>
        <p>Message preview</p>
        <blockquote>{message}</blockquote>
        <div className={styles.atlasFieldActions}>
          <button type="button" className={styles.atlasPrimary} disabled={status === "sending"} onClick={() => void send()}>
            {status === "sending" ? "Sending…" : "Send in Together chat"}
          </button>
          <button type="button" disabled={status === "sending"} onClick={() => setStatus("idle")}>Cancel</button>
        </div>
        {status === "error" ? <p role="alert">Couldn’t confirm the message was sent. Try again.</p> : null}
      </>}
    </> : <p>There’s no Together chat to mute or send a message to yet.</p>}
  </section>;
}
