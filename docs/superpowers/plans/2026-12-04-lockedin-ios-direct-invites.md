# Native Direct Invites and Mutual Lock In Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans and test-driven development for this dependent, inline build.

**Goal:** Invite someone from iPhone, let them accept on the web, then open Together on iPhone after both people choose Lock In.

**Architecture:** Port the already-defined web flow into the SwiftUI Inbox and Together shell. Keep the server authoritative for direct-chat access and mutual consent; confirm the resulting chat ID and mutual state through a fresh Together overview before navigating.

**Tech Stack:** SwiftUI, LockedInKit, existing same-origin HTTPS JSON routes.

**Spec:** [iPhone parity roadmap, phase 2](../specs/2026-12-04-lockedin-ios-foundation-design.md); the requested test is iPhone sender, web recipient.

## Constraints

- iOS 17+, no dependencies, no backend deployment or new tables. Native outgoing invite; incoming invite acceptance can stay on the web.
- An invitation opens a chat only. Requesting Lock In is not mutual consent. Confirmation identifies the current server request. Withdrawal and declining do not end chat.
- Explicit sends and confirmation, in-memory session and drafts. Backend email delivery is best-effort; show an optional recipient-bound share link, not a delivery guarantee. No live invitations or relationship changes in development verification.

## Work and checks

- [x] **Wire contracts.** In `DirectConnectionModels.swift`, `LockedInAPI.swift`, and `InboxAPI.swift`, add the validated invite receipt, `createDirectInvite(email:ownerID:)`, `directLockIn(in:ownerID:)`, and `chooseDirectLockIn(_:in:ownerID:)`. In `DirectConnectionTests.swift`, first prove an invite can't use a mismatched session; assert email-only POST, the same-origin link, owner-bound Lock In payload, and a stale request that doesn't sign the user out.
- [x] **State.** In `LockedInStore.swift` and `InboxStore.swift`, make invite sending explicit and bound to the form and account; fit the Lock In states into the existing chat refresh and safety gates. Test cancel/replacement, unavailable chats, stale request IDs and overview changes. `openTogether(in:)` requires a fresh, matching, mutually locked overview.
- [x] **Phone flow.** In `WorkspaceViews.swift`, `TogetherView.swift`, `InboxView.swift`, and `ChatView.swift`, add the invite form, acknowledgement and share link, and the consent and waiting controls in eligible chats. Give the offline sample an alternate invite-to-chat-to-Together path in `SampleWorkspace.swift` without changing the existing Sam sample. Exercise acceptance without consent, then mutual consent and the same chat ID using Swift tests and the offline simulator.
- [x] **Development handoff.** Document the iPhone/web test in the iOS README. Build 0.1.0 (4), run the entire Swift test suite, check the SwiftUI flow, and install the signed development build only if the paired test phone is reachable.

## Review focus

- Mismatched account or stale view cannot send an invite or make a consent decision for another chat.
- A non-consent, stale ID, network failure, or denied chat can't open Together.
- Guest accepts on web; only refresh adds the same shared chat, and no local fake relationship is created.
- A valid lock-in in another chat can't redirect a user from the wrong conversation.
- Email and link are not carried into the sample, app switcher, logs, or a different session.

## Verification

- The consent review caught that a contact block can leave a relationship active but remove chat access. The regression reproduced the stale navigation and passes with the fresh Lock In access check.
- 52 Swift tests passed. The offline simulator walkthrough verified invite, chat-only acceptance, waiting, withdrawal, and opening Together after the second choice. The signed iPhone build was installed and verified as 0.1.0 (4).
- No real invitation or choice was sent. The live iPhone/web handoff remains a two-account manual test. The withdraw path was exercised in the sample; the native pass path has no dedicated end-to-end test yet.
