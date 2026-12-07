import type { ReactNode } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it, vi } from "vitest";
const fixture = vi.hoisted(() => ({ canModerate: true }));
vi.mock("./DiscoveryShell", () => ({ default: ({ children }: { children: ReactNode }) => children, useDiscovery: () => ({ userId: "moderator", me: { canModerate: fixture.canModerate }, busy: false }) }));
vi.mock("./use-discovery-resource", () => ({ useDiscoveryResource: (_owner: string, key: string) => ({ value: key === "reflection"
  ? { revision: 0, text: "" }
  : { items: key.startsWith("photos:")
    ? [{ id: "photo-id", state: "NEEDS_REVIEW", reason: "Needs operator review", canPreview: true, failedJobs: [] }]
    : [{ id: "direct-report", sourceType: "MESSAGE", reason: "SPAM", detail: null, evidence: { text: "<em>Example text</em>", sentAt: "2026-11-17T14:00:00Z", publicName: "Example", version: 2 }, profileId: null, suspended: true, resolvedAt: "2026-11-17", audits: [] }], nextCursor: null } }) }));
import DiscoveryModerationPage from "./DiscoveryModerationPage";
import DiscoveryPhotoModeration from "./photos/DiscoveryPhotoModeration";
import PrivateReflectionPage from "./PrivateReflectionPage";
describe("direct account moderation", () => {
  it("offers restoration for suspended reported accounts without requiring a Discovery profile", () => {
    expect(renderToStaticMarkup(<DiscoveryModerationPage/>)).toContain("Restore account access");
  });
  it("formats captured evidence as text and keeps less common fields discoverable", () => {
    const html = renderToStaticMarkup(<DiscoveryModerationPage/>);
    expect(html).toContain("Reported text");
    expect(html).toContain("&lt;em&gt;Example text&lt;/em&gt;");
    expect(html).toMatch(/datetime="2026-11-17T14:00:00Z"/i);
    expect(html).toContain("Additional evidence");
    expect(html).toContain("<dt>Version</dt>");
    expect(html).not.toContain("<pre");
  });
  it("does not display evidence or the photo queue without moderator access", () => {
    fixture.canModerate = false;
    try {
      const html = renderToStaticMarkup(<DiscoveryModerationPage/>);
      expect(html).toContain("Moderator access required");
      expect(html).not.toContain("Example text");
      expect(renderToStaticMarkup(<DiscoveryPhotoModeration/>)).toBe("");
    } finally { fixture.canModerate = true; }
  });
  it("keeps restricted photos unopened until a moderator chooses a preview", () => {
    const html = renderToStaticMarkup(<DiscoveryPhotoModeration/>);
    expect(html).toContain("Needs review");
    expect(html).toContain("Open preview");
    expect(html).not.toContain("<img");
    expect(html).not.toContain("Decision reason");
  });
  it("keeps the reflection visibly private and disabled until text changes", () => {
    const html = renderToStaticMarkup(<PrivateReflectionPage/>);
    expect(html).toContain("Only you");
    expect(html).toContain("never published or shared");
    expect(html).toMatch(/<button[^>]*disabled=""[^>]*>Save only for me/);
    expect(html).toContain('maxLength="4000"');
  });
});
