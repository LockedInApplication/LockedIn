CREATE TYPE "LittlePalSpecies" AS ENUM ('FOX');

CREATE TABLE "LittlePal" (
    "relationshipId" TEXT NOT NULL,
    "species" "LittlePalSpecies",
    "name" VARCHAR(32),
    "startDay" VARCHAR(10),
    "proposedDay" VARCHAR(10),
    "proposedById" TEXT,
    "proposalVersion" INTEGER NOT NULL DEFAULT 0,
    CONSTRAINT "LittlePal_pkey" PRIMARY KEY ("relationshipId"),
    CONSTRAINT "LittlePal_pet_fields" CHECK (("species" IS NULL) = ("name" IS NULL)),
    CONSTRAINT "LittlePal_proposal_fields" CHECK (("proposedDay" IS NULL) = ("proposedById" IS NULL)),
    CONSTRAINT "LittlePal_relationshipId_fkey" FOREIGN KEY ("relationshipId") REFERENCES "Relationship"("id") ON DELETE CASCADE ON UPDATE CASCADE
);
