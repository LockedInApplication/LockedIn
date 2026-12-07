import { renderToStaticMarkup } from "react-dom/server";
import { expect, it } from "vitest";
import DiscoveryProfileCard from "./DiscoveryProfileCard";
import type { DiscoveryProfileInput } from "./discovery.types";

const draftPhoto = "00000000-0000-4000-8000-000000000000";
const publishedPhotos = ["11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"];
const profile: DiscoveryProfileInput = { publicName: "Sam", avatarPreset: "sun", bio: "Hello", intention: "LONG_TERM", interests: ["Reading"], pace: null, areaId: "new-york", photoIds: [draftPhoto] };

it("keeps conversation and active-photo replies accessible in the compact Discover card", () => {
  const html = renderToStaticMarkup(<DiscoveryProfileCard compact profile={profile} photoIds={publishedPhotos}
    primaryAction={<button>Start a conversation</button>} onReply={() => {}}/>);
  expect(html.indexOf("<h2>Sam</h2>")).toBeLessThan(html.indexOf("Start a conversation"));
  expect(html.indexOf("Start a conversation")).toBeLessThan(html.indexOf("Reply to photo 1"));
  expect(html).toContain('aria-label="Show photo 2"');
  expect(html).not.toContain(publishedPhotos[1]);
  expect(html).not.toContain(draftPhoto);
});

it("interleaves the supplied photos without rendering draft IDs", () => {
  const html = renderToStaticMarkup(<DiscoveryProfileCard profile={profile} area="New York" photoIds={publishedPhotos}/>);
  expect(html).toContain(`src="/api/discovery/photos/${publishedPhotos[0]}/media"`);
  expect(html).not.toContain(draftPhoto);
  expect(html).toContain(`src="/api/discovery/photos/${publishedPhotos[1]}/media"`);
  expect(html.indexOf("New York")).toBeLessThan(html.indexOf(publishedPhotos[1]));
  expect(html).toContain("New York");
  expect(html).toContain("Looking for a long-term relationship");
  expect(html).toContain("Reading");
});

it("falls back to the avatar without published photos", () => {
  const html = renderToStaticMarkup(<DiscoveryProfileCard profile={profile}/>);
  expect(html).toContain('data-preset="sun"');
  expect(html).not.toContain("/api/discovery/photos/");
});

it("leads with the first published photo in Discover without exposing draft media", () => {
  const html = renderToStaticMarkup(<DiscoveryProfileCard photoFirst profile={profile} photoIds={publishedPhotos}/>);
  const name = html.indexOf("<h2>Sam</h2>");
  const first = html.indexOf(`src="/api/discovery/photos/${publishedPhotos[0]}/media"`);
  expect(first).toBeGreaterThanOrEqual(0);
  expect(name).toBeGreaterThan(first);
  expect(html.indexOf(`src="/api/discovery/photos/${publishedPhotos[1]}/media"`)).toBeGreaterThan(name);
  expect(html).not.toContain(draftPhoto);
});

it("shows an owner’s details first and one published photo at a time", () => {
  const answered = { ...profile, prompts: [{ key: "sunday" as const, answer: "A long walk." }] };
  const html = renderToStaticMarkup(<DiscoveryProfileCard ownerPreview profile={answered} photoIds={publishedPhotos}/>);
  const name = html.indexOf("<h2>Sam</h2>");
  expect(name).toBeGreaterThanOrEqual(0);
  expect(html.indexOf(publishedPhotos[0])).toBeGreaterThan(name);
  expect(html).not.toContain(publishedPhotos[1]);
  expect(html).not.toContain(draftPhoto);
  expect(html).toContain("A long walk.");
  expect(html).toContain("Photo 1 of 2");
  expect(html).toMatch(/aria-label="Show photo 1"[^>]*aria-pressed="true"/);
  expect(html).toMatch(/aria-label="Show photo 2"[^>]*aria-pressed="false"/);
  expect(renderToStaticMarkup(<DiscoveryProfileCard ownerPreview profile={profile}/>)).not.toContain("Published photos");
});

it("shows the profile answer and offers a reply only on a peer card", () => {
  const answered = { ...profile, promptAnswer: "Make the time." };
  expect(renderToStaticMarkup(<DiscoveryProfileCard profile={answered}/>)).toContain("Make the time.");
  expect(renderToStaticMarkup(<DiscoveryProfileCard profile={answered}/>)).not.toContain("Reply to this answer");
  expect(renderToStaticMarkup(<DiscoveryProfileCard profile={answered} onReply={() => {}}/>)).toContain("Reply to this answer");
  expect(renderToStaticMarkup(<DiscoveryProfileCard profile={profile} onReply={() => {}}/>)).not.toContain("Reply to this answer");
});

it("shows optional details and captions only for the displayed photos", () => {
  const expanded: DiscoveryProfileInput = { ...profile, about: { heightCm: 175, languages: ["English", "Twi"], pets: "have" }, prompts: [{ key: "sunday", answer: "A long walk." }], photoPrompts: [{ photoId: publishedPhotos[0]!, key: "story" }, { photoId: draftPhoto, key: "happy_place" }] };
  const html = renderToStaticMarkup(<DiscoveryProfileCard profile={expanded} photoIds={publishedPhotos} onReply={() => {}}/>);
  expect(html).toContain("The story behind this photo");
  expect(html).not.toContain("My happy place");
  expect(html).toContain("175 cm");
  expect(html).toContain("English, Twi");
  expect(html).toContain("A long walk.");
  expect(html).toContain("Reply to photo 1");
});
