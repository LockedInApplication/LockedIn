CREATE TABLE "DateRoulette" (
  "conversationId" TEXT PRIMARY KEY REFERENCES "ChatConversation"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "round" INTEGER NOT NULL DEFAULT 0,
  "state" JSONB NOT NULL
);

CREATE FUNCTION clear_date_roulette() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  DELETE FROM "DateRoulette" WHERE "conversationId" = NEW.id;
  RETURN NEW;
END;
$$;

CREATE TRIGGER clear_date_roulette AFTER UPDATE OF "closedAt" ON "ChatConversation"
FOR EACH ROW WHEN (NEW."closedAt" IS NOT NULL) EXECUTE FUNCTION clear_date_roulette();
