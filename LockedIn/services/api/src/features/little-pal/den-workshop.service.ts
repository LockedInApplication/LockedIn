import { randomUUID } from "node:crypto";
import { Prisma } from "../../../generated/prisma/client.js";
import { withLockedTogether } from "../relationships/locked-together.service.js";
import { LittlePalUnavailable } from "./little-pal.service.js";
import { DEN_CATALOG } from "./den-catalog.js";
import { denStored } from "./den-workshop.contract.js";
import { applyDenCommand, createDefaultDen, type DenCommand, type DenState } from "./den-workshop.rules.js";

export class DenChanged extends Error {}
export class DenInvalid extends Error {}
const unavailable = () => new LittlePalUnavailable();

function snapshot(state: DenState, actorId: string) {
  const { proposal, ...room } = state;
  if (!proposal) return { ...room, proposal: null, catalog: DEN_CATALOG };
  const { proposerId, ...quote } = proposal;
  return { ...room, proposal: { ...quote, yours: proposerId === actorId }, catalog: DEN_CATALOG };
}

export async function denWorkshop(relationshipId: string, actorId: string, command?: DenCommand) {
  const { value } = await withLockedTogether(relationshipId, actorId, unavailable, async tx => {
    const where = { relationshipId };
    const pal = await tx.littlePal.findUnique({ where, select: { species: true, name: true, den: true } });
    if (pal?.species !== "FOX" || !pal.name) throw unavailable();
    const state = pal.den ? denStored.parse(pal.den) : createDefaultDen();
    if (!command) return snapshot(state, actorId);
    const result = applyDenCommand(state, command, actorId, randomUUID());
    if (!result.ok) {
      if (result.kind === "invalid") throw new DenInvalid();
      throw new DenChanged();
    }
    const { proposal, ...room } = result.state;
    const data = { ...room, proposal: proposal ?? Prisma.DbNull };
    await tx.littlePalDen.upsert({ where, create: { relationshipId, ...data }, update: data });
    return snapshot(result.state, actorId);
  });
  return value;
}
