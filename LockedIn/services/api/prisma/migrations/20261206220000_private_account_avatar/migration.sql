CREATE TABLE "AccountAvatar" (
    "userId" TEXT NOT NULL,
    "jpeg" BYTEA NOT NULL,
    CONSTRAINT "AccountAvatar_pkey" PRIMARY KEY ("userId")
);

ALTER TABLE "AccountAvatar" ADD CONSTRAINT "AccountAvatar_userId_fkey"
    FOREIGN KEY ("userId") REFERENCES "user"("id") ON DELETE CASCADE ON UPDATE CASCADE;
