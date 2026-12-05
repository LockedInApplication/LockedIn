# LockedIn for iPhone

`LockedIn.xcodeproj` is the native iPhone app (iOS 17+). It uses the same account, chat, invitation and Together routes as the web app. This is a development build, not a release candidate or a second LockedIn service.

## Run locally

1. Open `LockedIn.xcodeproj` in Xcode 16 or later.
2. If no iPhone is listed, install an iOS simulator runtime from **Xcode → Settings → Components**. Select the `LockedIn` scheme and an iPhone simulator, then press Run.
3. Choose **Try a sample space** to open Together as Avery and Sam. Try a note, then tap **Message Sam** or open **Inbox → Sam** and send a sample reply. Use **Profile → Exit sample space** to reset it. Nothing in this flow leaves the device.
4. Choose **Try a sample invite** on the sign-in screen to practice from the beginning. Invite Sam, simulate Sam accepting, open Sam in Inbox, and ask to lock in. Together stays closed until you also simulate Sam choosing Lock In.
5. In **Try a sample space**, tap **Next up** or **Together → Plans**. Open **Coffee and a walk**, tap **Mark complete**, and check **Past plans**. The sample resets when you exit it and never changes a real plan.
6. Open **Together → Memories** and tap **By the lake** to view a shared photo. Go back and tap **Add a photo**, name the memory, choose a photo, and tap **Share photo**. No plan is required. Photos picked in sample mode are never uploaded.

Logging in instead uses the existing public LockedIn site and needs a verified account. A first request may have to wait for the hosted API to wake. Use a controlled test account when verifying live behavior. The first build keeps sessions in memory; quitting the process requires logging in again. It does not transfer a session to Safari, so web links may ask you to log in there separately. A device install needs a development signing team; the bundle ID here is for development and is not registered for distribution by this work.

## Verify

From this directory:

```sh
swift test --package-path Core
xcodebuild -project LockedIn.xcodeproj -scheme LockedIn \
  -destination 'generic/platform=iOS' -derivedDataPath DerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

The Swift tests use synthetic inputs, not LockedIn accounts or a production server. A generic iOS build compiles against the SDK without running it on a device. Before a beta, check sign-in and sign-out on a simulator or iPhone, and use two controlled accounts to share a note from iPhone to web and back. Verify that leaving or losing account access also removes the visible notes.

## What’s native today

- Sign-in, the four-tab shell, Profile's signed-in identity and sign-out, and Together's note read/write flow.
- Inbox and text chat for existing Discover, direct-invite, and Together conversations, with earlier message history, reporting and contact blocking. Open the same thread from Together’s Message button.
- Outgoing private invitations from Inbox or the empty Together screen, with a native share link. Accept the invitation on the web, then use the same chat on both platforms. The direct chat supports requesting, withdrawing, accepting or passing on Lock In.
- Together’s next upcoming agreed plan, native Plans list and details, and **Mark complete**. The web and iPhone use the same plans and completion window; changes are checked against the server before displaying completion.
- Together’s Memories gallery, photo detail and **Add a photo**, plus **Save a memory** from a completed plan. Sharing uses the same private photo on the iPhone and web. If one partner already saved a photo for that plan, **Open memory** opens it.
- To add context to a report, tap the ellipsis next to a received message and choose **Other**. **Cancel** discards the explanation without submitting; **Send report** submits it with the selected message.
- Discover browsing and Discover-origin Lock In, invitation management and accepting email invites, sign-up, recovery, settings, plan creation and editing, and Together’s Talk, envelopes, written/voice photo details, and Our Week Together remain on the web.

## Test Memories across iPhone and web

1. Use a locked-in pair of test accounts. Plans can be empty. Share a synthetic photo on the web and open it in **Together → Memories** on iPhone.
2. Tap **Add a photo**, enter a name, and preview a test photo. **Cancel** should leave the gallery unchanged. Reopen, name the memory, pick a photo, and tap **Share photo**.
3. Check that the photo opens natively, that Back returns to Memories, and that the other account sees it in **Loose photos** on the web after refreshing.
4. For the plan shortcut, open a completed plan without a photo and tap **Save a memory**. Sharing should return to that plan via Back and show **Open memory**; a second person trying to save from the same plan should open the first photo instead.

## Test native Plans across iPhone and web

1. Use a locked-in pair of test accounts. On the web, create and accept a shared plan without a date, or use one whose scheduled day has started.
2. On iPhone, open **Together → Plans** or **Next up**. Select the plan and verify its title, date and note. A future-dated plan stays visible but cannot be completed early.
3. Tap **Mark complete**. Verify the detail says **Completed**, the plan is in **Past plans**, and the other account sees the same completed record after refreshing Plans on the web.

## Test an invite and Lock In across iPhone and web

1. Use two verified test accounts that aren't already locked in. On the iPhone, open **Inbox → Invite someone**, enter the other account’s email, and tap **Send private invite**. The recipient can use the email or **Share private link**.
2. On the web, sign in with the invited email, open and accept the invitation. Refresh Inbox on the iPhone and open the resulting conversation. Confirm you can message each other and Together is still closed.
3. On the iPhone, choose **Ask to lock in → Send request**. Confirm the iPhone is waiting and Together still hasn’t opened. On the web, open the same chat, choose **Lock in together**, and confirm.
4. In the iPhone chat, wait for the foreground refresh (about 15 seconds) or tap **⋯ → Refresh**. Tap **Open Together**. Confirm the same partner appears and **Message** returns to the same conversation. For the reverse consent test, have the web account initiate the Lock In request and confirm on the iPhone.

## Test iPhone ↔ web messaging

1. Install the new development build from Xcode on your iPhone. Sign in as one member of a pair of already-connected, verified test accounts.
2. Sign in as the other member on the web, for example in a private browsing window. Open the same conversation in Inbox on both devices.
3. Send a short test message on the iPhone and reply on the web. Leave the phone chat open for up to one foreground refresh interval (about 15 seconds), or pull down to refresh. Check that the reply appears in the same thread.

The existing live API is used for signed-in tests. Use the offline sample for practice or controlled test accounts for block/report; those actions are real when signed in. No server deploy is required for this build. Native unread status, push notifications, attachments and rich plan cards are not part of this test.

See the [foundation and parity roadmap](../../../docs/superpowers/specs/2026-12-04-lockedin-ios-foundation-design.md) for the build order.
