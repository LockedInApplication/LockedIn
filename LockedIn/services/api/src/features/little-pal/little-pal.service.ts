import type { LittlePal, Prisma } from "../../../generated/prisma/client.js";
import { withLockedTogether } from "../relationships/locked-together.service.js";

export type LittlePalAction =
  | { action: "adopt"; name: string }
  | { action: "proposeDay"; day: string }
  | { action: "confirmDay"; version: number };

export class LittlePalUnavailable extends Error {
  constructor() { super("Our Little Pal isn’t available in this space."); }
}

export class LittlePalChanged extends Error {
  constructor() { super("Your shared settings changed. Open the latest version and try again."); }
}

const unavailable = () => new LittlePalUnavailable();

function view(row: LittlePal | null, actorId: string) {
  return {
    pet: row?.species && row.name ? { species: row.species, name: row.name } : null,
    startDay: row?.startDay ?? null,
    proposal: row?.proposedDay && row.proposedById ? {
      day: row.proposedDay, version: row.proposalVersion, yours: row.proposedById === actorId,
    } : null,
  };
}

export async function readLittlePal(relationshipId: string, actorId: string) {
  const { value } = await withLockedTogether(relationshipId, actorId, unavailable, async tx =>
    view(await tx.littlePal.findUnique({ where: { relationshipId } }), actorId));
  return value;
}

export async function saveLittlePal(relationshipId: string, actorId: string, command: LittlePalAction) {
  const { value } = await withLockedTogether(relationshipId, actorId, unavailable, async (tx, partnerId) => {
    const where = { relationshipId };
    const row = await tx.littlePal.findUnique({ where });
    let update: Prisma.LittlePalUncheckedUpdateInput;
    switch (command.action) {
      case "adopt":
        if (row?.species) {
          if (row.name === command.name) return view(row, actorId);
          throw new LittlePalChanged();
        }
        update = { species: "FOX", name: command.name };
        break;
      case "proposeDay": {
        if (row?.proposedDay === command.day || row?.startDay === command.day) return view(row, actorId);
        const version = row?.proposalVersion ?? 0;
        if (version >= 2_000_000_000) throw new LittlePalChanged();
        update = { proposedDay: command.day, proposedById: actorId, proposalVersion: version + 1 };
        break;
      }
      case "confirmDay":
        if (!row?.proposedDay || row.proposedById !== partnerId || row.proposalVersion !== command.version) {
          throw new LittlePalChanged();
        }
        update = { startDay: row.proposedDay, proposedDay: null, proposedById: null };
        break;
    }
    if (row) return view(await tx.littlePal.update({ where, data: update }), actorId);
    // The pair lock serializes creation with adoption, proposals, account deletion and leaving.
    const create = command.action === "adopt" ? { species: "FOX" as const, name: command.name }
      : command.action === "proposeDay" ? { proposedDay: command.day, proposedById: actorId, proposalVersion: 1 } : null;
    if (!create) throw new LittlePalChanged();
    return view(await tx.littlePal.create({ data: { relationshipId, ...create } }), actorId);
  });
  return value;
}
