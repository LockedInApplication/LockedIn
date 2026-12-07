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
  {
    const opening = word.key === "space" ? "When has time alone helped you feel closer?"
      : word.key === "quality-time" ? "When did an ordinary moment together feel special?"
      : "When did support feel real to you?";
    const prompts = [
      { title: opening, placeholder: "One moment that comes to mind is…", value: example, set: setExample },
      { title: `What does ${word.title.toLowerCase()} mean to you?`, placeholder: `To me, ${word.title.toLowerCase()} means…`, value: definition, set: setDefinition },
      { title: `What might be mistaken for ${word.title.toLowerCase()}?`, placeholder: "It feels different when…", value: notMeaning, set: setNotMeaning },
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
      <p id="atlas-private-hint">{step === 0 ? "A short example is enough. " : ""}Your answers stay private until both of you submit.</p>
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

}
