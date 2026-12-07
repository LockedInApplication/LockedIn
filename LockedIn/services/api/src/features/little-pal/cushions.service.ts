import { withLockedTogether } from "../relationships/locked-together.service.js";
import { LittlePalUnavailable } from "./little-pal.service.js";
import { persistTask } from "../notifications/notification.service.js";
import { notificationBroker } from "../notifications/notification.broker.js";

const kind = "LITTLE_PAL_CUSHION";

export async function littlePalCushions(relationshipId: string, actorId: string, action?: "place" | "leave") {
  const { value, partnerId } = await withLockedTogether(relationshipId, actorId, () => new LittlePalUnavailable(), async (tx, partnerId) => {
    const pal = await tx.littlePal.findUnique({ where: { relationshipId }, select: { species: true } });
    if (pal?.species !== "FOX") throw new LittlePalUnavailable();
    if (action === "place") {
      const placed = await tx.$executeRaw`INSERT INTO "LittlePalCushion" ("relationshipId", "userId", "expiresAt")
        VALUES (${relationshipId}, ${actorId}, CURRENT_TIMESTAMP + INTERVAL '5 minutes')
        ON CONFLICT ("relationshipId", "userId") DO UPDATE SET "expiresAt" = EXCLUDED."expiresAt"
        WHERE "LittlePalCushion"."expiresAt" <= CURRENT_TIMESTAMP`;
      if (placed) {
        const partner = await tx.$queryRaw<{ userId: string }[]>`SELECT "userId" FROM "LittlePalCushion"
          WHERE "relationshipId" = ${relationshipId} AND "userId" = ${partnerId} AND "expiresAt" > CURRENT_TIMESTAMP`;
        await tx.notification.updateMany({ where: { relationshipId, kind, resolvedAt: null }, data: { resolvedAt: new Date() } });
        if (!partner.length) await persistTask(tx, { recipientId: partnerId, relationshipId, kind,
          entityId: relationshipId, wordKey: null, eventKey: JSON.stringify([kind, relationshipId, actorId]) });
      }
    } else if (action === "leave") {
      await tx.$executeRaw`DELETE FROM "LittlePalCushion" WHERE "relationshipId" = ${relationshipId} AND "userId" = ${actorId}`;
      await tx.notification.updateMany({ where: { relationshipId, kind, recipientId: partnerId, resolvedAt: null }, data: { resolvedAt: new Date() } });
    }
    const active = await tx.$queryRaw<{ userId: string }[]>`SELECT "userId" FROM "LittlePalCushion"
      WHERE "relationshipId" = ${relationshipId} AND "expiresAt" > CURRENT_TIMESTAMP AND "userId" IN (${actorId}, ${partnerId})`;
    return { yours: active.some(row => row.userId === actorId), partner: active.some(row => row.userId === partnerId) };
  });
  if (action) for (const id of [actorId, partnerId]) notificationBroker.publish(id, false);
  return value;
}
