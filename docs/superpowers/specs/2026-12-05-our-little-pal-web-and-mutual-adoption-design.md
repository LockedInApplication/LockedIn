# Our Little Pal on web and iPhone: adopt together

## Experience

Add a dedicated Cozy Den room under Together on the web. Match iPhone build 19 using the same fox illustration and familiar LockedIn controls. Both platforms show the same pet, its short optional greeting, an envelope into existing Together notes, Next Date from an agreed plan, and Days Together from a mutually confirmed start date. Home Screen widget setup remains on iPhone.

## Mutual adoption

- Before a fox exists, either partner can propose a name. The den stays empty on both devices until the other partner confirms that exact proposal.
- The receiving partner can confirm or suggest another name. A changed name replaces the proposal and requires confirmation from the other partner. The proposer can withdraw it. No action is taken merely by opening the room.
- Confirming a stale, withdrawn, or superseded proposal never creates a pet. The server enforces membership, current mutual lock-in, and proposal ownership/version in the same transaction as the write. Separate adoption and start-date proposal states must not overwrite one another.
- Foxes already adopted stay exactly as they are. Existing automatic-adoption calls from older iPhone builds must not create a pet after rollout; show an update-required error instead. No automatic migration of existing pets into pending requests.
- Adoption details stay private to the pair. Do not publish pending names to widgets or add analytics, reminders, games, or new note storage. Lost access clears private room state, including after a late response.

## Approaches

- **Chosen:** a dedicated web room using the existing private shared API, with the same mutual-adoption checks enforced on web and iPhone.
- **Not chosen:** embed a small card in the web Together home and keep web-only approval. This would crowd the home and let older phones bypass consent.

Verify both directions with test accounts: propose on iPhone and confirm on web, then reverse the roles in a fresh pair. Verify a replacement name and a withdrawal reject stale confirmations, two simultaneous writes cannot adopt twice, legacy calls cannot bypass agreement, and the upgrade preserves existing foxes. Build and test locally first; pushing, deploying, or installing are separate steps.
