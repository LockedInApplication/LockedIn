import { withLockedTogether } from "../relationships/locked-together.service.js";
import { LittlePalUnavailable } from "./little-pal.service.js";

export async function littlePalCushions(relationshipId: string, actorId: string, action?: "place" | "leave") {
  const { value } = await withLockedTogether(relationshipId, actorId, () => new LittlePalUnavailable(), async (tx, partnerId) => {
    const pal = await tx.littlePal.findUnique({ where: { relationshipId }, select: { species: true } });
    if (pal?.species !== "FOX") throw new LittlePalUnavailable();
    if (action === "place") {
      await tx.$executeRaw`INSERT INTO "LittlePalCushion" ("relationshipId", "userId", "expiresAt")
        VALUES (${relationshipId}, ${actorId}, CURRENT_TIMESTAMP + INTERVAL '5 minutes')
        ON CONFLICT ("relationshipId", "userId") DO UPDATE SET "expiresAt" = EXCLUDED."expiresAt"`;
    } else if (action === "leave") {
      await tx.$executeRaw`DELETE FROM "LittlePalCushion" WHERE "relationshipId" = ${relationshipId} AND "userId" = ${actorId}`;
    }
    const active = await tx.$queryRaw<{ userId: string }[]>`SELECT "userId" FROM "LittlePalCushion"
      WHERE "relationshipId" = ${relationshipId} AND "expiresAt" > CURRENT_TIMESTAMP AND "userId" IN (${actorId}, ${partnerId})`;
    return { yours: active.some(row => row.userId === actorId), partner: active.some(row => row.userId === partnerId) };
  });
  return value;
}
