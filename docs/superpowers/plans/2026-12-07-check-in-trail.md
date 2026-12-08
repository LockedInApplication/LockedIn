# Illustrated Check-ins Trail Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans to implement the plan. Steps use checkboxes.

**Goal:** Make the approved illustrated trail the web Check-ins entry point.

**Architecture:** Derive a read-only milestone and action model from the existing overview. Render a local WebP and a five-stop route, then hand off to the topic chooser, existing on-page form, or an anchored Roadmap step using the workspace's guarded navigation.

**Tech Stack:** React, Next.js, Sass, Vitest.

**Spec:** `docs/superpowers/specs/2026-12-07-check-in-trail-design.md`.

## Review Focus

Privacy wording must follow reveal state. Test pending topic choices, privately submitted answers, unconfirmed sharing, actionable plan proposals, due and future revisits, and a completed check-in. Preserve usable navigation without artwork and without changing browser notification anchors or unsaved-draft protection.

## Task 1: Replace the read-only journey with the illustrated check-in trail

- [x] Add server-rendered tests for the five stops, the prominent action and its destination, and waiting/privacy text.
- [x] Verify red with `npm test -- TogetherHome.spec.tsx` from `LockedIn/apps/web`.
- [x] Implement the trail model and update `SharedJourneyPath` and `JourneyWorkspace` to use it. Preserve existing topic choice copy and navigate to existing forms or Roadmap.
- [x] Refresh the trail Sass and add the optimized illustration. Verify the full web suite, scoped lint, and TypeScript.

Review follow-up: Roadmap entries lack source check-in IDs. Once there is check-in history, use the active session status to determine Plan/Revisit/Complete and link to Roadmap when a specific entry cannot be attributed safely. Keep pending proposals actionable on the first check-in. Both regressions were verified red, then green.

Responsive rules were reviewed in source. Live narrow-screen and two-account browser checks have not been run.
