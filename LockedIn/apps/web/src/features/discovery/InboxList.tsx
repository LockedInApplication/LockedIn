"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useInboxUnread } from "@/features/journey/components/MemberChrome";
import { knownPartnerName } from "@/features/journey/relationship-name";
import { journeyRequest, type JourneyOverview } from "@/lib/journey";
import { messagingRequest } from "@/features/messaging/messaging.client";
import type { ConversationMetadata } from "@/features/messaging/messaging.types";
import { ChatPageBody } from "@/features/messaging/ChatPage";
import ProfileAvatar from "@/features/profile/ProfileAvatar";
import DirectInvite from "@/features/invitations/DirectInvite";
import { useDiscovery } from "./DiscoveryShell";
import { discoveryRequest } from "./discovery.client";
import { useDiscoveryResource } from "./use-discovery-resource";
import type { PageOf, DiscoveryConnectionView } from "./discovery.types";
import { inboxEntries } from "./inbox-entries";
import { Connection } from "./ConnectionPage";
import { inboxThreadDestination, type InboxThread } from "./discovery-navigation";
import styles from "./discovery.module.scss";
import inboxStyles from "./inbox.module.scss";

export default function InboxList({ compose, thread }: { compose: boolean; thread?: InboxThread }) {
  const { userId, me, chatRevision, leave } = useDiscovery();
  const unread = useInboxUnread();
  const [cursors, setCursors] = useState<(string | null)[]>([null]);
  const heading = useRef<HTMLHeadingElement>(null);
  const hasThread = !!thread;
  const previouslyOpen = useRef(hasThread);
  useEffect(() => {
    if (previouslyOpen.current && !hasThread) heading.current?.focus({ preventScroll: true });
    previouslyOpen.current = hasThread;
  }, [hasThread]);
  const before = cursors.at(-1);
  const load = useCallback((signal: AbortSignal) => discoveryRequest<PageOf<DiscoveryConnectionView>>(userId,
    `/api/discovery/connections${before ? `?before=${encodeURIComponent(before)}` : ""}`, { signal }), [userId, before]);
  const connections = useDiscoveryResource(userId, compose ? "" : `connections:${before ?? ""}`, load, chatRevision);
  const readInvites = useCallback(async (signal: AbortSignal) => {
    const data = await journeyRequest<JourneyOverview>("/api/journey/overview", { signal, cache: "no-store" });
    if (data.user.id !== userId) throw new Error("Your account changed. Reopen Inbox to continue.");
    return { pending: data.pendingInvites, canInvite: data.canInviteToChat ?? !data.relationship, chatFirst: data.canInviteToChat !== undefined,
      directChats: data.directChats, chatId: data.messaging?.enabled ? data.messaging.conversationId : null,
      together: data.relationship ? { lockedIn: data.relationship.isMutuallyLockedIn === true,
        partnerName: knownPartnerName(data.relationship.partner.name, data.relationship.partner.email) } : undefined };
  }, [userId]);
  const direct = useDiscoveryResource(userId, "inbox-invites", readInvites, chatRevision);
  const directChatId = direct.value?.chatId;
  const readChat = useCallback((signal: AbortSignal) => messagingRequest<ConversationMetadata>(userId,
    `/api/messaging/conversations/${encodeURIComponent(directChatId ?? "")}`, { signal }), [userId, directChatId]);
  const linked = useDiscoveryResource(userId, !compose && directChatId ? `inbox-shared-chat:${directChatId}` : "", readChat, chatRevision);
  const { chats, invitations, history, offPageUnread } = inboxEntries(connections.value?.items ?? [], linked.value, unread, !!me.chatEnabled && (me.canChat ?? me.canDiscover), direct.value?.directChats, direct.value?.together);
  const settled = !!connections.value && !!direct.value && (!directChatId || !!linked.value);
  const pending = !connections.error && !direct.error && !linked.error && !settled;
  const empty = !thread && settled && !connections.error && !direct.error && !linked.error &&
    !before && !chats.length && !offPageUnread && !invitations.length && !direct.value?.pending.length;
  const selectedHref = thread ? `/${thread.kind === "shared" ? "messages" : "connections"}/${encodeURIComponent(thread.id)}` : undefined;
  const openThread = (href: string) => leave(inboxThreadDestination(href));

  if (compose) return <>
    <button onClick={() => void leave("/connections")}>← Inbox</button>
    <h1>Invite someone you know</h1>
    {direct.error ? <p role="alert">{direct.error} <button onClick={direct.retry}>Try again</button></p> :
      !direct.value ? <p role="status">Checking invitation availability…</p> :
      !direct.value.canInvite ? <section className={styles.card}><p>New invitations are unavailable right now. You can keep chatting in Inbox.</p></section> :
      <DirectInvite chatFirst={direct.value.chatFirst}/>}
  </>;

  if (empty) return <InboxEmpty canInvite={!!direct.value?.canInvite} onOpen={leave}/>;

  return <div className={inboxStyles.workspace} data-thread-open={!!thread || undefined}>
    <header className={inboxStyles.heading}>
      <div><h1 tabIndex={-1} ref={heading}>Inbox</h1><p>Pick up where you left off.</p></div>
      <div className={styles.actions}>
        {direct.value?.canInvite ? <button className={styles.primary} onClick={() => void leave("/connections?compose=invite")}>Invite someone</button> : null}
      </div>
    </header>
    <div className={inboxStyles.split}>
    <aside className={inboxStyles.rail} aria-label="Inbox conversations">
    <button className={inboxStyles.sentInvitations} onClick={() => void leave("/journey?invitations=manage")}>Sent invitations <span aria-hidden="true">›</span></button>
    {connections.error ? <p role="alert">Discovery conversations couldn’t load. <button onClick={connections.retry}>Try again</button></p> : null}
    {direct.error ? <p role="alert">Direct invitations couldn’t load. <button onClick={direct.retry}>Try again</button></p> : null}
    {linked.error ? <p role="alert">Your shared-space chat couldn’t load. <button onClick={linked.retry}>Try again</button></p> : null}
    {pending ? <p role="status">Loading your conversations…</p> : null}
    {invitations.length || direct.value?.pending.length ? <section aria-labelledby="inbox-invitations" className={inboxStyles.section}>
      <h2 id="inbox-invitations">Invitations</h2>
      <InboxRows rows={[...(direct.value?.pending ?? []).map(invite => ({
        href: `/journey?invitation=${encodeURIComponent(invite.id)}`, partner: { publicName: invite.inviter.name, avatarPreset: "initials" },
        status: "Invitation to review", detail: direct.value?.chatFirst ? "Invited you to chat" : "Invited you to a private shared space", unread: false,
      })), ...invitations]} onOpen={leave}/>
    </section> : null}
    {chats.length || offPageUnread ? <section aria-labelledby="inbox-chats" className={inboxStyles.section}>
      <h2 id="inbox-chats">Messages</h2>
      {chats.length ? <InboxRows rows={chats} onOpen={openThread} selectedHref={selectedHref}/> : null}
      {offPageUnread ? <button onClick={() => void openThread(offPageUnread)}>Open next unread conversation</button> : null}
    </section> : null}
    {history.length ? <details className={styles.card}>
      <summary>Past or unavailable connections</summary>
      <InboxRows rows={history} onOpen={leave}/>
    </details> : null}
    <div className={styles.actions}>
      {cursors.length > 1 ? <button onClick={() => setCursors(value => value.slice(0, -1))}>Newer connections</button> : null}
      {connections.value?.nextCursor ? <button onClick={() => setCursors(value => [...value, connections.value!.nextCursor])}>Older connections</button> : null}
    </div>
    </aside>
    {thread ? <ThreadPane key={`${thread.kind}:${thread.id}`} thread={thread} togetherName={thread.id === directChatId && direct.value?.together?.lockedIn ? direct.value.together.partnerName : undefined}/> :
      <section className={`${inboxStyles.thread} ${inboxStyles.threadEmpty}`} aria-label="Conversation"><p>Select a conversation to start reading.</p></section>}
    </div>
  </div>;
}

function ThreadPane({ thread, togetherName }: { thread: InboxThread; togetherName?: string }) {
  const { leave } = useDiscovery();
  const pane = useRef<HTMLElement>(null);
  useEffect(() => { pane.current?.focus({ preventScroll: true }); }, []);
  return <section className={inboxStyles.thread} aria-label="Conversation" tabIndex={-1} ref={pane}>
    <button type="button" className={inboxStyles.threadBack} onClick={() => void leave("/connections")}>← Back to Inbox</button>
    {thread.kind === "shared" ? <SharedInboxThread id={thread.id} togetherName={togetherName}/> : <Connection id={thread.id} embedded/>}
  </section>;
}

function SharedInboxThread({ id, togetherName }: { id: string; togetherName?: string }) {
  const { userId, chatRevision, refreshAccess } = useDiscovery();
  const read = useCallback(async (signal: AbortSignal) => {
    const result = await messagingRequest<ConversationMetadata>(userId, `/api/messaging/conversations/${encodeURIComponent(id)}`, { signal });
    if (result.id !== id) throw new Error("This conversation is unavailable.");
    return result;
  }, [id, userId]);
  const { value, error, retry } = useDiscoveryResource(userId, `inbox-open:${id}`, read, chatRevision);
  const [ended, setEnded] = useState(false);
  const endAccess = () => { setEnded(true); refreshAccess(); };
  const metadata = value && !error && !ended ? (value.canChat && togetherName ? { ...value, partner: { ...value.partner, publicName: togetherName } } : value) : null;
  if (ended) return <p role="status">This chat is no longer available.</p>;
  return <ChatPageBody userId={userId} metadata={metadata} error={error ?? ""} retry={retry} onAccessEnded={endAccess}/>;
}

export function InboxEmpty({ canInvite, onOpen }: { canInvite: boolean; onOpen: (href: string) => Promise<boolean> }) {
  return <section className={inboxStyles.empty} aria-labelledby="empty-inbox-title">
    <p className={inboxStyles.eyebrow}>Inbox</p>
    <h1 id="empty-inbox-title">No conversations yet.</h1>
    <p className={inboxStyles.emptyIntro}>When you connect with someone, your chat appears here. You don’t have to lock in to start talking.</p>
    <div className={inboxStyles.emptyCard}>
      <span className={inboxStyles.mailIcon} aria-hidden="true">
        <svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="currentColor" strokeWidth="1.55" strokeLinecap="round" strokeLinejoin="round">
          <rect x="3" y="5.5" width="18" height="13" rx="2" /><path d="m4 7 8 6 8-6" />
        </svg>
      </span>
      <h2>Nothing waiting for you.</h2>
      <p>New chats and invitations to review will show up here.</p>
    </div>
    <button className={inboxStyles.sentLink} type="button" aria-labelledby="inbox-sent-title" aria-describedby="inbox-sent-description"
      onClick={() => void onOpen("/journey?invitations=manage")}>
      <span><strong id="inbox-sent-title">Sent invitations</strong>
        <span id="inbox-sent-description" className={inboxStyles.sentDescription}>See who you invited and whether they accepted.</span></span>
      <span aria-hidden="true">→</span>
    </button>
    <div className={inboxStyles.emptyActions}>
      <button type="button" className={inboxStyles.emptyPrimary} onClick={() => void onOpen("/journey")}>Back to Together</button>
      {canInvite ? <button type="button" onClick={() => void onOpen("/connections?compose=invite")}>Invite someone</button> : null}
      <button type="button" onClick={() => void onOpen("/discover")}>Go to Discover</button>
    </div>
  </section>;
}

type InboxRow = Pick<ReturnType<typeof inboxEntries>["chats"][number], "href" | "partner" | "status" | "detail" | "unread">;
export function InboxRows({ rows, onOpen, selectedHref }: { rows: InboxRow[]; onOpen: (href: string) => Promise<boolean>; selectedHref?: string }) {
  return <ul className={inboxStyles.rows} role="list">{rows.map(({ href, partner, status, detail, unread }) =>
    <li key={href}>
      <button type="button" aria-current={href === selectedHref ? "true" : undefined} className={`${inboxStyles.row}${unread ? ` ${inboxStyles.unread}` : ""}`} onClick={() => void onOpen(href)}>
        <ProfileAvatar name={partner.publicName} preset={partner.avatarPreset}/>
        <span className={inboxStyles.text}><strong>{partner.publicName}</strong><span>{detail}</span></span>
        <span className={inboxStyles.status} data-locked={(!unread && status === "Locked in") || undefined}>{unread ? "New message" : status}</span>
      </button>
    </li>
  )}</ul>;
}
