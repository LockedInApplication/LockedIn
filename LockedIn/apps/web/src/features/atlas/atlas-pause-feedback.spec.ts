import { expect, it } from "vitest";
import { playReunionOnce, shouldPlayReunion } from "./atlas-pause-feedback";

const paused = { id: "pause-a", status: "paused", completedAt: null } as const;
const complete = { id: "pause-a", status: "completed", completedAt: "2026-12-07T20:00:00.000Z" } as const;
const options = { optedIn: true, visible: true, observationGapMs: 8000 };

it("plays only for a live, visible, opted-in transition of the same pause", () => {
  expect(shouldPlayReunion(paused, complete, options)).toBe(true);
  expect(shouldPlayReunion(null, complete, options)).toBe(false);
  expect(shouldPlayReunion(complete, complete, options)).toBe(false);
  expect(shouldPlayReunion({ ...paused, id: "other" }, complete, options)).toBe(false);
  expect(shouldPlayReunion(paused, paused, options)).toBe(false);
  expect(shouldPlayReunion(paused, complete, { ...options, visible: false })).toBe(false);
  expect(shouldPlayReunion(paused, complete, { ...options, optedIn: false })).toBe(false);
  expect(shouldPlayReunion(paused, complete, { ...options, observationGapMs: 90_000 })).toBe(false);
});

it("deduplicates two tabs and never retries a blocked sound", async () => {
  const storage = new Map<string, string>();
  const memory = { getItem: (key: string) => storage.get(key) ?? null, setItem: (key: string, value: string) => void storage.set(key, value) };
  let chain: Promise<unknown> = Promise.resolve();
  const withLock = (_key: string, fn: () => void) => {
    chain = chain.then(fn);
    return chain;
  };
  let played = 0;
  const attempt = () => playReunionOnce("owner", "pause-a", { memory, withLock }, () => {
    played++;
    throw new Error("Playback was blocked");
  });
  await Promise.all([attempt(), attempt()]);
  await attempt();
  expect(played).toBe(1);
  await playReunionOnce("owner", "pause-b", { memory }, () => { played++; });
  expect(played).toBe(1);
});

it("only lets a successful local ready response authorize playback on browsers without locks", async () => {
  const data = new Map<string, string>();
  const memory = { getItem: (key: string) => data.get(key) ?? null, setItem: (key: string, value: string) => void data.set(key, value) };
  let played = 0;
  const play = () => { played++; };
  await playReunionOnce("owner", "pause-c", { memory, localCompletionId: "other" }, play);
  expect(played).toBe(0);
  await playReunionOnce("owner", "pause-c", { memory, localCompletionId: "pause-c" }, play);
  expect(played).toBe(1);
});
