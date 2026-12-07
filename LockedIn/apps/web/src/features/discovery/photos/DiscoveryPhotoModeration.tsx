"use client";
import { useCallback, useRef, useState } from "react";
import { useDiscovery } from "../DiscoveryShell";
import { discoveryRequest } from "../discovery.client";
import type { PageOf } from "../discovery.types";
import { useDiscoveryResource } from "../use-discovery-resource";
import { DiscoveryPhotoImage } from "./DiscoveryPhotoGallery";
import type { PhotoReview } from "./discovery-photo.types";
import common from "../discovery.module.scss";
import styles from "./discovery-photo.module.scss";
import moderation from "../moderation.module.scss";
import { moderationLabel, ModerationTime } from "../ModerationEvidence";

type Action = "APPROVE" | "REJECT" | "REMOVE";
function ScreeningDetails({ screening }: Pick<PhotoReview, "screening">) {
  const formatLabel = ({name, parent, confidence}: NonNullable<PhotoReview["screening"]>["labels"][number]) =>
    `${name}${parent ? ` (${parent})` : ""} · ${confidence.toLocaleString(undefined, { maximumFractionDigits: 2 })}% confidence`;
  return <details><summary>Automated screening details</summary>
    {screening ? <>
      <p>Provider result: {screening.providerStatus ?? "not recorded"}{screening.policyVersion ? ` · Policy: ${screening.policyVersion}` : ""}.</p>
      {screening.triggers.length ? <ul>{screening.triggers.map(({ rule, label }, index) => <li key={index}>{rule}{label ? `: ${formatLabel(label)}` : "."}</li>)}</ul>
        : <p>No rule trigger can be identified from the saved screening details.</p>}
      {screening.labels.length ? <details><summary>All provider labels</summary><ul>{screening.labels.map((label, index) => <li key={index}>{formatLabel(label)}</li>)}</ul></details> : null}
    </> : <p>No completed screening details are available for this record.</p>}
  </details>;
}

export default function DiscoveryPhotoModeration() {
  const { userId, me, setBusy, busy } = useDiscovery();
  const [before, setBefore] = useState<string | null>(null), [open, setOpen] = useState("");
  const [reason, setReason] = useState(""), [notice, setNotice] = useState(""), [error, setError] = useState("");
  const pending = useRef(false), attempts = useRef(new Map<string, string>());
  const load = useCallback((signal: AbortSignal) => discoveryRequest<PageOf<PhotoReview>>(userId, `/api/discovery/moderation/photos${before ? `?before=${encodeURIComponent(before)}` : ""}`, { signal }), [userId, before]);
  const resource = useDiscoveryResource(userId, me.canModerate ? `photos:${before ?? ""}` : "", load);
  if (!me.canModerate) return null;
  async function act(photo: PhotoReview, action: Action) {
    if (busy || pending.current || !reason.trim() || !window.confirm(`${action === "REMOVE" ? "Remove this photo from Discover" : `${action === "APPROVE" ? "Approve" : "Reject"} this photo`}? Your decision and reason will be recorded.`)) return;
    pending.current = true; setBusy(true); setError(""); setNotice("");
    try {
      const body = { action, reason: reason.trim(), decisionRevision: photo.decisionRevision };
      const key = `${photo.id}:${JSON.stringify(body)}`;
      const requestId = attempts.current.get(key) ?? crypto.randomUUID(); attempts.current.set(key, requestId);
      await discoveryRequest(userId, `/api/discovery/moderation/photos/${photo.id}/review`, { method: "POST", body: JSON.stringify({ ...body, requestId }) });
      setOpen(""); setReason(""); setNotice("Decision saved. Approval does not publish the photo."); resource.retry();
    } catch (cause) { setError(cause instanceof Error ? cause.message : "Could not save the review."); }
    finally { pending.current = false; setBusy(false); }
  }
  return <section aria-labelledby="photo-review-title" className={moderation.queue}>
    <header className={moderation.queueHeading}><h2 id="photo-review-title">Photo review queue</h2><p>Flagged photos, appeals, and reports. Open a preview only when you need to review it.</p></header>
    {error || resource.error ? <p role="alert">{error || resource.error}</p> : null}
    {notice ? <p role="status">{notice}</p> : null}
    {!resource.value && !resource.error ? <p role="status">Loading photo reviews…</p> : null}
    {resource.value?.items.length === 0 ? <p className={moderation.card}>No photos to review.</p> : null}
    {resource.value?.items.map(photo => <article key={photo.id} className={moderation.card}>
      <header className={moderation.cardHeading}><h3>{photo.appealed ? "Appeal" : photo.reported ? "Reported photo" : "Photo check"}</h3>
        <span className={moderation.badge}>{photo.removed ? "Removed from Discover" : moderationLabel(photo.state)}</span></header>
      {photo.reason ? <p>{photo.reason}</p> : null}
      {photo.failedJobs.length ? <p role="status">Worker needs attention: {photo.failedJobs.join(", ")}.</p> : null}
      {open === photo.id ? <div className={moderation.reviewBody}>
        {photo.canPreview ? <DiscoveryPhotoImage key={`${photo.id}:${photo.decisionRevision}`} id={photo.id} kind="review" className={styles.preview} alt="Restricted photo evidence" fallback={<p>Preview is unavailable.</p>}/> : <p>No preview is available for this record.</p>}
        <ScreeningDetails screening={photo.screening}/>
        {photo.canApprove || (!photo.removed && photo.reported) ? <label className={moderation.decisionReason}>Decision reason<textarea disabled={busy} maxLength={1000} value={reason} onChange={event => setReason(event.target.value)}/></label> : null}
        <div className={styles.actions}>
          {photo.canApprove ? <><button disabled={busy || !reason.trim()} onClick={() => void act(photo, "APPROVE")}>Approve</button><button disabled={busy || !reason.trim()} onClick={() => void act(photo, "REJECT")}>Reject</button></> : null}
          {!photo.removed && photo.reported ? <button className={common.danger} disabled={busy || !reason.trim()} onClick={() => void act(photo, "REMOVE")}>Remove photo</button> : null}
          <button disabled={busy} onClick={() => { setOpen(""); setReason(""); }}>Close review</button>
        </div>
        <details className={moderation.audit}><summary>Photo audit history</summary>{photo.audits.length ? <ul>{photo.audits.map((audit, index) => <li key={`${audit.createdAt}:${index}`}>
          {moderationLabel(audit.action)} · <ModerationTime date={audit.createdAt}/>{audit.reason ? <> · {audit.reason}</> : null}
        </li>)}</ul> : <p>No audit entries yet.</p>}</details>
      </div> : <button disabled={busy} onClick={() => { setOpen(photo.id); setReason(""); }}>{photo.canPreview ? "Open preview" : "Open record"}</button>}
    </article>)}
    <div className={styles.actions}>
      <button disabled={busy} onClick={() => { setOpen(""); resource.retry(); }}>Refresh queue</button>
      {before ? <button disabled={busy} onClick={() => { setOpen(""); setBefore(null); }}>Latest photos</button> : null}
      {resource.value?.nextCursor ? <button disabled={busy} onClick={() => { setOpen(""); setBefore(resource.value!.nextCursor); }}>Older photos</button> : null}
    </div>
  </section>;
}
