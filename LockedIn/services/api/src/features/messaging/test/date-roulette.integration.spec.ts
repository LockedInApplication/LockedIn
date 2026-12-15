import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { createPerson } from "../../discovery/test/discovery.fixtures.js";

vi.mock("../../journey-notifications/journey-email.service.js", () => ({ sendJourneyEmailSafely: async () => {} }));

describe.skipIf(process.env.DISCOVERY_INTEGRATION !== "true")("Date Roulette", () => {
  let app: Awaited<ReturnType<typeof import("../../../app.js").buildServer>>;
  beforeAll(async () => {
    vi.stubEnv("SHARED_MESSAGING_ENABLED", "true");
    vi.stubEnv("DATE_PLANS_ENABLED", "true");
    app = await (await import("../../../app.js")).buildServer();
  });
  afterAll(async () => {
    await app?.close();
    await (await import("../../../lib/prisma.js")).prisma.$disconnect();
    vi.unstubAllEnvs();
  });

  it("keeps picks private, resolves votes once, rejects stale writes and clears on closure", async () => {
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
    const url = base + "/date-plans/roulette";
    const read = (actor: typeof a) => app.inject({ method: "GET", url, headers: headers(actor) });
    const post = (actor: typeof a, payload: object, owner = actor.id) =>
      app.inject({ method: "POST", url, headers: { ...headers(actor), "x-messaging-owner": owner }, payload });
    const preferences = { budget: "Free", energy: "Relaxed", setting: "Outdoors", time: "Evening", mood: "Romantic" };
    const choose = { action: "choose", round: 0, preferences };
    vi.stubEnv("DATE_PLANS_ENABLED", "false");
    expect((await read(a)).statusCode).toBe(404);
    vi.stubEnv("DATE_PLANS_ENABLED", "true");
    expect((await post(stranger, choose)).statusCode).toBe(404);
    expect((await post(a, choose, b.id)).statusCode).toBe(409);
    expect((await post(a, { ...choose, preferences: {} })).statusCode).toBe(400);
    const initial = await read(b);
    expect(initial.headers["cache-control"]).toBe("private, no-store");
    expect((await post(a, choose)).json().value.phase).toBe("waiting");
    expect((await read(b)).body).toBe(initial.body);
    const conflict = await post(b, { ...choose, preferences: { ...preferences, setting: "Indoors" } });
    expect(conflict.json().value.phase).toBe("conflict");
    const compatible = await post(b, { ...choose, preferences: { ...preferences, budget: "$60", mood: "Playful", setting: "Either" } });
    const { ideas } = compatible.json().value;
    expect(ideas).toHaveLength(3);
    expect(new Set(ideas.map((i: { title: string }) => i.title)).size).toBe(3);
    for (const idea of ideas) {
      expect(idea).toMatchObject({ setting: "Outdoors", time: "Evening" });
      expect(idea.description).not.toContain("$");
    }
    expect((await read(a)).json().value).toEqual({ phase: "vote", round: 0, ideas });
    const vote = { action: "vote", round: 0, vote: 0 };
    expect((await post(a, vote)).json().value.phase).toBe("voted");
    expect((await read(b)).body).toBe(compatible.body);
    expect((await post(a, vote)).statusCode).toBe(409);
    const result = (await post(b, { ...vote, vote: 1 })).json().value;
    expect([ideas[0], ideas[1]]).toContainEqual(result.winner);
    expect((await read(a)).json().value).toEqual({ phase: "winner", round: 1, winner: result.winner });
    const where = { conversationId: id };
    expect((await prisma.dateRoulette.findUniqueOrThrow({ where })).state).toEqual({ winner: result.winner });
    expect((await post(a, { action: "reset", round: 0 })).statusCode).toBe(409);
    expect((await post(a, { action: "reset", round: 1 })).json().value.round).toBe(2);
    expect((await post(b, vote)).statusCode).toBe(409);
    await Promise.all([a, b].map(actor => post(actor, { ...choose, round: 2 })));
    const next = (await read(b)).json().value;
    await Promise.all([a, b].map(actor => post(actor, { ...vote, round: 2 })));
    expect((await read(a)).json().value.winner).toEqual(next.ideas[0]);
    expect(await prisma.discoveryMessage.count({ where })).toBe(0);
    await app.inject({ method: "POST", url: base + "/block", headers: headers(b) });
    expect((await read(a)).statusCode).toBe(404);
    expect(await prisma.dateRoulette.count({ where })).toBe(0);
  });
});
