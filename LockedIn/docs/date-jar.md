# The Date Jar

Open **Together → Plans** after mutual Lock In. Choose a jar, add an idea or shake to draw. Our Jar starts empty. Little Adventures, Under $30, Stay In, Miles Apart and Someday come with three starter ideas each. The budget label is a suggestion in USD. Check actual prices before making a plan.

## Sharing and surprises

Both people see ordinary additions, the latest draw and the shared Saved for later list. Use **Refresh jar** to see your partner’s changes. Each person can add up to 100 ideas and remove their own slips. Drawing skips the last slip when another option is available in the same jar.

For Surprise Me, only the author can read a sealed slip. The recipient sees a count and can draw a random unopened surprise. Drawing permanently reveals it to both people. Removing a slip does not erase a separate plan or memory. The server checks active membership and mutual Lock In on reads and writes. The database deletes the jar when the relationship leaves active status or is deleted.

In Inbox → Plan a date → Date Roulette, a winner can be saved to Our Jar once the pair is mutually locked in. Only the winning title and details go into the jar. **Plan it** fills in an editable suggestion. Sending, accepting and completing the plan follow the existing Plans flow. Either person can choose **Save a memory** after completion.

## Deployment and verification

This builds on the Date Roulette branch. In staging, apply migration `20261215030000_date_jar` after `20261215020000_date_roulette` with `npm run prisma -- migrate deploy` from services. Run `npm run prisma:generate`, deploy the API, then deploy the web client. No new flag is needed. The standalone jar works independently of the Inbox date planner flag.

Run the following from services with a disposable local PostgreSQL administrator URL in `DISCOVERY_TEST_ADMIN_URL`, Playwright and Chrome installed.

```sh
DISCOVERY_TEST_FILES=date-jar.integration.spec.ts,date-roulette.integration.spec.ts LOCKEDIN_BROWSER_SCENARIO=roulette node scripts/verify-discovery.mjs --messaging-browser
```

Repeat the two-account journey in staging before production. Check that a recipient cannot read a sealed title or note, that a second draw skips a previous pick when possible, and that a completed plan offers memory creation.
