import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { ChatPageBody, ConversationContent } from "./ChatPage";
import type { ConversationMetadata } from "./messaging.types";
const base: ConversationMetadata = { id: "conversation", partner: { publicName: "Sam", avatarPreset: "leaf" }, canChat: true, unavailableReason: null };
describe("neutral Messages page", () => {
  it("offers private questions only for eligible conversations", () => {
    const render = (extra: Partial<ConversationMetadata>) => renderToStaticMarkup(
      <ConversationContent userId="a" metadata={{ ...base, ...extra }} onAccessEnded={() => {}}/>
    );
    expect(render({ almostEnabled: true })).toContain("The Almost Question");
    expect(render({})).not.toContain("The Almost Question");
    expect(render({ almostEnabled: true, inTogether: true })).not.toContain("The Almost Question");
    expect(render({ almostEnabled: true, canChat: false })).not.toContain("The Almost Question");
  });
  it("keeps the chat mounted during a transient availability refresh failure", () => {
    const html = renderToStaticMarkup(<ChatPageBody userId="a" metadata={base} error="Could not refresh" retry={() => {}} onAccessEnded={() => {}}/>);
    expect(html).toContain("Could not refresh"); expect(html).toContain('aria-label="Sam"');
  });
  it("opens direct chat without Discovery or exposing a public profile action", () => {
    const html = renderToStaticMarkup(<ConversationContent userId="a" metadata={base} onAccessEnded={() => {}}/>);
    expect(html).toContain('aria-label="Sam"'); expect(html).toContain('aria-label="Messages"');
    expect(html.match(/<h1\b/g)).toHaveLength(1); expect(html).not.toContain(">Messages</h2>");
    expect(html).not.toContain("View Sam"); expect(html).not.toContain("Save privately");
  });
  it("offers authorized profile viewing only when metadata permits it", () => {
    const html = renderToStaticMarkup(<ConversationContent userId="a" metadata={{...base,profileConnectionId:"discovery-source"}} onAccessEnded={() => {}}/>);
    expect(html).toContain('aria-label="View Sam’s profile"');
  });
  it("expands chat safety on a direct shortcut without opening a block or report form", () => {
    const standard = renderToStaticMarkup(<ConversationContent userId="a" metadata={base} onAccessEnded={() => {}}/>);
    expect(standard).toMatch(/<details id="chat-safety"[^>]*><summary/);
    expect(standard).not.toMatch(/<details id="chat-safety"[^>]*\bopen=/);
    const direct = renderToStaticMarkup(<ConversationContent userId="a" metadata={base} onAccessEnded={() => {}} openSafety/>);
    expect(direct).toMatch(/<details id="chat-safety"[^>]*\bopen=""/);
    expect(direct).toContain("To report a message, open its message actions and choose Report message.");
    expect(direct).not.toContain("Report selected message");
  });
  it("explains own verification, otherwise uses generic unavailability with no opener or composer", () => {
    const unverified = renderToStaticMarkup(<ConversationContent userId="a" metadata={{ ...base,canChat:false,unavailableReason:"VERIFY_EMAIL" }} onAccessEnded={() => {}}/>);
    expect(unverified).toContain("Verify your email"); expect(unverified).not.toContain("Scrollable conversation");
    const unavailable = renderToStaticMarkup(<ConversationContent userId="a" metadata={{ ...base,canChat:false,unavailableReason:"UNAVAILABLE" }} onAccessEnded={() => {}}/>);
    expect(unavailable).toContain("This chat is unavailable"); expect(unavailable).not.toContain("suspended");
  });
});
