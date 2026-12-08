import { Children, createRef, isValidElement, type ReactElement, type ReactNode } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { expect, it, vi } from "vitest";
import ConversationTopicPreview from "./ConversationTopicPreview";

const pack = { key: "direction", title: "Where are we going?", description: "Talk through your next chapter.",
  icon: "↗", accent: "teal", questionCount: 4 };
const base = { pack, matching: false, busy: false, canStart: true, headingRef: createRef<HTMLHeadingElement>(),
  onBack: () => {}, onChoose: () => {} };

it("shows a real sample question for the partner’s topic before offering to match it", () => {
  const html = renderToStaticMarkup(<ConversationTopicPreview {...base} matching />);
  expect(html).toContain("A sample question");
  expect(html).toContain("How do you currently see this relationship?");
  expect(html).toContain("Choose this too");
  expect(html).not.toContain("Suggest this topic");
});

it("offers a suggestion when the topic does not match the partner’s latest choice", () => {
  const html = renderToStaticMarkup(<ConversationTopicPreview {...base} />);
  expect(html).toContain("Suggest this topic");
  expect(html).not.toContain("Choose this too");
});

type Button = ReactElement<{ children?: ReactNode; disabled?: boolean; onClick?: () => void }>;
function buttonContaining(tree: ReactNode, text: string): Button | undefined {
  for (const child of Children.toArray(tree)) {
    if (!isValidElement<{ children?: ReactNode }>(child)) continue;
    if (child.type === "button" && Children.toArray(child.props.children).some(part => typeof part === "string" && part.includes(text)))
      return child as Button;
    const nested = buttonContaining(child.props.children, text);
    if (nested) return nested;
  }
}

it.each([[pack, "Suggest this topic", "direction"], [null, "Confirm either works", null]] as const)(
  "submits only the explicit confirmed choice", (selected, label, expected) => {
    const onChoose = vi.fn();
    const tree = ConversationTopicPreview({ ...base, pack: selected, onChoose });
    expect(onChoose).not.toHaveBeenCalled();
    const button = buttonContaining(tree, label);
    expect(button?.props.onClick).toBeTypeOf("function");
    button?.props.onClick?.();
    expect(onChoose).toHaveBeenCalledExactlyOnceWith(expected);
  });

it("disables confirmation when another check-in is active", () => {
  const onChoose = vi.fn();
  const tree = ConversationTopicPreview({ ...base, canStart: false, onChoose });
  const button = buttonContaining(tree, "Suggest this topic");
  expect(button?.props.disabled).toBe(true);
  button?.props.onClick?.();
  expect(onChoose).not.toHaveBeenCalled();
});
