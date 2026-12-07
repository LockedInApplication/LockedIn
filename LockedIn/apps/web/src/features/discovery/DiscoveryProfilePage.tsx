"use client";
import {useCallback,useEffect,useRef,useState} from "react";
import {discoveryVisibilityAnchor} from "@/features/journey/journey.navigation";
import DiscoveryShell,{useDiscovery} from "./DiscoveryShell";
import {discoveryRequest} from "./discovery.client";
import {useDiscoveryResource} from "./use-discovery-resource";
import type {OwnDiscoveryProfile,DiscoveryProfileInput} from "./discovery.types";
import DiscoveryProfileEditor from "./DiscoveryProfileEditor";
import DiscoveryProfileCard from "./DiscoveryProfileCard";
import DiscoveryPhotoEditor from "./photos/DiscoveryPhotoEditor";
import DiscoveryMatchPreferences from "./DiscoveryMatchPreferences";
import styles from "./discovery.module.scss";
export default function DiscoveryProfilePage(){return <DiscoveryShell><ProfileEditor/></DiscoveryShell>;}
function ProfileEditor(){
  const {userId,me,setDirty,dirty,setBusy,busy}=useDiscovery(),[notice,setNotice]=useState(""),[editing,setEditing]=useState(false),[manageMatching,setManageMatching]=useState(false);
  const load=useCallback((signal:AbortSignal)=>discoveryRequest<OwnDiscoveryProfile>(userId,"/api/discovery/profile",{signal}),[userId]);
  const own=useDiscoveryResource(userId,"profile",load);
  const [backStep,setBackStep]=useState<"draft"|"matching"|null>(null);
  const setupHeading=useRef<HTMLHeadingElement>(null);
  const visibilityControls=useRef<HTMLDivElement>(null);
  const [focusPhotos,setFocusPhotos]=useState(false);
  const hasProfile=!!own.value;
  useEffect(()=>{
    if (!hasProfile || manageMatching || window.location.hash!==`#${discoveryVisibilityAnchor}`) return;
    visibilityControls.current?.focus({preventScroll:true});
    visibilityControls.current?.scrollIntoView({block:"start",behavior:"instant"});
  },[hasProfile,manageMatching]);
  const save=async(draft:DiscoveryProfileInput)=>{setBusy(true);try{own.install(await discoveryRequest(userId,"/api/discovery/profile",{method:"PUT",body:JSON.stringify({...draft,revision:own.value!.revision})}));setNotice("Private draft saved. It has not been published.");setDirty(false);}finally{setBusy(false);}};
  const publish=async()=>{setBusy(true);try{own.install(await discoveryRequest(userId,"/api/discovery/profile/publish",{method:"POST",body:JSON.stringify({draftRevision:own.value!.revision,adultAttested:true})}));setNotice("Profile published. Your earlier invitations keep their send-time information.");setDirty(false);setEditing(false);}finally{setBusy(false);}};
  const visibility=async(paused:boolean)=>{setBusy(true);try{own.install(await discoveryRequest(userId,"/api/discovery/profile/visibility",{method:"POST",body:JSON.stringify({paused})}));setNotice(paused?"Discovery paused. Existing conversations remain available.":"Discovery visibility resumed.");}catch(error){setNotice(error instanceof Error?error.message:"Please try again.");}finally{setBusy(false);}};
  const canManage=me.canManageProfile??me.canDiscover;
  const hasPhotoEditor=!!(canManage&&me.photos?.enabled&&me.photos.configured)||!!own.value?.draft?.photoIds?.length||!!own.value?.published?.photoIds?.length;
  const hasMatchingSettings=!!(me.matching&&(me.canDiscover||me.matching.complete)||me.hasSavedMatchingSettings);
  const published=own.value?.published;
  const viewing=!!published&&canManage&&!editing;
  const showPhotos=!!(me.photos?.enabled&&me.photos.configured);
  const previewArea=me.location?.required?me.location.areaId:published?.areaId;
  const worldwide=me.location?.mode==="worldwide";
  const needsLocation=me.location?.required&&!(worldwide?me.location.expiresAt:previewArea);
  const paused=!!own.value?.paused;
  const suspended=!!own.value?.suspended;
  const lockedPause=!!published&&paused&&me.discoveryLockedIn;
  const guided=!!own.value&&canManage&&!published&&!own.value.suspended&&!own.value.paused;
  const needsMatching=!!me.matching&&!me.matching.complete;
  const step=!own.value?.draft||backStep==="draft"?"draft":needsMatching||backStep==="matching"?"matching":"review";
  useEffect(()=>{
    if(guided)setupHeading.current?.focus();
  },[guided,step]);
  useEffect(()=>{
    if(!focusPhotos||viewing)return;
    const heading=document.getElementById("discovery-photos-heading");
    heading?.focus({preventScroll:true});
    heading?.scrollIntoView({block:"start"});
    setFocusPhotos(false);
  },[focusPhotos,viewing]);
  if(guided&&own.value){
    const stepNumber=step==="draft"?1:step==="matching"?2:me.matching?3:2;
    const total=me.matching?3:2;
    const title=step==="draft"?"Create your profile":step==="matching"?"Set private preferences":"Preview and publish";
    return <>
      <p className={styles.eyebrow}>Discover setup · Step {stepNumber} of {total}</p>
      <h1 ref={setupHeading} tabIndex={-1}>{title}</h1>
      {step==="matching"?<>
        <p>Your birthday and preferences won’t appear on your profile.</p>
        <DiscoveryMatchPreferences onSaved={value=>{if(value.settings)setBackStep(null);}}/>
      </>:<>
        {step==="review"?<DiscoveryPhotoEditor profile={own.value} install={own.install}/>:null}
        <DiscoveryProfileEditor key={`${step}:${own.value.revision}:${worldwide}`} mode={step}
          initial={own.value} areas={me.areas} onDirty={setDirty} onSave={async draft=>{await save(draft);setBackStep(null);}}
          onPublish={publish} externallyBusy={busy} localDiscovery={me.location?.required} worldwideDiscovery={worldwide}/>
      </>}
      {step!=="draft"?<div className={styles.actions}><button type="button" disabled={busy||dirty} onClick={()=>setBackStep(step==="review"&&me.matching?"matching":"draft")}>Back</button></div>:null}
    </>;
  }
  if(manageMatching)return <><h1>Discovery matching</h1><DiscoveryMatchPreferences onCancel={()=>setManageMatching(false)} onSaved={value=>{setManageMatching(false);setNotice(value.settings?"Matching preferences saved.":"Matching setup removed. Existing chats are unchanged.");}}/></>;
  return <><header className={styles.discoverHeading}>
    <p className={styles.eyebrow}>Public profile</p>
    <h1>{viewing?"My Discovery profile":"Edit Discovery profile"}</h1>
    <p>Choose what people can see in Discover. Your account settings stay separate.</p>
  </header>{notice?<p role="status" className={styles.notice}>{notice}</p>:null}{own.error?<p role="alert">{own.error}<button onClick={own.retry}>Try again</button></p>:null}{!own.value&&!own.error?<p role="status">Loading your profile…</p>:null}{own.value?<>
    {viewing&&published?<section className={`${styles.personDetail} ${styles.ownerPreviewPanel}`} aria-label="Published Discovery profile">
      <p className={styles.eyebrow}>Published preview</p>
      <DiscoveryProfileCard key={own.value.publicationVersion} ownerPreview profile={published} area={worldwide?"Nearby":me.areas.find(area=>area.id===previewArea)?.label} photoIds={showPhotos?published.photoIds:undefined}/>
    </section>:null}
    {hasPhotoEditor||hasMatchingSettings||published&&canManage?<section className={`${styles.card} ${styles.ownerSettings}`} aria-labelledby="owner-settings-title">
      <h2 id="owner-settings-title">Profile settings</h2>
      <div className={styles.actions}>
        {hasPhotoEditor?<button type="button" disabled={busy} onClick={()=>{setEditing(true);setFocusPhotos(true);}}>Manage profile photos</button>:null}
        {hasMatchingSettings?<button type="button" disabled={busy||dirty} onClick={()=>setManageMatching(true)}>Matching preferences</button>:null}
        {published&&canManage?<button type="button" disabled={busy||dirty} onClick={()=>setEditing(viewing)}>{viewing?"Edit profile":"View published profile"}</button>:null}
      </div>
    </section>:null}
    <div className={styles.ownerVisibility} id={discoveryVisibilityAnchor} ref={visibilityControls}
      role="group" aria-labelledby="owner-visibility-title" tabIndex={-1}>
      <div className={styles.ownerVisibilityCopy}>
        <div className={styles.ownerVisibilityTitle}>
          <h2 id="owner-visibility-title">Discovery visibility</h2>
          <span className={styles.status} data-inactive={!published||paused||suspended||undefined}>
            {suspended ? "Unavailable" : published ? paused ? "Paused" : "Published" : "Not published"}
          </span>
        </div>
        <p>{suspended?"Your profile is currently unavailable in Discover.":lockedPause?"Your profile is hidden from Discover while you’re locked in.":paused?"Your profile is hidden from Discover.":!published?"Your draft stays private until you publish it.":me.matching&&!me.matching.complete?"Complete matching setup to appear in Discover.":needsLocation?"Confirm your location in Discover to appear nearby.":"Eligible people can find your published profile in Discover."}</p>
        {published&&paused&&!suspended?<p>Existing connections can still see your published profile.</p>:null}
      </div>
      <div className={`${styles.actions} ${styles.ownerVisibilityActions}`}>
        {published&&!lockedPause?<button type="button" disabled={busy||dirty||(paused&&!me.canDiscover)} onClick={()=>void visibility(!paused)}>
          {paused?"Resume visibility":"Pause discovery"}
        </button>:null}
      </div>
    </div>
    {!viewing?<>
    {canManage?<DiscoveryProfileEditor key={`${own.value.revision}:${own.value.publicationVersion}:${worldwide}`} initial={own.value} areas={me.areas} onDirty={setDirty} onSave={save} onPublish={publish} externallyBusy={busy} localDiscovery={me.location?.required} worldwideDiscovery={worldwide}/>:<section className={styles.card}><p>New discovery is unavailable for this account. You can still pause an existing publication. Existing connections may see its published information.</p></section>}
    <DiscoveryPhotoEditor profile={own.value} install={own.install}/>
    </>:null}
  </>:null}</>;
}
