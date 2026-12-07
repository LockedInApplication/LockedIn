import type { ReactNode } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { expect, it, vi } from "vitest";
import DiscoveryProfilePage from "./DiscoveryProfilePage";

const flags = vi.hoisted(() => ({ paused: true, locked: true, photos: false }));

vi.mock("./DiscoveryShell", () => ({
  default: ({ children }: { children: ReactNode }) => children,
  useDiscovery: () => ({
    userId: "owner", busy: false, dirty: false,
    me: { canDiscover: !flags.locked, canManageProfile: true, discoveryLockedIn: flags.locked, areas: [], photos: { enabled: flags.photos, configured: flags.photos } },
  }),
}));

vi.mock("./use-discovery-resource", () => ({
  useDiscoveryResource: () => ({ value: {
    revision: 1, publicationVersion: 2, paused: flags.paused,
    published: { publicName: "Sam", avatarPreset: "initials", intention: "LONG_TERM", interests: [] },
  } }),
}));

it.each([
  { paused: true, locked: true, action: null, hint: "hidden from Discover while you’re locked in" },
  { paused: true, locked: false, action: "Resume visibility", hint: "Existing connections can still see" },
  { paused: false, locked: false, action: "Pause discovery", hint: "Eligible people can find" },
])("keeps the appropriate visibility actions next to the preview (%j)", ({ paused, locked, action, hint }) => {
  flags.paused = paused;
  flags.locked = locked;
  const html = renderToStaticMarkup(<DiscoveryProfilePage/>);
  expect(html).toContain('id="discovery-visibility"');
  expect(html).toContain(hint);
  expect(html).toContain("Edit profile");
  expect(html).toContain("Published preview");
  if (action) expect(html).toContain(`>${action}</button>`);
  else expect(html).not.toContain("Resume visibility");
});

it.each([true, false])("shows the photo management shortcut on the published preview when available (%s)", (enabled) => {
  flags.photos = enabled;
  const html = renderToStaticMarkup(<DiscoveryProfilePage/>);
  expect(html).toContain("Published preview");
  expect(html.indexOf("Published preview")).toBeLessThan(html.indexOf(">Profile settings</h2>"));
  expect(html.indexOf(">Profile settings</h2>")).toBeLessThan(html.indexOf(">Discovery visibility</h2>"));
  expect(html.includes(">Manage profile photos</button>")).toBe(enabled);
});
