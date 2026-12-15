import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { createPerson } from "../discovery/test/discovery.fixtures.js";

vi.mock("../../lib/email.js", () => ({ sendEmail: async () => {}, sendExistingAccountEmail: async () => {}, sendPasswordResetEmail: async () => {} }));

describe.skipIf(process.env.DISCOVERY_INTEGRATION !== "true")("Quiet Together and leaving", () => {
  let app: Awaited<ReturnType<typeof import("../../app.js").buildServer>>;
  let db: typeof import("../../lib/prisma.js").prisma;
  type Person = Awaited<ReturnType<typeof createPerson>>;
  beforeAll(async () => {
    ({ prisma: db } = await import("../../lib/prisma.js"));
    app = await (await import("../../app.js")).buildServer();
  });
  afterAll(async () => { await app?.close(); await db?.$disconnect(); });
  async function pair() {
    const a = await createPerson(), b = await createPerson();
    const room = await db.relationship.create({ data: {
      directLockedInAt: new Date(), members: { create: [{ userId: a.id }, { userId: b.id }] },
    } });
    return { a, b, path: "/api/journey/relationships/" + room.id };
  }
  const request = (person: Person, method: "GET" | "PATCH" | "POST", url: string, payload?: object, origin = "http://localhost:3001", owner = person.id) =>
    app.inject({ method, url, payload, headers: { cookie: person.cookie, origin, "x-together-owner": owner } });
  const overview = async (person: Person) => {
    const response = await request(person, "GET", "/api/journey/overview");
    expect(response.statusCode).toBe(200);
    expect(response.headers["cache-control"]).toBe("private, no-store");
    return response.json();
  };
  const choices = { hideTogetherDays: true, hideLittlePal: true, hideMemoryThrowbacks: true };

  it("keeps preferences private and rejects cross-origin, nonmember, and stale-account updates", async () => {
    const { a, b, path } = await pair();
    const outsider = await createPerson();
    expect((await request(outsider, "PATCH", path + "/quiet-view", choices)).statusCode).toBe(404);
    expect((await request(a, "PATCH", path + "/quiet-view", choices, "https://example.test")).statusCode).toBe(403);
    expect((await request(a, "PATCH", path + "/quiet-view", choices, "http://localhost:3001", b.id)).statusCode).toBe(409);
    expect((await request(a, "PATCH", path + "/quiet-view", choices)).statusCode).toBe(200);
    expect((await overview(a)).relationship.quietView).toEqual(choices);
    expect((await overview(b)).relationship.quietView).toEqual({ hideTogetherDays: false, hideLittlePal: false, hideMemoryThrowbacks: false });
  });

  it("ends once and delivers an explicit goodbye only to the receiving partner", async () => {
    const { a, b, path } = await pair();
    const outsider = await createPerson();
    expect((await request(a, "POST", path + "/leave-with-goodbye", { goodbye: " " })).statusCode).toBe(400);
    expect((await request(a, "POST", path + "/leave-with-goodbye", { goodbye: "Take care." })).statusCode).toBe(200);
    expect((await request(b, "POST", path + "/leave-with-goodbye", { goodbye: "Second note" })).statusCode).toBe(409);
    expect(await overview(a)).toMatchObject({ relationship: null, togetherEnded: { goodbye: null } });
    expect(await overview(b)).toMatchObject({ relationship: null, togetherEnded: { goodbye: "Take care." } });
    expect((await overview(outsider)).togetherEnded).toBeUndefined();
    await db.invitationBlock.create({ data: { blockerId: b.id, blockedId: a.id } });
    expect((await overview(b)).togetherEnded).toEqual({ goodbye: null });
  });

  it("does not send across a block and still permits leaving without a note", async () => {
    const { a, b, path } = await pair();
    await db.invitationBlock.create({ data: { blockerId: b.id, blockedId: a.id } });
    expect((await request(a, "POST", path + "/leave-with-goodbye", { goodbye: "Take care." })).statusCode).toBe(409);
    expect((await request(a, "POST", path + "/leave")).statusCode).toBe(200);
    expect((await overview(b)).togetherEnded).toEqual({ goodbye: null });
  });
});
