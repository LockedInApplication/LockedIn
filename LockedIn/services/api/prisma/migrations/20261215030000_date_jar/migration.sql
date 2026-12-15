CREATE TABLE "DateJar" (
  "relationshipId" TEXT PRIMARY KEY REFERENCES "Relationship"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  "state" JSONB NOT NULL
);

CREATE FUNCTION clear_ended_date_jar() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  DELETE FROM "DateJar" WHERE "relationshipId" = NEW.id;
  RETURN NEW;
END;
$$;

CREATE TRIGGER clear_ended_date_jar AFTER UPDATE OF "status" ON "Relationship"
FOR EACH ROW WHEN (NEW."status" <> 'ACTIVE') EXECUTE FUNCTION clear_ended_date_jar();
