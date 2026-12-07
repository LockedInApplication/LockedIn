"use client";

import { useState } from "react";
import type { AtlasPauseController } from "./use-atlas-pause";
import { useAtlasReunionSound } from "./use-atlas-reunion-sound";
import styles from "./atlas-pause.module.scss";

const localTime = (iso: string) => new Intl.DateTimeFormat(undefined, {
  dateStyle: "medium", timeStyle: "short",
}).format(new Date(iso));

function checkInInstant(choice: "15" | "30" | "custom", date: string, now: number) {
  if (choice !== "custom") return new Date(now + Number(choice) * 60_000).toISOString();
  const value = new Date(date);
  if (!Number.isFinite(+value) || +value <= now) return null;
  const pad = (part: number) => String(part).padStart(2, "0");
  const normalized = [value.getFullYear(), pad(value.getMonth() + 1), pad(value.getDate())].join("-") +
    "T" + pad(value.getHours()) + ":" + pad(value.getMinutes());
  return normalized === date ? value.toISOString() : null;
}

export default function AtlasPauseCard({ state, ownerId, chatHref }: {
  state: AtlasPauseController; ownerId: string; chatHref: string | null;
}) {
  const { snapshot, pending, error, submit, refresh } = state;
  const [draft, setDraft] = useState<{ revision: number; completed: boolean } | null>(null);
  const [choice, setChoice] = useState<"15" | "30" | "custom">("15");
  const [custom, setCustom] = useState("");
  const [note, setNote] = useState("");
  const [validation, setValidation] = useState("");
  const pause = snapshot?.pause;
  const sound = useAtlasReunionSound(ownerId, pause ?? null, state.localCompletionId);
  const proposed = pause?.status === "proposed" || pause?.status === "rescheduling";
  const completed = pause?.status === "completed";
  const canCompose = !!snapshot?.eligible && (!proposed || !pause?.proposalIsYours);
  const composing = canCompose && !!draft && (!completed || draft.completed);
  const start = () => {
    if (!snapshot) return;
    setChoice("15"); setCustom(""); setNote(""); setValidation(""); setDraft({ revision: snapshot.revision, completed });
  };
  if (snapshot && !snapshot.eligible) return null;

  return <section className={styles.card} aria-labelledby="atlas-pause-title">
    <header>
      <p className={styles.kicker}>Space · Put it into practice</p>
      <h2 id="atlas-pause-title">Pause and come back</h2>
      <p>Agree on a time to check in. You can each come back when you’re ready.</p>
    </header>
    {error && <div role="alert"><p>{error}</p>{!snapshot && <button type="button" onClick={refresh}>Try again</button>}</div>}
    {!snapshot && !error && <p role="status">Loading your shared pause…</p>}

    {pause && <div className={styles.statusPanel}>
      <div className={styles.markers} aria-hidden="true" data-reunion={completed} data-phase={pause.status}>
        <span data-ready={pause.youReady} /><span data-ready={pause.partnerReady} />
      </div>
      <div aria-live="polite">
        <strong>{completed ? "You’re both ready" : pause.status === "paused" ? "Taking a pause" :
          pause.status === "rescheduling" ? "A new time is proposed" : pause.proposalIsYours ? "Waiting for an answer" : "Your partner asked for a pause"}</strong>
        {pause.agreedCheckInAt && !completed && <p>Agreed check-in: <time dateTime={pause.agreedCheckInAt}>{localTime(pause.agreedCheckInAt)}</time></p>}
        {pause.proposedCheckInAt && <p>Suggested time: <time dateTime={pause.proposedCheckInAt}>{localTime(pause.proposedCheckInAt)}</time></p>}
        {pause.status === "paused" && <p>{pause.youReady ? "You’re ready." : "You’re taking space."} {pause.partnerReady ? "Your partner is ready." : "Your partner hasn’t marked ready."}</p>}
      </div>
      {pause.note && <blockquote>{pause.note}</blockquote>}
    </div>}

    {composing && <form className={styles.composer} onSubmit={async event => {
      event.preventDefault();
      if (!snapshot) return;
      if (snapshot.revision !== draft.revision) {
        setDraft({ revision: snapshot.revision, completed });
        setValidation("The pause changed. Check the latest details before sending.");
        return;
      }
      const checkInAt = checkInInstant(choice, custom, Date.now());
      if (!checkInAt) { setValidation("Choose a valid future time in your time zone."); return; }
      setValidation("");
      if (await submit({ action: "propose", checkInAt, note })) setDraft(null);
    }}>
      <fieldset disabled={pending}>
        <legend>When should we check back in?</legend>
        <div className={styles.options}>
          {(["15", "30", "custom"] as const).map(value => <label key={value}>
            <input type="radio" name="atlas-pause-time" checked={choice === value} onChange={() => setChoice(value)} />
            {value === "custom" ? "Choose a time" : value + " minutes"}
          </label>)}
        </div>
        {choice === "custom" && <label>Your local date and time
          <input type="datetime-local" required value={custom} onChange={event => setCustom(event.target.value)} />
        </label>}
        <label>A note for your partner (optional)
          <textarea maxLength={300} value={note} onChange={event => setNote(event.target.value)} placeholder="I need a few minutes, but I want to finish talking." />
        </label>
      </fieldset>
      {validation && <p role="alert">{validation}</p>}
      <div className={styles.actions}><button type="submit" disabled={pending}>Send pause request</button>
        <button type="button" disabled={pending} onClick={() => setDraft(null)}>Keep it private</button></div>
    </form>}

    {snapshot?.eligible && !composing && <div className={styles.actions}>
      {(!pause || completed) && <button type="button" disabled={pending} onClick={start}>{completed ? "Start a new pause" : "Ask for a pause"}</button>}
      {completed && chatHref && <a href={chatHref}>Open Together chat</a>}
      {proposed && (pause.proposalIsYours ?
        <button type="button" disabled={pending} onClick={() => void submit({ action: "withdraw" })}>Withdraw request</button> : <>
          <button type="button" disabled={pending} onClick={() => void submit({ action: "accept" })}>Accept check-in time</button>
          <button type="button" disabled={pending} onClick={start}>Suggest another time</button>
          <button type="button" disabled={pending} onClick={() => void submit({ action: "decline" })}>Decline</button>
        </>)}
      {pause?.status === "paused" && <>
        <button type="button" disabled={pending} onClick={() => {
          if (!pause.youReady) sound.markReadyGesture();
          void submit({ action: pause.youReady ? "unready" : "ready" });
        }}>
          {pause.youReady ? "Take back my readiness" : "I’m ready"}
        </button>
        <button type="button" disabled={pending} onClick={start}>I need more time</button>
        <button type="button" disabled={pending} onClick={() => void submit({ action: "cancel" })}>End pause</button>
      </>}
      {pause?.status === "rescheduling" && <button type="button" disabled={pending} onClick={() => void submit({ action: "cancel" })}>End pause</button>}
    </div>}
    {snapshot?.eligible && <label className={styles.sound}>
      <input type="checkbox" checked={sound.enabled} onChange={event => sound.toggle(event.target.checked)} />
      Play two soft taps when we’re both ready
    </label>}
  </section>;
}
