# Atlas Space Chat Mute Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox syntax for tracking.

**Goal:** Let someone on Atlas Space mute just their Together chat until they manually unmute, or separately tell their partner they need space without typing.

**Architecture:** Store private mute membership by conversation and viewer, with no partner broadcast. Keep message and read-marker paths intact; filter muted chats out of the viewer's global unread alerts. Reuse the existing Together chat sender for the optional preset message.

**Tech Stack:** Next.js/React, Fastify, Prisma/PostgreSQL, Vitest.

**Spec:** [Atlas Space: private chat mute on web](../specs/2026-12-10-atlas-space-chat-mute-design.md)

## Global Constraints

- Web controls only. No required writing, return time, completed chapter, or partner approval.
- No message, partner-visible state, or notification when changing mute. No effect on other conversations, delivery, or read markers.
- Preserve existing Atlas chapters, chat access and account guards, and the shared pause feature. No deployment.

## Review Focus

- An outsider, blocked account, or stale browser account cannot read or change mute state.
- Muting a chat with existing unread messages immediately hides it from the global badge; unmuting does not replay alerts.
- Muting, unmuting, and sending “I need some space right now.” are independent.
- An absent Together chat and a failed mutation cannot appear successful.
- Active or historic Atlas chapters must coexist with the new Space actions.

### Task 1: Private conversation setting and unread suppression

**Files:** `LockedIn/services/api/prisma/schema.prisma`, additive migration under `LockedIn/services/api/prisma/migrations`, `LockedIn/services/api/src/features/messaging/{messaging.routes.ts,messaging-unread.service.ts,messaging-mute.service.ts,test/messaging-mute.integration.spec.ts}`.

**Interface:** GET/PUT `/api/messaging/conversations/:id/mute`; PUT accepts exactly `{muted: boolean}`; both return the existing messaging envelope with `value: {muted: boolean}` for the current member only.

- [ ] On the clean production-based checkout, run existing API messaging and web suites as baseline.
- [ ] Write failing HTTP tests using two members plus an outsider: A mutes an already-unread chat; A's global unread omits it; B can send; A reads the new message in history; B's mute remains false; another chat remains unread; mismatched owner, outsider, and blocked chat are denied. Unmute restores normal badge behavior without acknowledgments or partner alerts.
- [ ] Run the new suite against disposable PostgreSQL with the repo's messaging integration flag and observe the missing endpoint.
- [ ] Add `ChatMute` keyed by `conversationId,userId` with cascading relations; absent row means unmuted. Guard reads and writes like existing private messaging APIs, and serialize the change using the established authorized conversation transaction. Exclude the viewer's muted conversation in `listUnreadChats` before pagination, leaving send/history and read markers unchanged. Refresh only the actor's unread projection.
- [ ] Generate Prisma client, apply migration only to the disposable database, rerun focused tests and API type checks, and commit the API slice.

### Task 2: Add Space and chat controls

**Files:** `LockedIn/apps/web/src/features/messaging/{chat-mute.client.ts,ChatMuteControl.tsx,Chat.tsx}`, `LockedIn/apps/web/src/features/atlas/{AtlasView.tsx,AtlasSpaceActions.tsx,AtlasView.spec.tsx}`, and focused component/client tests alongside the features.

**Interface:** Reusable `ChatMuteControl` takes the current owner and conversation identifiers and uses the API above. `AtlasSpaceActions` receives Together chat context; it shows the mute control and an independent exact-message preview and send action.

- [ ] Write failing web tests for Space before a shared definition exists, both actions independently available, no required input, pre-send confirmation, and unchanged historical chapters. Cover no conversation and a rejected mutation with no false success status.
- [ ] Run focused tests and observe failure.
- [ ] Integrate the actions ahead of optional Space reflection. Use the same mutation from the web chat menu, preserve existing routes and account-keyed state, and ensure failure leaves the last confirmed mute state visible. Reuse the existing sender for the separate no-input preview and explicit send.
- [ ] Run focused tests, the full web suite, and a production build. Exercise two accounts at phone width where possible; report any untested manual paths. Commit the web slice and docs. No push or deploy unless requested.
