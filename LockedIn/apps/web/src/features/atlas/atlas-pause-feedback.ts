import type { Pause } from "./atlas-pause.client";

type Moment = Pick<Pause, "id" | "status" | "completedAt">;
export function shouldPlayReunion(previous: Moment | null, next: Moment | null, {
  optedIn, visible, observationGapMs,
}: { optedIn: boolean; visible: boolean; observationGapMs: number }): boolean {
  return !!(optedIn && visible && previous && next && previous.id === next.id &&
    previous.status === "paused" && next.status === "completed" &&
    next.completedAt && observationGapMs >= 0 && observationGapMs <= 12_000);
}

type PlaybackGate = {
  memory: Pick<Storage, "getItem" | "setItem">;
  withLock?: ((key: string, fn: () => void) => Promise<unknown>) | undefined;
  localCompletionId?: string | null | undefined;
};

export async function playReunionOnce(ownerId: string, pauseId: string, gate: PlaybackGate, play: () => void) {
  const key = `lockedin:atlas-reunion:${ownerId}:${pauseId}`;
  const claim = () => {
    if (gate.memory.getItem(key)) return;
    gate.memory.setItem(key, "1");
    play();
  };
  try {
    if (gate.withLock) await gate.withLock(key, claim);
    else if (gate.localCompletionId === pauseId) claim();
  } catch { /* Audio and storage support must never block reconnection. */ }
}

export function playCeramicTaps(ctx: AudioContext) {
  if (ctx.state !== "running") return;
  const start = ctx.currentTime + 0.015;
  for (const [offset, base] of [[0, 510], [0.145, 680]] as const) {
    for (const [multiple, level, tail] of [[1, 0.075, 0.136], [2.58, 0.024, 0.064], [4.1, 0.007, 0.03]] as const) {
      const note = ctx.createOscillator();
      const volume = ctx.createGain();
      const at = start + offset;
      note.frequency.value = base * multiple;
      volume.gain.setValueAtTime(0.0001, at);
      volume.gain.exponentialRampToValueAtTime(level, at + 0.006);
      volume.gain.exponentialRampToValueAtTime(0.0001, at + tail);
      note.connect(volume).connect(ctx.destination);
      note.onended = () => { note.disconnect(); volume.disconnect(); };
      note.start(at);
      note.stop(at + tail + 0.01);
    }
  }
}
