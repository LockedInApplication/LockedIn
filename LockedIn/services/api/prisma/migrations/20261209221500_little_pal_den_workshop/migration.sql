CREATE TABLE "LittlePalDen" (
    "relationshipId" TEXT NOT NULL,
    "revision" INTEGER NOT NULL DEFAULT 0,
    "tokens" INTEGER NOT NULL DEFAULT 100,
    "colors" JSONB NOT NULL,
    "items" JSONB NOT NULL,
    "proposal" JSONB,

    CONSTRAINT "LittlePalDen_pkey" PRIMARY KEY ("relationshipId"),
    CONSTRAINT "LittlePalDen_tokens_nonnegative" CHECK ("tokens" >= 0),
    CONSTRAINT "LittlePalDen_relationshipId_fkey" FOREIGN KEY ("relationshipId")
        REFERENCES "LittlePal"("relationshipId") ON DELETE CASCADE ON UPDATE CASCADE
);
