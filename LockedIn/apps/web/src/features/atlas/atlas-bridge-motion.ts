import type { Pause } from "./atlas-pause.client";

export type BridgePause = Pick<Pause, "id" | "status">;
export const WALK_DURATION_MS = 4_800;

export function planBridgeMotion(previous: BridgePause | null, current: BridgePause, allowMotion: boolean) {
  const distance = current.status === "paused" || current.status === "rescheduling" ? 1 : 0;
  const walk = allowMotion && previous?.id === current.id && (
    (previous.status === "proposed" && current.status === "paused") ||
    (previous.status === "paused" && current.status === "completed")
  );
  return { distance, walk };
}
