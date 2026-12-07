import type { Prisma } from "../../../generated/prisma/client.js";
import { prisma } from "../../lib/prisma.js";
import { inAppActivityAllowed } from "../notifications/notification-preferences.js";
import { persistTask } from "../notifications/notification.service.js";
import { withLockedTogether } from "../relationships/locked-together.service.js";
import type { PauseTransition } from "./atlas-pause.service.js";
import { currentPause } from "./atlas-pause.state.js";

const proposed = "ATLAS_PAUSE_PROPOSED";
const checkIn = "ATLAS_PAUSE_CHECK_IN";
class Unavailable extends Error {}

export async function syncAtlasPauseNotices(tx: Prisma.TransactionClient, transition: PauseTransition, now: Date) {
  const { relationshipId, actorId, partnerId, before, after } = transition;
  const active = { relationshipId, resolvedAt: null };
  await tx.notification.updateMany({ where: { ...active, kind: proposed }, data: { resolvedAt: now } });
  if (after.proposedById === actorId && after.proposedCheckInAt) {
    await persistTask(tx, { recipientId: partnerId, relationshipId, kind: proposed, entityId: after.id, wordKey: "space",
      eventKey: JSON.stringify([proposed, after.id, after.revision]) });
  }
  if (after.status !== "paused" || before?.agreementVersion !== after.agreementVersion) {
    await tx.notification.updateMany({ where: { ...active, kind: checkIn }, data: { resolvedAt: now } });
  } else if (after.readyById) {
    await tx.notification.updateMany({ where: { ...active, kind: checkIn, recipientId: after.readyById }, data: { resolvedAt: now } });
  }
}

export async function reconcileAtlasPauseInbox(userId: string, now: Date): Promise<void> {
  const due = await prisma.atlasSharedPause.findMany({ where: {
    relationship: { status: "ACTIVE", members: { some: { userId } } },
    OR: [
      { proposedCheckInAt: { lte: now } },
      { status: "paused", agreedCheckInAt: { lte: now }, OR: [{ readyById: null }, { readyById: { not: userId } }] },
      { relationship: { notifications: { some: { recipientId: userId, kind: { in: [proposed, checkIn] }, resolvedAt: null, suppressed: false } } } },
    ],
  }, select: { relationshipId: true } });
  for (const { relationshipId } of due) {
    try {
      await withLockedTogether(relationshipId, userId, () => new Unavailable(), async tx => {
        const stored = await tx.atlasSharedPause.findUnique({ where: { relationshipId } });
        const pause = currentPause(stored, now);
        if (stored?.proposedCheckInAt && stored.proposedCheckInAt <= now) {
          await tx.notification.updateMany({ where: { relationshipId, kind: proposed, resolvedAt: null }, data: { resolvedAt: now } });
        }
        if (pause?.status !== "paused" || !pause.agreedCheckInAt || pause.agreedCheckInAt > now || pause.readyById === userId) return;
        const eventKey = JSON.stringify([checkIn, pause.id, pause.agreementVersion]);
        if (!await inAppActivityAllowed(tx, userId)) return;
        await tx.notification.createMany({ data: {
          recipientId: userId, relationshipId, kind: checkIn, entityId: pause.id, wordKey: "space", eventKey,
        }, skipDuplicates: true });
      });
    } catch (error) {
      if (!(error instanceof Unavailable)) throw error;
      await prisma.notification.updateMany({ where: { relationshipId, recipientId: userId, kind: { in: [proposed, checkIn] },
        resolvedAt: null }, data: { resolvedAt: now } });
    }
  }
}
