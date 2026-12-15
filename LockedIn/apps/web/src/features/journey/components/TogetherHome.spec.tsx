import { renderToStaticMarkup } from "react-dom/server";
import { expect, it } from "vitest";
import SessionStage from "@/features/check-ins/SessionStage";
import type { JourneyOverview, JourneySession } from "../journey.types";
import SharedJourneyPath from "./SharedJourneyPath";
import WorkspaceNav from "./WorkspaceNav";
import TogetherChatActions from "./TogetherChatActions";
import { QuietTogetherHome, TogetherHomeHeading, TogetherPlan, TogetherWelcome } from "./TogetherHome";
import { daysTogether, getTogetherNextUp, getUpcomingTogetherPlan, shouldCelebrateLockIn } from "../together-home";
import type { SimplePlan } from "@/features/roadmap/roadmap.types";
import type { Memories } from "@/features/memories/memory-api";

const session: JourneySession = {
  id: "conversation", topic: "Feeling connected", packKey: "support", createdAt: "2026-11-20T12:00:00Z",
  status: "REVEALED", questions: [],
  ownResponse: { answers: {}, shareKeys: [], contextNotes: {}, contextShareKeys: [], revealConsented: true },
  partnerState: { name: "Jordan", submitted: true, revealConsented: true },
  bothRevealed: true, alignment: [], proposals: [], proposalHistory: [], nextSteps: [], nextStep: null,
};
const plan: SimplePlan = { id: "a/b", title: "Try the café", status: "ACCEPTED", note: null, day: "2099-11-24", completionOpensAt: "2099-11-24T05:00:00.000Z", version: 1, yours: true, proposerName: "Devon", resolvedBy: null };
const overview: JourneyOverview = {
  user: { id: "me", name: "Devon", email: "devon@example.test" },
  relationship: { id: "space", isMutuallyLockedIn: true, partner: { name: "Maya", email: "maya@example.test" } },
  messaging: { enabled: true, conversationId: "chat" }, pendingInvites: [], session: null,
  simplePlans: [plan], checkInHistory: [], conversationPacks: [], conversationSelection: null, atlas: { words: [] },
};
const emptyMemories = { gallery: { photos: [], envelopes: [] }, error: "" };
const emptyNotes = { data: { yours: null, partner: null }, error: "", retry: () => {}, share: async () => {} };
const letter = { busy: false, notes: emptyNotes, onBusy: () => {}, onDirty: () => {} };
const recap = { revision: 0, onExpired: () => {} };

it("prioritizes the right Inbox action and keeps Discover on the photo welcome", () => {
  const fresh = renderToStaticMarkup(<TogetherWelcome canInvite hasInboxActivity={false} />);
  const returning = renderToStaticMarkup(<TogetherWelcome canInvite hasInboxActivity />);
  const paused = renderToStaticMarkup(<TogetherWelcome canInvite={false} hasInboxActivity />);
  expect(fresh).toContain("Make time <span>for <em>someone.</em></span>");
  expect(fresh).toContain('alt="Two coffees on a café table, one with a heart in the foam"');
  expect(fresh.indexOf("Invite someone you know")).toBeLessThan(fresh.indexOf("Open Inbox"));
  expect(returning.indexOf("Open Inbox")).toBeLessThan(returning.indexOf("Invite someone you know"));
  expect(paused).not.toContain("Invite someone you know");
  for (const page of [fresh, returning, paused]) expect(page).toContain('href="/discover"');
  expect(fresh).toContain('href="#lock-in-details"');
  expect(fresh).toContain('id="lock-in-details"');
  expect(fresh).toContain("Your existing chats stay open.");
  expect(fresh).toContain("Example · 1 of 3 landmarks explored");
  expect(fresh).toContain("Ask if I want advice or just someone to listen.");
  expect(fresh.match(/<details\b/g)).toHaveLength(3);
  expect(renderToStaticMarkup(<TogetherWelcome canInvite hasInboxActivity={false} requiresLockIn={false} />)).not.toContain("What unlocks");
});

it("celebrates a recent server-confirmed choice only once", () => {
  const now = Date.parse("2026-11-22T15:00:00.000Z");
  const recent = "2026-11-22T14:59:59.000Z";
  expect(shouldCelebrateLockIn(recent, null, now)).toBe(true);
  expect(shouldCelebrateLockIn(recent, recent, now)).toBe(false);
  expect(shouldCelebrateLockIn("2026-11-21T14:59:59.000Z", null, now)).toBe(false);
  expect(shouldCelebrateLockIn("2026-11-23T14:59:59.000Z", null, now)).toBe(false);
  expect(shouldCelebrateLockIn("invalid", null, now)).toBe(false);
  const props = { userId: "me", user: { name: "Devon", avatarPreset: "sun" }, partner: { name: "Maya", avatarPreset: "moon" } };
  const shared = renderToStaticMarkup(<TogetherHomeHeading {...props} now={now} lockedAt={recent} locked />);
  expect(shared).toContain("You <em>&amp;</em> Maya");
  expect(shared).toContain("You both chose to lock in today.");
  expect(shared).toContain('/scenes/lock-in.svg');
  const quiet = renderToStaticMarkup(<TogetherHomeHeading {...props} now={now} locked />);
  expect(quiet).toContain("/scenes/lock-in.svg");
  expect(quiet).toContain("Locked in together.");
  expect(quiet).not.toContain("<time");
  expect(shared).toContain('data-preset="moon"');
  const unlocked = renderToStaticMarkup(<TogetherHomeHeading {...props} now={now} lockedAt={recent} locked={false} />);
  expect(unlocked).not.toContain('role="status"');
  expect(unlocked).not.toContain("/scenes/lock-in.svg");
  const earlier = new Date(2026, 2, 14, 12).toISOString();
  const later = Date.parse(earlier) + 212 * 86_400_000 + 1_000;
  const established = renderToStaticMarkup(<TogetherHomeHeading {...props} now={later} lockedAt={earlier} locked />);
  expect(established).toContain("/scenes/lock-in.svg");
  expect(established).toContain('role="status">Locked in since');
  expect(established).toContain("March 14</time> · <strong>212 days</strong>");
  expect(daysTogether(earlier, Date.parse(earlier) + 86_399_999)).toBe(0);
  expect(daysTogether(earlier, Date.parse(earlier) + 86_400_000)).toBe(1);
  expect(daysTogether("invalid", later)).toBeNull();
});

it("keeps the illustrated header after a week without repeating the first-day welcome", () => {
  const html = renderToStaticMarkup(<TogetherHomeHeading locked userId="me"
    user={{ name: "Devon" }} partner={{ name: "Maya" }}
    lockedAt="2026-12-07T12:00:00Z" now={Date.parse("2026-12-14T12:00:00Z")} />);
  expect(html).toContain("/scenes/lock-in.svg");
  expect(html).toContain("<strong>7 days</strong>");
  expect(html).not.toContain("You both chose to lock in today.");
});

it("shows only the next actual shared plan and links directly to it", () => {
  const base: SimplePlan = { id: "a/b", title: "Try the café", status: "ACCEPTED", note: null, day: "2026-11-24", completionOpensAt: "2026-11-24T05:00:00.000Z", version: 1, yours: true, proposerName: "Devon", resolvedBy: null };
  const otherPlans = [
    { ...base, id: "past", day: "2026-11-20" },
    { ...base, id: "pending", status: "PENDING", day: "2026-11-22" } as const,
    { ...base, id: "undated", day: null },
  ];
  expect(getUpcomingTogetherPlan([...otherPlans, base], "2026-11-22")).toEqual(base);
  expect(getUpcomingTogetherPlan(otherPlans.slice(0, 2), "2026-11-22")).toBeUndefined();
  const html = renderToStaticMarkup(<TogetherPlan plan={base} onOpen={() => {}} />);
  expect(html).toContain('href="/journey?view=roadmap#step-a%2Fb"');
  expect(html).toContain("Try the café");
});

it("opens the main chat without a draft and has no separate prompt shortcut", () => {
  const html = renderToStaticMarkup(<TogetherChatActions conversationId="chat" partnerName="Maya" confirmLeave={() => true} />);
  expect(html).toContain('href="/messages/chat?from=together"');
  expect(html).not.toContain("starter=");
  expect(html).not.toContain("Try a prompt");
  expect(html).not.toContain("<form");
});

it("puts the four approved shortcuts in the home navigation", () => {
  const html = renderToStaticMarkup(<WorkspaceNav section="home" lockedTogether onNavigate={() => {}} />);
  expect(html.match(/<a\b/g)).toHaveLength(4);
  for (const scene of ["talk", "roadmap", "memories", "little-pal"]) {
    expect(html).toContain(`/together/${scene}.svg`);
  }
  expect(html).toContain('href="/journey?view=talk"');
  expect(html).toContain('href="/journey?view=roadmap"');
  expect(html).toContain('href="/journey?view=memories"');
  expect(html).toContain('href="/journey?view=little-pal"');
  expect(html).not.toMatch(/view=(atlas|chapters|conversations|room-to-talk)/);
});

it("respects Quiet Together when displaying the scrapbook and shortcut art", () => {
  const html = renderToStaticMarkup(<QuietTogetherHome {...recap}
    overview={{ ...overview, relationship: { ...overview.relationship!, quietView: {
      hideLittlePal: true, hideTogetherDays: true, hideMemoryThrowbacks: true,
    } } }} memories={emptyMemories} letter={letter} onNavigate={() => {}} confirmLeave={() => true} />);
  expect(html).toContain("/together/memories.svg");
  expect(html).not.toContain("/together/little-pal.svg");
  expect(html).not.toContain("Our Week Together");
  expect(html).not.toContain("Locked in since");
});

it("puts Room to Talk, Check-ins and Atlas under Talk", () => {
  const html = renderToStaticMarkup(<WorkspaceNav section="talk" lockedTogether onNavigate={() => {}} />);
  expect(html.match(/<a\b/g)).toHaveLength(3);
  expect(html).toContain('href="/journey?view=room-to-talk"');
  expect(html).toContain('href="/journey?view=check-ins"');
  expect(html).toContain('href="/journey?view=atlas"');
  expect(html).not.toMatch(/view=(roadmap|memories|chapters)/);
});

it("keeps Memories and Room to Talk gated by the mutual lock-in", () => {
  const home = renderToStaticMarkup(<WorkspaceNav section="home" lockedTogether={false} onNavigate={() => {}} />);
  const talk = renderToStaticMarkup(<WorkspaceNav section="talk" lockedTogether={false} onNavigate={() => {}} />);
  expect(home).not.toContain("Memories");
  expect(home).not.toContain("Our Little Pal");
  expect(talk).not.toContain("Room to Talk");
  expect(talk).toContain("Check-ins");
});

it("places the recap after the shortcuts and only offers it after mutual Lock In", () => {
  const home = (locked: boolean) => renderToStaticMarkup(<QuietTogetherHome {...recap}
    overview={{ ...overview, relationship: { ...overview.relationship!, isMutuallyLockedIn: locked } }} memories={emptyMemories} letter={letter}
    onNavigate={() => {}} confirmLeave={() => true} />);
  const locked = home(true);
  expect(locked).toContain('href="/journey?view=our-week"');
  expect(locked.indexOf("Together sections")).toBeLessThan(locked.indexOf("Our Week Together"));
  expect(home(false)).not.toContain("Our Week Together");
});

it("leads with the note and shortcuts while retaining the message link and next action", () => {
  const waitingOnMe = { ...session, bothRevealed: false, ownResponse: null };
  const gallery: Memories = { photos: [], envelopes: [{ id: "day-1", title: "Sunday", day: null, tone: "LINEN", coverPhotoId: null,
    captions: [{ yours: false, text: "Thanks for being there." }] }] };
  const html = renderToStaticMarkup(<QuietTogetherHome {...recap} overview={{ ...overview, session: waitingOnMe }} memories={{ gallery, error: "" }} letter={letter}
    onNavigate={() => {}} confirmLeave={() => true} />);
  expect(html.match(/data-next-up\b/g)).toHaveLength(1);
  expect(html).toContain('href="/journey?view=memories#memory-envelope/day-1"');
  expect(html).toContain("Open in Memories");
  expect(html).toContain("“Thanks for being there.”");
  expect(html.indexOf("A note from Maya")).toBeLessThan(html.indexOf("Message Maya"));
  expect(html.indexOf("Message Maya")).toBeLessThan(html.indexOf("Answer your private check-in"));
  expect(html.indexOf("Together sections")).toBeLessThan(html.indexOf("Answer your private check-in"));
  expect(html).toContain('href="/journey?view=check-ins#current-action"');
  expect(html).toContain('aria-label="Manage Together"');
  expect(html).not.toMatch(/Try a prompt|Shared progress|Try the café|Past check-ins/);
});

it("offers to write the first note only after a successful empty read in a locked space", () => {
  const props = { ...recap, onNavigate: () => {}, confirmLeave: () => true, letter };
  const html = renderToStaticMarkup(<QuietTogetherHome {...props} overview={overview} memories={emptyMemories} />);
  expect(html).toContain("No notes yet.");
  expect(html).toContain("Leave Maya something to find the next time they open the app.");
  expect(html).toMatch(/<button[^>]*>Write the first note/);
  expect(html).not.toMatch(/<a[^>]*>Write the first note/);
  const loading = renderToStaticMarkup(<QuietTogetherHome {...props} overview={overview} memories={emptyMemories}
    letter={{ ...letter, notes: { ...emptyNotes, data: null } }} />);
  expect(loading).not.toContain("No notes yet.");
  const unlocked = { ...overview, relationship: { ...overview.relationship!, isMutuallyLockedIn: false } };
  expect(renderToStaticMarkup(<QuietTogetherHome {...props} overview={unlocked} memories={emptyMemories} />)).not.toContain("Notes in Together");
});

it("shows a standalone incoming note in full above the sender’s own note or an older memory", () => {
  const updatedAt = "2026-11-24T19:00:00Z";
  const gallery: Memories = { photos: [], envelopes: [{ id: "old", title: "Old", day: null, tone: "LINEN", coverPhotoId: null,
    captions: [{ yours: false, text: "Old memory caption" }] }] };
  const props = { ...recap, overview, memories: { gallery, error: "" }, onNavigate: () => {}, confirmLeave: () => true };
  const yours = { text: "My own note", updatedAt };
  const html = renderToStaticMarkup(<QuietTogetherHome {...props} letter={{ ...letter,
    notes: { ...emptyNotes, data: { yours, partner: { text: "I loved our walk.", updatedAt } } },
  }} />);
  expect(html).toContain('aria-label="A note from Maya"');
  expect(html).toContain('data-full="true">“I loved our walk.”');
  expect(html).not.toContain("My own note");
  expect(html).not.toContain("Old memory caption");
  expect(html).toMatch(/<button[^>]*>Write one back/);
  const sent = renderToStaticMarkup(<QuietTogetherHome {...props} letter={{ ...letter, notes: { ...emptyNotes, data: { yours, partner: null } } }} />);
  expect(sent).toContain('aria-label="Your note to Maya"');
  expect(sent).toContain("My own note");
  expect(sent).toMatch(/<button[^>]*>Edit your note/);
});

it("falls back to the next accepted plan when a check-in is waiting and leaves the slot empty when there is nothing due", () => {
  const waiting = { ...session, bothRevealed: false, partnerState: { ...session.partnerState, submitted: false } };
  expect(getTogetherNextUp({ ...overview, session: waiting }, "2026-11-24")).toEqual({ kind: "plan", plan });
  expect(getTogetherNextUp({ ...overview, simplePlans: [] }, "2026-11-24")).toBeUndefined();
  const invitation = { ownChoice: { submitted: false, packKey: null }, partnerChoice: { submitted: true, packKey: "support", name: "Maya" } };
  expect(getTogetherNextUp({ ...overview, conversationSelection: invitation })).toMatchObject({
    kind: "check-in", href: "/journey?view=conversations#your-topic", title: "Review a check-in topic",
  });
});

function renderCheckInTrail(state: Partial<JourneyOverview> = {}) {
  return renderToStaticMarkup(<SharedJourneyPath overview={{ ...overview, ...state }} busy={false} onNavigate={() => {}} onFocusCurrent={() => {}} />);
}

it("puts an actionable topic link below an illustrated trail of five read-only stops", () => {
  const html = renderCheckInTrail();
  expect(html).toContain("/check-ins/field-trail.webp");
  expect(html).toMatch(/href="\/journey\?view=conversations#your-topic"[^>]*>Choose a topic/);
  expect(html).toContain('aria-labelledby="journey-map-title"');
  expect(html.match(/<a\b/g)).toHaveLength(1);
  expect(html.match(/<li\b/g)).toHaveLength(5);
  expect(html.match(/aria-current="step"/g)).toHaveLength(1);
  expect(html).toContain("Reflect privately");
  expect(html).not.toMatch(/<(button|input)\b/);
});

it("preserves choice review when the partners picked different topics", () => {
  const html = renderCheckInTrail({ conversationSelection: {
    ownChoice: { submitted: true, packKey: "support" },
    partnerChoice: { submitted: true, packKey: "space", name: "Maya" },
  } });
  expect(html).toMatch(/href="\/journey\?view=conversations#your-topic"[^>]*>Review our choices/);
});

it("takes the current partner to their private reflection even if the other person already answered", () => {
  const html = renderCheckInTrail({ session: { ...session, bothRevealed: false, ownResponse: null } });
  expect(html).toMatch(/href="#current-action"[^>]*>Answer my questions/);
  expect(html).toContain("Step 2 of 5");
});

it.each([
  [2, false, "Your reflection is saved", "hasn’t finished answering yet"],
  [3, true, "You chose what to share", "also agrees to share"],
] as const)("keeps the trail on step %s while the partner still needs to act", (step, submitted, title, reason) => {
  const html = renderCheckInTrail({ session: { ...session, bothRevealed: false,
    ownResponse: { answers: { one: "PRIVATE TEXT" }, shareKeys: [], contextNotes: {}, contextShareKeys: [], revealConsented: submitted },
    partnerState: { ...session.partnerState, submitted, revealConsented: false },
  } });
  expect(html).toContain(`Step ${step} of 5`);
  expect(html).toContain(`<h3>${title}</h3>`);
  expect(html).toContain(reason);
  expect(html).toContain("Your answers are still private");
  expect(html).not.toContain("PRIVATE TEXT");
});

it("identifies the mutual-sharing decision without exposing the answers", () => {
  const html = renderCheckInTrail({ session: { ...session, bothRevealed: false,
    ownResponse: { answers: { one: "PRIVATE TEXT" }, shareKeys: [], contextNotes: {}, contextShareKeys: [], revealConsented: false },
  } });
  expect(html).toContain("Step 3 of 5");
  expect(html).toMatch(/href="#current-action"[^>]*>Review sharing choices/);
  expect(html).not.toContain("PRIVATE TEXT");
});

it("links a shared check-in to the existing plan form and keeps another topic available", () => {
  const html = renderCheckInTrail({ session });
  expect(html).toMatch(/href="\/journey\?view=roadmap#step-propose"[^>]*>Suggest a next step/);
  expect(html).toContain("Pick another topic");
});

it("anchors the trail to a real revisit and shows completion once both reflected", () => {
  const nextStep: JourneySession["nextSteps"][number] = {
    id: "walk/1", title: "Go for a walk", details: null, targetDate: null, status: "ACCEPTED",
    reflectionAvailable: true, reflectionOpensAt: null, proposedByCurrentUser: true, proposedByName: "Devon",
    ownReflection: null, partnerReflection: { submitted: false, outcome: null },
  };
  const html = renderCheckInTrail({ session: { ...session, nextSteps: [nextStep] } });
  expect(html).toMatch(/href="\/journey\?view=roadmap#step-walk%2F1"[^>]*>Reflect on this step/);
  const complete = renderCheckInTrail({ session: { ...session, nextSteps: [{ ...nextStep,
    ownReflection: { outcome: "DONE", note: null }, partnerReflection: { submitted: true, outcome: "DONE" },
  }] } });
  expect(complete).toContain("Check-in complete");
  expect(complete).not.toContain('aria-current="step"');
  expect(complete).toContain("Pick another topic");
  const awaitingSuggestion = renderCheckInTrail({ session: { ...session,
    nextSteps: [{ ...nextStep, ownReflection: { outcome: "DONE", note: null }, partnerReflection: { submitted: true, outcome: "DONE" } }],
    proposals: [{ id: "new-idea", title: "Another walk", details: null, targetDate: null, proposedByCurrentUser: true, proposedByName: "Devon" }],
  } });
  expect(awaitingSuggestion).toMatch(/href="\/journey\?view=roadmap#step-new-idea"[^>]*>View your suggestion/);
  expect(awaitingSuggestion).not.toContain("Check-in complete");
});

it("does not count an older check-in’s completed plan toward a newly shared check-in", () => {
  const nextStep: JourneySession["nextSteps"][number] = {
    id: "archived-step", title: "Earlier plan", details: null, targetDate: null, status: "COMPLETED",
    reflectionAvailable: true, reflectionOpensAt: null, proposedByCurrentUser: true, proposedByName: "Devon",
    ownReflection: { outcome: "DONE", note: null }, partnerReflection: { submitted: true, outcome: "DONE" },
  };
  const checkInHistory = [{ id: "older", topic: "Earlier topic", createdAt: "2026-10-01", revealedAt: "2026-10-02", alignment: [] }];
  const recent = renderCheckInTrail({ session: { ...session, nextSteps: [nextStep] }, checkInHistory });
  expect(recent).toContain("Step 4 of 5");
  expect(recent).not.toContain("Check-in complete");
  expect(recent).not.toContain("#step-archived-step");
  const inProgress = renderCheckInTrail({ session: { ...session, status: "ACTION_CHOSEN", nextSteps: [nextStep] }, checkInHistory });
  expect(inProgress).toContain("Step 5 of 5");
  expect(inProgress).toMatch(/href="\/journey\?view=roadmap"[^>]*>Open Roadmap/);
  expect(inProgress).not.toContain("#step-archived-step");
});

it("only offers the check-in handoff after mutual reveal", () => {
  const props = { busy: false, onProposeNextStep: () => {}, runAction: async () => {} };
  const shared = renderToStaticMarkup(<SessionStage session={session} {...props} />);
  expect(shared).toContain("Make this a next step");
  const waiting = renderToStaticMarkup(<SessionStage {...props} session={{ ...session,
    bothRevealed: false, partnerState: { ...session.partnerState, revealConsented: false },
  }} />);
  expect(waiting).not.toContain("Make this a next step");
});
