# The Almost Question

In an eligible web Inbox conversation, open **The Almost Question** below the composer. Choose whether you’d like a call, to meet each other’s friends, or to talk about dating exclusively. Selecting an item can reveal a match immediately. It never sends a message, changes Discovery visibility, or starts Lock In.

Open the panel again or select **Refresh choices** to see current matches. No push alerts or automatic refresh are used. Withdrawing removes the selection and the match on the next read. It cannot erase something the other person already saw.

## Rollout order

Leave `ALMOST_QUESTION_ENABLED` off during deployment.

- If shared messaging is off, complete the [shared messaging rollout](shared-messaging-rollout.md) first, including its writer upgrade and backfill checks. This flag changes direct invitation acceptance to open Inbox chat first. It does not grant mutual Lock In.
- From the API deployment’s services directory run `npm run check:almost -- --before-migrate` before migration. This checks the target PostgreSQL version and fails if the Almost Question flag is already on. The trigger uses [PostgreSQL 11 or newer syntax](https://www.postgresql.org/docs/11/sql-createtrigger.html). Use a supported PostgreSQL version. The local test database is independent of production.
- Run the following steps in staging before repeating them in production.

1. Apply the API migrations (including `20261215010000_almost_choices`) with `npm run prisma -- migrate deploy` and run `npm run prisma:generate` from the services directory.
2. Deploy the updated API and web client with the feature off. Run `npm run check:almost` in the API environment. The read-only check verifies the generated Prisma model, migration record, table, cleanup trigger, shared messaging flag and messaging integrity counts. It does not apply a backfill or change any settings. Stop if the command fails.
3. Set `ALMOST_QUESTION_ENABLED=true` on all API instances and restart them. Repeat `npm run check:almost` and confirm the reported flag is now true.
4. Open the same pre-Lock In conversation with two separate test accounts. Choose a question as one person. Check that the other still sees three unselected questions. Choose the same question as the second person and refresh the first panel. Both should see the match.
5. Withdraw, refresh the other panel, and check that the match disappears. Confirm the chat transcript and Lock In state have not changed.

## Local two-account browser check

From the services directory, set `DISCOVERY_TEST_ADMIN_URL` to a disposable local PostgreSQL administrator connection. Use the existing harness with Playwright and Chrome installed. Set `LOCKEDIN_PLAYWRIGHT_MODULE` if Playwright is installed outside the project.

```sh
DISCOVERY_TEST_FILES=almost-question.integration.spec.ts LOCKEDIN_BROWSER_SCENARIO=almost node scripts/verify-discovery.mjs --messaging-browser
```

The check also simulates a temporary failure, confirms cleanup after a separate mutual Lock In, and opens Little Pal settings at 320 and 393 pixels.

## Data handling

The API stores only selected topics with their user and conversation IDs. The database removes choices on withdrawal, chat closure, promotion to a relationship, or deletion of the associated user or conversation. Disabling the feature hides it without deleting active choices. The web panel uses the shared messaging conversation route. Native iOS and legacy Discovery chat screens do not include it.
