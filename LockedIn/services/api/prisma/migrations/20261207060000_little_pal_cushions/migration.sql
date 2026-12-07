CREATE TABLE "LittlePalCushion" (
    "relationshipId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "LittlePalCushion_pkey" PRIMARY KEY ("relationshipId", "userId"),
    CONSTRAINT "LittlePalCushion_relationshipId_fkey" FOREIGN KEY ("relationshipId") REFERENCES "Relationship"("id") ON DELETE CASCADE ON UPDATE CASCADE,
    CONSTRAINT "LittlePalCushion_userId_fkey" FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE INDEX "LittlePalCushion_userId_idx" ON "LittlePalCushion"("userId");
