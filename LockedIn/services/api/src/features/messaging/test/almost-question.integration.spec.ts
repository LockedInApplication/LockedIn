import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { createPerson } from "../../discovery/test/discovery.fixtures.js";

vi.mock("../../journey-notifications/journey-email.service.js", () => ({ sendJourneyEmailSafely: async () => {} }));

describe.skipIf(process.env.DISCOVERY_INTEGRATION !== "true")("Almost Question", () => {
  let app: Awaited<ReturnType<typeof import("../../../app.js").buildServer>>;
  beforeAll(async () => {
    vi.stubEnv("SHARED_MESSAGING_ENABLED", "true");
    vi.stubEnv("ALMOST_QUESTION_ENABLED", "true");
    app = await (await import("../../../app.js")).buildServer();
  });
  afterAll(async () => {
    await app?.close();
    await (await import("../../../lib/prisma.js")).prisma.$disconnect();
    vi.unstubAllEnvs();
  });

  it("reveals only mutual choices and respects withdrawal, account changes and closure", async () => {
    const a = await createPerson(), b = await createPerson(), stranger = await createPerson();
    const { prisma } = await import("../../../lib/prisma.js");
    const invite = await prisma.relationshipInvite.create({ data: {
      inviterId: a.id, inviteeId: b.id, inviteeEmail: b.email, expiresAt: new Date(Date.now() + 60000),
    } });
    const headers = (actor: typeof a) => ({
      cookie: actor.cookie, origin: "http://localhost:3001", "x-messaging-owner": actor.id,
    });
    const accepted = await app.inject({ method: "POST", url: "/api/journey/invites/" + invite.token + "/accept", headers: headers(b) });
    expect(accepted.statusCode).toBe(201);
    const id = accepted.json().conversationId;
    const base = "/api/messaging/conversations/" + id;
    const url = base + "/almost";
    const read = (actor: typeof a) => app.inject({ method: "GET", url, headers: headers(actor) });
    const choose = (actor: typeof a, selected: boolean, topic = "call", owner = actor.id) =>
      app.inject({ method: "PUT", url, headers: { ...headers(actor), "x-messaging-owner": owner }, payload: { selected, topic } });
    vi.stubEnv("ALMOST_QUESTION_ENABLED", "false");
    expect((await read(a)).statusCode).toBe(404);
    vi.stubEnv("ALMOST_QUESTION_ENABLED", "true");
    expect((await app.inject({ method: "GET", url: base, headers: headers(a) })).json().value.almostEnabled).toBe(true);
    const chatState = () => prisma.chatConversation.findUniqueOrThrow({
      where: { id }, select: { relationshipId: true, lockInRequestedBy: true, lockInRequestId: true, accessMode: true },
    });
    const before = await chatState();
    const initial = await read(b);
    expect(initial.statusCode).toBe(200);
    expect(initial.headers["cache-control"]).toBe("private, no-store");
    expect((await choose(stranger, true)).statusCode).toBe(404);
    expect((await choose(a, true, "call", b.id)).statusCode).toBe(409);
    expect((await choose(a, true, "unknown")).statusCode).toBe(400);
    expect((await choose(a, true)).json().value[0]).toMatchObject({ selected: true, mutual: false });
    expect((await read(b)).body).toEqual(initial.body);
    await choose(a, false);
    expect((await choose(b, true)).json().value[0].mutual).toBe(false);
    await Promise.all([choose(a, true), choose(a, true)]);
    for (const actor of [a, b]) expect((await read(actor)).json().value[0].mutual).toBe(true);
    await choose(b, false);
    expect((await read(a)).json().value[0].mutual).toBe(false);
    expect(await prisma.discoveryMessage.count({ where: { conversationId: id } })).toBe(0);
    expect(await chatState()).toEqual(before);
    expect(await prisma.almostChoice.count({ where: { conversationId: id } })).toBe(1);
    const block = await app.inject({ method: "POST", url: base + "/block", headers: headers(b) });
    expect(block.statusCode).toBe(200);
    expect((await prisma.chatConversation.findUniqueOrThrow({ where: { id } })).closedAt).not.toBeNull();
    expect((await read(a)).statusCode).toBe(404);
    expect((await choose(b, true)).statusCode).toBe(404);
    expect(await prisma.almostChoice.count({ where: { conversationId: id } })).toBe(0);
  });
});
