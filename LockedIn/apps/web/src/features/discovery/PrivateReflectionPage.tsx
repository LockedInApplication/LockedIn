"use client";
import {useCallback,useState} from "react";
import DiscoveryShell,{useDiscovery} from "./DiscoveryShell";
import {discoveryRequest} from "./discovery.client";
import {useDiscoveryResource} from "./use-discovery-resource";
import type {PrivateReflectionView} from "./discovery.types";
import styles from "./discovery.module.scss";
import reflection from "./private-reflection.module.scss";
export default function PrivateReflectionPage(){return <DiscoveryShell><Reflection/></DiscoveryShell>;}
function Reflection(){
  const {userId,leave,busy}=useDiscovery(),load=useCallback((signal:AbortSignal)=>discoveryRequest<PrivateReflectionView>(userId,"/api/discovery/reflection",{signal}),[userId]);
  const resource=useDiscoveryResource(userId,"reflection",load);
  return <div className={reflection.page}>
    <button type="button" className={reflection.back} disabled={busy} onClick={()=>void leave("/profile")}>← Profile</button>
    <header className={reflection.heading}>
      <p className={reflection.privacy}>Only you</p><h1>Private reflection</h1>
      <p id="reflection-privacy">This reflection is never published or shared.</p>
    </header>
    {resource.error?<div role="alert"><p>{resource.error}</p><button type="button" onClick={resource.retry}>Try again</button></div>:null}
    {!resource.value&&!resource.error?<p role="status">Loading your reflection…</p>:null}
    {resource.value?<ReflectionEditor key={`${userId}:${resource.value.revision}`} initial={resource.value} onSaved={resource.install}/>:null}
  </div>;
}
function ReflectionEditor({initial,onSaved}:{initial:PrivateReflectionView;onSaved:(value:PrivateReflectionView)=>void}){
  const {userId,setDirty,busy,setBusy}=useDiscovery(),[text,setText]=useState(initial.text),[notice,setNotice]=useState("");
  const save=async()=>{setBusy(true);try{const value=await discoveryRequest<PrivateReflectionView>(userId,"/api/discovery/reflection",{method:"PUT",body:JSON.stringify({text,revision:initial.revision})});setDirty(false);onSaved(value);}catch(error){setNotice(error instanceof Error?error.message:"Please try again.");}finally{setBusy(false);}};
  return <form className={`${reflection.editor} ${styles.form}`} onSubmit={event=>{event.preventDefault();void save();}}>
    <div className={reflection.prompt}><p className={styles.eyebrow}>A moment to reflect</p><h2 id="reflection-question">What would you like to bring to a relationship?</h2></div>
    <label>Your private reflection<textarea rows={7} aria-describedby="reflection-question reflection-privacy" value={text} disabled={busy} maxLength={4000}
      onChange={event=>{setText(event.target.value);setDirty(event.target.value!==initial.text);}}/></label>
    <div className={reflection.footer}>
      <button type="submit" className={styles.primary} disabled={busy||text===initial.text}>{busy?"Saving…":"Save only for me"}</button>
      {initial.revision>0?<p className={styles.muted}>Your saved reflection is private.</p>:null}
    </div>
    {notice?<p role="alert">{notice}</p>:null}
  </form>;
}
