# Check-in topic cards

Make choosing a web check-in topic feel like opening a set of conversation cards. The key distinction is that opening a preview never submits a choice; the explicit action inside it does.

## Approach

The existing list already supports partner suggestions and previews. Instead of recoloring the list or introducing a swipe deck, use the approved mockup: a featured invitation for the partner’s specific suggestion, a compact two-column topic grid that stacks on small screens, and a focused preview. Use LockedIn’s existing palette with restrained theme accents and decorative symbols.

## Behavior

- Feature the partner’s specific suggestion with **Preview topic**. Keep the same topic from appearing twice when it is featured. Preserve the existing current and pending choice highlighting and support “either” and unavailable partner choices.
- Show the real topic description and a clearly labeled example question when one is available for that topic. Use **Choose this too** for a currently matching suggestion and **Suggest this topic** for another topic. Do not promise a match unless the server confirms one.
- Keep **Either works for me** available with a short explanation and explicit confirmation. It must use the existing flexible choice, not silently send a specific topic key.
- Preserve withdrawal, active check-in restrictions, busy and error handling, Back/Escape and focus restoration, and the `#your-topic` link from Check-ins and notifications. Keep privacy copy visible; opening or choosing a topic never shares answers.

This is a web-only change. Reuse the current topic catalog and choice mutation; no API, migration, notification, or iOS change. Verify suggestion previews, alternate choices, flexible choice, withdrawal, active restrictions, and keyboard navigation.
