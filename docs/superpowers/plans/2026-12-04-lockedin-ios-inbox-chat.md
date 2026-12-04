# LockedIn iOS Inbox and Chat Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Open and reply to the same existing LockedIn chat from iPhone and web.

**Architecture:** A native Inbox and chat store share the ephemeral workspace session. Two typed thread identifiers select the existing Messaging and Discovery contracts; the sample implements those same store interfaces without HTTP.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing, Foundation HTTPS, iOS 17 or later.

**Spec:** `docs/superpowers/specs/2026-12-04-lockedin-ios-inbox-chat-design.md`.

## Global Constraints

- iOS 17+, existing web API and bundle identity, no new dependencies, no production changes or test messages sent by the developer.
- In-memory drafts and transcripts; reject foreign owners and clear on denial, account change or sign-out.
- Only existing chats, basic text and chat safety. Invites, mutual Lock In, read-state sync and enhanced content stay on web.

## Review Focus

- A Discover row reused by a direct chat appears once and routes to the direct chat.
- A retry after an unacknowledged send reuses its request UUID and never clears the draft early.
- Inbox responses and mutation receipts for another account never reach the visible state.
- A late transcript response after leaving, signing out or covering the app cannot restore private content.
- Blocking clears the selected conversation, and an unrelated Discovery outage does not hide accessible direct chats.

### Task 1: Existing messaging contract

**Files:** `LockedIn/apps/ios/Core/Sources/LockedInKit/{InboxModels,InboxAPI,LockedInAPI,WorkspaceModels}.swift`; `LockedIn/apps/ios/Core/Tests/LockedInKitTests/InboxAPITests.swift`.

**Interfaces:** `InboxService.inbox(ownerID:before:) -> InboxPage`, `messages(in:ownerID:before:) -> ChatPage`, `sendMessage(_:in:ownerID:requestID:) -> ChatMessage`, `block(_:ownerID:)`, and `report(_:in:ownerID:reason:detail:requestID:)` are async throws. `ChatKey.shared(UUID)` and `.discovery(UUID)` disambiguate the two APIs.

- [x] Write tests asserting a reused connection is listed once, a partial Discovery failure preserves direct rows, an owner mismatch throws `accountChanged`, and both routes emit the web's headers and send/report/block payloads. Exercise the 2,000-unit limit and mutation receipt.
- [x] Run `swift test --package-path LockedIn/apps/ios/Core --filter InboxAPI`; expect missing Inbox interfaces before implementation.
- [x] Decode overview and owner-bound pages, map available chats with the same server IDs, attach the route-specific owner on writes, and validate the response.
- [x] Run the full Swift test suite; expect all tests pass.

### Task 2: Session state, sample and native UI

**Files:** `LockedIn/apps/ios/Core/Sources/LockedInKit/{InboxStore,LockedInStore,SampleWorkspace}.swift`; `LockedIn/apps/ios/Core/Tests/LockedInKitTests/InboxStoreTests.swift`; `LockedIn/apps/ios/LockedIn/{InboxView,ChatView,WorkspaceViews,TogetherView}.swift`; Xcode project and README.

**Interfaces:** `LockedInStore.inbox` is scoped to the signed-in connection. `InboxStore` owns the selected `InboxThread`, `ChatPage`, draft, request and visibility state; its message and safety actions use `InboxService`.

- [x] Write tests for a failed send followed by an unchanged retry, pagination without duplicates, denied access clearing content, discarded late results across visibility/sign-out, and a sample reply with no live transport.
- [x] Run `swift test --package-path LockedIn/apps/ios/Core --filter InboxStore`; expect missing state and sample APIs before implementation.
- [x] Implement the session-scoped store and SwiftUI Inbox and Chat views. Connect the Together Message action. Use existing navigation on the web for the rest.
- [x] Run the full Swift tests and Xcode builds. Open the sample chat in the simulator; install the signed iPhone build for the two-account test. Run an independent read-only review and keep everything local unless the user asks to push or deploy.

## Verification

36 Swift tests passed. Xcode compiled the simulator and signed device builds; the simulator opened the native sample chat from Together, and the paired iPhone reported build 2 installed. No live messages were sent as part of verification. Follow the iOS README with two already-connected test accounts to verify the live round trip.

The review led to regression tests for cross-page thread reuse, history gaps, retries after going back, visibility changes, safety actions during a poll, pasted text trimming and notes-only denial after chat closure.
