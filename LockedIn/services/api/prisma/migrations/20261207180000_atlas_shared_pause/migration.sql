CREATE TYPE "AtlasPauseStatus" AS ENUM ('proposed', 'paused', 'rescheduling', 'completed', 'cancelled');

CREATE TABLE "AtlasSharedPause" (
    "relationshipId" TEXT NOT NULL PRIMARY KEY REFERENCES "Relationship"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "id" TEXT NOT NULL UNIQUE,
    "revision" INTEGER NOT NULL,
    "agreementVersion" INTEGER NOT NULL,
    "status" "AtlasPauseStatus" NOT NULL,
    "agreedCheckInAt" TIMESTAMP(3),
    "proposedCheckInAt" TIMESTAMP(3),
    "proposedById" TEXT REFERENCES "user"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "note" TEXT,
    "readyById" TEXT REFERENCES "user"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    "completedAt" TIMESTAMP(3)
);

CREATE INDEX "AtlasSharedPause_proposedById_idx" ON "AtlasSharedPause"("proposedById");
CREATE INDEX "AtlasSharedPause_readyById_idx" ON "AtlasSharedPause"("readyById");
