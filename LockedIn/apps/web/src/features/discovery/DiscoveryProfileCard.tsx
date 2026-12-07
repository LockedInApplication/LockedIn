"use client";

import { useId, useState, type ReactNode } from "react";
import ProfileAvatar from "@/features/profile/ProfileAvatar";
import type { DiscoveryProfileInput } from "./discovery.types";
import { DiscoveryPhotoImage } from "./photos/DiscoveryPhotoGallery";
import common from "./discovery.module.scss";
import styles from "./discovery-profile-card.module.scss";
import { familyOptions, heightLabel, petOptions, photoPrompts, profileAnswers, writtenPrompts, type ProfileReply } from "./discovery-prompt";

export default function DiscoveryProfileCard({ profile, area, photoIds = [], photoFirst = false, ownerPreview = false, compact = false, primaryAction, onReply, children }: {
  profile: DiscoveryProfileInput; area?: string; photoIds?: string[]; photoFirst?: boolean; ownerPreview?: boolean; compact?: boolean; primaryAction?: ReactNode; onReply?: (target: ProfileReply) => void; children?: ReactNode;
}) {
  const photos = photoIds.slice(0, 3);
  const answers = profileAnswers(profile);
  const { heightCm, languages, pets, familyPlans } = profile.about ?? {};
  const avatar = <div className={styles.fallback}><ProfileAvatar name={profile.publicName} preset={profile.avatarPreset}/></div>;
  const photo = (id: string, index: number) => {
    const prompt = profile.photoPrompts?.find(item => item.photoId === id);
    return <div className={styles.visual}>
      <div className={styles.frame}>
        <DiscoveryPhotoImage key={id} id={id} className={styles.photo} alt={`Photo ${index + 1} of ${profile.publicName}`} fallback={avatar}/>
      </div>
      {prompt ? <p className={styles.caption}>{photoPrompts[prompt.key]}</p> : null}
      {onReply ? <button type="button" onClick={() => onReply({ photo: id })}>Reply to photo {index + 1}</button> : null}
    </div>;
  };
  const answerCard = (item: typeof answers[number]) => <section key={item.key} className={styles.prompt}>
    <h3>{writtenPrompts[item.key]}</h3><p className={common.quote}>{item.answer}</p>
    {onReply ? <button type="button" onClick={() => onReply({ prompt: item.key })}>Reply to this answer</button> : null}
  </section>;
  const identity = <div className={styles.identity}>
    <ProfileAvatar name={profile.publicName} preset={profile.avatarPreset}/>
    <div><h2>{profile.publicName}</h2>{area ? <p className={common.muted}>{area}</p> : null}</div>
  </div>;
  const intention = <p className={styles.intention}>{profile.intention === "LONG_TERM" ? "Looking for a long-term relationship" : "Open to a long-term relationship"}</p>;
  const details = <>
      {profile.bio || heightCm || languages?.length || pets || familyPlans ? <section><h3>About me</h3>
        {profile.bio ? <p className={common.quote}>{profile.bio}</p> : null}
        <ul className={styles.interests}>
          {heightCm ? <li>{heightCm} cm · {heightLabel(Math.round(heightCm / 2.54))}</li> : null}
          {languages?.length ? <li>Speaks {languages.join(", ")}</li> : null}
          {pets ? <li>{petOptions[pets]}</li> : null}
          {familyPlans ? <li>{familyOptions[familyPlans]}</li> : null}
        </ul>
      </section> : null}
      {profile.interests.length ? <div><h3>Interests</h3><ul className={styles.interests}>{profile.interests.map((interest, i) => <li key={i}>{interest}</li>)}</ul></div> : null}
      {profile.pace ? <div><h3>Communication pace</h3><p className={common.quote}>{profile.pace}</p></div> : null}
  </>;

  if (compact) return <div className={`${styles.ownerPreview} ${styles.compact}`} data-has-photos={photos.length > 0 || undefined}>
    <div className={`${styles.ownerDetails} ${styles.compactHeading}`}>{identity}{intention}{primaryAction}</div>
    {photos.length ? <PublishedPhotos photos={photos} profile={profile} fallback={avatar} onReply={onReply}/> : null}
    <div className={styles.ownerDetails}>{details}{answers.map(answerCard)}{children}</div>
  </div>;

  if (ownerPreview) return <div className={styles.ownerPreview} data-has-photos={photos.length > 0 || undefined}>
    <div className={styles.ownerDetails}>{identity}{intention}{details}{answers.map(answerCard)}{children}</div>
    {photos.length ? <PublishedPhotos photos={photos} profile={profile} fallback={avatar}/> : null}
  </div>;

  return <div className={styles.story} data-photo-first={photoFirst || undefined}>
      {photoFirst && photos[0] ? photo(photos[0], 0) : null}
      {identity}{intention}
      {!photoFirst && photos[0] ? photo(photos[0], 0) : null}
      {answers[0] ? answerCard(answers[0]) : null}
      {details}
      {[1, 2].map(index => <div className={styles.storyPart} key={index}>
        {photos[index] ? photo(photos[index], index) : null}
        {answers[index] ? answerCard(answers[index]) : null}
      </div>)}
      {children}
  </div>;
}

function PublishedPhotos({ photos, profile, fallback, onReply }: { photos: string[]; profile: DiscoveryProfileInput; fallback: ReactNode; onReply?: (target: ProfileReply) => void }) {
  const [index, setIndex] = useState(0);
  const active = Math.min(index, photos.length - 1);
  const photoId = photos[active];
  const photoRegion = useId();
  const prompt = profile.photoPrompts?.find(item => item.photoId === photoId);
  return <section className={styles.ownerGallery} aria-label="Published photos">
    <div id={photoRegion} className={styles.ownerPhotoFrame}>
      <DiscoveryPhotoImage key={photoId} id={photoId} className={styles.photo} alt={`Photo ${active + 1} of ${profile.publicName}`} fallback={fallback}/>
    </div>
    {prompt ? <p className={styles.caption}>{photoPrompts[prompt.key]}</p> : null}
    <div className={styles.photoBar}>
      <span role="status">Photo {active + 1} of {photos.length}</span>
      {photos.length > 1 ? <div className={styles.photoPages} role="group" aria-label="Choose a published photo">
        {photos.map((id, i) => <button key={id} type="button" aria-label={`Show photo ${i + 1}`} aria-controls={photoRegion}
          aria-pressed={i === active} onClick={() => setIndex(i)}>{i + 1}</button>)}
      </div> : null}
    </div>
    {onReply ? <button type="button" onClick={() => onReply({ photo: photoId })}>Reply to photo {active + 1}</button> : null}
  </section>;
}
