import Image from "next/image";
import Link from "next/link";
import styles from "@/app/journey/journey.module.scss";
import { getCheckInTrail, trailStops } from "../journey.check-in-trail";
import { conversationTopicHref } from "../journey.navigation";
import type { JourneyOverview } from "../journey.types";

const currentActionAnchor = "#current-action";
const route = "M10 70 C18 70 22 50 30 50 S44 64 50 64 S62 47 70 47 S83 61 90 61";

export default function SharedJourneyPath({ overview, busy, onNavigate, onFocusCurrent }: {
  overview: JourneyOverview;
  busy: boolean;
  onNavigate: (href: string) => void;
  onFocusCurrent: () => void;
}) {
  const trail = getCheckInTrail(overview);
  if (!trail) return null;

  function navigate(href: string) {
    if (busy) return;
    if (href === currentActionAnchor) onFocusCurrent();
    else onNavigate(href);
  }

  return (
    <section className={styles.journeyMap} aria-labelledby="journey-map-title">
      <header className={styles.journeyMapHeader}>
        <div>
          <p className={styles.trailKicker}>Together / Check-ins</p>
          <h2 id="journey-map-title">Your check-in trail</h2>
        </div>
        <p className={styles.trailConnected}><span aria-hidden="true">✓</span> Connected</p>
      </header>
      <div className={styles.pathCanvas}>
        <Image className={styles.trailArtwork} src="/check-ins/field-trail.webp" alt="" width={1450} height={483} unoptimized />
        <svg className={styles.pathSvg} viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true" focusable="false">
          <path d={route} vectorEffect="non-scaling-stroke" />
        </svg>
        <ol className={styles.milestoneList} aria-label="Check-in steps" role="list">
          {trailStops.map(([shortLabel, fullLabel], index) => (
            <li key={shortLabel} data-state={index < trail.stop ? "complete" : index === trail.stop ? "current" : "upcoming"}
              aria-current={index === trail.stop ? "step" : undefined}>
              <span className={styles.milestoneNode} aria-hidden="true">{index < trail.stop ? "✓" : String(index + 1).padStart(2, "0")}</span>
              <span className={styles.milestoneCopy} aria-hidden="true">{shortLabel}</span>
              <span className={styles.trailScreenReader}>{fullLabel}{index < trail.stop ? " — complete" : ""}</span>
            </li>
          ))}
        </ol>
      </div>
      <div className={styles.trailAction}>
        <div aria-live="polite">
          <p className={styles.trailKicker}>{trail.stop === trailStops.length ? "Complete" :
            `Step ${trail.stop + 1} of ${trailStops.length} · ${trail.waiting ? "Waiting for your partner" : trail.stop === 0 ? "Start here" : trailStops[trail.stop][1]}`}</p>
          <h3>{trail.title}</h3>
          <p className={styles.trailDescription}>{trail.description}</p>
        </div>
        <div className={styles.trailLinks}>
          {busy ? <button className={styles.trailPrimary} disabled type="button">{trail.label}</button> :
            <Link className={styles.trailPrimary} href={trail.href}
              onNavigate={event => { event.preventDefault(); navigate(trail.href); }}>
              {trail.label} <span aria-hidden="true">→</span>
            </Link>}
          {trail.otherTopic && !busy ? <Link className={styles.trailSecondary} href={conversationTopicHref}
            onNavigate={event => { event.preventDefault(); navigate(conversationTopicHref); }}>{trail.otherTopic}</Link> : null}
        </div>
        {trail.stop === 0 ? <p className={styles.trailPrivacy}>You’ll reflect privately before choosing what to share.</p> : null}
      </div>
    </section>
  );
}
