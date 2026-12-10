# Atlas Space: private chat mute on web

## Goal

Give someone who needs space an immediate, useful action with no writing, no partner approval, and no change to their relationship. Keep the Atlas trail and existing chapters intact.

## Approach

- Keep the existing shared pause as its own coordinated activity. Reusing it for a private mute would mix two distinct actions and could disclose that someone took space.
- Avoid the existing account-wide notification switch: muting one conversation should not silence unrelated chats.
- Use a private preference for the signed-in person and the existing Together conversation. Surface it from the Space landmark and the web chat menu. Muting is distinct from blocking or leaving Together.

## Web behavior

- Selecting Space leads with **Mute this chat**, even without a completed Space chapter. Explain: “Messages still come through. Your partner won’t be notified.” Keep reflection available as an optional path, including existing shared material and saved work.
- A successful mute changes the control to **Unmute this chat**. The preference persists across reloads and signed-in devices until manually reversed. If no existing Together chat is available, explain that there is no chat to mute; do not create one automatically.
- The mute silences that conversation’s alerts and removes it from the global unread badge while muted. Messages still arrive and remain available in the conversation. Do not mark messages as read as part of mute/unmute. Do not replay alerts on unmute; existing unread messages may count again through the normal unread summary.
- **Tell my partner I need space** is separate. Preview “I need some space right now.” Send only on explicit confirmation, through the existing Together chat. No writing or return time required. Muting does not send the message; sending does not mute.
- A failed change must show an error and must not claim the chat is muted or unmuted until confirmed. This release adds web controls only. No new reminder, Atlas scoring, or changes to the other landmarks.

## Privacy and verification

- Keep the preference private to the authenticated conversation member. Do not send a chat event, partner notification, or partner-visible mute field. Do not affect the partner’s settings or unrelated conversations. Preserve existing chat access, blocking, and account-switching guards.
- Verify with two accounts: A mutes, B sends, A receives the message quietly, and B sees no mute status. Verify persistence after reload, other conversations’ alerts, unmute without replaying alerts or marking messages read, and explicit sending of the preset message without changing mute state.
- Add an additive database migration for persistent mute state. Implementation and release are separate; no production deployment is part of this design.
