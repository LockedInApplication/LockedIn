# Atlas Bridge Walk Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans or superpowers:subagent-driven-development. Steps use checkboxes.

**Goal:** Replace the web Pause card markers and taps with the approved silent Field Atlas walk.

**Architecture:** Keep pause state server-owned. Derive the decorative canvas pose from the pause ID and status, and animate only observed transitions on the same pause. Load the approved valley as a local WebP.

**Tech Stack:** React, TypeScript, Canvas 2D, Next Image, Sass, Vitest.

**Spec:** `docs/superpowers/specs/2026-12-07-atlas-bridge-walk-design.md`.

## Global Constraints

No API, notification, database, or iOS changes. Honor reduced motion and preserve immediacy of chat and readiness controls.

## Review Focus

Check opening settled pauses, extension states, skipped poll states, interruption and reduced motion. Verify status text and controls work without the image or canvas.

### Task 1: Attach the walk to the Pause card

- [x] Add Pause card markup checks and transition tests in `AtlasPauseCard.spec.tsx` and `atlas-bridge-motion.spec.ts`. Assert initial poses, same-pause acceptance and completion, silence, no animation on repeats, extensions, replacement IDs, or when motion is disabled.
- [x] Run both tests with `npm test -- AtlasPauseCard.spec.tsx atlas-bridge-motion.spec.ts` from `LockedIn/apps/web`; expect missing bridge behavior.
- [x] Implement `planBridgeMotion(previous, current, allowMotion)` and the decorative `AtlasPauseBridge` renderer. Wire it into `AtlasPauseCard`; remove the sound hook from the card; preserve actions and live status.
- [x] Run the web test suite, TypeScript check, and scoped lint. All 39 Atlas tests passed, as did scoped lint and TypeScript after `next typegen`. The web suite has one Sass fingerprint failure reproduced against unmodified base `813739a`.
