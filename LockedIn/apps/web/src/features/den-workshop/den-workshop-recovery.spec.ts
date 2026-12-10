import { expect, it, vi } from "vitest";
import { recoverDenConflict, type DenFeedback } from "./den-workshop-state";

it("offers a non-blocking notice after reloading a room with a stale revision", async () => {
  const restore = vi.fn(async () => true);
  const feedback: DenFeedback[] = [];
  await recoverDenConflict(restore, new AbortController().signal, status => feedback.push(status));
  expect(restore).toHaveBeenCalledTimes(1);
  expect(feedback).toEqual([{ kind: "notice", message: expect.stringContaining("Review") }]);
});

it("keeps the reload error when the latest room could not be confirmed", async () => {
  const feedback: DenFeedback[] = [];
  await recoverDenConflict(async () => false, new AbortController().signal, status => feedback.push(status));
  expect(feedback).toEqual([]);
});

it("does not show a conflict notice after leaving the room", async () => {
  const request = new AbortController();
  const feedback: DenFeedback[] = [];
  await recoverDenConflict(async () => { request.abort(); return true; }, request.signal, status => feedback.push(status));
  expect(feedback).toEqual([]);
});
