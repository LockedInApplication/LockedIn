"use client";
import {useCallback,useRef,useState} from "react";
import DiscoveryShell,{useDiscovery} from "./DiscoveryShell";
import {discoveryRequest} from "./discovery.client";
import {useDiscoveryResource} from "./use-discovery-resource";
import type {PageOf} from "./discovery.types";
import styles from "./discovery.module.scss";
import DiscoveryPhotoModeration from "./photos/DiscoveryPhotoModeration";
import ModerationEvidence,{moderationLabel,ModerationTime} from "./ModerationEvidence";
import moderation from "./moderation.module.scss";
type Report={id:string;sourceType?:string;createdAt?:string;reason:string;detail:string|null;evidence:unknown;profileId:string|null;suspended:boolean;resolvedAt:string|null;audits:{id:string;action:string;createdAt:string}[]};
export default function DiscoveryModerationPage(){return <DiscoveryShell><Moderation/></DiscoveryShell>;}
function Moderation(){
  const {me,busy}=useDiscovery(),[tab,setTab]=useState<"reports"|"photos">("reports");
  if(!me.canModerate)return <section className={styles.card}><h1>Moderator access required.</h1><p>Report evidence is restricted to assigned moderators.</p></section>;
  return <div className={moderation.workspace}>
    <header className={moderation.heading}><p className={styles.eyebrow}>Restricted operator area</p><h1>Discovery moderation</h1>
      <p>Decisions are audited. Keep report evidence out of public conversations.</p></header>
    <nav className={moderation.tabs} aria-label="Moderation tools">
      <button type="button" disabled={busy} aria-pressed={tab==="reports"} onClick={()=>setTab("reports")}>Reports</button>
      <button type="button" disabled={busy} aria-pressed={tab==="photos"} onClick={()=>setTab("photos")}>Photo review</button>
    </nav>
    {tab==="photos"?<DiscoveryPhotoModeration/>:<Reports/>}
  </div>;
}
function Reports(){
  const {userId,me,busy,setBusy}=useDiscovery(),[before,setBefore]=useState<string|null>(null),[message,setMessage]=useState("");
  const requests=useRef(new Map<string,string>());
  const load=useCallback((signal:AbortSignal)=>discoveryRequest<PageOf<Report>>(userId,`/api/discovery/moderation/reports${before?`?before=${before}`:""}`,{signal}),[userId,before]);
  const resource=useDiscoveryResource(userId,me.canModerate?`reports:${before??""}`:"",load);
  const act=async(report:Report,action:"DISMISS"|"SUSPEND"|"RESTORE")=>{if(!window.confirm(`${action.toLowerCase()} this account/report? Existing shared spaces will not end. Closed chats will not reopen.`))return;setBusy(true);try{const key=`${report.id}:${action}`;if(!requests.current.has(key))requests.current.set(key,crypto.randomUUID());await discoveryRequest(userId,action==="RESTORE"?`/api/discovery/moderation/reports/${report.id}/restore-account`:`/api/discovery/moderation/reports/${report.id}/review`,{method:"POST",body:JSON.stringify({...(action==="RESTORE"?{}:{action}),requestId:requests.current.get(key)})});setMessage("Moderation action saved and audited.");resource.retry();}catch(error){setMessage(error instanceof Error?error.message:"Please try again.");}finally{setBusy(false);}};
  if(!me.canModerate)return <section className={styles.card}><h1>Moderator access required.</h1><p>Report evidence is restricted to assigned moderators.</p></section>;
  return <section className={moderation.queue} aria-labelledby="report-review-title">
    <h2 id="report-review-title">Report review</h2>
    {message?<p role="status">{message}</p>:null}
    {resource.error?<div role="alert"><p>{resource.error}</p><button type="button" disabled={busy} onClick={resource.retry}>Try again</button></div>:null}
    {!resource.value&&!resource.error?<p role="status">Loading reports…</p>:null}
    {resource.value?.items.map(report=><article className={moderation.card} key={report.id}>
      <header className={moderation.cardHeading}><div>
        <h3>{moderationLabel(report.reason)}</h3>
        <div className={moderation.meta}>{report.sourceType?<span>{moderationLabel(report.sourceType)}</span>:null}{report.createdAt?<ModerationTime date={report.createdAt}/>:null}</div>
      </div><span className={moderation.badge}>{report.resolvedAt?"Reviewed":"Awaiting review"}</span></header>
      {report.detail?<div className={moderation.evidenceQuote}><h4>Reporter’s note</h4><p>{report.detail}</p></div>:null}
      <ModerationEvidence evidence={report.evidence}/>
      <div className={styles.actions}>
        {!report.resolvedAt?<><button type="button" disabled={busy} onClick={()=>void act(report,"DISMISS")}>Dismiss report</button><button type="button" className={styles.danger} disabled={busy} onClick={()=>void act(report,"SUSPEND")}>Suspend account access</button></>:null}
        {report.suspended?<button type="button" disabled={busy} onClick={()=>void act(report,"RESTORE")}>Restore account access</button>:null}
      </div>
      <details className={moderation.audit}><summary>Audit history</summary>{report.audits.length?<ul>{report.audits.map(audit=><li key={audit.id}>{moderationLabel(audit.action)} · <ModerationTime date={audit.createdAt}/></li>)}</ul>:<p>No audit entries yet.</p>}</details>
    </article>)}
    {resource.value?.items.length===0?<p className={moderation.card}>No reports to review.</p>:null}
    {before||resource.value?.nextCursor?<div className={styles.actions}>{before?<button type="button" disabled={busy} onClick={()=>setBefore(null)}>Latest reports</button>:null}{resource.value?.nextCursor?<button type="button" disabled={busy} onClick={()=>setBefore(resource.value!.nextCursor)}>Older reports</button>:null}</div>:null}
  </section>;
}
