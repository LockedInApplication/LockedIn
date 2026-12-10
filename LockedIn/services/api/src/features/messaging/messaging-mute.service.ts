import type { Prisma } from "../../../generated/prisma/client.js";
import { chatMissing, openConversation } from "./messaging-access.service.js";
import type { ChatResult } from "./messaging.types.js";

export async function chatMute(tx: Prisma.TransactionClient, conversationId: string, userId: string,
  muted?: boolean): Promise<ChatResult<{ muted: boolean }>> {
  if (!await openConversation(tx, conversationId, userId)) return chatMissing;
  const key = { conversationId, userId };
  if (muted === undefined) {
    const stored = await tx.chatMute.findUnique({ where: { conversationId_userId: key } });
    return { ok: true, value: { muted: Boolean(stored) } };
  }
  if (muted) await tx.chatMute.createMany({ data: key, skipDuplicates: true });
  else await tx.chatMute.deleteMany({ where: key });
  return { ok: true, value: { muted } };
}
