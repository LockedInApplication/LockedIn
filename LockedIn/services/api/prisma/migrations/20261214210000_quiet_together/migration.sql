ALTER TABLE "Relationship" ADD COLUMN "leftTogetherAt" TIMESTAMP(3),
  ADD COLUMN "goodbyeAuthorId" TEXT, ADD COLUMN "goodbyeText" TEXT;
ALTER TABLE "Relationship" ADD CONSTRAINT "Relationship_goodbye_pair"
  CHECK (("goodbyeText" IS NULL AND "goodbyeAuthorId" IS NULL) OR
    ("goodbyeText" IS NOT NULL AND "goodbyeAuthorId" IS NOT NULL AND "leftTogetherAt" IS NOT NULL));
ALTER TABLE "RelationshipMember" ADD COLUMN "hideTogetherDays" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN "hideLittlePal" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN "hideMemoryThrowbacks" BOOLEAN NOT NULL DEFAULT false;
