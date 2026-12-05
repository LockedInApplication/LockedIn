import { expect, test, vi } from "vitest";
import { JourneyApiError, journeyRequest } from "../journey.client";
import { refreshLittlePalConflict } from "./little-pal-conflict";

test("a proposal conflict refreshes without hiding the den", async () => {
  const hide = vi.fn(), install = vi.fn();
  await refreshLittlePalConflict(new JourneyApiError("Changed", 409, "LITTLE_PAL_CHANGED"),
    new AbortController().signal, async () => "current", hide, install);
  expect(hide).not.toHaveBeenCalled();
  expect(install).toHaveBeenCalledWith("current");
});

test("an unknown conflict hides private data and a late result cannot reinstall it", async () => {
  const controller = new AbortController(), hide = vi.fn(), install = vi.fn();
  const work = refreshLittlePalConflict(new JourneyApiError("Account changed", 409), controller.signal, async () => {
    controller.abort();
    return "old den";
  }, hide, install);
  expect(hide).toHaveBeenCalledOnce();
  await work;
  expect(install).not.toHaveBeenCalled();
});

test("the request client preserves the server's structured conflict code", async () => {
  vi.stubGlobal("fetch", async () => new Response(JSON.stringify({ error: "Changed", code: "LITTLE_PAL_CHANGED" }), { status: 409 }));
  try {
    await expect(journeyRequest("/private")).rejects.toMatchObject({ status: 409, code: "LITTLE_PAL_CHANGED" });
  } finally { vi.unstubAllGlobals(); }
});
