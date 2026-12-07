"use client";

import styles from "@/app/journey/journey.module.scss";
import { journeyRequest } from "@/features/journey/journey.client";
import AtlasDiscovery from "./AtlasDiscovery";
import AtlasPrivateForm from "./AtlasPrivateForm";
import AtlasSharedChapter from "./AtlasSharedChapter";
import type { AtlasWord } from "./atlas.types";

export type AtlasLandmarkStageProps = {
  word: AtlasWord;
  relationshipId: string;
  partnerName: string;
  busy: boolean;
  runAction: (action: () => Promise<unknown>, successMessage?: string) => Promise<void>;
};

export default function AtlasLandmarkStage({
  word,
  relationshipId,
  partnerName,
  busy,
  runAction,
}: AtlasLandmarkStageProps) {
  const chapter = word.chapter;
  const startChapter = () =>
    runAction(
      () => journeyRequest(`/api/journey/relationships/${relationshipId}/atlas/${encodeURIComponent(word.key)}`, { method: "POST" }),
      `Your ${word.title.toLowerCase()} landmark is open. Begin privately.`,
    );

  if (!chapter) {
    return (
      <article className={styles.atlasFieldNote} aria-labelledby="atlas-landmark-title">
          <span className={styles.atlasStageLabel}>Landmark · {word.title}</span>
          <h2 id="atlas-landmark-title">Explore {word.title.toLowerCase()} together</h2>
          <p>{word.description}</p>
          <p>Write separately. You’ll see each other’s answers after you’ve both submitted, and you’ll both approve any shared meaning.</p>
          <div className={styles.atlasFieldActions}>
          <button className={styles.atlasPrimary} disabled={busy} onClick={startChapter}>
            {busy ? "Opening…" : "Start private reflection"}
          </button>
        </div>
      </article>
    );
  }

  if (chapter.status === "SHARED" && (word.key === "support" || !chapter.ownResponse || !chapter.partnerResponse.submitted)) {
    return <AtlasSharedChapter word={word} chapter={chapter} busy={busy} onStartAgain={startChapter} />;
  }

  if (!chapter.ownResponse) {
    return <AtlasPrivateForm word={word} chapter={chapter} busy={busy} runAction={runAction} />;
  }

  if (!chapter.partnerResponse.submitted) {
    return (
      <article className={styles.atlasStage}>
        <div className={styles.atlasWaitingOrb}><span>✓</span><i /></div>
        <div className={styles.atlasWaitingCopy}>
          <span className={styles.atlasStageLabel}>YOUR MEANING IS SAFE</span>
          <h3>Your side of “{word.title}” is ready.</h3>
          <p>
            The discovery stays locked until {partnerName} adds their private meaning. They
            cannot see yours yet—and you cannot see theirs.
          </p>
          <div className={styles.atlasDualKey}>
            <span className={styles.atlasKeyReady}>You <b>✓</b></span>
            <i>＋</i>
            <span>{partnerName} <b>…</b></span>
          </div>
        </div>
      </article>
    );
  }

  return (
    <AtlasDiscovery
      word={word}
      chapter={chapter}
      partnerName={partnerName}
      busy={busy}
      runAction={runAction}
      onStartAgain={startChapter}
    />
  );
}
