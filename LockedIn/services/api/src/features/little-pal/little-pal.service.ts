import type { LittlePal, Prisma } from "../../../generated/prisma/client.js";
import { withLockedTogether } from "../relationships/locked-together.service.js";
import { persistTask } from "../notifications/notification.service.js";
import { notificationBroker } from "../notifications/notification.broker.js";

const adoptionAlert = "LITTLE_PAL_ADOPTION";
const dateAlert = "LITTLE_PAL_DATE";

export type LittlePalAction =
  | { action: "adopt"; name: string }
  | { action: "proposeAdoption"; name: string; version: number }
  | { action: "confirmAdoption" | "withdrawAdoption"; version: number }
  | { action: "proposeDay"; day: string }
  | { action: "confirmDay" | "withdrawDay"; version: number };

export class LittlePalUnavailable extends Error {
  constructor() { super("Our Little Pal isn’t available in this space."); }
}

export class LittlePalChanged extends Error {
  constructor() { super("Your shared settings changed. Open the latest version and try again."); }
}
export class LittlePalUpdateRequired extends Error {
  constructor() { super("Update LockedIn to adopt a fox together."); }
}

const unavailable = () => new LittlePalUnavailable();

function view(row: LittlePal | null, actorId: string) {
  return {
    pet: row?.species && row.name ? { species: row.species, name: row.name } : null,
    startDay: row?.startDay ?? null,
    adoptionVersion: row?.adoptionVersion ?? 0,
    adoptionProposal: row?.adoptionName && row.adoptionById ? {
      name: row.adoptionName, version: row.adoptionVersion, yours: row.adoptionById === actorId,
    } : null,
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
  let refresh = false;
  const { value, partnerId } = await withLockedTogether(relationshipId, actorId, unavailable, async (tx, partnerId) => {
    const where = { relationshipId };
    const row = await tx.littlePal.findUnique({ where });
    let update: Prisma.LittlePalUncheckedUpdateInput;
    switch (command.action) {
      case "adopt":
        throw new LittlePalUpdateRequired();
      case "proposeAdoption": {
        const version = row?.adoptionVersion ?? 0;
        if (row?.species || command.version !== version || version >= 2_000_000_000) throw new LittlePalChanged();
        update = { adoptionName: command.name, adoptionById: actorId, adoptionVersion: version + 1 };
        break;
      }
      case "confirmAdoption":
      case "withdrawAdoption": {
        const expected = command.action === "confirmAdoption" ? partnerId : actorId;
        if (!row?.adoptionName || row.species || row.adoptionById !== expected ||
            row.adoptionVersion !== command.version || row.adoptionVersion >= 2_000_000_000) throw new LittlePalChanged();
        update = { adoptionName: null, adoptionById: null, adoptionVersion: row.adoptionVersion + 1,
          ...(command.action === "confirmAdoption" ? { species: "FOX" as const, name: row.adoptionName } : {}) };
        break;
      }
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
      case "withdrawDay":
        if (!row?.proposedDay || row.proposedById !== actorId || row.proposalVersion !== command.version) {
          throw new LittlePalChanged();
        }
        update = { proposedDay: null, proposedById: null };
        break;
    }
    // The pair lock serializes creation with adoption, proposals, account deletion and leaving.
    const create = command.action === "proposeAdoption" ? { adoptionName: command.name, adoptionById: actorId, adoptionVersion: 1 }
      : command.action === "proposeDay" ? { proposedDay: command.day, proposedById: actorId, proposalVersion: 1 } : null;
    if (!row && !create) throw new LittlePalChanged();
    const saved = row ? await tx.littlePal.update({ where, data: update })
      : await tx.littlePal.create({ data: { relationshipId, ...create! } });
    const kind = command.action.endsWith("Adoption") ? adoptionAlert : dateAlert;
    await tx.notification.updateMany({ where: { relationshipId, kind, resolvedAt: null }, data: { resolvedAt: new Date() } });
    if (command.action === "proposeDay" || command.action === "proposeAdoption") {
      const revision = kind === dateAlert ? saved.proposalVersion : saved.adoptionVersion;
      const key = JSON.stringify([partnerId, kind, relationshipId, revision]);
      await persistTask(tx, { recipientId: partnerId, relationshipId, kind, entityId: relationshipId,
        wordKey: null, eventKey: key });
    }
    refresh = true;
    return view(saved, actorId);
  });
  if (refresh) for (const id of [actorId, partnerId]) notificationBroker.publish(id, false);
  return value;
}
