import type { Prisma } from "../../../generated/prisma/client.js";
import { withLockedTogether } from "../relationships/locked-together.service.js";
import { AtlasPauseConflict, currentPause, transitionPause, type PauseCommand, type PauseState } from "./atlas-pause.state.js";
import { notificationBroker } from "../notifications/notification.broker.js";

export class AtlasPauseUnavailable extends Error {}
const unavailable = () => new AtlasPauseUnavailable("This Together space is not available.");

function snapshot(raw: PauseState | null, eligible: boolean, actorId: string, partnerId: string, now: Date) {
  const active = currentPause(raw, now);
  const state = eligible && active?.status !== "cancelled" ? active : null;
  return { revision: raw?.revision ?? 0, eligible, pause: state && {
    id: state.id, status: state.status, agreedCheckInAt: state.agreedCheckInAt?.toISOString() ?? null,
    proposedCheckInAt: state.proposedCheckInAt?.toISOString() ?? null, note: state.note,
    proposalIsYours: state.proposedById === actorId, youReady: state.status === "completed" || state.readyById === actorId,
    partnerReady: state.status === "completed" || state.readyById === partnerId, completedAt: state.completedAt?.toISOString() ?? null,
  } };
}
export type PauseSnapshot = ReturnType<typeof snapshot>;
export type PauseTransition = { relationshipId: string; actorId: string; partnerId: string; before: PauseState | null; after: PauseState };
type OnMutation = (tx: Prisma.TransactionClient, transition: PauseTransition, now: Date) => Promise<void>;

async function eligibleSpace(tx: Prisma.TransactionClient, relationshipId: string) {
  return !!await tx.meaningChapter.findFirst({ where: {
    relationshipId, wordKey: "space", status: "SHARED", AND: [{ sharedDefinition: { not: null } }, { sharedDefinition: { not: "" } }],
  }, select: { id: true } });
}

export async function readAtlasPause(relationshipId: string, actorId: string): Promise<PauseSnapshot> {
  const { value } = await withLockedTogether(relationshipId, actorId, unavailable, async (tx, partnerId) => {
    const state = await tx.atlasSharedPause.findUnique({ where: { relationshipId } });
    return snapshot(state, await eligibleSpace(tx, relationshipId), actorId, partnerId, new Date());
  });
  return value;
}

export async function writeAtlasPause(relationshipId: string, actorId: string, command: PauseCommand, onMutation?: OnMutation): Promise<PauseSnapshot> {
  const { value, partnerId } = await withLockedTogether(relationshipId, actorId, unavailable, async (tx, partnerId) => {
    const now = new Date();
    if (!await eligibleSpace(tx, relationshipId)) throw new AtlasPauseConflict("Agree on what Space means before starting a pause.");
    const stored = await tx.atlasSharedPause.findUnique({ where: { relationshipId } });
    const before: PauseState | null = stored;
    const after = transitionPause(before, actorId, partnerId, command, now);
    if (after.revision !== before?.revision) {
      await tx.atlasSharedPause.upsert({ where: { relationshipId }, create: { relationshipId, ...after }, update: after });
      await onMutation?.(tx, { relationshipId, actorId, partnerId, before, after }, now);
    }
    return snapshot(after, true, actorId, partnerId, now);
  });
  notificationBroker.publish(actorId, false);
  notificationBroker.publish(partnerId, false);
  return value;
}
