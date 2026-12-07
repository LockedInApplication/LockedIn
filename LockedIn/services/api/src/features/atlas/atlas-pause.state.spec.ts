import { describe, expect, it } from "vitest";
import { transitionPause } from "./atlas-pause.state.js";

const noon = new Date("2026-12-07T12:00:00.000Z");
const proposal = { action: "propose", revision: 0, checkInAt: "2026-12-07T12:15:00.000Z" } as const;
describe("Atlas pause transitions", () => {
  it("allows a new proposal when the first expires exactly at its proposed time", () => {
    const first = transitionPause(null, "a", "b", proposal, noon);
    const second = transitionPause(first, "b", "a", { ...proposal, revision: 1, checkInAt: "2026-12-07T12:30:00.000Z" }, new Date(proposal.checkInAt));
    expect(second).toMatchObject({ revision: 2, status: "proposed", proposedById: "b" });
    expect(second.id).not.toBe(first.id);
  });

  it("resumes the original time without either person's previous readiness after a declined extension", () => {
    const first = transitionPause(null, "a", "b", proposal, noon);
    const accepted = transitionPause(first, "b", "a", { action: "accept", revision: 1 }, noon);
    const waiting = transitionPause(accepted, "a", "b", { action: "ready", revision: 2 }, noon);
    const rescheduling = transitionPause(waiting, "b", "a", { ...proposal, revision: 3, checkInAt: "2026-12-07T12:30:00.000Z" }, noon);
    const resumed = transitionPause(rescheduling, "a", "b", { action: "decline", revision: 4 }, noon);
    expect(resumed).toMatchObject({ status: "paused", agreementVersion: 1, agreedCheckInAt: new Date(proposal.checkInAt), readyById: null });
  });
});
