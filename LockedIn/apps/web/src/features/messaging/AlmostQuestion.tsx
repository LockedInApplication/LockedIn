"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { JourneyApiError } from "@/lib/journey";
import { messagingRequest } from "./messaging.client";
import styles from "./almost-question.module.scss";

type Question = { topic: string; prompt: string; selected: boolean; mutual: boolean };
type Props = { userId: string; conversationId: string };

export default function AlmostQuestion(props: Props) {
  const [open, setOpen] = useState(false);
  return <details className={styles.panel} onToggle={event => setOpen(event.currentTarget.open)}>
    <summary>
      <span className={styles.art} aria-hidden="true" />
      <span className={styles.heading}>
        <span className={styles.kicker}>Just between you</span>
        <span>The Almost Question</span>
      </span>
      <svg aria-hidden="true" width="20" height="20" viewBox="0 0 20 20" fill="none">
        <path d="m4 7 6 6 6-6" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round"/>
      </svg>
    </summary>
    {open && <Choices key={props.userId + ":" + props.conversationId} {...props} />}
  </details>;
}

function Choices({ userId, conversationId }: Props) {
  const [questions, setQuestions] = useState<Question[]>([]);
  const [busy, setBusy] = useState(true);
  const [error, setError] = useState(false);
  const pending = useRef<AbortController | null>(null);
  const path = "/api/messaging/conversations/" + encodeURIComponent(conversationId) + "/almost";

  const load = useCallback(async (change?: Question) => {
    if (pending.current) return;
    const controller = new AbortController();
    pending.current = controller;
    setBusy(true);
    setError(false);
    try {
      const result = await messagingRequest<Question[]>(userId, path, {
        signal: controller.signal,
        ...(change ? { method: "PUT", body: JSON.stringify({ topic: change.topic, selected: !change.selected }) } : {}),
      });
      if (!controller.signal.aborted) setQuestions(result);
    } catch (failure) {
      if (!controller.signal.aborted) {
        // A switch of account or loss of access must clear private answers.
        if (failure instanceof JourneyApiError && [401, 403, 404, 409, 410].includes(failure.status)) {
          setQuestions([]);
        }
        setError(true);
      }
    } finally {
      if (pending.current === controller) {
        pending.current = null;
        setBusy(false);
      }
    }
  }, [path, userId]);

  useEffect(() => {
    // The panel remounts on account or conversation changes.
    void load();
    return () => { pending.current?.abort(); pending.current = null; };
  }, [load]);

  return <QuestionList questions={questions} busy={busy} error={error} onLoad={load}/>;
}

export function QuestionList({ questions, busy, error, onLoad }: {
  questions: Question[];
  busy: boolean;
  error: boolean;
  onLoad: (question?: Question) => void;
}) {
  return <div className={styles.body}>
    <p>What have you almost asked? Pick a question and it stays private until you both choose it.</p>
    {error && <p role="alert">{questions.length ? "Showing your last confirmed choices. " : ""}Couldn’t confirm your choices. Refresh to check what was saved.</p>}
    <div aria-live="polite" aria-busy={busy}>
      {questions.map(question => <section key={question.topic} className={styles.card} data-mutual={question.mutual}>
        <div>
          <h3 id={"almost-" + question.topic}>{question.prompt}</h3>
          {question.mutual ? <strong>You both said yes</strong>
            : question.selected ? <span>Chosen privately</span> : null}
        </div>
        <button type="button" aria-describedby={"almost-" + question.topic} disabled={busy}
          onClick={() => onLoad(question)}>{question.selected ? "Withdraw" : "I’d like that"}</button>
      </section>)}
    </div>
    <div className={styles.footer}>
      <p>No message is sent. You can withdraw anytime. Lock In is a separate choice.</p>
      <button type="button" disabled={busy} onClick={() => onLoad()}>
        {busy ? "Checking…" : "Refresh choices"}
      </button>
    </div>
  </div>;
}
