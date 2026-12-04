# LockedIn for iPhone

`LockedIn.xcodeproj` is the native iPhone app (iOS 17+). It uses the same account and Together note routes as the web app. This is the first development build, not a release candidate or a second LockedIn service.

## Run locally

1. Open `LockedIn.xcodeproj` in Xcode 16 or later.
2. If no iPhone is listed, install an iOS simulator runtime from **Xcode → Settings → Components**. Select the `LockedIn` scheme and an iPhone simulator, then press Run.
3. Choose **Try a sample space** to open Together as Avery and Sam. Write a note, edit it, and then use **Profile → Exit sample space**. Nothing in this flow leaves the device.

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
- Discover, Inbox, sign-up, recovery, settings, and Together’s Talk, Plans, Memories, and Our Week Together open the existing web pages while their native screens are built.

See the [foundation and parity roadmap](../../../docs/superpowers/specs/2026-12-04-lockedin-ios-foundation-design.md) for the build order.
