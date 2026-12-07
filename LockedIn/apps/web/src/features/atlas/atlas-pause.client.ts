import { JourneyApiError, journeyRequest } from "../journey/journey.client";

export type PauseIntent = { action: "propose"; checkInAt: string; note?: string } |
  { action: "accept" | "decline" | "withdraw" | "ready" | "unready" | "cancel" };
export type Pause = {
  id: string; status: "proposed" | "paused" | "rescheduling" | "completed";
  agreedCheckInAt: string | null; proposedCheckInAt: string | null; note: string | null;
  proposalIsYours: boolean; youReady: boolean; partnerReady: boolean; completedAt: string | null;
};
export type PauseSnapshot = { revision: number; eligible: boolean; pause: Pause | null };

export function pauseSessionLost(cause: unknown): boolean {
  return cause instanceof JourneyApiError &&
    (cause.status === 401 || cause.status === 409 && cause.code !== "ATLAS_PAUSE_CHANGED");
}

export function getAtlasPause(relationshipId: string, ownerId: string, signal: AbortSignal, intent?: PauseIntent & { revision: number }) {
  return journeyRequest<PauseSnapshot>("/api/journey/relationships/" + encodeURIComponent(relationshipId) + "/atlas/pause", {
    signal, cache: "no-store", headers: { "X-Together-Owner": ownerId },
    ...(intent ? { method: "POST", body: JSON.stringify(intent) } : {}),
  });
}
