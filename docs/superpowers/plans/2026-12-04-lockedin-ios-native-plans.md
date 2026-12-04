# Native Together Plans Implementation Plan

> **For agentic workers:** Execute this slice inline with superpowers:executing-plans and test-driven development.

**Goal:** In iPhone build 5, see what’s next, open a shared plan, and mark it complete without leaving Together.

**Architecture:** Read Together plans from the existing owner-checked overview. Native navigation uses the existing plan UUID. Submit the existing versioned, idempotent `done` command and refresh the same authorized record before displaying completion.

**Tech Stack:** SwiftUI, LockedInKit, and the existing Together JSON API.

**Spec:** [iPhone parity roadmap, phase 3](../specs/2026-12-04-lockedin-ios-foundation-design.md), scoped by the approved build 5 flow. Keep the current Quiet Home and add at most one upcoming plan card.

## Global constraints

- iOS 17+, no new dependencies, server routes, migrations, deployment, or analytics. Reuse the web’s shared plans instead of creating a second set of records.
- Only a checked, mutually locked Together space shows plan details. Clear them on denied access, backgrounding or account/space changes. An empty list differs from an unavailable one.
- Only an agreed plan with an open completion window can be completed. Both people see the same result. Creating, replying to, editing and canceling plans, older reflection-based steps, and chat date invites are out of scope.

## Review focus

- The day is a calendar day, even for users in different zones. Undated, overdue, closed and future plans follow the web’s ordering and completion rules.
- An already closed plan, stale version, wrong account or different relationship must not produce a new write.
- A mismatched or lost receipt cannot claim completion. Retry the unchanged action with the same request ID; check the refreshed record for its version and status.
- Server conflicts and denial must not leave an actionable stale detail or sign out a valid account for an ordinary conflict.
- The sample uses the same native screens and never sends a real update.

## Work and checks

- [x] Add `TogetherPlan` and `TogetherPlanOrdering` in `TogetherPlan.swift`. Extend `WorkspaceOverview` and `LockedInAPI.markPlanComplete(_:version:relationshipID:ownerID:requestID:)` after writing a failing wire/ordering test in `TogetherPlanTests.swift`.
- [x] Add `LockedInStore.plans` and `completePlan(_:version:in:)`; handle confirmed receipts, retry, changed plans and privacy invalidation. In the same test suite, prove no write before an eligible explicit action and no completion before a fresh, owner-checked response.
- [x] Add `PlansView.swift`, wire native list/detail and the optional next-up card in `TogetherView.swift`, and add sample records in `SampleWorkspace.swift`. Show loading, empty, unavailable, waiting, error and completed states.
- [x] Run all Swift tests, review the change, and verify the sample on the simulator. Sign build 0.1.0 (5) and install only on the paired test iPhone if it is reachable. No live plan changes.

## Verification

- All 68 Swift tests passed, including regressions for a late block receipt, an access denial during refresh, an overview begun before backgrounding, and an unadvanced completion version.
- In the final offline simulator build, **Next up** opened the native detail, completion updated it, the next card advanced, and the completed record appeared in **Past plans**. The signed iPhone installation was verified as 0.1.0 (5).
- No live plan was changed. The next real cross-platform check uses two verified test accounts. A retry of the most recent matching command reuses its request ID; a later attempt on a different plan can replace that pending retry, with the server’s version check still preventing duplicate application.
