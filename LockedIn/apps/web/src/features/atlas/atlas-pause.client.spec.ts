import { expect, it } from "vitest";
import { JourneyApiError } from "../journey/journey.client";
import { pauseSessionLost } from "./atlas-pause.client";

it("invalidates private state when the server reports an owner mismatch, not a revision conflict", () => {
  expect(pauseSessionLost(new JourneyApiError("Account changed", 409))).toBe(true);
  expect(pauseSessionLost(new JourneyApiError("The pause changed", 409, "ATLAS_PAUSE_CHANGED"))).toBe(false);
  expect(pauseSessionLost(new JourneyApiError("Sign in", 401))).toBe(true);
});
