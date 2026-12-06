# LockedIn for iPhone

`LockedIn.xcodeproj` is the native iPhone app (iOS 17+). It uses the same account, chat, invitation and Together routes as the web app. This is a development build, not a release candidate or a second LockedIn service.

## Run locally

1. Open `LockedIn.xcodeproj` in Xcode 16 or later.
2. If no iPhone is listed, install an iOS simulator runtime from **Xcode → Settings → Components**. Select the `LockedIn` scheme and an iPhone simulator, then press Run.
3. Choose **Try a sample space** to open Together as Avery and Sam. Try a note, then tap **Message Sam** or open **Inbox → Sam** and send a sample reply. Use **Profile → Exit sample space** to reset it. Nothing in this flow leaves the device.
4. Choose **Try a sample invite** on the sign-in screen to practice from the beginning. Invite Sam, simulate Sam accepting, open Sam in Inbox, and ask to lock in. Together stays closed until you also simulate Sam choosing Lock In.
5. In **Try a sample space**, open **Together → Plans**. Send a suggestion or open **Make pizza together** under **Needs a reply** and accept it or suggest a change. Open **Coffee and a walk** to mark it complete and undo completion. The sample resets when you exit it and never changes a real plan.
6. Open **Together → Memories**. Start a **New envelope**, then use **Tuck in photos** to put **By the lake** inside. Watch the print slide into the pocket after the save. Tap **Flip to captions** to write on the postcard back. Back on the front, open the photo and tap **Pin a detail**. Tap a spot and choose **Text** or **Voice**. Sample voice notes use a synthetic sound; nothing uses the microphone or leaves the device.
7. From the Together home, open **Our Week Together**. Open **Coffee at the market** and go Back to the recap, then open **By the lake** and go Back again. Both open the original sample item in the app.
8. Open **Together → Talk → Room to Talk**. In **Suggestions**, open Sam’s question and tap **Let’s talk**. Send a sample reply and tap **Mark discussed**. Open the topic again from its shelf to see the reply and optional takeaway.
9. Open **Together → Talk → Check-ins**. Suggest a topic, then use the sample buttons to have Sam choose it, answer, and consent. Choose one answer to share and confirm your own consent separately. You can start another check-in and find the first one under **Past check-ins**.
10. Open **Together → Talk → Atlas → Support**. Explore the landmark and write your private meaning. Use the sample buttons to have Sam add a meaning, check what you heard, write a proposal, choose, and approve. Open the saved chapter to see the read-only result.
11. Open **Together → ⋯ → Manage Together**. Tap **Chat safety** to open Sam’s chat, then **Back to Manage Together**. Open **Leave Together** and choose **Stay in Together**; the sample must stay open. Reopen the sheet and confirm **Leave Together** to close only the sample. Verify that the sample-linked chat disappears from Inbox.
12. From **Try a sample invite**, open **Discover → Open Discovery profile**. Set up and save a private draft, then confirm that nothing is published until you review the draft, confirm you’re 18 or older, and tap **Publish profile**. Try **Pause Discovery** and **Resume visibility**. From **Try a sample space**, open **Manage Together → Discovery visibility** to verify the locked-in profile can’t resume.
13. After publishing the sample profile, go back to **Discover**. Open Riley to view a fictional profile and photo. Try **More people**, then **Previous people**. From Riley’s profile, cancel a report before sending a sample report, then block Riley and check that Jules is still in the results. No report or block leaves the device in the sample.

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
- Together’s next agreed plan and native Plans: suggest a plan with an optional day and note; accept, pass, suggest a change, or withdraw; then mark complete, undo completion, or cancel an agreed plan. The web and iPhone share the same records and enforce the same completion window.
- Together’s Memories gallery, photo detail and **Add a photo**, plus **Save a memory** from a completed plan. Sharing uses the same private photo on the iPhone and web. If one partner already saved a photo for that plan, **Open memory** opens it.
- Shared envelopes with a sealed shelf, open pocket, and postcard back, using the same cover photos and captions as the web. A short tuck animation follows confirmed filing; with **Reduce Motion**, the confirmation is still. Each partner can read the other’s caption and edit only their own. Removing an envelope without captions moves its photos to **Loose photos**.
- **Behind the Photo**: pin a spot on a photo, play a shared voice note, or write and record your own side. Recordings are up to 10 seconds and are only shared when you tap **Share voice note**.
- **Our Week Together** is an optional, private recap of the last completed Monday–Sunday week (UTC), with the same highlights as the web. Tap a completed plan or shared photo to open it natively; Back returns to the recap.
- **Room to Talk** opens natively under Together’s Talk. Use the same shelves, topics, suggestions, replies, follow-up questions, in-person labels, and takeaways as on the web. Removing a shelf moves its topics and history to **Unsorted**.
- **Check-ins** opens natively under Talk. Both people choose a topic, save answers privately, and separately consent to reveal. Written context is opt-in too. The iPhone shows the server’s mutually selected comparison and past shared snapshots.
- **The Atlas of Us** opens natively under Talk. Both people write independently, check what they heard, and preserve separate proposals. Choose one, blend them, or keep both; only two approvals on the same version create a shared chapter. You can revisit earlier chapters without changing them.
- **Manage Together** opens natively from Together’s **⋯**. Chat safety opens the linked native chat when available, and Discovery visibility opens its in-app controls. Together reporting still opens on the web. Confirming **Leave Together** ends the space and closes its linked chat for both people. Other chats stay open and Discovery visibility doesn’t change automatically. Test leaving only in the sample or with controlled accounts.
- **Discovery profile** supports private drafts, reviewing and explicitly publishing text changes, and pausing or resuming visibility. Its text editor preserves existing photos and photo prompts. Photo management and publishing changes to attached photos, matching preferences, and location checks stay on the web.
- **Discover browsing** shows the same eligible profiles and approved photos as the web. Browse by confirmed area, saved distance preferences, or city as the current settings allow. Profiles and photos can be reported in the app, and blocking a profile removes it from the results. Sending a new Discovery invitation still opens the web.
- To add context to a report, tap the ellipsis next to a received message and choose **Other**. **Cancel** discards the explanation without submitting; **Send report** submits it with the selected message.
- Discover-origin Lock In, invitation management and accepting email invites, sign-up, recovery, and most account settings remain on the web.

## Test Discover browsing across iPhone and web

1. Use an eligible test account with a published profile. Finish any required matching and location setup on the web. Open **Discover** on iPhone. Compare eligibility, order, and approved photos with the same account on the web.
2. Navigate **More people → Previous people**. Open a profile and go Back. If a second test account pauses or removes its publication, reopening its profile should say it’s unavailable; refreshing should remove it from results.
3. On the web, pause the browsing account or update its matching preferences. Reopen Discover on iPhone and check that the app respects those changes. An expired location check should prompt you to confirm your area rather than switching to a broader search.
4. Test profile/photo reports and blocks in the sample or with disposable accounts. Confirm that cancel sends nothing and that blocking removes only that profile from results.

## Test Discovery profile across iPhone and web

1. Use an eligible test account. In **Discover → Open Discovery profile**, save a private draft on iPhone. Open the web editor with the same test account and confirm it has the draft while the published profile is unchanged.
2. On iPhone, review and publish the saved draft with explicit consent. Pause it and check that the web shows **Paused** without closing existing chats. Save another private edit, resume, and verify that only the already-published version is visible.
3. Change the draft on the web while it’s being edited or reviewed on iPhone. A stale save or publish must ask for a refresh, not overwrite or publish the newer draft. Check that saving text does not change existing photo order or photo prompts.
4. With two controlled accounts, lock in and check **Manage Together → Discovery visibility**. Resume must be unavailable. After leaving Together, check that the previously paused profile stays paused until you explicitly resume it.

## Test Atlas across iPhone and web

1. Use a locked-in pair of test accounts. Open **Together → Talk → Atlas** on both platforms. Start a landmark from one side and add one meaning privately. The other side should see that a response is ready without seeing it yet.
2. Add the second meaning, summarize what each person heard, and confirm both summaries. Write separate proposals and use the same or different choices to check the final draft or blend flow.
3. Approve one version. Revise it from the other account and verify neither approval carries over. Approve the new version from both sides, then open the completed chapter on iPhone and confirm it is read-only.

## Test Check-ins across iPhone and web

1. Use a locked-in pair of test accounts. Suggest a topic in **Together → Talk → Check-ins** on iPhone. On the web, accept the same topic or choose **Either works for me**. Pull down to refresh the iPhone check-in.
2. Save answers on both sides. Select one answer on both accounts, and leave another private on one account. Add written context on iPhone but leave its separate sharing toggle off. Saving alone must not show a comparison.
3. Consent on only one platform first, and verify the other person still has a consent choice and no comparison. Then consent on the other account. Verify that both see only the mutually selected answer, without the unshared context. Choosing a new check-in should put that comparison in **Past check-ins**.

## Test Room to Talk across iPhone and web

1. Use two locked-in test accounts. On iPhone, add a topic and tap **Suggest we talk**. On the web, open the other account’s **Room to Talk → Suggestions** and tap **Let’s talk**.
2. Pull to refresh the topic on iPhone. Send a reply, then add a follow-up from the web. Answer it on iPhone and check that the quoted question appears on both platforms. A topic opened before a change refreshes while visible.
3. Mark the topic discussed with an optional takeaway. Verify that both accounts can read the history, but neither can post a new reply until the topic is reopened and both agree to talk again.
4. With a topic open, cover the app or leave Together from the other test account. Verify private contents and any draft no longer appear until the app confirms access again.

## Test the weekly recap across iPhone and web

1. Use a locked-in pair of test accounts with a completed plan or shared photo from the previous UTC week. Compare the dates and highlights in **Together → Our Week Together** on iPhone and web.
2. Tap a plan or photo, verify it opens the original item, and tap Back. A week without highlights should show the empty message, not an error.
3. With the recap open on iPhone, leave Together on the other test account. After a refresh, verify that the recap is no longer accessible.

## Test Memories across iPhone and web

1. Use a locked-in pair of test accounts. Plans can be empty. Share a synthetic photo on the web and open it in **Together → Memories** on iPhone.
2. Tap **Add a photo**, enter a name, and preview a test photo. **Cancel** should leave the gallery unchanged. Reopen, name the memory, pick a photo, and tap **Share photo**.
3. Check that the photo opens natively, that Back returns to Memories, and that the other account sees it in **Loose photos** on the web after refreshing.
4. For the plan shortcut, open a completed plan without a photo and tap **Save a memory**. Sharing should return to that plan via Back and show **Open memory**; a second person trying to save from the same plan should open the first photo instead.
5. On iPhone, create and customize an envelope, tuck in a photo, and write a back caption. Check that the other account can open it on the web. Make an edit on the web and verify it appears in the open iPhone Memories view after the next refresh, or pull down to refresh.
6. Pin a spot and share a written note. On your first voice note, tap **Enable microphone**, allow it in the iOS prompt, then tap **Record** when you’re ready. Preview before sharing. Play it from the test partner’s web account, and confirm replacing your voice keeps your text and your partner’s side.
7. Use the app switcher while a draft is open or a clip plays; the draft should be concealed and playback should stop. Test headphone disconnection during playback and verify VoiceOver can select more than one photo position. Denying microphone access must not stop you from writing.

## Test native Plans across iPhone and web

1. Use a locked-in pair of test accounts. On iPhone, open **Together → Plans → Suggest a plan**, enter a title and note, and leave the day blank. Cancel once to verify nothing was sent, then reopen and send it.
2. On the web, open the recipient’s **Needs a reply** and suggest a change. Pull down to refresh Plans on iPhone. Accept the changed suggestion and verify both accounts see it under **Coming up**.
3. Open the plan and tap **Mark complete**, then **Undo completion**. Verify that both sides show the same status after refreshing. A future-dated plan can’t be completed early. A saved memory stays in Memories even if completion is undone.
4. Try passing on a received suggestion, withdrawing an outgoing suggestion, and canceling an agreed plan. Verify the corresponding entries in **Past plans** on both platforms.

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

## Our Little Pal preview

In the sample workspace, open **Together → Our Little Pal**, name and adopt a fox, and try **Play cozy scene**. Suggest a start date and use **Have Sam confirm (sample)** to test the two-step confirmation without a live account.

The three medium Home Screen widgets are **Pet at Home**, **Next Date**, and **Days Together**. Add them individually and drag them onto each other to swipe between them in a stack. Smart Rotate is managed by iOS. The optional toggle in the fox room allows date counts on this device. Without a qualifying agreed plan or confirmed date, the corresponding card shows a generic fox. The widget never shows pet names or plan titles.

The simulator uses the included shared entitlements. To test live counts on a physical iPhone, an authorized team owner needs to register or verify `group.com.lockedinapplication.lockedin.widgets`, associate it with both the app and widget App IDs, and configure both targets’ device entitlements and signing profiles. Live adoption and confirmation also require deploying the API and its migration. None of those release steps is performed by the simulator build.
