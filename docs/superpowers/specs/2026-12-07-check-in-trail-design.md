# Illustrated check-in trail

Replace the tall zigzag on web Check-ins with the approved illustrated map. A partner should immediately see where they are, what they can do, and whether anything has been shared.

## Approaches

We compared the compact Shared Notebook and the Illustrated Trail. The selected trail keeps LockedIn's journey metaphor without making users scan a full-height roadmap. Use the Field Atlas river artwork shown in the mockup, a compact horizontal route, and a single current-action area below.

## Behavior

- Show five stops: Topic, Reflect, Share, Plan, Revisit. Show Connected as context, not a step. Use an explicit current step and completed states; the markers are read-only, so they cannot skip consent or jump ahead. Preserve an accessible text sequence on mobile and without artwork.
- With no active check-in, the primary button goes to the existing topic chooser. If either person has already picked a topic, use the existing choice and waiting copy rather than asking them to start over.
- During reflection or sharing, the button takes the user to the existing form on Check-ins. Waiting states distinguish topic agreement, unanswered reflections, and unconfirmed sharing. Only say answers are private when they have not been revealed.
- When answers are shared, point to the existing controls for proposing, agreeing on, or revisiting a next step. Keep the option to start another check-in and the link to Past check-ins. Keep `#current-action` notification navigation and unsaved-draft behavior intact.
- Build the trail from existing session and choice data only. No sample topics or sample-save controls in production. No new API, migration, change to consent or notification behavior, or native app change.

Verify initial topic selection, unmatched choices, private reflection, both waiting states, shared answers, plan and revisit states, and navigation on a narrow viewport.
