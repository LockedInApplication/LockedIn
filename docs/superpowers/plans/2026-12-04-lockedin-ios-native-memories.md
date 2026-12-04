# Native Together Memories Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans and test-driven development. The checked build is handed off locally; pushing, merging, and deployment are separate requests.

**Goal:** In iPhone build 6, open shared photos in Together and save one from a completed plan so both partners can open it on iPhone or web.

**Architecture:** Use the existing owner-bound Memories multipart upload and private list/thumbnail/media routes. Scope the native gallery and composer to a checked Together relationship. Keep the selected photo in memory and confirm the saved ID and plan link from the refreshed gallery.

**Tech Stack:** SwiftUI, PhotosUI, ImageIO, LockedInKit, and the existing Together API.

**Spec:** [iPhone parity roadmap, phase 3](../specs/2026-12-04-lockedin-ios-foundation-design.md) and the approved photo-only scope for build 6. Existing web behavior is described in [Save a memory: pilot](../../../LockedIn/docs/plan-memories-pilot.md).

## Global constraints

- iOS 17+, no new dependencies, server routes, migrations, analytics, signing changes, or deployment. The sample uses no live accounts or uploads.
- The photo picker only supplies the chosen image. Prepare a bounded still JPEG without filename or location metadata; don't send anything before Share photo.
- One photo per plan. Keep an already-shared photo if the other partner saves first. Envelope editing, written and voice details, and Our Week Together stay on the web.

## Review focus

- A late list, image, or share receipt may not restore content after access is covered, denied, or transferred to a different account or space.
- The completed plan is resolved from the current Together snapshot, not from a stale screen. The server still checks DONE under its transaction lock.
- An existing, mismatched, or interrupted receipt must open the right photo or leave the part of the flow that needs retry clear to the user. Retry the same selected photo with the same upload ID.
- iPhone photos may have different encodings, sizes, or orientations. Normalize in memory and reject a selection that cannot be prepared.

## Tasks

- [x] **Wire and image boundary.** Add `TogetherMemory`, `PreparedMemoryPhoto`, and `TogetherMemoryService` in `TogetherMemory.swift` and `MemoryAPI.swift`. First pin the multipart `id`/`title`/`sourcePlanId`/`file` shape, private image paths, normalization, and ordinary 409 conflicts in `TogetherMemoryTests.swift`; run the Swift suite to see it fail, implement, and rerun.
- [x] **Private gallery and completed-plan share.** Add `TogetherMemoriesStore` and attach it to `LockedInStore` on the existing checked notes/relationship gate. Test incomplete plans, retry, concurrent save, wrong linkage, background/session denial, and the offline sample. Re-reads prove what the app says was shared.
- [x] **Native pages.** Add `MemoriesView.swift`, route Together's Memories row to it, and add a photo composer and return path from a completed plan. Bump the app build to 6 while preserving local signing.

## Verification

- All 87 Swift tests passed. The final review added coverage for plan refresh, an ordinary deleted-photo 404 versus a denied space, in-flight upload and gallery replies across access changes, and owner conflict.
- In the offline simulator: opened an existing photo, previewed a synthetic photo and canceled without saving, then shared and reopened from the completed plan and gallery. Rechecked the final signed-source revision in the simulator with a synthetic HEIC photo.
- Existing backend photo normalization tests and web plan-memory tests passed. The shared upload and read contract is exercised with synthetic responses in the Swift suite; a live two-account share was not run. No server changes or deployment.
- The signed development app was installed on the paired iPhone 17 Pro. The device app list confirmed LockedIn 0.1.0 (6). No live member content was opened or changed.
