"use client";

import { useEffect, useRef, useState } from "react";
import { ChatSession } from "@/features/messaging/chat-state";
import { togetherChatHref } from "@/features/messaging/chat-starter";
import { workspaceHref } from "@/features/journey/journey.navigation";
import styles from "@/app/journey/journey.module.scss";
import type { AtlasWord } from "./atlas.types";

const actions = [
  { key: "support", label: "Support", title: "Sit with me", detail: "Ask for quiet company in Little Pal.", color: "coral" },
  { key: "space", label: "Space", title: "Pause and come back", detail: "Take a breath and suggest a time to reconnect.", color: "sage" },
  { key: "quality-time", label: "Quality time", title: "Do our thing", detail: "Invite your partner to a little ritual you both enjoy.", color: "gold" },
] as const;
type Action = typeof actions[number];

export function atlasActionMessage(key: Action["key"], time: string, ritual: string, note: string) {
  const first = key === "support" ? "Want to sit together? Open Together → Our Little Pal → Sit with me."
    : key === "space" ? (time.trim() ? `Can we pause and check back in? My suggestion: ${time.trim()}` : "")
    : (ritual.trim() ? `Want to do our thing together? ${ritual.trim()}` : "");
  return first ? [first, note.trim()].filter(Boolean).join("\n\n") : "";
}

export default function AtlasActions({ words, ownerId, conversationId, onNavigate }: {
  words: AtlasWord[]; ownerId: string; conversationId: string | null; onNavigate: (href: string) => void;
}) {
  const [selected, select] = useState<Action | null>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => { if (selected) heading.current?.focus(); }, [selected]);
  const available = actions.flatMap(action => {
    const word = words.find(word => word.key === action.key);
    const agreement = word?.chapter?.status === "SHARED" && word.chapter.sharedDefinition
      || word?.previousDefinitions?.find(entry => entry.definition)?.definition;
    return agreement ? [{ action, agreement }] : [];
  });
  if (!available.length) return null;
  const active = available.find(({ action }) => action.key === selected?.key);
  return <section className={styles.atlasFieldNote} aria-labelledby="atlas-actions-title">
    <span className={styles.atlasStageLabel}>Put it into practice</span>
    <h2 id="atlas-actions-title" ref={heading} tabIndex={-1}>{active ? active.action.title : "What helps right now?"}</h2>
    {active ? <>
      <blockquote>{active.agreement}</blockquote>
      <ActionComposer key={active.action.key} action={active.action} ownerId={ownerId} conversationId={conversationId} onNavigate={onNavigate} />
      <div className={styles.atlasFieldActions}><button type="button" onClick={() => { select(null); heading.current?.focus(); }}>Back to actions</button></div>
    </> : <>
      <p>Choose an activity for a landmark you’ve already agreed on.</p>
      <div className={styles.atlasActionCards}>{available.map(({ action }) => <button key={action.key} type="button"
        className={`${styles.atlasActionCard} ${styles[`atlasStage_${action.color}`]}`} onClick={() => select(action)}>
        <span className={styles.atlasStageLabel}>{action.label}</span>
        <strong>{action.title}</strong><span>{action.detail}</span>
      </button>)}</div>
      <p>Nothing is sent until you choose to invite your partner.</p>
    </>}
  </section>;
}

function ActionComposer({ action, ownerId, conversationId, onNavigate }: {
  action: Action; ownerId: string; conversationId: string | null; onNavigate: (href: string) => void;
}) {
  const [time, setTime] = useState("");
  const [ritual, setRitual] = useState("");
  const [note, setNote] = useState("");
  const [status, setStatus] = useState<"idle" | "sending" | "sent" | "error">("idle");
  const session = useRef<ChatSession | null>(null);
  const sending = useRef(false);
  useEffect(() => {
    const current = conversationId ? new ChatSession(ownerId, conversationId) : null;
    session.current = current;
    return () => current?.close();
  }, [ownerId, conversationId]);
  const message = atlasActionMessage(action.key, time, ritual, note);
  const locked = status === "sending" || status === "sent";
  return <>
    {action.key === "support" ? <div className={styles.atlasFieldActions}>
      <button type="button" onClick={() => onNavigate(`${workspaceHref("little-pal")}&sit=1`)}>Open Little Pal</button>
    </div> : null}
    {!conversationId ? <p>Invitations are available when your Together chat is open.</p> : <form className={styles.atlasActionForm} onSubmit={async event => {
      event.preventDefault();
      const current = session.current;
      if (!current || sending.current || locked || !message) return;
      sending.current = true;
      setStatus("sending");
      try { await current.send(message); setStatus("sent"); }
      catch { if (!current.controller.signal.aborted) setStatus("error"); }
      finally { sending.current = false; }
    }}>
      <fieldset disabled={locked}>
        {action.key === "space" ? <label>When should we check back in?<input required value={time} maxLength={60} onChange={event => setTime(event.target.value)} placeholder="For example, tonight at 8" /></label> : null}
        {action.key === "quality-time" ? <label>What would you like to do together?<input required value={ritual} maxLength={120} onChange={event => setRitual(event.target.value)} placeholder="For example, tea and our favorite record" /></label> : null}
        <label>Add a note (optional)<textarea value={note} maxLength={300} onChange={event => setNote(event.target.value)} /></label>
      </fieldset>
      {message ? <div><p><strong>Invitation preview</strong></p><blockquote>{message}</blockquote></div> : null}
      <div className={styles.atlasFieldActions}>
        <button type="submit" className={styles.atlasPrimary} disabled={locked || !message}>{status === "sending" ? "Sending…" : "Send invitation in chat"}</button>
        {status === "sent" ? <button type="button" onClick={() => onNavigate(togetherChatHref(conversationId))}>Open Together chat</button> : null}
      </div>
      {status === "sent" ? <p role="status">Invitation sent. Your partner can reply in Together chat.</p> : null}
      {status === "error" ? <p role="alert">Couldn’t confirm the invitation was sent. Try again.</p> : null}
    </form>}
  </>;
}
