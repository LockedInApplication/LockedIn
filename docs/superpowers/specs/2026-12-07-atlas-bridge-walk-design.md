# Atlas Pause bridge walk

Replace the web Atlas Pause card's two dots and optional reunion taps with the approved Field Atlas illustration and silent walkers. Taking space should feel temporary, and reconnecting should still be a mutual choice.

## Approach

Use the approved still illustration with lightweight, separately animated walkers. A prerecorded clip would also show the walk, but would need multiple clips or cuts for live readiness changes and a separate still for reduced motion. The illustration can show the right pose for each server state without replaying motion on load.

## Behavior

- When a pause is accepted while the card is open, the walkers head toward opposite banks. The bridge stays visible. A proposal alone does not trigger the walk.
- The first person's readiness changes the existing status text only. Once both are ready, the walkers return and stop with a little space between them. Both full walks take about 4.8 seconds.
- First load, refresh, and reduced motion show the pose for the current state immediately. Do not animate on repeated updates for the same state. The existing chat action is available as soon as the pause completes, without waiting for the animation.
- Remove the optional taps from this card. Keep readiness text, consent, extension behavior, notifications, and existing controls. The artwork is decorative; the status text carries the meaning.

This is a web-only presentation update. No API changes, database migration, notification changes, or iOS changes. Verify the two live transitions, single readiness, reload and reduced motion.
