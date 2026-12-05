# Add a Photo from iPhone Memories Implementation Plan

> **For agentic workers:** Use test-driven development and execute the plan inline. Build 7 is a local device handoff; pushing, merging, and deployment are separate.

**Goal:** Share a photo from Together → Memories even when there are no plans.

**Architecture:** Port the existing web **Add a photo** action and names. Reuse the native photo composer and the owner-bound Memories endpoint; a direct upload omits `sourcePlanId` and `envelopeId`. The completed-plan shortcut still uses the same verified plan link.

**Tech Stack:** SwiftUI, PhotosUI, LockedInKit, existing Together API.

**Spec:** The shelf action in [MemoryEnvelopes.tsx](../../../LockedIn/apps/web/src/features/memories/MemoryEnvelopes.tsx) and the photo form in [BehindThePhoto.tsx](../../../LockedIn/apps/web/src/features/memories/BehindThePhoto.tsx). The user confirmed using the web flow for the missing gallery action.

## Global constraints

- iOS 17+, no dependencies, server or analytics changes. Reuse the existing worktree and development signing settings.
- Match **Add a photo → Share a photo → Name this memory / Photo → Share photo / Cancel**. Make the button visible on an empty or populated authorized gallery. No plan or envelope required.
- Only the selected, normalized JPEG is uploaded, after explicit sharing. Both partners use the same private gallery. Envelope editing, photo stories, and Our Week Together are out of scope.

## Tasks and review focus

- [x] Prove that the real Swift client can share a trimmed title and multipart photo with the same owner and no plan/envelope fields when `simplePlans` is empty. Reject an empty, overlong, or NUL-containing title before a POST. Verify a matching standalone ID and no plan link from the server before success; an unrelated existing-photo receipt only makes sense for a linked plan.
- [x] Generalize `TogetherMemoryService.sharePhoto(_:title:sourcePlanID:uploadID:relationshipID:ownerID:)` and `TogetherMemoriesStore.share`. Add `LockedInStore.saveMemory(_:title:uploadID:in:accessID:)` without weakening the existing completed-plan guard. Reject late results after access changes, including in the direct path.
- [x] Reuse the composer from `MemoriesView`; cancel without posting, only enable sharing with a valid name and selected photo, retry an uncertain share with the same ID and content, and open the confirmed photo with Back to Memories. Keep the plan shortcut with its prefilled title and date.
- [x] Bump build to 7, run the Swift suite, and verify the offline picker, Cancel, and share from the gallery without touching Plans. Verify signed install if the paired iPhone is available.

## Verification

- All 92 Swift tests passed. The review caught a rate-limited gallery check following an accepted upload; the new regression proves the unchanged draft can be retried without a duplicate photo.
- In the offline sample, opened **Add a photo** from the gallery, confirmed Cancel does not add an item, then named, picked, previewed and shared a synthetic photo. It opened natively and Back returned to the gallery. The completed-plan form still opens with its name filled in.
- Installed and verified LockedIn 0.1.0 (7) on the paired iPhone 17 Pro. No live accounts or photos used for verification; no server changes or deployment.
