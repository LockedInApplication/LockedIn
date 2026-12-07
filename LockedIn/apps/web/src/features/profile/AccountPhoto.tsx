"use client";

import { useRef, useState } from "react";
import ProfileAvatar from "./ProfileAvatar";
import { useMemberAccountPhoto } from "./use-account-photo";
import styles from "./profile.module.scss";

export function AccountProfileAvatar({ name, preset }: { name: string; preset?: string }) {
  const photo = useMemberAccountPhoto();
  return <ProfileAvatar name={name} preset={preset} photoUrl={photo?.url} />;
}

export function AccountPhotoControls() {
  const photo = useMemberAccountPhoto();
  const input = useRef<HTMLInputElement>(null);
  const [notice, setNotice] = useState("");
  if (!photo) return null;
  return <>
    <div className={styles.accountPhotoControls}>
      <input ref={input} type="file" hidden accept="image/jpeg,image/png,image/webp" onChange={async event => {
        const file = event.currentTarget.files?.[0];
        event.currentTarget.value = "";
        if (!file) return;
        setNotice("");
        if (await photo.update(file)) setNotice("Account photo saved.");
      }} />
      <button type="button" disabled={!photo.ready || photo.busy} onClick={() => input.current?.click()}>
        {photo.hasPhoto ? "Replace account photo" : "Upload account photo"}
      </button>
      {photo.hasPhoto ? <button type="button" disabled={photo.busy} onClick={async () => {
        if (!window.confirm("Remove your account photo and use your avatar preset instead?")) return;
        setNotice("");
        if (await photo.update()) setNotice("Account photo removed.");
      }}>Remove account photo</button> : null}
      {!photo.ready && photo.error ? <button type="button" onClick={photo.retry}>Retry loading photo</button> : null}
    </div>
    {photo.error ? <p role="alert">{photo.error}</p> : null}
    <p role="status">{photo.busy ? "Updating your account photo…" : notice}</p>
  </>;
}
