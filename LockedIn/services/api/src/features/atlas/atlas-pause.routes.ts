import type { FastifyInstance, FastifyReply } from "fastify";
import { z } from "zod";
import { requireAccountMutationIdentity } from "../../lib/account-mutation-http.js";
import { requireUser, sendError } from "../../lib/journey-http.js";
import { readAtlasPause, writeAtlasPause, AtlasPauseUnavailable } from "./atlas-pause.service.js";
import { AtlasPauseConflict, AtlasPauseInvalidTime } from "./atlas-pause.state.js";
import { syncAtlasPauseNotices } from "./atlas-pause-notifications.js";

const path = "/api/journey/relationships/:relationshipId/atlas/pause";
const params = z.strictObject({ relationshipId: z.uuid() });
const revision = z.number().int().min(0).max(2_000_000_000);
const input = z.union([
  z.strictObject({ action: z.literal("propose"), revision, checkInAt: z.string().max(30), note: z.string().trim().max(300).optional() }),
  z.strictObject({ action: z.enum(["accept", "decline", "withdraw", "ready", "unready", "cancel"]), revision }),
]);

function respond(error: unknown, reply: FastifyReply) {
  if (error instanceof AtlasPauseUnavailable) return sendError(reply, 404, error.message);
  if (error instanceof AtlasPauseInvalidTime) return sendError(reply, 400, error.message);
  if (error instanceof AtlasPauseConflict) return reply.code(409).send({ error: error.message, code: "ATLAS_PAUSE_CHANGED" });
  throw error;
}

export async function registerAtlasPauseRoutes(server: FastifyInstance) {
  server.get(path, async (request, reply) => {
    reply.header("Cache-Control", "private, no-store");
    const user = await requireUser(request, reply);
    if (!user) return;
    if (request.headers["x-together-owner"] !== user.id) return sendError(reply, 409, "Your account changed. Reload Together.");
    const space = params.safeParse(request.params);
    if (!space.success) return sendError(reply, 404, "This Together space is not available.");
    try { return await readAtlasPause(space.data.relationshipId, user.id); }
    catch (error) { return respond(error, reply); }
  });
  server.post(path, { bodyLimit: 4096 }, async (request, reply) => {
    const identity = await requireAccountMutationIdentity(request, reply, "x-together-owner");
    if (!identity) return;
    const space = params.safeParse(request.params);
    if (!space.success) return sendError(reply, 404, "This Together space is not available.");
    const command = input.safeParse(request.body);
    if (!command.success) return sendError(reply, 400, "Check your pause request and try again.");
    try { return await writeAtlasPause(space.data.relationshipId, identity.userId, command.data, syncAtlasPauseNotices); }
    catch (error) { return respond(error, reply); }
  });
}
