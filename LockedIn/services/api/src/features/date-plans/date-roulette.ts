import { randomInt } from "node:crypto";
import { z } from "zod";
import type { Prisma } from "../../../generated/prisma/client.js";
import { chatMissing, openConversation } from "../messaging/messaging-access.service.js";
import type { ChatResult } from "../messaging/messaging.types.js";

const preferences = z.strictObject({
  budget: z.enum(["Free", "$20", "$40", "$60"]),
  energy: z.enum(["Relaxed", "Active", "Either"]),
  setting: z.enum(["Indoors", "Outdoors", "Either"]),
  time: z.enum(["Morning", "Afternoon", "Evening", "Anytime"]),
  mood: z.enum(["Romantic", "Playful", "Adventurous"]),
});
const round = z.number().int().nonnegative();
const vote = z.number().int().min(0).max(2);
export const rouletteInput = z.discriminatedUnion("action", [
  z.strictObject({ action: z.literal("choose"), round, preferences }),
  z.strictObject({ action: z.literal("vote"), round, vote }),
  z.strictObject({ action: z.literal("reset"), round }),
]);
const idea = z.object({ title: z.string(), description: z.string(), setting: z.string(), time: z.string() });
const saved = z.object({
  low: preferences.optional(), high: preferences.optional(),
  lowVote: vote.optional(), highVote: vote.optional(),
  ideas: z.array(idea).optional(), winner: idea.optional(),
});
type Preferences = z.infer<typeof preferences>;
type State = z.infer<typeof saved>;
type View = { relationshipId?: string; round: number; phase: "choose" | "waiting" | "conflict" | "vote" | "voted" | "winner";
  preferences?: Preferences; ideas?: z.infer<typeof idea>[]; winner?: z.infer<typeof idea> };

function combine(a: string, b: string, flexible: string) {
  if (a === b && a === flexible) return null;
  if (a === b || b === flexible) return a;
  return a === flexible ? b : false;
}

const decks = {
  Romantic: [
    ["Postcards from us", "Write a postcard from a future trip together. Swap and read them aloud."],
    ["A soundtrack for two", "Each pick three songs for a perfect day together. Tell the story behind one."],
    ["The golden hour", "Frame a portrait of your date in three photos. Pick one to keep together."],
    ["Two little wishes", "Each invent a tiny surprise for the other person’s next ordinary Tuesday."],
    ["Tiny museum", "Find three details that remind you of each other. Give each one a little gallery label."],
  ],
  Playful: [
    ["The stranger game", "Pretend you’ve just met. Invent ridiculous jobs and try to spot the one true detail."],
    ["Portrait swap", "Draw each other in one minute without looking down. Give your masterpieces titles."],
    ["The five-minute film", "Cast yourselves in a movie set right here. Improvise the opening scene."],
    ["Unlikely gifts", "Find the funniest imaginary gift for each other without buying a thing."],
    ["Five clues", "Choose something in sight. Give five increasingly obvious clues, then switch roles."],
  ],
  Adventurous: [
    ["The color hunt", "Pick a color for each other and photograph five unexpected objects in that shade."],
    ["Secret tour", "Take turns playing tour guide. Invent a local legend about something nearby."],
    ["The postcard mission", "Find the most unusual view nearby and write a six-word travel story about it."],
    ["One-way ticket", "Choose a destination neither of you has visited. Build a wild itinerary in five minutes."],
    ["The alphabet mission", "Find something for each letter of your names. Turn the finds into a story together."],
  ],
} as const;

export function deal(a: Preferences, b: Preferences) {
  const setting = combine(a.setting, b.setting, "Either");
  const time = combine(a.time, b.time, "Anytime");
  if (setting === false || time === false) return [];
  const active = a.energy !== "Relaxed" && b.energy !== "Relaxed" && [a.energy, b.energy].includes("Active");
  const cap = Math.min(Number(a.budget.slice(1)) || 0, Number(b.budget.slice(1)) || 0);
  const moods = [a.mood, b.mood, randomInt(2) ? a.mood : b.mood];
  const offset = randomInt(decks.Romantic.length);
  const cards = moods.map((mood, i) => {
    const [title, prompt] = decks[mood][(i + offset) % decks[mood].length]!;
    const indoors = setting ? setting === "Indoors" : i === 1;
    const location = indoors ? (active ? "Walk through a public gallery." : "Find a seat in a public atrium.")
      : (active ? "Walk a busy park loop." : "Pick a bench in a lively square.");
    if (cap && i === 1 && mood === "Playful") {
      const each = Math.min(15, cap / 2);
      return { title: "The $" + each * 2 + " challenge",
        description: (indoors ? "Meet in a public market." : "Meet at an outdoor market.") +
          " Each find a little surprise for the other for up to $" + each + ". Window shopping counts.",
        setting: indoors ? "Indoors" : "Outdoors", time: time ?? "Afternoon" };
    }
    if (!indoors && time === "Evening" && i === 1 && mood === "Romantic") {
      return { title: "The sunset mission", description: location + (cap ? " Share dessert for up to $10." : "") +
        " Watch the sky change and trade three questions you’ve never asked before.", setting: "Outdoors", time };
    }
    const treat = cap && i === 1 ? " Split a snack for up to $" + Math.min(10, cap) + " total." : "";
    return { title, description: location + " " + prompt + treat, setting: indoors ? "Indoors" : "Outdoors",
      time: time ?? ["Morning", "Afternoon", "Evening"][i]! };
  });
  // Shuffle so the position of a suggestion doesn't identify whose mood inspired it.
  for (let i = cards.length - 1; i > 0; i--) {
    const j = randomInt(i + 1);
    [cards[i], cards[j]] = [cards[j]!, cards[i]!];
  }
  return cards;
}

export async function roulette(tx: Prisma.TransactionClient, conversationId: string, userId: string,
  input?: z.infer<typeof rouletteInput>): Promise<ChatResult<View>> {
  const chat = await openConversation(tx, conversationId, userId, true);
  if (!chat) return chatMissing;
  const row = await tx.dateRoulette.findUnique({ where: { conversationId } });
  let current = row?.round ?? 0;
  let state: State = saved.parse(row?.state ?? {});
  const side = chat.userLowId === userId ? "low" : "high";
  const ballot = side === "low" ? "lowVote" : "highVote";
  const stale = { ok: false as const, status: 409, error: "This round changed. Refresh to see the latest." };
  if (input) {
    if (current !== input.round) return stale;
    if (input.action === "reset") {
      if (!state.winner && !state[side]) return stale;
      current++;
      state = {};
    } else if (input.action === "choose") {
      if (state.winner || state.ideas?.length || state[side] && !state.ideas) return stale;
      state[side] = input.preferences;
      if (state.low && state.high) state.ideas = deal(state.low, state.high);
    } else {
      if (!state.ideas?.[input.vote] || state[ballot] !== undefined) return stale;
      state[ballot] = input.vote;
      if (state.lowVote !== undefined && state.highVote !== undefined) {
        const winner = state.ideas[randomInt(2) ? state.lowVote : state.highVote]!;
        // Invalidate outstanding reset requests from the voting screen.
        current++;
        state = { winner };
      }
    }
    const data = { round: current, state };
    await tx.dateRoulette.upsert({ where: { conversationId }, create: { conversationId, ...data }, update: data });
  }
  const own = state[side];
  const value: View = { round: current, phase: "choose" };
  if (state.winner) {
    // Legacy shared chats may have a relationship before mutual Lock In.
    const space = chat.relationshipId && await tx.relationship.findFirst({
      where: { id: chat.relationshipId, status: "ACTIVE", OR: [
        { directLockedInAt: { not: null } },
        { discoveryConnection: { is: { state: "PROMOTED", lockedInAt: { not: null }, closedAt: null } } },
      ] },
      select: { id: true },
    });
    return { ok: true, value: { ...value, phase: "winner", winner: state.winner,
      ...(space ? { relationshipId: space.id } : {}) } };
  }
  if (state.ideas?.length) return { ok: true, value: { ...value, phase: state[ballot] === undefined ? "vote" : "voted", ideas: state.ideas } };
  if (own) return { ok: true, value: { ...value, phase: state.ideas ? "conflict" : "waiting", preferences: own } };
  return { ok: true, value };
}
