import type { FastifyInstance, FastifyReply, FastifyRequest } from "fastify";
import { z } from "zod";
import { env } from "../../config/env.js";
import { requireUser, sendError } from "../../lib/journey-http.js";
import { prisma } from "../../lib/prisma.js";
import { discoveryPairEligible } from "../discovery/discovery-connection.service.js";
import { connectionAllowsChat } from "../discovery/discovery-lock-in.js";
import { lockDiscoveryUsers } from "../discovery/discovery-locks.js";
import { openConversation } from "../messaging/messaging-access.service.js";
import { pairClosure } from "../messaging/messaging-conversation.service.js";
import { withLockedTogether } from "../relationships/locked-together.service.js";
import { accountAvatarUploadLimit, normalizeAccountAvatar } from "./account-avatar-image.js";

const root = "/api/profile/account-photo";
const scope = z.strictObject({ kind: z.enum(["chat", "connection", "together"]), id: z.uuid() });
const unavailable = new Error("Account photo unavailable");

export async function registerAccountAvatar(server: FastifyInstance) {
  const origins = new Set(["http://localhost:3000", "http://localhost:3001", new URL(env.APP_URL).origin]);
  server.addContentTypeParser("image/jpeg", { parseAs: "buffer", bodyLimit: accountAvatarUploadLimit }, (_request, bytes, done) => done(null, bytes));

  async function actor(request: FastifyRequest, reply: FastifyReply) {
    reply.header("Cache-Control", "private, no-store").header("X-Content-Type-Options", "nosniff");
    if (request.method !== "GET" && (!request.headers.origin || !origins.has(request.headers.origin))) {
      sendError(reply, 403, "This request must come from LockedIn.");
      return null;
    }
    const user = await requireUser(request, reply);
    if (!user) return null;
    if (request.headers["x-profile-owner"] !== user.id) {
      sendError(reply, 409, "Your account changed. Reload before trying again.");
      return null;
    }
    return user;
  }

  function sendPhoto(reply: FastifyReply, photo: { jpeg: Uint8Array } | null) {
    return photo ? reply.type("image/jpeg").send(Buffer.from(photo.jpeg)) : reply.code(204).send();
  }

  server.get(root, { exposeHeadRoute: false }, async (request, reply) => {
    const user = await actor(request, reply);
    if (!user) return;
    return sendPhoto(reply, await prisma.accountAvatar.findUnique({ where: { userId: user.id } }));
  });

  server.put(root, { bodyLimit: accountAvatarUploadLimit }, async (request, reply) => {
    const user = await actor(request, reply);
    if (!user) return;
    let jpeg: Buffer;
    try {
      if (!Buffer.isBuffer(request.body)) throw Error("Expected JPEG");
      jpeg = await normalizeAccountAvatar(request.body);
    } catch {
      return sendError(reply, 400, "Choose a still photo at least 80 pixels wide and tall.");
    }
    const bytes = new Uint8Array(jpeg);
    await prisma.accountAvatar.upsert({ where: { userId: user.id }, create: { userId: user.id, jpeg: bytes }, update: { jpeg: bytes } });
    return sendPhoto(reply, { jpeg: bytes });
  });

  server.delete(root, async (request, reply) => {
    const user = await actor(request, reply);
    if (!user) return;
    await prisma.accountAvatar.deleteMany({ where: { userId: user.id } });
    return reply.code(204).send();
  });

  server.get(`${root}/:kind/:id`, { exposeHeadRoute: false }, async (request, reply) => {
    const user = await actor(request, reply);
    if (!user) return;
    const parsed = scope.safeParse(request.params);
    if (!parsed.success) return sendError(reply, 404, "Account photo not found.");
    const { kind, id } = parsed.data;
    try {
      if (kind === "together") {
        const { value } = await withLockedTogether(id, user.id, () => unavailable, (tx, partnerId) =>
          tx.accountAvatar.findUnique({ where: { userId: partnerId } }));
        return sendPhoto(reply, value);
      }
      const photo = await prisma.$transaction(async tx => {
        if (kind === "chat") {
          const chat = await openConversation(tx, id, user.id);
          if (!chat) throw unavailable;
          const partnerId = chat.userLowId === user.id ? chat.userHighId : chat.userLowId;
          return tx.accountAvatar.findUnique({ where: { userId: partnerId } });
        }
        if (process.env.DISCOVERY_CHAT_ENABLED !== "true") throw unavailable;
        const initial = await tx.discoveryConnection.findFirst({
          where: { id, OR: [{ userLowId: user.id }, { userHighId: user.id }] },
          select: { userLowId: true, userHighId: true },
        });
        if (!initial) throw unavailable;
        await lockDiscoveryUsers(tx, [initial.userLowId, initial.userHighId]);
        await tx.$queryRaw`SELECT id FROM "DiscoveryConnection" WHERE id = ${id} FOR UPDATE`;
        const current = await tx.discoveryConnection.findUnique({ where: { id } });
        if (!current || current.userLowId !== initial.userLowId || current.userHighId !== initial.userHighId ||
            await pairClosure(tx, current.userLowId, current.userHighId) ||
            !await connectionAllowsChat(tx, current) || !await discoveryPairEligible(tx, current)) throw unavailable;
        const partnerId = current.userLowId === user.id ? current.userHighId : current.userLowId;
        return tx.accountAvatar.findUnique({ where: { userId: partnerId } });
      });
      return sendPhoto(reply, photo);
    } catch (error) {
      if (error === unavailable) return sendError(reply, 404, "Account photo not found.");
      throw error;
    }
  });
}
