"use client";
import { useState, useRef, useEffect } from "react";
import { conversationTopicAnchor } from "@/features/journey/journey.navigation";
import type { JourneyOverview } from "@/features/journey/journey.types";
import type { ConversationPack } from "./conversation.types";
import ConversationTopicPreview from "./ConversationTopicPreview";
import styles from "./conversation-library.module.scss";
export type ConversationLibraryProps = {
  packs: ConversationPack[];
  selection: JourneyOverview["conversationSelection"];
  currentPackKey: string | null;
  canStart: boolean;
  busy: boolean;
  onStart: (packKey: string | null) => void;
  onWithdraw: () => void;
  onContinue?: () => void;
};
type Preview = { kind: "topic"; pack: ConversationPack } | { kind: "either" };

export default function ConversationLibrary({
  packs,
  selection,
  currentPackKey,
  canStart,
  busy,
  onStart,
  onWithdraw,
  onContinue,
}: ConversationLibraryProps) {
  const [preview, setPreview] = useState<Preview | null>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  const libraryHeading = useRef<HTMLHeadingElement>(null);
  const returnTo = useRef<string | null>(null);
  const section = useRef<HTMLElement>(null);
  useEffect(() => {
    if (preview) {
      heading.current?.focus();
    } else if (returnTo.current) {
      const trigger = section.current?.querySelector<HTMLButtonElement>(returnTo.current);
      (trigger && !trigger.disabled ? trigger : libraryHeading.current)?.focus();
      returnTo.current = null;
    }
  }, [preview]);
  const partner = selection?.partnerChoice,
    own = selection?.ownChoice;
  const suggested = packs.find(pack => pack.key === partner?.packKey);
  const featured = partner?.submitted && canStart ? suggested : undefined;
  const topics = featured ? packs.filter(pack => pack.key !== featured.key) : packs;
  const pickedKey = own?.submitted ? own.packKey : currentPackKey;
  const hasPickedTopic = packs.some(pack => pack.key === pickedKey);
  const focusHeading = !hasPickedTopic && !own?.submitted;
  function openTopic(pack: ConversationPack) {
    returnTo.current = `[data-preview-key="${CSS.escape(pack.key)}"]`;
    setPreview({ kind: "topic", pack });
  }
  const name = (key: string | null) =>
    key === null
      ? "Either conversation"
      : (packs.find((p) => p.key === key)?.title ?? "Unavailable topic");

  function topicButton(pack: ConversationPack) {
    const picked = pack.key === pickedKey;
    return <button key={pack.key} className={styles.topic} type="button"
      id={picked ? conversationTopicAnchor : undefined} data-picked={picked || undefined}
      data-preview-key={pack.key} data-topic={pack.key} data-tone={pack.accent}
      disabled={busy} onClick={() => openTopic(pack)}>
      <span className={styles.topicGlyph} aria-hidden="true">{pack.icon}</span>
      <span>
        {picked ? <span className={styles.pickLabel}>{own?.submitted ? "Your pick" : "Current conversation"}</span> : null}
        <strong>{pack.title}</strong>
        <small>{pack.description || `${pack.questionCount} private prompts`}</small>
      </span>
      <span aria-hidden="true">›</span>
    </button>;
  }

  if (preview) {
    const pack = preview.kind === "topic" ? preview.pack : null;
    return (
      <ConversationTopicPreview
        pack={pack}
        matching={Boolean(pack && partner?.submitted && partner.packKey === pack.key)}
        partnerName={partner?.name}
        partnerTopic={partner?.submitted ? suggested?.title : undefined}
        canStart={canStart}
        busy={busy}
        headingRef={heading}
        onBack={() => setPreview(null)}
        onChoose={onStart}
      />
    );
  }
  return (
    <section
      ref={section}
      className={`${styles.library} ${styles.collection}`}
      aria-label="Conversation topics"
    >
      <header className={styles.collectionIntro}>
        <p className={styles.eyebrow}>Check-in topics</p>
        <h2 ref={libraryHeading} id={focusHeading ? conversationTopicAnchor : undefined} tabIndex={-1}>What’s on your mind?</h2>
        <p>Choose something to talk through together. You’ll each answer privately once you agree.</p>
      </header>
      {featured && partner ? (
        <aside className={styles.featured} aria-label="Partner’s suggestion">
          <div className={styles.featureCopy}>
            <p className={styles.eyebrow}><span className={styles.partnerInitial} aria-hidden="true">{Array.from(partner.name.trim())[0]?.toLocaleUpperCase() || "?"}</span>{partner.name} suggested</p>
            <h3>{featured.title}</h3>
            <p>{featured.description}</p>
            {featured.key === pickedKey ? <span className={styles.pickLabel}>{own?.submitted ? "Your pick" : "Current conversation"}</span> : null}
            <button type="button" className={styles.primary}
              id={featured.key === pickedKey ? conversationTopicAnchor : undefined}
              data-picked={featured.key === pickedKey || undefined} data-review-suggestion data-preview-key={featured.key}
              disabled={busy} onClick={() => openTopic(featured)}>
              Preview topic <span aria-hidden="true">→</span>
            </button>
          </div>
          <div className={styles.contours} aria-hidden="true"><span>{featured.icon}</span></div>
        </aside>
      ) : partner?.submitted && !suggested ? (
        <aside className={styles.suggestion}>
          <span className={styles.kicker}>{partner.name} suggested</span>
          <h3>{name(partner.packKey)}</h3>
          {partner.packKey === null ? <p>They’re happy for you to choose a topic.</p> : null}
        </aside>
      ) : null}
      {own?.submitted ? (
        <div className={styles.own} id={hasPickedTopic ? undefined : conversationTopicAnchor}
          tabIndex={hasPickedTopic ? undefined : -1} data-picked={own.packKey === null || undefined}>
          <span>
            Your choice: <strong>{name(own.packKey)}</strong>
          </span>
          <button type="button" disabled={busy} onClick={onWithdraw}>
            Withdraw
          </button>
        </div>
      ) : null}
      {!canStart ? (
        <div>
          <p role="status">
            Finish your current check-in together before choosing another
            conversation.
          </p>
          {onContinue ? (
            <button
              type="button"
              className={styles.secondary}
              disabled={busy}
              onClick={onContinue}
            >
              Continue current conversation →
            </button>
          ) : null}
        </div>
      ) : null}
      {topics.length ? <><h3>Explore topics</h3>
      <div className={styles.topics}>
        {topics.map(topicButton)}
      </div></> : null}
      <div className={styles.either}>
        <div><strong>Let your partner’s topic lead</strong><p>
          {featured ? `If you’re flexible, you can go with “${featured.title}”.` : "Your choice won’t name a topic. One of you still needs to pick one."}
        </p></div>
        <button type="button" data-preview-either className={styles.secondary} disabled={busy || !canStart}
          onClick={() => { returnTo.current = "[data-preview-either]"; setPreview({ kind: "either" }); }}>
          Either works for me
        </button>
      </div>
      <p className={styles.privacy}>
        Your answers begin privately. Sharing them is a separate choice.
      </p>
      <details>
        <summary>How choosing together works</summary>
        <p>
          Suggest a topic, accept your partner’s suggestion, or choose Either. A
          conversation begins only when your choices meet. You can withdraw your
          choice.
        </p>
      </details>
    </section>
  );
}
