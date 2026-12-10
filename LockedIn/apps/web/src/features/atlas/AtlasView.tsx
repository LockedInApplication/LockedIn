"use client";

import { useState } from "react";
import styles from "@/app/journey/journey.module.scss";
import AtlasLandmarkStage from "./AtlasLandmarkStage";
import AtlasHistory from "./AtlasHistory";
import AtlasActions from "./AtlasActions";
import AtlasSpaceActions from "./AtlasSpaceActions";
import AtlasPauseCard from "./AtlasPauseCard";
import type { AtlasPauseController } from "./use-atlas-pause";
import { togetherChatHref } from "../messaging/chat-starter";
import type { AtlasWord } from "./atlas.types";
import AtlasChapterDialog from "./AtlasChapterDialog";
import { createPortal } from "react-dom";

export type AtlasViewProps = {
  actionChat?: { ownerId: string; conversationId: string | null; onNavigate: (href: string) => void };
  sharedPause?: AtlasPauseController | undefined;
  initialWordKey?:string|null;
  targetChapterId?:string|null;
  words: AtlasWord[];
  relationshipId: string;
  partnerName: string;
  busy: boolean;
  runAction: (action: () => Promise<unknown>, successMessage?: string) => Promise<void>;
};

export default function AtlasView({
  words,
  relationshipId,
  partnerName,
  busy,
  runAction,
  initialWordKey,
  targetChapterId,
  actionChat,
  sharedPause,
}: AtlasViewProps) {
  const suggestedWord = words.find((word) => word.chapter && word.chapter.status !== "SHARED") ?? words[0];
  const [selectedKey, setSelectedKey] = useState(initialWordKey ?? suggestedWord?.key ?? "support");
  const [targetClosed,setTargetClosed]=useState(false);
  const selectedWord = words.find((word) => word.key === selectedKey) ?? words[0];
  const nextWord = words.find((word) => word.key !== selectedWord?.key && !word.chapter && word.versionCount === 0);

  if (!selectedWord) return null;

  return (
    <section className={styles.atlasShell} aria-labelledby="atlas-title">
      <div className={styles.atlasFieldGuideIntro}>
      <header className={styles.atlasHero}>
        <div>
          <span className={styles.atlasKicker}>UNDERSTAND EACH OTHER</span>
          <h1 id="atlas-title">The Atlas of Us</h1>
          <p>
            Find what helps in the moment. Explore what words like support and space mean when you’re ready.
          </p>
        </div>
      </header>

      <div className={styles.atlasMap} role="group" aria-label="Atlas landmarks">
        <svg className={styles.atlasTrail} viewBox="0 0 900 310" preserveAspectRatio="none" aria-hidden>
          <path d="M92 232 C215 52 330 56 443 166 C552 274 672 269 808 72" pathLength="100" />
        </svg>
        <div className={styles.atlasCloudOne} aria-hidden>☁</div>
        <div className={styles.atlasCloudTwo} aria-hidden>☁</div>
        {words.map((word, index) => {
          const active = word.key === selectedWord.key;
          const complete = word.versionCount > 0 || word.chapter?.status === "SHARED";
          const inProgress = Boolean(word.chapter && word.chapter.status !== "SHARED");
          return (
            <button
              key={word.key}
              className={`${styles.atlasLandmark} ${styles[`atlasLandmark_${index}`]} ${active ? styles.atlasLandmarkActive : ""} ${complete ? styles.atlasLandmarkComplete : ""}`}
              onClick={() => setSelectedKey(word.key)}
              aria-current={active ? "step" : undefined}
            >
              <span className={`${styles.atlasLandmarkNode} ${styles[`atlasColor_${word.color}`]}`}>
                <i>{complete ? "✓" : word.icon}</i>
                {inProgress ? <b className={styles.atlasPulse} aria-hidden /> : null}
              </span>
              <strong>{word.title}</strong>
              <small>{complete && inProgress ? "Shared · new chapter in progress" : complete ? "Shared" : inProgress ? "In progress" : "Unexplored"}</small>
            </button>
          );
        })}
      </div>
      </div>
      {actionChat && selectedWord.key === "space" ? <AtlasSpaceActions
        key={JSON.stringify([actionChat.ownerId, relationshipId, actionChat.conversationId])}
        ownerId={actionChat.ownerId} conversationId={actionChat.conversationId} /> : null}
      <AtlasHistory word={selectedWord} />
      {actionChat && selectedWord.key !== "space" ? <AtlasActions
        key={`${actionChat.ownerId}:${relationshipId}:${selectedWord.key}:${actionChat.conversationId ?? "none"}`}
        words={[selectedWord]} {...actionChat} /> : null}
      {actionChat && sharedPause && selectedWord.key === "space" &&
        (selectedWord.chapter?.status === "SHARED" && !!selectedWord.chapter.sharedDefinition ||
          selectedWord.previousDefinitions?.some(entry => !!entry.definition)) ?
        <AtlasPauseCard key={`${actionChat.ownerId}:${relationshipId}`} state={sharedPause}
          chatHref={actionChat.conversationId ? togetherChatHref(actionChat.conversationId) : null} /> : null}
      {!targetClosed && targetChapterId && (selectedWord.chapter?.id===targetChapterId && selectedWord.chapter.status==="SHARED" || selectedWord.previousDefinitions?.some(c=>c.id===targetChapterId)) ? createPortal(
        <AtlasChapterDialog chapterId={targetChapterId} wordTitle={selectedWord.title} onClose={()=>setTargetClosed(true)}/>,document.body,
      ):null}

      <AtlasLandmarkStage
        key={`${selectedWord.key}-${selectedWord.chapter?.id ?? "new"}-${selectedWord.chapter?.status ?? "empty"}-${selectedWord.chapter?.candidateVersion ?? 0}`}
        word={selectedWord}
        relationshipId={relationshipId}
        partnerName={partnerName}
        busy={busy}
        runAction={runAction}
      />
      {selectedWord.key === "support" && selectedWord.chapter?.status === "SHARED" && nextWord ? (
        <button type="button" className={styles.atlasExploreNext} onClick={() => setSelectedKey(nextWord.key)}>
          <span className={styles.atlasStageLabel}>Explore next</span>
          <strong>Explore {nextWord.title}</strong>
          <span>{nextWord.mysteryPrompt}</span>
        </button>
      ) : null}
    </section>
  );
}
