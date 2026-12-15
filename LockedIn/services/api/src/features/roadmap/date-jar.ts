import { randomInt } from "node:crypto";
import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { requireAccountMutationIdentity } from "../../lib/account-mutation-http.js";
import { requireUser, sendError } from "../../lib/journey-http.js";
import { withLockedTogether } from "../relationships/locked-together.service.js";

const jar = z.enum(["ours", "adventures", "budget", "home", "distance", "surprise", "someday"]);
const text = z.string().trim().min(3).max(120);
const note = z.string().trim().max(600);
const idea = z.object({
  id: z.string(), jar, title: text, note, author: z.string().nullable(),
  saved: z.boolean(), sealed: z.boolean(),
});
const storage = z.object({ items: z.array(idea), last: z.string().nullable() });
const input = z.discriminatedUnion("action", [
  z.strictObject({ action: z.literal("add"), jar, id: z.uuid(), title: text, note }),
  z.strictObject({ action: z.literal("draw"), jar }),
  z.strictObject({ action: z.literal("save"), id: z.string().max(64), saved: z.boolean() }),
  z.strictObject({ action: z.literal("remove"), id: z.string().max(64) }),
]);
type Item = z.infer<typeof idea>;
function starter(jar: Item["jar"], id: string, title: string, note: string): Item {
  return { jar, id, title, note, saved: false, sealed: false, author: null };
}
const starters = [
  starter("adventures", "postcards", "Postcards from our own town", "Walk a familiar street like tourists. Photograph a detail the other person has never noticed."),
  starter("adventures", "sunset", "Chase the last light", "Pick up a favorite snack and find a public spot to watch the sunset."),
  starter("adventures", "colors", "A rainbow in seven stops", "Pick a walking route and find one thing in each color of the rainbow."),
  starter("budget", "market", "The $10 market swap", "Take $10 each to a market and pick out a tiny surprise for each other."),
  starter("budget", "picnic", "A pantry picnic", "Bring what you have, a blanket and a playlist. Pick a shady spot together."),
  starter("budget", "books", "A story for you", "Visit a library. Each find a book that reminds you of the other person and read the first page aloud."),
  starter("home", "breakfast", "Breakfast after dark", "Make pancakes for dinner and put on the songs you loved growing up."),
  starter("home", "gallery", "Kitchen table gallery", "Draw each other without lifting your pen. Frame the funniest sketch on the fridge."),
  starter("home", "festival", "A tiny film festival", "Each pick a short film. Make popcorn, dim the lights and invent an award for each one."),
  starter("distance", "window", "Two windows, one sky", "Call from your windows. Trade three things you see and one thing you wish you could share."),
  starter("distance", "recipe", "Same recipe, different kitchens", "Choose a simple meal and cook it together on a call. Compare your first bites."),
  starter("distance", "radio", "Our late-night radio show", "Take turns introducing songs with a story about why you chose each one."),
  starter("someday", "rails", "A slow train somewhere new", "Choose a destination together and make a wish list for a weekend without a car."),
  starter("someday", "stars", "Sleep under the stars", "Find a night sky you want to see together and plan a future stargazing trip."),
  starter("someday", "roots", "A tour of where we grew up", "Each choose three childhood places and a favorite meal to share one day."),
];

class JarError extends Error {
  constructor(readonly status: 404 | 409, message: string) { super(message); }
}
const missing = () => new JarError(404, "This date jar isn’t available.");

async function openJar(relationshipId: string, ownerId: string, change?: z.infer<typeof input>) {
  const { value } = await withLockedTogether(relationshipId, ownerId, missing, async tx => {
    const row = await tx.dateJar.findUnique({ where: { relationshipId } });
    const state = storage.parse(row?.state ?? { items: starters, last: null });
    const canDraw = (item: Item) => item.jar !== "surprise" || (item.sealed && item.author !== ownerId);
    if (change) {
      if (change.action === "add") {
        const previous = state.items.find(item => item.id === change.id);
        if (previous) {
          if (previous.author !== ownerId || previous.title !== change.title || previous.note !== change.note || previous.jar !== change.jar)
            throw new JarError(409, "This slip changed. Refresh and try again.");
        } else {
          if (state.items.filter(item => item.author === ownerId).length >= 100)
            throw new JarError(409, "Remove one of your ideas before adding another.");
          state.items.push({ id: change.id, title: change.title, note: change.note, jar: change.jar,
            author: ownerId, saved: false, sealed: change.jar === "surprise" });
        }
      } else if (change.action === "draw") {
        const pool = state.items.filter(item => item.jar === change.jar && canDraw(item));
        if (!pool.length) throw new JarError(409, "No slips to draw here yet. Try another jar.");
        const options = pool.length > 1 ? pool.filter(item => item.id !== state.last) : pool;
        const pick = options[randomInt(options.length)]!;
        pick.sealed = false;
        state.last = pick.id;
      } else {
        const item = state.items.find(item => item.id === change.id);
        if (!item) throw missing();
        if (change.action === "remove") {
          if (item.author !== ownerId) throw missing();
          state.items = state.items.filter(other => other !== item);
          if (state.last === item.id) state.last = null;
        } else {
          if (item.sealed) throw missing();
          item.saved = change.saved;
        }
      }
      await tx.dateJar.upsert({ where: { relationshipId }, create: { relationshipId, state }, update: { state } });
    }
    return {
      ownerId, last: state.last,
      ready: state.items.filter(item => item.sealed && item.author !== ownerId).length,
      items: state.items.filter(item => !item.sealed || item.author === ownerId)
        .map(({ author, ...item }) => ({ ...item, yours: author === ownerId })),
    };
  });
  return value;
}

export function registerDateJar(server: FastifyInstance) {
  server.route<{ Params: { relationshipId: string } }>({
    method: ["GET", "POST"], url: "/api/journey/relationships/:relationshipId/date-jar", bodyLimit: 4096,
    async handler(request, reply) {
      reply.header("Cache-Control", "private, no-store");
      const write = request.method === "POST";
      const owner = write ? (await requireAccountMutationIdentity(request, reply, "x-roadmap-owner"))?.userId
        : (await requireUser(request, reply))?.id;
      if (!owner) return;
      const change = write ? input.safeParse(request.body) : undefined;
      if (change && !change.success) return sendError(reply, 400, "Check your date idea and try again.");
      try {
        return await openJar(request.params.relationshipId, owner, change?.data);
      } catch (error) {
        if (error instanceof JarError) return sendError(reply, error.status, error.message);
        throw error;
      }
    },
  });
}
