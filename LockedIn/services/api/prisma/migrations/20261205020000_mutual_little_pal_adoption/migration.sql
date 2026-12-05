ALTER TABLE "LittlePal"
  ADD COLUMN "adoptionName" VARCHAR(32),
  ADD COLUMN "adoptionById" TEXT,
  ADD COLUMN "adoptionVersion" INTEGER NOT NULL DEFAULT 0;
