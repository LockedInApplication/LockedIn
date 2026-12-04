# LockedIn for iPhone: Inbox and chat

Build the messaging part of the [iPhone parity roadmap](./2026-12-04-lockedin-ios-foundation-design.md) first. A person opens an existing conversation on iPhone, sends a text reply, and sees the same thread and replies on the web. Discover, direct-invite, and Together chats use the web app's existing identities and permissions. One phone and one browser logged into two connected accounts are the acceptance test.

## Approach

Use SwiftUI with the existing authenticated HTTPS session, native navigation and a small, foreground-only refresh while viewing a chat. This tests the real native app without starting a new messaging service. A browser wrapper would cover more actions quickly but would leave native messaging untested. Bringing the invite and mutual Lock In flows over now would make this first two-account test depend on substantially more consent and onboarding work.

## First build

- Show existing authorized conversations in Inbox. De-duplicate a Discover thread that is already in the direct or Together list. Load earlier connections and text history without losing messages or duplicating a reply after a retry. The Together Message action opens the same thread.
- Display sent and received text in one chronological transcript. Refresh only while the signed-in Inbox is visible and active. A send requires explicit action, at most 2,000 UTF-16 units after trimming, no NUL, and a matching server receipt. An unchanged retry reuses the request UUID.
- Report a received message and block contact via the existing source-specific endpoints. Confirm blocking and explain that it stops chat without ending Together or deleting sent messages. Never display an old thread after denied access; clear private state on logout or account change. Keep drafts and transcripts in memory, cover them while the app is inactive, and reload access before exposing them again.
- Add an offline sample conversation to the existing sample space. Sample messages and safety actions never reach the server and reset when the sample ends.
- iOS 17+, the existing web API and bundle identity, no new dependencies, no production changes or test messages sent by the developer. Direct invitation actions, mutual Lock In, unread/read-state sync, push notifications, attachments and native shared-plan cards are outside this build. The web remains available for those flows.
