"use client";

import { useEffect, useRef, useState } from "react";
import styles from "@/app/journey/journey.module.scss";
import { journeyRequest } from "@/features/journey/journey.client";
import type { AtlasChapter, AtlasWord } from "./atlas.types";

export type AtlasPrivateFormProps = {
  word: AtlasWord;
  chapter: AtlasChapter;
  busy: boolean;
  runAction: (action: () => Promise<unknown>, successMessage?: string) => Promise<void>;
};

export default function AtlasPrivateForm({
  word,
  chapter,
  busy,
  runAction,
}: AtlasPrivateFormProps) {
  const [definition, setDefinition] = useState("");
  const [example, setExample] = useState("");
  const [notMeaning, setNotMeaning] = useState("");
  const [step, setStep] = useState(0);
  const promptHeading = useRef<HTMLHeadingElement>(null);
  const moved = useRef(false);
  useEffect(() => { if (moved.current) promptHeading.current?.focus(); }, [step]);
  const complete = [definition, example, notMeaning].every((value) => value.trim().length >= 8);
  const save = () => {
    if (!complete || busy) return;
    void runAction(
      () => journeyRequest(`/api/journey/atlas/${chapter.id}/response`, {
        method: "PUT",
        body: JSON.stringify({ definition, example, notMeaning }),
      }),
      "Your meaning is saved privately.",
    );
  };
  if (word.key === "support") {
    const prompts = [
      { title: "When did support feel real to you?", placeholder: "One moment I felt supported was…", value: example, set: setExample },
      { title: "What does support mean to you?", placeholder: "To me, support means…", value: definition, set: setDefinition },
      { title: "What doesn’t feel like support?", placeholder: "It doesn’t help when…", value: notMeaning, set: setNotMeaning },
    ];
    const prompt = prompts[step]!;
    const last = step === prompts.length - 1;
    const go = (next: number) => { moved.current = true; setStep(next); };
    return <form className={styles.atlasFieldNote} onSubmit={event => {
      event.preventDefault();
      if (busy || prompt.value.trim().length < 8) return;
      if (last) save(); else go(step + 1);
    }}>
      <span className={styles.atlasStageLabel}>Private reflection · {step + 1} of {prompts.length}</span>
      <h2 id="atlas-private-prompt" ref={promptHeading} tabIndex={-1}>{prompt.title}</h2>
      <p id="atlas-private-hint">A short example is enough. Your answers stay private until both of you submit.</p>
      <textarea key={step} aria-labelledby="atlas-private-prompt" aria-describedby="atlas-private-hint"
        value={prompt.value} onChange={event => prompt.set(event.target.value)} maxLength={500} placeholder={prompt.placeholder} />
      <div className={styles.atlasFieldActions}>
        {step > 0 ? <button type="button" disabled={busy} onClick={() => go(step - 1)}>Back</button> : null}
        <button className={styles.atlasPrimary} disabled={busy || prompt.value.trim().length < 8 || (last && !complete)}>
          {busy ? "Saving privately…" : last ? "Lock in my meaning" : "Continue"}
        </button>
      </div>
    </form>;
  }

  return (
    <form
      className={styles.atlasPrivateForm}
      onSubmit={(event) => {
        event.preventDefault();
        save();
      }}
    >
      <div className={styles.atlasFormHeader}>
        <span className={`${styles.atlasStageIcon} ${styles[`atlasColor_${word.color}`]}`}>{word.icon}</span>
        <div>
          <span className={styles.atlasStageLabel}>PRIVATE TRAIL · ONLY YOU CAN SEE THIS</span>
          <h3>What does “{word.title}” mean in your world?</h3>
          <p>Write naturally. This is a map of lived meaning, not a test or compatibility score.</p>
        </div>
      </div>
      <div className={styles.atlasPromptGrid}>
        <label>
          <span><b>1</b> In my words</span>
          <textarea value={definition} onChange={(event) => setDefinition(event.target.value)} maxLength={500} placeholder={`${word.title} means…`} />
        </label>
        <label>
          <span><b>2</b> A moment that shows it</span>
          <small>{word.mysteryPrompt}</small>
          <textarea value={example} onChange={(event) => setExample(event.target.value)} maxLength={500} placeholder="One real moment was…" />
        </label>
        <label>
          <span><b>3</b> What it is not</span>
          <textarea value={notMeaning} onChange={(event) => setNotMeaning(event.target.value)} maxLength={500} placeholder={`${word.title} does not mean…`} />
        </label>
      </div>
      <button className={styles.atlasPrimary} disabled={busy || !complete}>
        {busy ? "Saving privately..." : "Lock in my meaning"}
      </button>
      <small className={styles.atlasPrivacyNote}>🔒 Your answers stay closed until both private keys are ready.</small>
    </form>
  );
}
