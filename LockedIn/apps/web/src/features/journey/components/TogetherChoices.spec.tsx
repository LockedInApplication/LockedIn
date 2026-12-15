import { renderToStaticMarkup } from "react-dom/server";
import { expect, test } from "vitest";
import { LeaveTogetherForm, TogetherEnded } from "./TogetherChoices";

test("leaving without a note remains an independent action", () => {
  const html = renderToStaticMarkup(<LeaveTogetherForm busy={false} onLeave={() => {}} onBack={() => {}} />);
  expect(html).toMatch(/<button type="button" class="([^"]+)"[^>]*>Leave without a message<\/button>.*<button type="submit" class="\1"/);
  expect(html).not.toContain("required");
});

test("an ended space without a goodbye never suggests there is a note", () => {
  const html = renderToStaticMarkup(<TogetherEnded goodbye={null} />);
  expect(html).toContain("Your Together space has ended.");
  expect(html).not.toContain("Read note");
  expect(renderToStaticMarkup(<TogetherEnded goodbye="Take care." />)).toContain("Read note");
});
