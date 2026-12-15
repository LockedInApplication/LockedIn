"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import type { QuietTogetherView } from "../journey.types";
import styles from "./manage-together.module.scss";

const suggestedGoodbye = "I’ve decided to leave our Together space. I wish you well.";
const labels = {
  hideTogetherDays: "Hide Days Together",
  hideLittlePal: "Hide Little Pal from home",
  hideMemoryThrowbacks: "Hide memory throwbacks",
} satisfies Record<keyof QuietTogetherView, string>;

function ChoiceHeading({ children }: { children: string }) {
  const heading = useRef<HTMLHeadingElement>(null);
  useEffect(() => { heading.current?.focus({ preventScroll: true }); }, []);
  return <h1 ref={heading} tabIndex={-1}>{children}</h1>;
}

export function QuietViewForm({ value, busy, onSave, onBack }: {
  value: QuietTogetherView; busy: boolean; onSave: (value: QuietTogetherView) => void; onBack: () => void;
}) {
  const [draft, setDraft] = useState(value);
  return <form className={styles.choice} onSubmit={event => { event.preventDefault(); if (!busy) onSave(draft); }}>
    <ChoiceHeading>A quieter Together</ChoiceHeading>
    <p>Only your view changes. Your partner won’t be notified.</p>
    <fieldset className={styles.quietChoices} aria-label="What to hide">
      {(Object.keys(labels) as (keyof QuietTogetherView)[]).map(key =>
        <label key={key}><span>{labels[key]}</span>
          <input type="checkbox" role="switch" checked={draft[key]} disabled={busy}
            onChange={event => setDraft({ ...draft, [key]: event.target.checked })} />
        </label>)}
    </fieldset>
    <p>Messages still come through.</p>
    <button className={styles.saveChoice} disabled={busy}>Save my view</button>
    <button type="button" className={styles.goBack} disabled={busy} onClick={onBack}>Go back</button>
  </form>;
}

export function LeaveTogetherForm({ busy, onLeave, onBack }: {
  busy: boolean; onLeave: (goodbye?: string) => void; onBack: () => void;
}) {
  const [note, setNote] = useState("");
  return <form className={styles.choice} onSubmit={event => {
    event.preventDefault();
    if (!busy && note.trim()) onLeave(note.trim());
  }}>
    <ChoiceHeading>Leave Together?</ChoiceHeading>
    <p>You’ll both lose access to your shared space, plans, memories, and linked chat.</p>
    <p><strong>Your account and other chats stay open.</strong> Your Discovery visibility won’t change.</p>
    <div className={styles.noteBox}>
      <label htmlFor="together-goodbye">Optional goodbye</label>
      <textarea id="together-goodbye" rows={3} maxLength={500} value={note} disabled={busy}
        onChange={event => setNote(event.target.value)} />
      <button type="button" className={styles.goBack} disabled={busy} onClick={() => setNote(suggestedGoodbye)}>Use a ready-made goodbye</button>
    </div>
    <button type="button" className={styles.leaveChoice} disabled={busy} onClick={() => onLeave()}>Leave without a message</button>
    <button type="submit" className={styles.leaveChoice} disabled={busy || !note.trim()}>Send goodbye and leave</button>
    <button type="button" className={styles.goBack} disabled={busy} onClick={onBack}>Go back</button>
  </form>;
}

export function TogetherEnded({ goodbye }: { goodbye: string | null }) {
  return <section className={styles.choice}>
    <h1>Your Together space has ended.</h1>
    <p>Your Discovery visibility hasn’t changed.</p>
    {goodbye ? <details className={styles.noteBox}>
      <summary><strong>A goodbye note</strong><span>Read note</span></summary>
      <p className={styles.goodbyeText}>{goodbye}</p>
    </details> : null}
    <Link className={styles.goBack} href="/connections">Go to Inbox</Link>
  </section>;
}
