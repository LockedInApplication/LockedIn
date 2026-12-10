import type { Prisma } from "../../../generated/prisma/client.js";
import { chatMissing, openConversation } from "./messaging-access.service.js";
import type { ChatResult } from "./messaging.types.js";
import { messageScope } from "./messaging-message.service.js";

export async function chatMute(tx: Prisma.TransactionClient, conversationId: string, userId: string,
  muted?: boolean): Promise<ChatResult<{ muted: boolean }>> {
  const conversation = await openConversation(tx, conversationId, userId);
  if (!conversation) return chatMissing;
  const key = { conversationId, userId };
  const where = { conversationId_userId: key };
  const stored = await tx.chatMute.findUnique({ where });
  if (muted === undefined) {
    return { ok: true, value: { muted: stored?.muted ?? false } };
  }
  if (muted && !stored?.muted) {
    await tx.chatMute.upsert({ where, create: key, update: { muted: true } });
  } else if (!muted && stored?.muted) {
    // End the quiet period at the latest delivered message without touching read receipts.
    const latest = await tx.discoveryMessage.findFirst({
      where: { ...messageScope(conversation), senderId: { not: userId } },
      orderBy: { sequence: "desc" }, select: { sequence: true },
    });
    const through = latest?.sequence ?? 0n;
    await tx.chatMute.update({ where, data: { muted: false, silentThrough: through > stored.silentThrough ? through : stored.silentThrough } });
  }
  return { ok: true, value: { muted } };
}
