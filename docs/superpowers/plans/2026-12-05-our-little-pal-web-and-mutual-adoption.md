# Our Little Pal Web and Mutual Adoption Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Ship the same private Cozy Den on web and iPhone, with server-enforced mutual adoption.

**Architecture:** Extend the existing locked-pair endpoint rather than duplicating state. Both clients render the server’s adoption proposal and read existing notes and date data from Together. The migration adds optional fields and preserves all adopted foxes.

**Tech Stack:** Fastify, Prisma, PostgreSQL, Next.js, SwiftUI, Vitest, Swift Testing.

**Spec:** [Web and mutual adoption design](../specs/2026-12-05-our-little-pal-web-and-mutual-adoption-design.md).

## Global Constraints

No new note storage, widget payload fields, analytics, or games. Preserve unrelated local iPhone changes. No push, deploy, or install without a separate request.

## Review Focus

- Two requests with the same stale revision cannot silently replace each other.
- Withdrawal advances the revision, so withdrawing and re-proposing the same name does not revive an old confirmation.
- Older clients cannot create a fox through the old endpoint action, and existing foxes remain unchanged.
- Switching account, losing pair access, or a late response cannot restore another pair’s den.
- The widget cache contains no proposed name or partner identifier.

### Task 1: Enforce mutual approval in the shared API

**Files:** Prisma schema and a new additive migration under `LockedIn/services/api/prisma`; route, store, and integration tests under `LockedIn/services/api/src/features/little-pal`.

- [ ] Add integration tests that demonstrate: propose returns no pet; the proposer cannot confirm; only the other partner can confirm the current proposal; a counterproposal or withdrawal rejects the old confirmation; simultaneous updates from the same revision cannot both win; legacy `adopt` returns `LITTLE_PAL_UPDATE_REQUIRED` without writes; previously adopted foxes remain readable.
- [ ] Run the cases against an isolated migrated database and observe the failure.
- [ ] Add nullable proposed name/proposer and a separate monotonic adoption revision. Extend the existing JSON with `adoptionVersion: number` and `adoptionProposal: { name, version, yours } | null`. Accept `proposeAdoption(name, version)`, `confirmAdoption(version)`, and `withdrawAdoption(version)` as action payloads; validate and apply writes inside the existing pair lock. Only the proposer can withdraw; proposing against the current revision changes ownership to the proposer. Keep adoption revisions independent of start-date proposals.
- [ ] Rerun the API suite; verify migration conversion with an existing adopted row and distinguish the embedded DB’s limits from actual multi-client verification.

### Task 2: Add the web Cozy Den

**Files:** `LockedIn/apps/web/src/features/journey/JourneyWorkspace.tsx`, `journey.navigation.ts`, `components/TogetherHome.tsx`; new `components/LittlePalRoom.tsx`, its styles and tests, plus local Cozy Den art assets.

- [ ] Add failing tests for the private navigation and room actions: show an empty den while pending, show Confirm only to the other partner, keep conflicts visible and refresh, and suppress late results after account/pair change. Verify that the envelope uses existing Together notes and that greeting respects reduced motion.
- [ ] Reuse the web authenticated request conventions and Task 1’s action/response contract. Add the dedicated Together destination, responsive scene, proposal controls, and two date summaries. Reuse existing Together note navigation and do not create a new note composer.
- [ ] Run the web tests and production build. Smoke-test mobile and desktop layout, keyboard controls, and navigation back to Together.

### Task 3: Update native iPhone adoption

**Files:** `LockedIn/apps/ios/Core/Sources/LockedInKit/LittlePal.swift`, `LittlePalAPI.swift`, `LittlePalStore.swift`, `SampleWorkspace.swift`, `LockedIn/apps/ios/LockedIn/LittlePalView.swift`, and the existing Little Pal Swift tests.

- [ ] Add failing tests for exact-version actions and sample partner approval with no network access. Add a regression test that widget encoding never includes adoption fields.
- [ ] Replace immediate adoption with the shared proposal actions. Show the same awaiting, review, and adopted states as web. Keep sample partner confirmation explicitly labelled and preserve all existing privacy and scene behavior.
- [ ] Run Swift tests and compile iPhone and simulator previews. Verify both client directions against isolated test accounts where possible and report any device or deployment checks that remain.
