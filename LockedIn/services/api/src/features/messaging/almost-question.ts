import { z } from "zod";
import type { Prisma } from "../../../generated/prisma/client.js";
import { chatMissing, openConversation } from "./messaging-access.service.js";
import type { ChatResult } from "./messaging.types.js";

const questions = {
  call: "Would you like to have a phone call?",
  friends: "Would you like to meet each other’s friends?",
  focus: "Would you like to talk about dating exclusively?",
};

export const almostInput = z.strictObject({
  topic: z.enum(["call", "friends", "focus"]),
  selected: z.boolean(),
});

type Question = { topic: string; prompt: string; selected: boolean; mutual: boolean };

export async function almostQuestions(
  tx: Prisma.TransactionClient, conversationId: string, userId: string,
  change?: z.infer<typeof almostInput>,
): Promise<ChatResult<Question[]>> {
  // Serialize both people's choices with chat closure, blocks and Lock In.
  const chat = await openConversation(tx, conversationId, userId);
  if (!chat || chat.relationshipId) return chatMissing;
  if (change) {
    const key = { conversationId, userId, topic: change.topic };
    if (change.selected) {
      await tx.almostChoice.upsert({
        where: { conversationId_userId_topic: key }, create: key, update: {},
      });
    } else {
      await tx.almostChoice.deleteMany({ where: key });
    }
  }
  const peer = chat.userLowId === userId ? chat.userHighId : chat.userLowId;
  const rows = await tx.almostChoice.findMany({ where: { conversationId }, select: { topic: true, userId: true } });
  // Never expose a partner's unmatched choices, even through ordering or counts.
  return { ok: true, value: Object.entries(questions).map(([topic, prompt]) => {
    const selected = rows.some(row => row.topic === topic && row.userId === userId);
    return { topic, prompt, selected, mutual: selected && rows.some(row => row.topic === topic && row.userId === peer) };
  }) };
}
