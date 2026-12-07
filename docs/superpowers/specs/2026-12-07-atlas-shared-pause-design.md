# Atlas shared pause design

Give partners a way to take space without leaving the other person guessing about when to check back in. The agreed time is a reminder; only the partners decide when they are ready to talk.

## Approaches

The existing Atlas action sends a proposed time as a Together chat message. Polishing that composer would be a smaller web-only change, but Atlas could not tell whether a time was accepted or both people were ready. The chosen approach is a shared pause tied to the relationship. It adds backend state so the card, web bell and reunion all reflect the same decisions.

## Space and Together

Atlas shows actions for the selected landmark only. A landmark remains eligible if it has a previous shared definition and a new chapter in progress. Before Space has an agreed definition, show its existing reflection or waiting state without showing Support’s actions. After agreement, show **Pause and come back** next to the shared definition. Surface an active pause as a small card in Together that opens the same Space flow.

1. Either partner can propose 15 minutes, 30 minutes, or a specific future time, with an optional note. The time is a concrete instant shown in each person’s local time. Nothing is shared until **Send pause request**.
2. The other partner gets a quiet web-bell invitation and can accept, counter with a new time, or decline. A counter replaces the pending proposal and requires the other person’s acceptance. The proposer can withdraw. If a proposed time passes without acceptance, the proposal expires; start again to suggest a new time.
3. An accepted pause shows the agreed check-in time. At or after that time, show one silent web-bell reminder per partner for the current agreement if they are not already ready. No sound, alarm, device push or automatic chat opening. The card remains usable if alerts are turned off.
4. Either person can tap **I’m ready** before or after the check-in time. Before both are ready, they can withdraw their own readiness. **I need more time** opens a private composer. Sending the new proposal, rather than opening it, clears readiness on both sides. If the reunion completes while someone is composing, reject the stale proposal. The existing agreed time stays visible while a replacement is pending, but the reunion and original reminders are suspended. Resolve any existing reminder when a replacement is proposed. If the proposal is declined, withdrawn, or expires, resume the original agreement with readiness reset; each partner can get a due reminder only if they did not already receive one for that agreement. Accepting a different time starts a new reminder cycle.
5. When both are ready, the pause completes once and offers **Open Together chat**. Atlas Space shows the latest completed pause until someone starts a new one, then replaces it; Together only shows unfinished pauses. There is no pause history UI in this release. Either person may cancel before completion, which resolves any actionable alerts. There is one unfinished pause per relationship.

## Motion and sound

Use Atlas’s existing serif type, a sage surface, and two markers with text labels. At acceptance the markers drift apart. One ready partner’s marker moves halfway and waits; they meet only when both are ready. [Still](https://dribbble.com/shots/27915307-Still-A-Quieter-Health-App) informs the slow, soft motion; [Diana Larussa’s breathing app](https://dribbble.com/shots/27205119-Breathing-Exercise-App-UI-Meditation) informs keeping controls within easy reach. Use those as references, not assets or layouts to copy.

Sound is off by default and enabled separately by each person. Play two soft ceramic taps once during a live reunion in the visible, opted-in tab if playback is available. Do not play on first load, refresh, tab return, proposal, first readiness, timer expiry, or bell delivery. A blocked sound never prevents completion. Reduced motion uses static marker states; plain text announces both people’s readiness regardless of sound, motion, or color.

## Boundaries and delivery

The web release uses the existing locked Together membership and account checks, web bell, and shared-space navigation. Relationship closure or blocking removes access. Only the two partners can read the pause and optional note; bell text never contains the note. Keep original Atlas definitions and private reflection visibility unchanged. No chat message is sent automatically. No changes to native clients in this release.

Persist the pause and its revision in the API with an additive Prisma migration. Mutations are atomic, safe to retry and reject stale revisions. The server determines readiness, due reminders and access; do not rely on an open browser timer to make reminders eligible. Pending alerts must be deduplicated, respect the recipient’s in-app activity preference, and resolve when superseded or no longer actionable. The plan can choose the reminder mechanism, API shape, audio asset and exact motion timings.

## Acceptance checks

- Two accounts can negotiate a time, reload, and see matching state. Concurrent or repeated actions do not create duplicate pauses or alerts. Unrelated accounts and closed relationships cannot access it.
- No Support card appears under Space. Space remains usable after a new chapter starts if a prior definition was shared.
- Reminders appear once when due, including after both users have left the page, and stop being actionable if the pause completes, is cancelled or has an accepted replacement time.
- Readiness can be withdrawn before completion. Neither a past check-in time nor one person’s readiness triggers reunion. Agreed extension resets both sides.
- Check keyboard and screen-reader access, narrow layouts, reduced motion, sound off, live playback, and reopening an already completed pause. Verify the web and API deployment together.
