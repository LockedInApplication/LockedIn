import { useEffect, useEffectEvent, useRef, useState } from "react";
import { messagingRequest } from "./messaging.client";
import { dateJar } from "../roadmap/date-jar.client";
import styles from "./roulette.module.scss";

const fields = {
  budget: ["Free", "$20", "$40", "$60"],
  energy: ["Relaxed", "Active", "Either"],
  setting: ["Indoors", "Outdoors", "Either"],
  time: ["Morning", "Afternoon", "Evening", "Anytime"],
  mood: ["Romantic", "Playful", "Adventurous"],
};
type Preferences = Record<keyof typeof fields, string>;
type Idea = { title: string; description: string; time: string; setting: string };
type View = { relationshipId?: string; phase: "choose" | "waiting" | "conflict" | "vote" | "voted" | "winner";
  round: number; ideas?: Idea[]; preferences?: Preferences; winner?: Idea };

function Card({ idea }: { idea: Idea }) {
  return <>
    <small>{idea.time} · {idea.setting}</small>
    <h4>{idea.title}</h4>
    <p>{idea.description}</p>
  </>;
}

export default function DateRoulette({ userId, conversationId }: { userId: string; conversationId: string }) {
  const [jarStatus, setJarStatus] = useState<"pending" | "saved" | "error" | null>(null);
  const slip = useRef<string | null>(null);
  async function saveWinner(relationshipId: string, winner: Idea) {
    setJarStatus("pending");
    slip.current ??= crypto.randomUUID();
    try {
      await dateJar(relationshipId, userId, { action: "add", jar: "ours", id: slip.current, title: winner.title,
        note: winner.time + " · " + winner.setting + " — " + winner.description });
      setJarStatus("saved");
    } catch { setJarStatus("error"); }
  }
  const [view, setView] = useState<View>();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const panel = useRef<HTMLDetailsElement>(null);
  const request = useRef<AbortController | null>(null);
  useEffect(() => () => request.current?.abort(), []);

  async function load(change?: { action: "choose"; preferences: Preferences } | { action: "vote"; vote: number } | { action: "reset" }) {
    if (request.current) return;
    const controller = new AbortController();
    request.current = controller;
    setBusy(true);
    setError(false);
    setConfirm(false);
    try {
      const next = await messagingRequest<View>(userId, `/api/messaging/conversations/${conversationId}/date-plans/roulette`, {
        signal: controller.signal, ...(change ? { method: "POST", body: JSON.stringify({ ...change, round: view?.round }) } : {}),
      });
      if (!controller.signal.aborted) {
        if (next.round !== view?.round) {
          slip.current = null;
          setJarStatus(null);
        }
        setView(next);
        if (change) panel.current?.scrollIntoView({ block: "start" });
      }
    } catch {
      if (!controller.signal.aborted) setError(true);
    } finally {
      request.current = null;
      if (!controller.signal.aborted) setBusy(false);
    }
  }
  const phase = view?.phase;
  const refreshWaiting = useEffectEvent(() => {
    if (panel.current?.open && panel.current.getClientRects().length && document.visibilityState === "visible"
      && !error && !confirm && !busy) void load();
  });
  useEffect(() => {
    if (phase !== "waiting" && phase !== "voted") return;
    const timer = window.setInterval(() => refreshWaiting(), 8000);
    return () => window.clearInterval(timer);
  }, [phase]);

  return <details className={styles.game} ref={panel} onToggle={event => {
    if (event.currentTarget.open) void load();
  }}>
    <summary>
      <svg aria-hidden="true" viewBox="0 0 64 64" width="54" height="54">
        <circle cx="32" cy="34" r="27" fill="#fff4dd" stroke="#673855" strokeWidth="3"/>
        <path d="M32 34V9A25 25 0 0 1 54 47ZM32 34 10 47A25 25 0 0 1 32 9Z" fill="#ee9674"/>
        <path d="M32 34 54 47A25 25 0 0 1 10 47Z" fill="#89bbaa"/>
        <path d="M32 44C8 28 30 21 32 30 36 21 55 28 32 44M24 2H40L32 18Z" fill="#673855"/>
      </svg>
      <span><strong>Date Roulette</strong>Three ideas, two votes, one date.</span>
    </summary>
    <div className={styles.body} aria-busy={busy}>
      {error && <p role="alert">Couldn’t confirm the latest round. Refresh before trying again.</p>}
      {busy && !view && <p role="status">Checking your round…</p>}
      {phase === "conflict" && <p role="status">Your times or settings don’t overlap. Try “Either” or “Anytime” together.</p>}
      {(phase === "choose" || phase === "conflict") && <form key={String(view?.round) + phase} onSubmit={event => {
        event.preventDefault();
        const values = Object.fromEntries(new FormData(event.currentTarget)) as Preferences;
        void load({ action: "choose", preferences: values });
      }}>
        <p>Pick privately. Your date sees the ideas, which may hint at your choices. The lower budget wins and relaxed takes priority.</p>
        {(Object.keys(fields) as (keyof Preferences)[]).map(key =>
          <fieldset key={key} disabled={busy || error}>
            <legend>{key === "budget" ? "Budget for two" : key[0].toUpperCase() + key.slice(1)}</legend>
            {fields[key].map(option => <label key={option}>
              <input type="radio" name={key} value={option} required defaultChecked={view?.preferences?.[key] === option}/>
              <span>{option}</span>
            </label>)}
          </fieldset>)}
        <button className={styles.primary} disabled={busy || error}>Save my picks</button>
      </form>}
      {phase === "waiting" && <p role="status">Picks saved. Ask your date to open Date Roulette here, then wait here for your ideas.</p>}
      {phase === "vote" && <p>Pick one privately. If you disagree, we’ll randomly draw one of the two picks.</p>}
      {phase === "voted" && <p role="status">Vote saved. The winner will appear here after both votes.</p>}
      {view?.ideas?.map((idea, vote) => <article key={idea.title}>
        <Card idea={idea}/>
        {phase === "vote" && <button type="button" disabled={busy || error} onClick={() => load({ action: "vote", vote })}>
          Vote for {idea.title}</button>}
      </article>)}
      {view?.winner && <article className={styles.winner}>
        <strong>✦ Your winning date</strong>
        <Card idea={view.winner}/>
        {view.relationshipId && <>
          <button type="button" disabled={busy || jarStatus === "pending" || jarStatus === "saved"}
            onClick={() => saveWinner(view.relationshipId!, view.winner!)}>
            {jarStatus === "saved" ? "Saved to Our Jar" : "Save to Date Jar"}
          </button>
          {jarStatus === "error" && <p role="alert">Couldn’t save this idea. Check your jar in Together → Plans.</p>}
        </>}
        <p>Agree on a public place and check costs and hours before sending an invite.</p>
        <button type="button" className={styles.primary} onClick={() => {
          if (panel.current) {
            panel.current.open = false;
            panel.current.querySelector("summary")?.focus();
            panel.current.scrollIntoView({ block: "start" });
          }
        }}>Continue to places ↓</button>
      </article>}
      <div className={styles.actions}>
        <button type="button" disabled={busy} onClick={() => load()}>Refresh round</button>
        {view && phase !== "choose" && !confirm && <button type="button" disabled={busy || error} onClick={() => setConfirm(true)}>Start over</button>}
        {confirm && <>
          <p>Clear this round for both of you, including any result?</p>
          <button type="button" onClick={() => load({ action: "reset" })}>Clear round</button>
          <button type="button" onClick={() => setConfirm(false)}>Keep round</button>
        </>}
      </div>
    </div>
  </details>;
}
