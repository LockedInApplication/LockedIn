"use client";
import type { RefObject } from "react";
import type { ConversationPack } from "./conversation.types";
import styles from "./conversation-library.module.scss";

// Public examples from the conversation catalog; unrecognized keys have no sample.
const samples: Readonly<Partial<Record<string, string>>> = {
  direction: "How do you currently see this relationship?",
  connection: "What kind of time together would help most?",
  communication: "What kind of repair feels meaningful?",
  money: "Which priority feels most important now?",
  family: "How involved should family be in your relationship?",
  space: "What makes space feel safe rather than distant?",
};

export default function ConversationTopicPreview({
  pack,
  matching,
  partnerName,
  partnerTopic,
  busy,
  canStart,
  onBack,
  onChoose,
  headingRef,
}: {
  pack: ConversationPack | null;
  matching: boolean;
  partnerName?: string;
  partnerTopic?: string;
  busy: boolean;
  canStart: boolean;
  onBack: () => void;
  onChoose: (packKey: string | null) => void;
  headingRef: RefObject<HTMLHeadingElement | null>;
}) {
  const question = pack && Object.hasOwn(samples, pack.key) ? samples[pack.key] : null;
  const label = !pack ? "Confirm either works" : matching ? "Choose this too" : "Suggest this topic";
  return (
    <section
      className={`${styles.library} ${styles.collection}`}
      aria-labelledby="conversation-preview-title"
      onKeyDown={(event) => {
        if (event.key === "Escape" && !busy) {
          event.preventDefault();
          onBack();
        }
      }}
    >
      <button
        type="button"
        className={styles.back}
        disabled={busy}
        onClick={onBack}
      >
        ← All topics
      </button>
      <div className={styles.topicPreview}>
        <p className={styles.eyebrow}>{!pack ? "Flexible choice" : matching ? `${partnerName ?? "Your partner"} suggested` : "Topic preview"}</p>
        <h2 tabIndex={-1} ref={headingRef} id="conversation-preview-title">
          {pack?.title ?? "Either works for me"}
        </h2>
        <p>{pack?.description ?? (partnerTopic ? `You’re happy to go with “${partnerTopic}” if it’s still your partner’s choice.` :
          "You’re happy for your partner to choose. If neither of you picks a specific topic, the check-in won’t start yet.")}</p>
        {pack ? <span className={styles.kicker}>{pack.questionCount} private prompts</span> : null}
        {question ? <figure className={styles.samplePrompt}>
          <figcaption className={styles.eyebrow}>A sample question</figcaption>
          <blockquote>{question}</blockquote>
        </figure> : null}
        <button
          type="button"
          className={styles.primary}
          disabled={busy || !canStart}
          onClick={() => { if (!busy && canStart) onChoose(pack?.key ?? null); }}
        >
          {busy ? "Saving…" : label}
        </button>
        <p className={styles.privacy}>You each answer privately. Sharing your answers is a separate choice you both make.</p>
      </div>
      {!canStart ? (
        <p>
          Finish your current check-in together before choosing another
          conversation.
        </p>
      ) : null}
    </section>
  );
}
