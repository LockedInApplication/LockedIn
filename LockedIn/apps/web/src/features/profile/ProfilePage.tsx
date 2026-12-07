"use client";
import { useCallback, useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { authClient } from "@/utils/authCLient";
import { useProfile } from "./use-profile";
import { AccountPhotoControls, AccountProfileAvatar } from "./AccountPhoto";
import ProfileDetails from "./ProfileDetails";
import ProfileSecurity from "./ProfileSecurity";
import ProfileNotifications from "./ProfileNotifications";
import ProfileMatchingSettings from "./ProfileMatchingSettings";
import ProfileSettingRow from "./ProfileSettingRow";
import ProfileDeletion from "./ProfileDeletion";
import ProfileTogetherReporting from "./ProfileTogetherReporting";
import InvitationBlocks from "@/features/invitations/InvitationBlocks";
import styles from "./profile.module.scss";
import { useProfileLeaveGuard } from "./use-profile-leave-guard";
import ConfirmDialog from "@/components/ConfirmDialog";
import MemberChrome from "@/features/journey/components/MemberChrome";
import { togetherReportingProfileAnchor, togetherReportingProfileHref } from "@/features/journey/journey.navigation";
import { notificationDestination } from "@/features/notifications";
import { discoveryRequest } from "@/features/discovery/discovery.client";
import type { DiscoveryMe } from "@/features/discovery/discovery.types";
import { useDiscoveryResource } from "@/features/discovery/use-discovery-resource";
const ignoreActivity = () => {};
const sections = [
  ["profile-shortcuts", "Personal settings"],
  ["profile-details", "Your details"],
  ["profile-security", "Account security"],
  ["profile-notifications", "Notifications"],
  ["profile-privacy", "Privacy & safety"],
] as const;
const profileSignInPath = () => `/login?returnTo=${encodeURIComponent(
  window.location.hash === `#${togetherReportingProfileAnchor}` ? togetherReportingProfileHref : "/profile",
)}`;

export default function ProfilePage() {
  const session = authClient.useSession();
  const router = useRouter();
  useEffect(() => {
    if (!session.isPending && !session.data?.user)
      router.replace(profileSignInPath());
  }, [session.isPending, session.data?.user, router]);
  if (session.isPending || !session.data?.user)
    return (
      <main className={styles.page}>
        <p role="status">Loading your profile…</p>
      </main>
    );
  return (
    <AccountProfile key={session.data.user.id} userId={session.data.user.id} name={session.data.user.name || "Your account"} />
  );
}
function AccountProfile({ userId, name }: { userId: string; name: string }) {
  const { profile, setProfile, error, retry } = useProfile(userId);
  const ready = !!profile;
  // Profile is loaded after navigation, so a direct section link may initially have no target.
  useEffect(() => {
    if (!ready) return;
    const id = window.location.hash.slice(1);
    if (id !== togetherReportingProfileAnchor && !sections.some(([section]) => section === id)) return;
    document.getElementById(id)?.scrollIntoView();
  }, [ready]);
  const [dirty, setDirty] = useState<Record<string, boolean>>({}),
    [signOutError, setSignOutError] = useState("");
  const router = useRouter();
  const expired = useCallback(() => router.replace(profileSignInPath()), [router]);
  const readAccess = useCallback((signal: AbortSignal) => discoveryRequest<DiscoveryMe>(userId, "/api/discovery/me", { signal }), [userId]);
  const access = useDiscoveryResource(userId, "profile-links", readAccess).value;
  const updateDirty = useCallback(
    (section: string, value: boolean) =>
      setDirty((old) =>
        old[section] === value ? old : { ...old, [section]: value },
      ),
    [],
  );
  const hasDirty = Object.values(dirty).some(Boolean);
  const { confirmLeave, resetApproval, allowLeave, dialog } =
    useProfileLeaveGuard(hasDirty);
  const leave = async (path: string) => {
    if (!await confirmLeave()) return false;
    router.push(path);
    return true;
  };
  const openReportingNotice = async () => {
    if (!await confirmLeave()) return;
    // Open the public notice at the top rather than reusing Profile’s scroll position.
    window.location.assign("/privacy");
  };
  const signOut = async () => {
    if (!(await confirmLeave())) return;
    setSignOutError("");
    try {
      const result = await authClient.signOut();
      if (result.error) throw Error("Unable to sign out. Please try again.");
      router.replace("/login");
    } catch (e) {
      resetApproval();
      setSignOutError(e instanceof Error ? e.message : "Unable to sign out.");
    }
  };
  return (
    <MemberChrome className={styles.page} userId={userId} user={{ name: profile?.displayName || name, avatarPreset: profile?.avatarPreset }}
      onNavigate={leave} onSignOut={signOut} onOpenNotification={item=>leave(notificationDestination(item))} onActivity={ignoreActivity} onExpired={expired}>
      <main className={styles.main}>
        {signOutError ? <p role="alert">{signOutError}</p> : null}
        {error ? (
          <div role="alert">
            <p>{error}</p>
            <button type="button" onClick={retry}>
              Try again
            </button>
          </div>
        ) : null}
        {!profile && !error ? (
          <p role="status">Loading your settings…</p>
        ) : null}
        {profile ? (
          <>
            <header className={styles.intro}>
              <AccountProfileAvatar
                name={profile.displayName}
                preset={profile.avatarPreset}
              />
              <div>
                <p className={styles.eyebrow}>Private account</p>
                <h1>Profile &amp; settings</h1>
                <p>Manage your account details, notifications, and privacy.</p>
                <AccountPhotoControls />
              </div>
            </header>
            <div className={styles.layout}>
              <nav className={styles.sectionNav} aria-label="Profile sections">
                <p className={styles.eyebrow}>On this page</p>
                <ul role="list">{sections.map(([id, label]) => <li key={id}><a href={`#${id}`}>{label}</a></li>)}</ul>
              </nav>
              <div className={styles.settings}>
                <section className={`${styles.card} ${styles.shortcutsCard}`} aria-labelledby="profile-shortcuts">
                  <h2 id="profile-shortcuts" tabIndex={-1}>Personal settings</h2>
                  <p>Your account and your published Discovery profile are separate.</p>
                  <ul className={styles.settingList} role="list">
                    <ProfileSettingRow title="Private reflection" description="Only you can see what you write." onOpen={() => void leave("/your-space")} />
                    {access?.canManageProfile || access?.canDiscover ? (
                      <ProfileSettingRow title="My Discovery profile" description="Manage your public bio, Discovery photos, and visibility." onOpen={() => void leave("/discover/profile")} />
                    ) : null}
                    <ProfileMatchingSettings userId={userId} onOpen={() => void leave("/discover/matching")} />
                  </ul>
                </section>
                <ProfileDetails
                  profile={profile}
                  onSaved={setProfile}
                  onDirty={(value) => updateDirty("details", value)}
                />
                <ProfileSecurity
                  profile={profile}
                  onLeave={leave}
                  onDirty={(value) => updateDirty("security", value)}
                />
                <ProfileNotifications
                  profile={profile}
                  onSaved={setProfile}
                  onDirty={(value) => updateDirty("notifications", value)}
                />
                <section className={`${styles.card} ${styles.privacyCard}`} aria-labelledby="profile-privacy">
                  <h2 id="profile-privacy" tabIndex={-1}>Privacy &amp; safety</h2>
                  <ProfileTogetherReporting userId={userId} onOpenNotice={openReportingNotice} />
                  <InvitationBlocks />
                  {access?.canModerate?<button type="button" className={styles.textButton} onClick={()=>void leave("/discovery/moderation")}>Moderation</button>:null}
                </section>
                <ProfileDeletion key={userId} userId={userId} pendingRequest={profile.accountDeletionRequest} onDeleted={processing => {
                  // The deletion already revoked all server sessions. A full navigation
                  // also discards in-memory account data, regardless of cookie cleanup.
                  allowLeave();
                  if (processing) {
                    try { sessionStorage.setItem("lockedin-deletion-receipt", processing.id); } catch { /* A receipt screen still works without storage. */ }
                  }
                  window.location.replace(processing ? "/account-deletion" : "/login");
                }} />
              </div>
            </div>
          </>
        ) : null}
      </main>
      <ConfirmDialog
        {...dialog}
        title="Leave without saving?"
        description="You have unsaved changes. Stay to keep editing, or leave and discard those changes."
        cancelLabel="Keep editing"
        confirmLabel="Leave without saving"
      />
    </MemberChrome>
  );
}
