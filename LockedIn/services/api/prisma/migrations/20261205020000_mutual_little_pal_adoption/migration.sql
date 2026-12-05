ALTER TABLE "LittlePal"
  ADD COLUMN "adoptionName" VARCHAR(32),
  ADD COLUMN "adoptionById" TEXT,
  ADD COLUMN "adoptionVersion" INTEGER NOT NULL DEFAULT 0,
  ADD CONSTRAINT "LittlePal_adoption_fields"
    CHECK (("adoptionName" IS NULL) = ("adoptionById" IS NULL));
