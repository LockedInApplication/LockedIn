import { renderToStaticMarkup } from "react-dom/server";
import { expect, it } from "vitest";
import { QuestionList } from "./AlmostQuestion";

const question = { topic: "call", prompt: "Would you like to have a phone call?", selected: false, mutual: false };
function render(selected: boolean, mutual: boolean) {
  return renderToStaticMarkup(<QuestionList questions={[{ ...question, selected, mutual }]} busy={false} error={false} onLoad={() => {}}/>);
}

it("distinguishes an unanswered question, a private choice and a mutual reveal in text", () => {
  expect(render(false, false)).toContain("I’d like that");
  const privateChoice = render(true, false);
  expect(privateChoice).toContain("Chosen privately");
  expect(privateChoice).not.toContain("You both said yes");
  const reveal = render(true, true);
  expect(reveal).toContain("You both said yes");
  expect(reveal).not.toContain("Chosen privately");
  for (const html of [privateChoice, reveal]) {
    expect(html).toContain("Withdraw");
    expect(html).toContain('aria-describedby="almost-call"');
  }
});

it("offers recovery without presenting unconfirmed choices as saved", () => {
  const html = renderToStaticMarkup(<QuestionList questions={[]} busy={false} error onLoad={() => {}}/>);
  expect(html).toContain('role="alert"');
  expect(html).toContain("Refresh choices");
  expect(html).not.toContain("Withdraw");
});

it("labels stale confirmed choices and offers refresh after a temporary failure", () => {
  const html = renderToStaticMarkup(<QuestionList questions={[{ ...question, selected: true }]} busy={false} error onLoad={() => {}}/>);
  expect(html).toContain("last confirmed choices");
  expect(html).toContain("Chosen privately");
  expect(html).toContain("Refresh choices");
});
