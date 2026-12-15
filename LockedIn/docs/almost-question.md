# The Almost Question

In an eligible web Inbox conversation, open **The Almost Question** below the composer. Choose whether you’d like a call, to meet each other’s friends, or to talk about dating exclusively. Selecting an item can reveal a match immediately. It never sends a message, changes Discovery visibility, or starts Lock In.

Open the panel again or select **Refresh choices** to see current matches. No push alerts or automatic refresh are used. Withdrawing removes the selection and the match on the next read. It cannot erase something the other person already saw.

## Enable in a test environment

1. Apply the API migrations with `npm run prisma -- migrate deploy` and run `npm run prisma:generate` from the services directory.
2. Set `SHARED_MESSAGING_ENABLED=true` and `ALMOST_QUESTION_ENABLED=true` on the API and restart it. Deploy the matching web client.
3. Open the same pre-Lock In conversation with two separate test accounts. Choose a question as one person. Check that the other still sees three unselected questions. Choose the same question as the second person and refresh the first panel. Both should see the match.
4. Withdraw, refresh the other panel, and check that the match disappears. Confirm the chat transcript and Lock In state have not changed.

The API stores only selected topics with their user and conversation IDs. The database removes choices on withdrawal, chat closure, promotion to a relationship, or deletion of the associated user or conversation. Disabling the feature hides it without deleting active choices. The web panel uses the shared messaging conversation route. Native iOS and legacy Discovery chat screens do not include it.
