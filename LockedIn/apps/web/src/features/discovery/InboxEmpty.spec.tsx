import { renderToStaticMarkup } from "react-dom/server";
import { expect, it } from "vitest";
import { InboxEmpty, InboxRows } from "./InboxList";
import { inboxThreadDestination, selectedInboxThread } from "./discovery-navigation";

it("explains that Lock In is optional for chat and keeps real Inbox actions available", () => {
  const onOpen = async () => true;
  const html = renderToStaticMarkup(<InboxEmpty canInvite onOpen={onOpen} />);
  expect(html).toContain("No conversations yet.");
  expect(html).toContain("You don’t have to lock in to start talking.");
  expect(html).toContain("Back to Together");
  expect(html).toContain("Invite someone");
  expect(html).toContain("Go to Discover");
  expect(html).toContain("Sent invitations");
  expect(html).toContain("See who you invited and whether they accepted.");
  expect(html.indexOf("Sent invitations")).toBeLessThan(html.indexOf("Back to Together"));
  expect(renderToStaticMarkup(<InboxEmpty canInvite={false} onOpen={onOpen} />)).not.toContain("Invite someone");
});

it("keeps thread selection in the Inbox and leaves invitation routes alone", () => {
  const shared = inboxThreadDestination("/messages/chat-1");
  const discovery = inboxThreadDestination("/connections/connection-1");
  const query = (href: string) => new URL(href, "https://example.test").searchParams;
  expect(selectedInboxThread(query(shared))).toEqual({ kind: "shared", id: "chat-1" });
  expect(selectedInboxThread(query(discovery))).toEqual({ kind: "discovery", id: "connection-1" });
  expect(inboxThreadDestination("/journey?invitation=pending")).toBe("/journey?invitation=pending");
  expect(selectedInboxThread(new URLSearchParams("chat=.."))).toBeUndefined();
  expect(selectedInboxThread(new URLSearchParams("chat=chat-1&connection=connection-1"))).toBeUndefined();
});

it("marks only the open conversation as current", () => {
  const rows = ["Sam", "River"].map(publicName => ({ href: `/messages/${publicName}`, partner: { publicName, avatarPreset: "initials" }, status: "Chat", detail: "Direct invite", unread: false }));
  const html = renderToStaticMarkup(<InboxRows rows={rows} selectedHref="/messages/Sam" onOpen={async () => true}/>);
  expect(html.match(/aria-current="true"/g)).toHaveLength(1);
  expect(html.indexOf('aria-current="true"')).toBeLessThan(html.indexOf("Sam"));
});
