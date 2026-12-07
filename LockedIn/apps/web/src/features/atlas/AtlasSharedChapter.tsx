"use client";

import { useState } from "react";
import styles from "@/app/journey/journey.module.scss";
import AtlasChapterButton from "./AtlasChapterButton";
import type { AtlasChapter, AtlasWord } from "./atlas.types";

export default function AtlasSharedChapter({ word, chapter, busy, onStartAgain }: {
  word: AtlasWord;
  chapter: AtlasChapter;
  busy: boolean;
  onStartAgain: () => void;
}) {
  const [copyStatus, setCopyStatus] = useState("");
  if (word.key === "support") return (
    <section className={styles.atlasFieldNote} aria-labelledby="atlas-field-note-title">
      <span className={styles.atlasStageLabel}>Field guide · Our agreement</span>
      <h2 id="atlas-field-note-title">Support, in our words</h2>
      {chapter.sharedDefinition ? <blockquote>{chapter.sharedDefinition}</blockquote> : <p>No shared wording was saved.</p>}
      <p><strong>Conversation starter:</strong> “Do you want me to listen, or help you figure it out?”</p>
      <div className={styles.atlasFieldActions}>
        {chapter.sharedDefinition ? <button type="button" className={styles.atlasPrimary} onClick={async () => {
          try {
            await navigator.clipboard.writeText(chapter.sharedDefinition!);
            setCopyStatus("Shared meaning copied.");
          } catch { setCopyStatus("Couldn’t copy automatically. You can select and copy the text above."); }
        }}>Copy our meaning</button> : null}
        <button type="button" onClick={onStartAgain} disabled={busy}>Revisit together</button>
        <AtlasChapterButton chapterId={chapter.id} wordTitle={word.title} />
      </div>
      <span role="status">{copyStatus}</span>
    </section>
  );
  return (
    <section className={styles.atlasSharedMoment}>
      <div className={styles.atlasConfetti} aria-hidden><i>✦</i><i>●</i><i>◆</i><i>✦</i><i>●</i></div>
      <span className={styles.atlasSharedSeal}>✓</span>
      <span className={styles.atlasStageLabel}>A SHARED LANDMARK</span>
      <h3>For us, “{word.title}” means…</h3>
      {chapter.sharedDefinition ? <blockquote>“{chapter.sharedDefinition}”</blockquote> : <p>No shared wording was saved.</p>}
      <p>This is a living definition, not a permanent verdict. You can explore it again when life changes.</p>
      <AtlasChapterButton chapterId={chapter.id} wordTitle={word.title} />
      <button onClick={onStartAgain} disabled={busy}>Explore a new chapter</button>
    </section>
  );
}
