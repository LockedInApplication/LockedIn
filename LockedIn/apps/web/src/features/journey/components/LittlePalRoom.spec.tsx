import { renderToStaticMarkup } from "react-dom/server";
import { expect, test } from "vitest";
import { LittlePalAdoption, dateSubmission } from "./LittlePalRoom";
import { CushionMonogram } from "./LittlePalCushions";
import { getWorkspaceView, workspaceBack } from "../journey.navigation";

test("the private room has a dedicated destination and returns to Together", () => {
  expect(getWorkspaceView("?view=little-pal")).toBe("little-pal");
  expect(workspaceBack("little-pal").view).toBe("home");
});

test("each cushion can show its owner's initials without printing their full name", () => {
  expect(renderToStaticMarkup(<CushionMonogram name="  Maya  Chen " />)).toContain(">MC</text>");
  expect(renderToStaticMarkup(<CushionMonogram name="Alex Rivera" />)).toContain(">AR</text>");
});

test("only the receiving partner gets a confirmation control", () => {
  const markup = (yours: boolean) => renderToStaticMarkup(<LittlePalAdoption
    proposal={{ name: "Maple", version: 2, yours }} version={2} busy={false} save={() => {}} />);
  expect(markup(true)).toContain("Withdraw request");
  expect(markup(true)).not.toContain("Adopt Maple together");
  expect(markup(false)).toContain("Adopt Maple together");
  expect(markup(false)).not.toContain("Withdraw request");
});

test("a different date can be sent for approval without replacing the confirmed date", () => {
  expect(dateSubmission("2024-02-29", "2024-02-28", null, false)).toEqual({
    disabled: false, label: "Send for approval", reason: null,
  });
  expect(dateSubmission("2024-02-28", "2024-02-28", null, false).reason)
    .toBe("Choose a different date to request a change.");
});
