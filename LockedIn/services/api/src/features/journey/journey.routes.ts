import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { requireAccountMutationIdentity } from "../../lib/account-mutation-http.js";
import { prisma } from "../../lib/prisma.js";
import { requireUser, sendError } from "../../lib/journey-http.js";
import { isRelationshipMember } from "../relationships/relationship-access.service.js";
import { registerAtlasRoutes } from "../atlas/atlas.routes.js";
import { registerAtlasPauseRoutes } from "../atlas/atlas-pause.routes.js";
import { registerConversationRoutes } from "../conversations/conversation.routes.js";
import { registerCheckInRoutes } from "../check-ins/check-in.routes.js";
import { registerRoadmapRoutes } from "../roadmap/roadmap.routes.js";
import { registerInvitationRoutes } from "../invitations/invitation.routes.js";
import { buildJourneyOverview } from "./overview.service.js";
import { leaveMessagingRelationship } from "../messaging/messaging-lifecycle.service.js";
import { registerNotificationRoutes } from "../notifications/notification.routes.js";
import { registerMemoryRoutes } from "../memories/memory.routes.js";
import { registerRoomTalkRoutes } from "../room-to-talk/room-to-talk.routes.js";
import { registerTogetherNoteRoutes } from "../together-notes/together-note.routes.js";
import { registerLittlePalRoutes } from "../little-pal/little-pal.routes.js";
import { registerOurWeekRoutes } from "./our-week.routes.js";

export async function journeyRoutes(server: FastifyInstance) {
  await registerNotificationRoutes(server);
  await registerAtlasRoutes(server);
  await registerAtlasPauseRoutes(server);
  await registerConversationRoutes(server);
  await registerCheckInRoutes(server);
  await registerRoadmapRoutes(server);
  await registerInvitationRoutes(server);
  await server.register(registerMemoryRoutes);
  await registerRoomTalkRoutes(server);
  await registerTogetherNoteRoutes(server);
  await registerLittlePalRoutes(server);
  await registerOurWeekRoutes(server);

  server.get("/api/journey/overview", async (request, reply) => {
    const user = await requireUser(request, reply);
    if (!user) return;
    reply.header("Cache-Control", "private, no-store");

    return buildJourneyOverview(user.id, user);
  });

  server.patch<{ Params: { relationshipId: string } }>("/api/journey/relationships/:relationshipId/quiet-view", { bodyLimit: 1024 }, async (request, reply) => {
    const actor = await requireAccountMutationIdentity(request, reply, "x-together-owner");
    if (!actor) return;
    const choices = z.strictObject({
      hideTogetherDays: z.boolean(), hideLittlePal: z.boolean(), hideMemoryThrowbacks: z.boolean(),
    }).safeParse(request.body);
    if (!choices.success) return sendError(reply, 400, "Check your view settings and try again.");
    const updated = await prisma.relationshipMember.updateMany({
      where: { relationshipId: request.params.relationshipId, userId: actor.userId, relationship: { status: "ACTIVE" } },
      data: choices.data,
    });
    if (!updated.count) return sendError(reply, 404, "Relationship space not found.");
    return choices.data;
  });

  server.post<{ Params: { relationshipId: string } }>("/api/journey/relationships/:relationshipId/leave-with-goodbye", { bodyLimit: 4096 }, async (request, reply) => {
    const actor = await requireAccountMutationIdentity(request, reply, "x-together-owner");
    if (!actor) return;
    const note = z.strictObject({ goodbye: z.string().trim().min(1).max(500).refine(text => !text.includes("\u0000")) }).safeParse(request.body);
    if (!note.success) return sendError(reply, 400, "Use a goodbye of 1 to 500 characters, or leave without a message.");
    if (!await leaveMessagingRelationship(request.params.relationshipId, actor.userId, note.data.goodbye))
      return sendError(reply, 409, "This goodbye can’t be sent. You can still leave without a message if the space is open.");
    return { left: true };
  });

  server.post<{ Params: { relationshipId: string } }>(
    "/api/journey/relationships/:relationshipId/leave",
    async (request, reply) => {
      // Keep the legacy clients' endpoint working; the web form also binds its action to the loaded account.
      const userId = request.headers["x-together-owner"]
        ? (await requireAccountMutationIdentity(request, reply, "x-together-owner"))?.userId
        : (await requireUser(request, reply))?.id;
      if (!userId) return;

      if (!(await isRelationshipMember(request.params.relationshipId, userId))) {
        return sendError(reply, 404, "Relationship space not found.");
      }

      if (!await leaveMessagingRelationship(request.params.relationshipId,userId)) return sendError(reply,404,"Relationship space not found.");

      return { left: true };
    },
  );
}
