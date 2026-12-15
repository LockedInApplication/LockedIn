# Date Roulette

In the web Inbox, open **Plan a date → Date Roulette** when there is no current plan. Both people need to open the same chat and save their own picks. No invitation, notification or message is sent by playing.

- The lower total budget sets the ceiling on suggested spending in USD. Free ideas assume free public spaces. Check opening hours, admission, prices and transport before agreeing to go.
- A relaxed preference takes priority. Conflicting times or settings require someone to adjust their choices. The deck mixes both moods. Ideas are prompts, not live venue listings.
- Both people see the same three ideas. A matching vote wins. Split votes are resolved by an equal random draw between the two selections. The first voter sees the result on refresh or within about eight seconds while waiting in the open panel.
- Continue to places returns to the regular planner. Choose a public venue and a time separately. The winning activity is not attached to the invite.
- Either person can clear a round after submitting picks. This also clears the other person’s choices. Closing the panel alone preserves the round.

## Privacy

The API stores one round per conversation. It returns no partner preference sheet or individual vote. Suggestions and results can still imply choices. In particular, a different winning idea tells you which idea your partner picked. Both ballots and preferences are discarded when the winner is saved. Clearing a round, closing a chat or deleting the chat removes its selections. The round survives mutual Lock In while the conversation remains open.

## Deployment

Apply migration `20261215020000_date_roulette` in staging first. From the services directory run `npm run prisma -- migrate deploy` and `npm run prisma:generate`. Deploy the matching API before the web client. This uses the existing `DATE_PLANS_ENABLED=true` setting. No new feature flag is required. Keep the additive migration in place if rolling back the web client.

## Verification

Use two test accounts in a chat with date planning enabled. Check a conflict, a compatible round, a split vote, the matching result on both accounts and the return to the place picker. Verify the chat transcript stays unchanged.

For the automated check, set `DISCOVERY_TEST_ADMIN_URL` to a disposable local PostgreSQL administrator connection. With Playwright and Chrome installed, run from services.

```sh
DISCOVERY_TEST_FILES=date-roulette.integration.spec.ts LOCKEDIN_BROWSER_SCENARIO=roulette node scripts/verify-discovery.mjs --messaging-browser
```
