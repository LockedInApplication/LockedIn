# Optional account photo for iPhone

- Profile has one optional account photo. Initials remain the default. Users preview and explicitly save a photo from their device, or remove it.
- You see your photo in Profile. Members of an active chat see their counterpart’s photo in Inbox and Chat; an active locked-in pair sees the partner photo in Together. Unaccepted invitations and Discover browsing do not expose it. An owner can explicitly preview and copy an approved published Discovery photo, without finding the original again. Saving or removing either photo never alters the other.
- Separate storage from Discovery, scoped authenticated media reads, no public URLs or persistent client cache. Recheck chat and Together authorization when requesting a counterpart’s photo. Use the existing block and leave rules. Discard displayed images when the screen is no longer active.
- Accept bounded JPEG uploads, decode and re-encode as a small square JPEG without original metadata. Cascading deletion removes the image on account deletion.
- No web UI redesign or live deployment in this pass. Build and test the server and native clients; apply the backend migration and deploy before shipping the phone build.
