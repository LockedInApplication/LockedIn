import { randomUUID } from "node:crypto";

export type PauseCommand = { revision: number } & (
  { action: "propose"; checkInAt: string; note?: string | undefined } |
  { action: "accept" | "decline" | "withdraw" | "ready" | "unready" | "cancel" }
);
export type PauseState = {
  id: string; revision: number; agreementVersion: number;
  status: "proposed" | "paused" | "rescheduling" | "completed" | "cancelled";
  agreedCheckInAt: Date | null; proposedCheckInAt: Date | null; proposedById: string | null;
  note: string | null; readyById: string | null; completedAt: Date | null;
};
export class AtlasPauseConflict extends Error {}
export class AtlasPauseInvalidTime extends Error {}

const emptyProposal = { proposedCheckInAt: null, proposedById: null, note: null };
function dismissProposal(state: PauseState): PauseState {
  return { ...state, ...emptyProposal, status: state.agreedCheckInAt ? "paused" : "cancelled", readyById: null };
}

export function currentPause(state: PauseState | null, now: Date): PauseState | null {
  return state?.proposedCheckInAt && state.proposedCheckInAt <= now ? dismissProposal(state) : state;
}

export function transitionPause(raw: PauseState | null, actorId: string, partnerId: string, command: PauseCommand, now: Date): PauseState {
  const revision = (raw?.revision ?? 0) + 1;
  if (command.revision !== revision - 1) throw new AtlasPauseConflict("The pause changed. Check the latest update.");
  const state = currentPause(raw, now);
  if (command.action === "propose") {
    const checkInAt = new Date(command.checkInAt);
    if (!Number.isFinite(+checkInAt) || checkInAt.toISOString() !== command.checkInAt || checkInAt <= now) {
      throw new AtlasPauseInvalidTime("Choose a future check-in time.");
    }
    const next = { revision, proposedCheckInAt: checkInAt, proposedById: actorId,
      note: command.note?.trim() || null, readyById: null };
    if (!state || state.status === "completed" || state.status === "cancelled") {
      return { ...next, id: randomUUID(), agreementVersion: 0, status: "proposed", agreedCheckInAt: null, completedAt: null };
    }
    if (state.proposedById === actorId) throw new AtlasPauseConflict("Withdraw your current proposal before sending another.");
    return { ...state, ...next, status: state.agreedCheckInAt ? "rescheduling" : "proposed" };
  }
  if (!state || state.status === "completed" || state.status === "cancelled") throw new AtlasPauseConflict("This pause is no longer open.");
  if (command.action === "cancel") return { ...state, ...emptyProposal, revision, status: "cancelled", readyById: null };
  if (state.proposedCheckInAt) {
    if (command.action === "withdraw" && state.proposedById === actorId ||
        command.action === "decline" && state.proposedById === partnerId) {
      return { ...dismissProposal(state), revision };
    }
    if (command.action === "accept" && state.proposedById === partnerId) {
      const agreementVersion = state.agreedCheckInAt?.getTime() === state.proposedCheckInAt.getTime()
        ? state.agreementVersion : state.agreementVersion + 1;
      return { ...state, ...emptyProposal, revision, status: "paused", agreementVersion,
        agreedCheckInAt: state.proposedCheckInAt, readyById: null };
    }
  } else if (state.status === "paused") {
    if (command.action === "ready") {
      if (state.readyById === actorId) return state;
      if (state.readyById === partnerId) return { ...state, revision, status: "completed", completedAt: now };
      return { ...state, revision, readyById: actorId };
    }
    if (command.action === "unready" && state.readyById === actorId) return { ...state, revision, readyById: null };
  }
  throw new AtlasPauseConflict("That action is not available right now.");
}
