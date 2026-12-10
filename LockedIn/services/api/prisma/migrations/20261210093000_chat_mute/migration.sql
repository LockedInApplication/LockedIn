CREATE TABLE "ChatMute" (
    "conversationId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "muted" BOOLEAN NOT NULL DEFAULT true,
    "silentThrough" BIGINT NOT NULL DEFAULT 0,
    CONSTRAINT "ChatMute_pkey" PRIMARY KEY ("conversationId", "userId")
);
CREATE INDEX "ChatMute_userId_idx" ON "ChatMute"("userId");
ALTER TABLE "ChatMute" ADD CONSTRAINT "ChatMute_conversationId_fkey"
    FOREIGN KEY ("conversationId") REFERENCES "ChatConversation"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "ChatMute" ADD CONSTRAINT "ChatMute_userId_fkey"
    FOREIGN KEY ("userId") REFERENCES "user"("id") ON DELETE CASCADE ON UPDATE CASCADE;
