# LockedIn iOS: Lilac redesign

Reference: approved six-screen LockedIn mockup (lilac, plum and peach), Dec 6, 2026. Design sequence: profile setup → Discover → candidate profile → Inbox → mutual Lock In → Together.

## Shared rules

- Light canvas warm off-white `#FCFAF7`, soft lilac `#EEE8FB` for quiet surfaces, plum `#38284E` for primary actions, dark aubergine ink, peach `#F5D9CC` reserved for invitations and notes. Adapt dark mode without lowering legibility.
- Fraunces for editorial headings and names, Manrope for supporting text and actions. Retain native controls, Dynamic Type, VoiceOver and minimum 44-point targets.
- Use one dominant action per screen, rounded rectangles, restrained borders, consistent spacing and SF Symbols. Keep Discover, Inbox, Together and Profile navigation. Keep all existing account gates, privacy, and mutual consent. Do not render fictional mockup data in real profiles.

## Screen checklist

| Screen | Match the reference |
| --- | --- |
| Profile setup | Progress above the title; clear field labels; one primary save action; explain that drafts stay private. Photos remain optional. |
| Discover | Editorial title, subtle area control, lead photo then name and shared interests, one View profile action. No swipe actions. |
| Candidate profile | Large published photos, then relationship intention, bio and interests; conversation action retains current eligibility. |
| Inbox | Clear Inbox title, incoming invitations stand apart in peach, messages remain a simple list. |
| Lock In | Existing consent flow, distinct status for each person where available, one deliberate confirm action. Never imply mutual consent early. |
| Together | Pair heading, peach note card leading the workspace, lilac shortcuts for Talk, Plans, Memories and Our Little Pal. Preserve other accessible actions. |

## Verification

Check the implementation screen by screen against the mockup, not just the palette. Build the simulator, run the iOS core suite, and test representative visual states where a sample or test session is available. Report any screen or state not visually exercised. No push, install or web changes in this pass.

### First implementation pass

- Simulator build passed; both font binaries and OFL notices are bundled. The simulator launch screen was visually inspected for the new colors, wordmark, and legibility. The 194 iOS core tests passed.
- Setup: progress and labeled basics are in place; optional photo management remains after saving the draft, not inside the initial fields.
- Discover and candidate profile: larger images and photo-first order are in place; native media remains a vertical list rather than the mockup’s carousel. Starting a conversation still opens the web where required.
- Inbox: separate invitations and message areas in the new palette. The highlighted invitation entry is a web shortcut, not a live native invitation row.
- Lock In: choice status and primary action are styled inside chat. The full-screen illustrated ceremony is not part of this pass.
- Together: peach note card and lilac navigation tiles are in place. Existing user images and generated artwork are not substituted for the mockup's demonstration content.
- In-app visual acceptance is still open for all six flows, including larger Dynamic Type and dark mode.
