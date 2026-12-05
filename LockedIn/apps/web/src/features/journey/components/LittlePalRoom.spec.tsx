import { renderToStaticMarkup } from "react-dom/server";
import { expect, test } from "vitest";
import { LittlePalAdoption } from "./LittlePalRoom";
import { getWorkspaceView, workspaceBack } from "../journey.navigation";

test("the private room has a dedicated destination and returns to Together", () => {
  expect(getWorkspaceView("?view=little-pal")).toBe("little-pal");
  expect(workspaceBack("little-pal").view).toBe("home");
});

test("only the receiving partner gets a confirmation control", () => {
  const markup = (yours: boolean) => renderToStaticMarkup(<LittlePalAdoption
    proposal={{ name: "Maple", version: 2, yours }} version={2} busy={false} save={() => {}} />);
  expect(markup(true)).toContain("Withdraw request");
  expect(markup(true)).not.toContain("Adopt Maple together");
  expect(markup(false)).toContain("Adopt Maple together");
  expect(markup(false)).not.toContain("Withdraw request");
});
