import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import { z } from "zod";
import { requireAccountMutationIdentity } from "../../lib/account-mutation-http.js";
import { requireUser, sendError } from "../../lib/journey-http.js";
import { littlePalGame } from "./connect-four.service.js";
import { littlePalCushions } from "./cushions.service.js";
import { denCommand } from "./den-workshop.contract.js";
import { DenChanged, DenInvalid, denWorkshop } from "./den-workshop.service.js";
import { LittlePalChanged, LittlePalUnavailable, LittlePalUpdateRequired, readLittlePal, saveLittlePal } from "./little-pal.service.js";

const base = "/api/journey/relationships/:relationshipId/little-pal";
const ownerHeader = "x-together-owner";
const params = z.strictObject({ relationshipId: z.uuid() });
const calendarDay = z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(day => {
  if (day < "1900-01-01" || day > new Date().toISOString().slice(0, 10)) return false;
  const parsed = new Date(`${day}T00:00:00.000Z`);
  return !Number.isNaN(parsed.valueOf()) && parsed.toISOString().slice(0, 10) === day;
});
const petName = z.string().trim().min(1).max(32).refine(name => !/[\p{Cc}\u2028\u2029]/u.test(name));
const version = z.number().int().min(0).max(2_000_000_000);
const action = z.discriminatedUnion("action", [
  z.strictObject({ action: z.literal("adopt"), name: petName }),
  z.strictObject({ action: z.literal("proposeAdoption"), name: petName, version }),
  z.strictObject({ action: z.literal("confirmAdoption"), version: version.min(1) }),
  z.strictObject({ action: z.literal("withdrawAdoption"), version: version.min(1) }),
  z.strictObject({ action: z.literal("proposeDay"), day: calendarDay }),
  z.strictObject({ action: z.literal("confirmDay"), version: version.min(1) }),
  z.strictObject({ action: z.literal("withdrawDay"), version: version.min(1) }),
]);
const gameAction = z.discriminatedUnion("action", [
  z.strictObject({ action: z.literal("start"), revision: version }),
  z.strictObject({ action: z.literal("feed"), revision: version }),
  z.strictObject({ action: z.literal("drop"), revision: version, column: z.number().int().min(0).max(6) }),
]);

function route(write: boolean, mode: "room" | "game" | "cushions" | "den" = "room") {
  return async (request: FastifyRequest, reply: FastifyReply) => {
    reply.header("Cache-Control", "private, no-store");
    const actorId = write ? (await requireAccountMutationIdentity(request, reply, ownerHeader))?.userId
      : (await requireUser(request, reply))?.id;
    if (!actorId) return;
    if (!write && request.headers[ownerHeader] !== actorId) {
      return sendError(reply, 409, "Your account changed. Reload Together before opening Our Little Pal.");
    }
    const space = params.safeParse(request.params);
    if (!space.success) return sendError(reply, 404, new LittlePalUnavailable().message);
    try {
      if (mode === "den") {
        if (!write) return await denWorkshop(space.data.relationshipId, actorId);
        const input = denCommand.safeParse(request.body);
        if (!input.success) return sendError(reply, 400, "Check your room changes and try again.");
        return await denWorkshop(space.data.relationshipId, actorId, input.data);
      }
      if (mode === "cushions") {
        if (!write) return await littlePalCushions(space.data.relationshipId, actorId);
        const input = z.strictObject({ action: z.enum(["place", "leave"]) }).safeParse(request.body);
        if (!input.success) return sendError(reply, 400, "Choose a cushion action and try again.");
        return await littlePalCushions(space.data.relationshipId, actorId, input.data.action);
      }
      if (mode === "game") {
        if (!write) return await littlePalGame(space.data.relationshipId, actorId);
        const input = gameAction.safeParse(request.body);
        if (!input.success) return sendError(reply, 400, "Check the game action and try again.");
        return await littlePalGame(space.data.relationshipId, actorId, input.data);
      }
      if (!write) return await readLittlePal(space.data.relationshipId, actorId);
      const input = action.safeParse(request.body);
      if (!input.success) return sendError(reply, 400, "Check the name or calendar date and try again.");
      return await saveLittlePal(space.data.relationshipId, actorId, input.data);
    } catch (error) {
      if (error instanceof DenChanged) return reply.code(409).send({ error: "The den or proposal changed. Review the latest room.", code: "DEN_CHANGED" });
      if (error instanceof DenInvalid) return sendError(reply, 400, "Check your room changes and try again.");
      if (error instanceof LittlePalUnavailable) return sendError(reply, 404, error.message);
      if (error instanceof LittlePalChanged) return reply.code(409).send({ error: error.message, code: "LITTLE_PAL_CHANGED" });
      if (error instanceof LittlePalUpdateRequired) return reply.code(426).send({ error: error.message, code: "LITTLE_PAL_UPDATE_REQUIRED" });
      throw error;
    }
  };
}

export async function registerLittlePalRoutes(server: FastifyInstance) {
  server.get(base, route(false));
  server.post(base, { bodyLimit: 1024 }, route(true));
  server.get(base + "/connect-four", route(false, "game"));
  server.post(base + "/connect-four", { bodyLimit: 1024 }, route(true, "game"));
  server.get(base + "/cushions", route(false, "cushions"));
  server.post(base + "/cushions", { bodyLimit: 1024 }, route(true, "cushions"));
  server.get(base + "/den-workshop", route(false, "den"));
  server.post(base + "/den-workshop", { bodyLimit: 1024 }, route(true, "den"));
}
