import { describe, expect, it } from "vitest";
import { planBridgeMotion } from "./atlas-bridge-motion";

const proposal = { id: "pause", status: "proposed" } as const;
const paused = { ...proposal, status: "paused" } as const;
const completed = { ...proposal, status: "completed" } as const;
const extension = { ...proposal, status: "rescheduling" } as const;

describe("Atlas bridge motion", () => {
  it("opens directly in the saved pose, without replaying anything", () => {
    expect(planBridgeMotion(null, paused, true)).toEqual({ distance: 1, walk: false });
    expect(planBridgeMotion(null, extension, true)).toEqual({ distance: 1, walk: false });
    expect(planBridgeMotion(null, completed, true)).toEqual({ distance: 0, walk: false });
  });
  it("walks apart on live acceptance and back on live mutual readiness", () => {
    expect(planBridgeMotion(proposal, paused, true)).toEqual({ distance: 1, walk: true });
    expect(planBridgeMotion(paused, completed, true)).toEqual({ distance: 0, walk: true });
  });
  it("does not restart for readiness updates or time extensions", () => {
    expect(planBridgeMotion(paused, paused, true)).toEqual({ distance: 1, walk: false });
    expect(planBridgeMotion(paused, extension, true)).toEqual({ distance: 1, walk: false });
    expect(planBridgeMotion(extension, paused, true)).toEqual({ distance: 1, walk: false });
    expect(planBridgeMotion(completed, completed, true)).toEqual({ distance: 0, walk: false });
  });
  it("does not animate skipped states, different pauses, or disabled motion", () => {
    expect(planBridgeMotion(proposal, completed, true)).toEqual({ distance: 0, walk: false });
    expect(planBridgeMotion(proposal, { ...paused, id: "new" }, true)).toEqual({ distance: 1, walk: false });
    expect(planBridgeMotion(paused, completed, false)).toEqual({ distance: 0, walk: false });
  });
});
