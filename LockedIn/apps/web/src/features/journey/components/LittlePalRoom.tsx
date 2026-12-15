"use client";

import StoryPanel from "@/components/StoryPanel";
import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";
import DenWorkshop from "@/features/den-workshop/DenWorkshop";
import { useDiscoveryResource } from "@/features/discovery/use-discovery-resource";
import type { SimplePlan } from "@/features/roadmap/roadmap.types";
import { JourneyApiError, journeyRequest } from "../journey.client";
import { refreshLittlePalConflict } from "./little-pal-conflict";
import styles from "./little-pal-room.module.scss";
import LittlePalGame from "./LittlePalGame";
import LittlePalCushions from "./LittlePalCushions";

type Adoption = { name: string; version: number; yours: boolean };
type Space = {
  pet: { species: "FOX"; name: string } | null;
  adoptionVersion?: number;
  adoptionProposal?: Adoption | null;
  startDay: string | null;
  proposal: { day: string; version: number; yours: boolean } | null;
};
type Action = { action: "proposeAdoption"; name: string; version: number }
  | { action: "confirmAdoption" | "withdrawAdoption" | "confirmDay" | "withdrawDay"; version: number }
  | { action: "proposeDay"; day: string };

export function LittlePalAdoption({ proposal, version, busy, save }: {
  proposal?: Adoption | null; version: number; busy: boolean; save: (action: Action) => void;
}) {
  const [name, setName] = useState("");
  return <section className={styles.panel} aria-label="Adopt a fox">
    <h2>Adopt a fox together</h2>
    <p>Your fox moves in after you both agree.</p>
    {proposal ? <p>{proposal.yours ? `Waiting for your partner to agree on ${proposal.name}.` :
      `Your partner suggested ${proposal.name}.`}</p> : null}
    {proposal ? <button type="button" disabled={busy} onClick={() => save({
      action: proposal.yours ? "withdrawAdoption" : "confirmAdoption", version: proposal.version,
    })}>{proposal.yours ? "Withdraw request" : `Adopt ${proposal.name} together`}</button> : null}
    <form onSubmit={event => {
      event.preventDefault();
      if (!busy && name.trim()) save({ action: "proposeAdoption", name: name.trim(), version });
    }}>
      <label>Fox name <input required maxLength={32} value={name} onChange={event => setName(event.target.value)} disabled={busy} /></label>
      <button disabled={busy || !name.trim()}>{proposal ? "Suggest a different name" : "Suggest adopting a fox"}</button>
    </form>
  </section>;
}

const dateLabel = new Intl.DateTimeFormat("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
const startDateLabel = new Intl.DateTimeFormat("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
const dayFormat = (day: string) => dateLabel.format(new Date(`${day}T00:00:00Z`));
export function dateSubmission(day: string, confirmed: string | null, pending: string | null, busy: boolean) {
  const reason = busy ? "Sending your request…" : !day ? "Pick a start date first."
    : day === confirmed ? "Choose a different date to request a change."
    : day === pending ? "This date is already waiting for approval." : null;
  return { disabled: reason !== null, label: confirmed || pending ? "Send for approval" : "Suggest this date", reason };
}

function localCalendarDay(now: Date) {
  return [now.getFullYear(), now.getMonth() + 1, now.getDate()]
    .map(value => String(value).padStart(2, "0")).join("-");
}
const startDateFormat = (day: string) => startDateLabel.format(new Date(`${day}T00:00:00Z`));
function summaries(space: Space, plans: SimplePlan[], now: Date) {
  const today = [now.getFullYear(), now.getMonth() + 1, now.getDate()].map(n => String(n).padStart(2, "0")).join("-");
  const utcToday = now.toISOString().slice(0, 10);
  const next = plans.flatMap(plan => plan.status === "ACCEPTED" && plan.day && plan.day >= today ? [plan.day] : []).sort()[0];
  const count = space.startDay ? (Date.parse(utcToday) - Date.parse(space.startDay)) / 86_400_000 : NaN;
  return { next, count: Number.isInteger(count) && count >= 0 ? count : null };
}

export default function LittlePalRoom({ ownerId, relationshipId, plans, letter, onExpired, openGame = false, gameAlertId, openCushions = false, cushionNames, hideTogetherDays }: {
  ownerId: string; relationshipId: string; plans: SimplePlan[]; letter: ReactNode; onExpired: () => void;
  openGame?: boolean; gameAlertId?: string; openCushions?: boolean; cushionNames: [string, string];
  hideTogetherDays?: boolean;
}) {
  const [showLetter, setShowLetter] = useState(false);
  const [openedLetter, setOpenedLetter] = useState(false);
  const envelope = useRef<HTMLButtonElement>(null);
  const [settings, setSettings] = useState(false);
  const settingsPanel = useRef<HTMLElement>(null);
  const [day, setDay] = useState("");
  const [greeting, setGreeting] = useState(false);
  const [showCushions, setShowCushions] = useState(openCushions);
  const [showWorkshop, setShowWorkshop] = useState(false);
  const workshopSlot = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!showWorkshop || !workshopSlot.current) return;
    workshopSlot.current.focus({ preventScroll: true });
    workshopSlot.current.scrollIntoView({
      block: "start",
      behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth",
    });
  }, [showWorkshop]);
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState("");
  const [revoked, setRevoked] = useState(false);
  const request = useRef<AbortController | null>(null);
  const endpoint = `/api/journey/relationships/${encodeURIComponent(relationshipId)}/little-pal`;
  const read = useCallback(async (signal: AbortSignal) => {
    try {
      const fresh = await journeyRequest<Space>(endpoint, { signal, cache: "no-store", headers: { "X-Together-Owner": ownerId } });
      if (!signal.aborted) setRevoked(false);
      return fresh;
    } catch (error) {
      if (!signal.aborted && error instanceof JourneyApiError && [401, 403, 404, 409].includes(error.status)) {
        request.current?.abort();
        request.current = null;
        setBusy(false);
        setRevoked(true);
        setShowLetter(false);
        setOpenedLetter(false);
        setSettings(false);
        if (error.status === 401) onExpired();
      }
      throw error;
    }
  }, [endpoint, ownerId, onExpired]);
  const { value, error, retry, install, cancel } = useDiscoveryResource<Space | null>(ownerId, endpoint, read);
  useEffect(() => {
    const panel = settingsPanel.current;
    if (!settings || !panel) return;
    panel.focus({ preventScroll: true });
    panel.scrollIntoView({ block: "start", behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth" });
  }, [settings]);
  useEffect(() => () => request.current?.abort(), [ownerId, endpoint]);
  useEffect(() => {
    if (busy || revoked) return;
    const visible = () => { if (!document.hidden && !request.current) retry(); };
    const timer = window.setInterval(visible, 15_000);
    document.addEventListener("visibilitychange", visible);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", visible);
    };
  }, [retry, busy, revoked]);
  useEffect(() => {
    if (!greeting) return;
    const timer = window.setTimeout(() => setGreeting(false), 1100);
    return () => window.clearTimeout(timer);
  }, [greeting]);

  async function save(action: Action) {
    if (request.current || !value || error || revoked) return;
    const controller = new AbortController();
    request.current = controller;
    cancel();
    setBusy(true);
    setFailure("");
    try {
      const saved = await journeyRequest<Space>(endpoint, { method: "POST", signal: controller.signal,
        headers: { "X-Together-Owner": ownerId }, body: JSON.stringify(action) });
      if (!controller.signal.aborted) install(saved);
    } catch (cause) {
      if (controller.signal.aborted) return;
      if (cause instanceof JourneyApiError && cause.status === 401) { install(null); setRevoked(true); onExpired(); }
      if (cause instanceof JourneyApiError && [403, 404].includes(cause.status)) { install(null); setRevoked(true); }
      if (cause instanceof JourneyApiError && cause.status === 409) {
        if (cause.code === "LITTLE_PAL_CHANGED") setFailure(cause.message);
        await refreshLittlePalConflict(cause, controller.signal, read, () => {
          install(null); setRevoked(true); setShowLetter(false); setOpenedLetter(false);
        }, install);
      }
      if (!controller.signal.aborted) setFailure(cause instanceof Error ? cause.message : "Couldn’t save. Try again.");
    } finally {
      if (request.current === controller) request.current = null;
      if (!controller.signal.aborted) setBusy(false);
    }
  }

  if (error || revoked || !value) return <section className={styles.room}>
    <h1>Our Little Pal</h1>
    {error || revoked ? <><p role="alert">{error ?? "Your room needs to be checked again."}</p>
      <button disabled={busy} onClick={retry}>Check again</button></>
      : <p role="status">Opening your den…</p>}
  </section>;
  const { next, count } = summaries(value, plans, new Date());
  const artwork = value.pet ? "fox" : "empty";
  const openLetter = () => { setOpenedLetter(true); setShowLetter(true); };
  return <section className={`${styles.room}${showWorkshop ? ` ${styles.roomExpanded}` : ""}`}>
    <StoryPanel scene="home">
      <p>Our Little Pal</p>
      <h1>{value.pet ? `${value.pet.name}’s home` : "A little home for two"}</h1>
      <button aria-expanded={settings} onClick={() => setSettings(!settings)}>Settings</button>
    </StoryPanel>
    {value.pet ? showCushions ? <LittlePalCushions endpoint={endpoint} ownerId={ownerId} name={value.pet.name} onExpired={onExpired} cushionNames={cushionNames} />
      : <button type="button" onClick={() => setShowCushions(true)}>Sit with me</button> : null}
    {!(value.pet && showCushions) ? <div className={styles.scene}>
      {value.pet ? <button className={styles.fox} aria-label={`Say hello to ${value.pet.name}`} onClick={() => setGreeting(true)}>
        <img alt="" src="/little-pal/fox.jpg" />
        <img alt="" className={styles.awake} data-awake={greeting} src="/little-pal/awake.jpg" />
        {greeting ? <span aria-hidden="true">♥</span> : null}
      </button> : <img alt="A cozy den waiting for your fox" src={`/little-pal/${artwork}.jpg`} />}
      <button ref={envelope} className={styles.envelope} aria-label="Open Together notes" aria-expanded={showLetter} onClick={openLetter}>✉</button>
    </div> : null}
    {value.pet && <LittlePalGame key={gameAlertId} endpoint={endpoint + "/connect-four"} ownerId={ownerId} openFromAlert={openGame}
      onFed={() => setGreeting(true)} />}
    {value.pet ? <>
      <button type="button" aria-expanded={showWorkshop} onClick={() => setShowWorkshop(open => !open)}>
        {showWorkshop ? "Close Den Workshop" : "Decorate the den"}
      </button>
      {showWorkshop ? <div className={styles.workshopSlot} ref={workshopSlot} tabIndex={-1}>
        <DenWorkshop key={JSON.stringify([ownerId, relationshipId])} endpoint={endpoint} ownerId={ownerId} onExpired={onExpired} />
      </div> : null}
    </> : null}
    {failure ? <p role="alert">{failure}</p> : null}
    {value.pet ? null : value.adoptionVersion === undefined ? <p>Shared adoption isn’t available on this server yet.</p>
      : <LittlePalAdoption proposal={value.adoptionProposal} version={value.adoptionVersion} busy={busy} save={save} />}
    <button className={styles.noteAction} aria-expanded={showLetter} onClick={openLetter}>Leave a little note</button>
    {openedLetter ? <section hidden={!showLetter} aria-label="Together notes">
      <button type="button" onClick={() => { setShowLetter(false); envelope.current?.focus(); }}>Close notes</button>
      {letter}
    </section> : null}
    <div className={styles.dates}><div>Next Date<strong>{next ? dayFormat(next) : "Nothing planned"}</strong></div>
      {!hideTogetherDays ? <button type="button" aria-expanded={settings} onClick={() => setSettings(!settings)}>
        Days Together<strong>{count === null ? "No start date yet" : `${count.toLocaleString()} ${count === 1 ? "day" : "days"}`}</strong>
        <span>{value.proposal && !value.proposal.yours ? "Review start date" : value.startDay ? "Change start date" : "Set start date"}</span>
      </button> : null}</div>
    {value.proposal && !value.proposal.yours && !settings ? <button onClick={() => setSettings(true)}>Review your partner’s start date</button> : null}
    {settings ? <section ref={settingsPanel} tabIndex={-1} className={`${styles.panel} ${styles.settingsPanel}`} aria-label="Little Pal settings">
      <h2>Days Together</h2>
      {value.startDay ? <p>Confirmed start date: {startDateFormat(value.startDay)}.</p> : null}
      {value.proposal ? <p>{value.proposal.yours ? "Waiting for your partner to confirm " : "Your partner suggested "}
        {startDateFormat(value.proposal.day)}.</p> : null}
      {value.proposal && !value.proposal.yours ? <button disabled={busy} onClick={() => {
        if (value.proposal) void save({ action: "confirmDay", version: value.proposal.version });
      }}>Confirm {startDateFormat(value.proposal.day)}</button> : null}
      {value.proposal?.yours ? <button disabled={busy} onClick={() => {
        if (value.proposal) void save({ action: "withdrawDay", version: value.proposal.version });
      }}>Withdraw date request</button> : null}
      {value.startDay ? <h3>Change start date</h3> : null}
      <form onSubmit={event => { event.preventDefault();
        if (!dateSubmission(day, value.startDay, value.proposal?.day ?? null, busy).disabled) void save({ action: "proposeDay", day });
      }}>
        <label>Your start date <input type="date" required min="1900-01-01" max={localCalendarDay(new Date())}
          value={day} onChange={event => setDay(event.target.value)} disabled={busy}/></label>
        <button disabled={dateSubmission(day, value.startDay, value.proposal?.day ?? null, busy).disabled}>
          {dateSubmission(day, value.startDay, value.proposal?.day ?? null, busy).label}
        </button>
        <p aria-live="polite">{dateSubmission(day, value.startDay, value.proposal?.day ?? null, busy).reason ??
          "Your partner needs to approve this date before it takes effect."}</p>
      </form>
    </section> : null}
  </section>;
}
