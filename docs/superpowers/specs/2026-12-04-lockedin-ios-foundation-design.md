# LockedIn for iPhone: foundation

## Intent

Build toward parity with the member-facing web app. Use the same accounts, relationships and permissions so a couple can mix iPhone and web. Start by proving one complete flow: sign in, open a mutually locked space, and read or share a Together note. This first build is not the full app or a distribution build.

## Approach

Use a SwiftUI iPhone target and a dependency-free local Swift package for the API and workspace state. An embedded website could cover more screens quickly but would not establish native navigation, session handling or device behavior. React Native would be useful if Android were in scope; the existing browser components still could not ship unchanged. SwiftUI is the chosen starting point for iPhone.

## First milestone

- Build `LockedIn.xcodeproj` for iPhone on iOS 17 or later, with the four existing member tabs in their current order. Start signed-in users on Together. Discover, Inbox, and unfinished account and Together features have clearly labeled web links rather than fake native actions. Sign-up, verification and recovery use the existing site for now.
- Sign in against the existing HTTPS web API using its existing verified-account flow. Keep sessions and drafts in memory for this build; do not store passwords, copy session cookies to Safari, enable extra reporting, or change the backend. Creation of a live account, deployment and App Store submission are out of scope.
- Read the signed-in overview and require matching account identity. Read and write one active note per partner through `/api/journey/relationships/:id/home-notes`, with the expected owner header. Only load notes in a mutually locked space. A denied or expired request clears displayed notes. Do not cache private data. A failed write preserves the draft while access remains valid.
- Match the warm paper, wine accents and editorial typography of LockedIn. The recipient and private sharing boundary are explicit. A replacement replaces the writer's previous note. Trim notes, limit them to 280 UTF-16 units, and reject empty or NUL-containing text as the web API does.
- Offer an explicitly labeled offline sample using the same view and state logic, with no network traffic or connection to production data. The sample resets when closed.

## Path to parity

1. Sign-in and Together notes, the milestone above.
2. Native Inbox, direct invitations, chat, mutual Lock In and their block/report flows.
3. Together's Talk (Room to Talk, check-ins and Atlas), Plans, Memories and Our Week Together, including record links and back navigation.
4. Discover browsing, onboarding, profile publication, visibility, preferences and moderation/report entry points; native Profile, recovery, privacy, deletion and notification controls.
5. Device tests for all access and consent paths, then a private TestFlight build with separate approval. No moderator reports, analytics policy changes or new product features are part of porting the existing member app.
