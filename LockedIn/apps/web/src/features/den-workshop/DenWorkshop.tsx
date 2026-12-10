"use client";

import { Fragment, useState } from "react";
import DenScene from "./DenScene";
import { useDenWorkshop } from "./den-workshop.client";
import { denPreview, denProposalDetails, denSurfaces as surfaces, equalDenPlacement, moveDenDraft, startDenDraft, type DenColors, type DenPlacement, type DenSnapshot } from "./den-workshop-state";
import styles from "./den-workshop.module.scss";

const nudges = [
  { label: "Left", x: -24, y: 0 }, { label: "Right", x: 24, y: 0 },
  { label: "Up", x: 0, y: -16 }, { label: "Down", x: 0, y: 16 },
];

export default function DenWorkshop({ endpoint, ownerId, onExpired }: { endpoint: string; ownerId: string; onExpired: () => void }) {
  const workshop = useDenWorkshop(endpoint, ownerId, onExpired);
  if (!workshop.room) return <section className={styles.workshop} aria-label="Den Workshop">
    <p role="status">{workshop.issue ?? "Opening your shared den…"}</p>
    {workshop.issue ? <button type="button" onClick={() => void workshop.refresh()}>Try again</button> : null}
  </section>;
  return <DenEditor {...workshop} room={workshop.room} />;
}

function DenEditor({ room, busy, issue, notice, refresh, save }: ReturnType<typeof useDenWorkshop> & { room: DenSnapshot }) {
  const [panel, setPanel] = useState<"paint" | "shop">("paint");
  const [surface, setSurface] = useState<keyof DenColors>("whole");
  const [paint, setPaint] = useState<DenColors | null>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [tryOn, setTryOn] = useState<DenPlacement | null>(null);
  const [reviewId, setReviewId] = useState<string | null>(null);
  const [undo, setUndo] = useState<{ revision: number; previous: DenPlacement } | null>(null);
  const [note, setNote] = useState("");
  const proposal = room.proposal;
  const review = Boolean(proposal && proposal.id === reviewId);
  const item = room.catalog.items.find(item => item.id === selectedId);
  const owned = room.items.find(placement => placement.itemId === selectedId);
  const candidate = tryOn?.itemId === selectedId ? tryOn : owned ?? (item ? startDenDraft(item) : null);
  const currentPaint = paint ?? room.colors;
  const paintChanged = Object.keys(surfaces).some(key => currentPaint[key as keyof DenColors] !== room.colors[key as keyof DenColors]);
  const savingDisabled = busy || Boolean(issue);
  const editorDisabled = savingDisabled || review;
  const preview = denPreview(room, panel === "paint" ? paint : null, panel === "shop" ? candidate : null, review);

  async function place(placement: DenPlacement) {
    if (editorDisabled) return;
    if (owned && equalDenPlacement(owned, placement)) { setTryOn(null); return; }
    setTryOn(placement);
    if (!owned) return;
    const result = await save({ action: "editItem", revision: room.revision, placement });
    if (result) {
      setTryOn(null);
      setUndo({ revision: result.revision, previous: owned });
      setNote("Saved to your shared den.");
    }
  }

  function openPanel(next: "paint" | "shop") {
    setPanel(next);
    setReviewId(null);
    setNote("");
  }

  return <section className={styles.workshop} aria-label="Den Workshop">
    <header className={styles.heading}><div><p>Our Little Pal</p><h2>Decorate the den</h2></div>
      <span className={styles.balance}>{room.tokens} Den Tokens</span></header>
    <DenScene {...preview} catalog={room.catalog} revision={room.revision}
      label={review ? "Partner proposal preview" : panel === "paint" && paintChanged ? "Color preview" :
        panel === "shop" && candidate && (!owned || tryOn) ? "Furniture preview" : "Shared den"}
      editing={panel === "shop" && !editorDisabled ? candidate : null} onPlace={placement => void place(placement)} />

    <nav className={styles.actions} aria-label="Decorating tools">
      <button type="button" aria-pressed={panel === "paint" && !review} onClick={() => openPanel("paint")}>Room painter</button>
      <button type="button" aria-pressed={panel === "shop" && !review} onClick={() => openPanel("shop")}>Den Workshop</button>
    </nav>

    {proposal ? <section className={styles.proposal} aria-label="Shared proposal">
      <p>{proposal.kind === "paint" ? "Room color proposal" :
        `${room.catalog.items.find(item => item.id === proposal.placement.itemId)?.title ?? "Furniture"} · ${proposal.quotedCost} Den Tokens`}</p>
      <p>{proposal.yours ? "Waiting for your partner to review." : "Your partner sent this for you to review."}</p>
      {review ? <dl className={styles.quoteDetails}>
        {denProposalDetails(proposal, room.catalog).map(([label, value]) =>
          <Fragment key={label}><dt>{label}</dt><dd>{value}</dd></Fragment>)}
      </dl> : null}
      <div className={styles.actions}>
        <button type="button" aria-pressed={review} onClick={() => setReviewId(review ? null : proposal.id)}>
          {review ? "Back to editing" : "Preview proposal"}</button>
        {proposal.yours ? <button type="button" disabled={savingDisabled} onClick={() => void save({
          action: "withdraw", revision: room.revision, proposalId: proposal.id,
        })}>Withdraw</button> : review ? <>
          <button type="button" className={styles.primary} disabled={savingDisabled} onClick={() => void save({
            action: "approve", revision: room.revision, proposalId: proposal.id,
          }).then(result => { if (result) { setReviewId(null); setNote("Approved and saved to your den."); } })}>
            {proposal.kind === "paint" ? "Approve colors" : `Approve · ${proposal.quotedCost} tokens`}</button>
          <button type="button" disabled={savingDisabled} onClick={() => void save({
            action: "decline", revision: room.revision, proposalId: proposal.id,
          })}>Decline</button>
        </> : null}
      </div>
    </section> : null}

    {!review && (panel === "paint" ? <section className={styles.controls} aria-label="Room painter">
      <div className={styles.actions}>
        {room.catalog.looks.map(look => <button type="button" key={look.id} onClick={() => setPaint(look.colors)}>{look.label}</button>)}
      </div>
      <label>Surface <select value={surface} onChange={event => setSurface(event.target.value as keyof DenColors)}>
        {Object.entries(surfaces).map(([key, label]) => <option key={key} value={key}>{label}</option>)}
      </select></label>
      <div className={styles.swatches} role="group" aria-label="Paint color">
        {Object.entries(room.catalog.finishes).map(([id, finish]) =>
          <button type="button" aria-pressed={currentPaint[surface] === id} key={id}
            onClick={() => setPaint({ ...currentPaint, [surface]: id, ...(surface === "whole" ? { accent: id } : {}) })}>
            {finish.color ? <span aria-hidden="true" style={{ backgroundColor: finish.color }} /> : null}{finish.label}
          </button>)}
      </div>
      <div className={styles.actions}>
        <button type="button" className={styles.primary} disabled={!paintChanged || Boolean(proposal) || savingDisabled} onClick={() => void save({
          action: "proposePaint", colors: currentPaint, revision: room.revision,
        }).then(result => { if (result?.proposal) { setPaint(null); setReviewId(result.proposal.id); } })}>Suggest colors</button>
        {paintChanged ? <button type="button" onClick={() => setPaint(null)}>Clear color preview</button> : null}
      </div>
    </section> : <section className={styles.controls} aria-label="Furniture catalog">
      <div className={styles.catalog}>
        {room.catalog.items.map(entry => <button type="button" key={entry.id} aria-pressed={entry.id === selectedId}
          onClick={() => { setSelectedId(entry.id); setTryOn(null); setNote(""); }}>
          <span>{entry.title}</span><small>{room.items.some(placed => placed.itemId === entry.id) ? "In your den" :
            entry.cost ? `${entry.cost} tokens` : "Free"}</small>
        </button>)}
      </div>
      {item && candidate ? <>
        <p className={styles.hint}>{item.surface === "shelf" ? "Drag it or pick a surface." : "Drag the item in the den or use the placement buttons."}</p>
        <div className={styles.actions} role="group" aria-label="Place selected item">
          {item.surface === "shelf" ? item.spots.map(spot => <button type="button" key={spot.id}
            aria-pressed={candidate.spot === spot.id} disabled={editorDisabled}
            onClick={() => void place(moveDenDraft(item, candidate, spot))}>{spot.label}</button>) :
            nudges.map(direction => <button type="button" key={direction.label} disabled={editorDisabled}
              onClick={() => void place(moveDenDraft(item, candidate, { x: candidate.x + direction.x, y: candidate.y + direction.y }))}>
              {direction.label}</button>)}
          {owned && tryOn && !equalDenPlacement(owned, tryOn) ? <button type="button" disabled={editorDisabled}
            onClick={() => void place(tryOn)}>Save this preview</button> : null}
        </div>
        <label>Finish <select value={candidate.finishId} disabled={editorDisabled}
          onChange={event => void place({ ...candidate, finishId: event.target.value })}>
          {Object.entries(room.catalog.finishes).map(([id, finish]) => <option key={id} value={id}>{finish.label}</option>)}
        </select></label>
        {!owned ? <button type="button" className={styles.primary}
          disabled={savingDisabled || Boolean(item.cost && (proposal || item.cost > room.tokens))}
          onClick={() => void save({ action: item.cost ? "proposePurchase" : "placeFree", placement: candidate, revision: room.revision })
            .then(result => {
              if (result) { setTryOn(null); setNote(item.cost ? "Your partner can review the exact preview before spending tokens." : "Added to your shared den.");
                if (item.cost && result.proposal) setReviewId(result.proposal.id); }
            })}>{item.cost ? `Propose purchase · ${item.cost} tokens` : "Place free item"}</button> : null}
      </> : null}
      {undo?.revision === room.revision ? <button type="button" disabled={savingDisabled} onClick={() => void save({
        action: "editItem", revision: undo.revision, placement: undo.previous,
      }).then(result => { if (result) { setUndo(null); setTryOn(null); setNote("Last edit undone."); } })}>Undo last saved move or finish</button> : null}
    </section>)}

    <p className={styles.notice} role="status">{busy ? "Saving…" : issue ?? notice ?? note}</p>
    {issue ? <button type="button" disabled={busy} onClick={() => void refresh()}>Refresh room</button> : null}
  </section>;
}
