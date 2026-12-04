# LockedIn iOS Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the native iPhone foundation and first complete Together note flow.

**Architecture:** A SwiftUI app in `LockedIn/apps/ios` uses a local `LockedInKit` package for HTTP, decoding and workspace state. The sample and live app share the state and views; fixtures are not delivered to the live server.

**Tech Stack:** Swift 6, SwiftUI, Swift Package Manager, Foundation HTTPS, Swift Testing, Xcode.

**Spec:** `docs/superpowers/specs/2026-12-04-lockedin-ios-foundation-design.md`.

## Global Constraints

- iOS 17 or later; no third-party dependencies, backend edits, production writes or distribution.
- Existing verified-session cookies only, ephemeral storage, no private caching, exact viewer binding.
- Note text is trimmed, nonempty, at most 280 UTF-16 units, and excludes NUL.
- Sample is offline and explicitly labeled. Remaining member pages have clearly labeled browser entry points.

## Review Focus

- A PUT uses the authenticated owner and existing HTTPS origin; raw values never appear in URLs. Pin with `writesTheExistingPrivateNoteContract`.
- A session appearing to be for a different account cannot display notes. Pin with `refusesAnOverviewForAnotherAccount`.
- An ended or blocked space cannot retain the old note or allow a new one. Pin with `deniedNotesClearPreviouslyDisplayedContent`.
- A non-ASCII note must obey the API's length, not the number of visual glyphs. Pin with `validatesNoteAtTheServerBoundary`.
- An unavailable network must not erase a still-editable draft or produce a false success. Pin with `aFailedWritePreservesTheDraft`.

## Task 1: Xcode app and the Together note round trip

**Files:** `LockedIn/apps/ios/LockedIn.xcodeproj/`, `LockedIn/apps/ios/LockedIn/`, `LockedIn/apps/ios/Core/Package.swift`, `LockedIn/apps/ios/Core/Sources/LockedInKit/`, `LockedIn/apps/ios/Core/Tests/LockedInKitTests/`, `LockedIn/apps/ios/README.md`.

**Interfaces:** `LockedInAPI` implements `WorkspaceService` with `signIn(email:password:)`, `overview()`, `notes(relationshipID:ownerID:)`, `share(_:relationshipID:ownerID:)` and `close()`. `LockedInStore` owns the session, signed-in overview, displayed notes, in-memory draft, messages, and preview mode; the app views call it rather than creating requests.

- [x] Add package and behavior tests first. Observe missing behavior: `swift test --package-path LockedIn/apps/ios/Core` must not pass until the API and store are implemented.
- [x] Exercise the API boundary: `/api/auth/sign-in/email` returns a verified user; `/api/journey/relationships/7da74369-aa9e-4407-8ed6-a1f95486268a/home-notes` receives `PUT`, `Origin`, `X-Together-Owner`, and JSON `{"text":"See you soon."}` only. A 401, not-verified 403, and 409 remain distinct. Validate 140 two-unit emoji as valid and 141 as invalid.
- [x] Exercise signed-in state with a synthetic two-person space: notes are absent before mutual Lock In, a mismatched owner cannot load notes, a 404 clears content and prevents further writes, a retryable failure retains the draft, and signing out clears all private state. The sample must work when the live factory would fail a test if invoked.
- [x] Make `swift test --package-path LockedIn/apps/ios/Core` green. Assemble the native views and shared Xcode scheme using the passing interfaces.
- [x] Run `xcodebuild -project LockedIn/apps/ios/LockedIn.xcodeproj -scheme LockedIn -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`. Expect `BUILD SUCCEEDED`. Verify the simulator build and launch with no account.
- [x] Review scope, privacy and state transitions, rerun the package tests and check `git diff --check`. Keep this in the current worktree; no push or publish.

## Verification and remaining device checks

- Xcode 27.2 device and simulator builds succeeded unsigned. The iPhone 17 simulator launched the app and displayed the sign-in screen without account data. The sample's note round-trip and exit passed in the Swift state tests; the simulator interaction tool timed out before the complete UI flow could be exercised.
- 17 Swift tests passed. The existing web suite passed 328 tests and the API suite passed 207 tests, with the database-only tests skipped in that baseline run.
- Review fixes separate intentional logout from local invalidation, require acknowledgement before clearing drafts, preserve editing after a transient refresh failure, and cover private content while inactive. The simulator sign-in attempt timed out while Render's public API was also slow to respond; tests now pin a longer bounded window for sign-in and overview. No live sign-in was retested by the agent.
- Before inviting testers, exercise the full sample flow and a cross-device two-account round trip, and verify backgrounding, accessibility and cookie handling through the hosted API. The note counter currently counts the raw draft while the service trims it before enforcing the limit, matching the web convention.
