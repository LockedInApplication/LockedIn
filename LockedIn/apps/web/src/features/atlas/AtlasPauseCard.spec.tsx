import { renderToStaticMarkup } from "react-dom/server";
import { expect, it } from "vitest";
import AtlasPauseCard from "./AtlasPauseCard";
import type { PauseSnapshot } from "./atlas-pause.client";

const proposed = {
  id: "pause-id", status: "proposed", agreedCheckInAt: null, proposedCheckInAt: "2026-12-07T20:00:00.000Z",
  note: "Let’s talk after dinner.", proposalIsYours: false, youReady: false, partnerReady: false, completedAt: null,
} as const;
function render(pause: PauseSnapshot["pause"], chatHref: string | null = "/messages/chat") {
  return renderToStaticMarkup(<AtlasPauseCard chatHref={chatHref}
    state={{ snapshot: { revision: 1, eligible: true, pause }, pending: false, error: "", submit: async () => true, refresh: () => {} }} />);
}

it("gives only the recipient accept and counter controls", () => {
  expect(render(proposed)).toContain("Accept check-in time");
  expect(render(proposed)).toContain("Suggest another time");
  expect(render({ ...proposed, proposalIsYours: true })).not.toContain("Accept check-in time");
});

it("keeps chat out of the pause until both people are ready", () => {
  const paused = { ...proposed, status: "paused", proposedCheckInAt: null, agreedCheckInAt: proposed.proposedCheckInAt, youReady: true } as const;
  expect(render(paused)).toContain("Take back my readiness");
  expect(render(paused)).not.toContain("Open Together chat");
  const completed = { ...paused, status: "completed", partnerReady: true, completedAt: proposed.proposedCheckInAt } as const;
  expect(render(completed)).toContain("Open Together chat");
  expect(render(completed, null)).not.toContain("Open Together chat");
});

it("shows the bridge while keeping readiness readable and the card silent", () => {
  const html = render({ ...proposed, status: "paused", youReady: true });
  expect(html).toContain("/atlas/field-bridge.webp");
  expect(html).toContain("You’re ready.");
  expect(html).not.toContain("Play two soft taps");
});
