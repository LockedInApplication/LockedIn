# Web Together and Inbox — design QA

- Source: the approved “01 · Together / 02 · Inbox” desktop mockup in the design conversation (1536 × 1024 design board).
- Target states: mutually locked-in Together home with a note and weekly memories; Inbox with a private thread selected. Intended checks at 1440 × 900 and 390 × 844 CSS pixels, DPR 1.
- Implementation screenshot: unavailable. Both the in-app Browser and Chrome returned “Local browser access is unavailable for this chat.” Full-view and focused visual comparisons, interaction checks, and browser console checks could not be performed.

## Findings

- Browser QA is blocked. Confirm the loaded Fraunces and Manrope weights, note and tile spacing, peach/lilac balance, actual thumbnail crop and image clarity, and copy wrapping at both sizes. Check that the chat list remains visible alongside the open thread at desktop widths and is replaced by the thread and Back to Inbox action on narrow screens.
- The mockup uses fictional notes, photos, and messages. The implementation reads the existing private data and shows genuine empty and access states; fixture images are not shipped. Existing invitations, safety controls, account gates, and real chat routes remain available.

## Checks completed

- 339 web tests passed, including selected Inbox threads, shortcut and recap gating, and lilac palette contrast. TypeScript passed. Both changed local routes compiled and returned HTTP 200. These checks are not a visual comparison.

## Next check

Open both routes in a browser using a paired test account. Capture desktop and narrow-window screenshots, compare them with the mockup, and exercise thread selection, Back to Inbox, notes, and recap navigation before release.

final result: blocked
