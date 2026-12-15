CREATE TABLE "AlmostChoice" (
  "conversationId" TEXT NOT NULL REFERENCES "ChatConversation"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "userId" TEXT NOT NULL REFERENCES "user"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "topic" TEXT NOT NULL,
  PRIMARY KEY ("conversationId", "userId", "topic")
);
CREATE INDEX "AlmostChoice_userId_idx" ON "AlmostChoice"("userId");

-- All closure paths and promotions already update ChatConversation under lock.
-- Remove private selections as part of that same transaction.
CREATE FUNCTION clear_almost_choices() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  DELETE FROM "AlmostChoice" WHERE "conversationId" = NEW.id;
  RETURN NEW;
END;
$$;

CREATE TRIGGER clear_almost_choices
AFTER UPDATE OF "closedAt", "relationshipId" ON "ChatConversation"
FOR EACH ROW WHEN (NEW."closedAt" IS NOT NULL OR NEW."relationshipId" IS NOT NULL)
EXECUTE FUNCTION clear_almost_choices();
