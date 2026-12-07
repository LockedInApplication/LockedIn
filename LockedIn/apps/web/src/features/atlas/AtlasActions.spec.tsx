import { renderToStaticMarkup } from "react-dom/server";
import { expect, it } from "vitest";
import AtlasActions, { atlasActionMessage } from "./AtlasActions";
import type { AtlasWord } from "./atlas.types";

const word: AtlasWord = {
  key: "space", title: "Space", icon: "", color: "sage", description: "", mysteryPrompt: "", versionCount: 0, chapter: null,
};
const render = (words: AtlasWord[]) => renderToStaticMarkup(<AtlasActions words={words} ownerId="owner" conversationId="chat" onNavigate={() => {}} />);

it("only offers actions for landmarks with a shared meaning", () => {
  expect(render([word])).toBe("");
  const html = render([{ ...word, versionCount: 1, previousDefinitions: [{ id: "saved", definition: "Say when you’ll return", sharedAt: "2026-12-07" }] }]);
  expect(html).toBe("");
  expect(html).not.toContain("Sit with me");
  expect(html).not.toContain("Send invitation in chat");
});

it("builds a message from the action and optional note, not Atlas reflections", () => {
  expect(atlasActionMessage("support", "", "")).toContain("Our Little Pal → Sit with me");
  expect(atlasActionMessage("quality-time", "Tea", "A note")).toContain("Tea\n\nA note");
  expect(atlasActionMessage("quality-time", "  ", "")).toBe("");
});
