import { Writable } from "node:stream";
import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { createPerson } from "../discovery/test/discovery.fixtures.js";

vi.mock("../../lib/email.js", () => ({ sendEmail: async () => {}, sendPasswordResetEmail: async () => {} }));

describe.skipIf(process.env.DISCOVERY_INTEGRATION !== "true")("live den workshop", () => {
  let app: Awaited<ReturnType<typeof import("../../app.js").buildServer>>;
  let db: typeof import("../../lib/prisma.js").prisma;
  type Person = Awaited<ReturnType<typeof createPerson>>;
  const base = (id: string) => `/api/journey/relationships/${id}/little-pal`;
  const vanity = { itemId: "vanity", x: 416, y: 404, finishId: "pink" };
  beforeAll(async () => {
    ({ prisma: db } = await import("../../lib/prisma.js"));
    app = await (await import("../../app.js")).buildServer({ logStream: new Writable({ write: (_, __, done) => done() }) });
  });
  afterAll(async () => { await app?.close(); await db?.$disconnect(); });
  async function pair(adopted = true) {
    const a = await createPerson(), b = await createPerson();
    const space = await db.relationship.create({ data: { directLockedInAt: new Date(),
      members: { create: [{ userId: a.id }, { userId: b.id }] } } });
    if (adopted) await db.littlePal.create({ data: { relationshipId: space.id, species: "FOX", name: "Pookie" } });
    return { a, b, space: space.id };
  }
  function request(actor: Person, space: string, payload?: object, owner = actor.id, den = true) {
    return app.inject({ url: base(space) + (den ? "/den-workshop" : ""),
      headers: { cookie: actor.cookie, origin: "http://localhost:3001", "x-together-owner": owner },
      ...(payload ? { method: "POST", payload } : {}) });
  }

  it("uses read-only defaults and leaves the existing Little Pal response unchanged", async () => {
    const { a, space } = await pair();
    const result = await request(a, space);
    expect(result.statusCode).toBe(200);
    expect(result.headers["cache-control"]).toBe("private, no-store");
    expect(result.json()).toMatchObject({ tokens: 100, revision: 0, items: [{ itemId: "vase", spot: "table" }], proposal: null });
    expect(await db.$queryRaw`SELECT "relationshipId" FROM "LittlePalDen" WHERE "relationshipId" = ${space}`).toEqual([]);
    expect((await request(a, space, undefined, a.id, false)).json()).toEqual({
      pet: { species: "FOX", name: "Pookie" }, startDay: null, adoptionVersion: 0, adoptionProposal: null, proposal: null,
    });
  });

  it("denies unadopted, mismatched, outsider, and closed access", async () => {
    const { a, b, space } = await pair();
    const outsider = await createPerson();
    const unadopted = await pair(false);
    expect((await request(unadopted.a, unadopted.space)).statusCode).toBe(404);
    expect((await request(outsider, space)).statusCode).toBe(404);
    expect((await request(outsider, space, { action: "proposePurchase", revision: 0, placement: vanity })).statusCode).toBe(404);
    expect((await request(a, space, undefined, b.id)).statusCode).toBe(409);
    expect((await request(a, space, { action: "proposePurchase", revision: 0, placement: vanity }, b.id)).statusCode).toBe(409);
    const block = await db.invitationBlock.create({ data: { blockerId: b.id, blockedId: a.id } });
    expect((await request(a, space)).statusCode).toBe(404);
    expect((await request(b, space, { action: "proposePurchase", revision: 0, placement: vanity })).statusCode).toBe(404);
    await db.invitationBlock.delete({ where: { id: block.id } });
    await db.relationship.update({ where: { id: space }, data: { status: "ENDED" } });
    expect((await request(b, space)).statusCode).toBe(404);
  });

  it("commits one approval across concurrent requests and never exposes a proposer ID", async () => {
    const { a, b, space } = await pair();
    const proposed = await request(a, space, { action: "proposePurchase", revision: 0, placement: vanity });
    expect(proposed.statusCode).toBe(200);
    const quote = proposed.json().proposal;
    expect(quote).toEqual({ id: expect.any(String), kind: "purchase", placement: vanity, quotedCost: 14, yours: true });
    expect((await request(b, space)).json().proposal.yours).toBe(false);
    const approve = { action: "approve", proposalId: quote.id, revision: 1 };
    expect((await request(a, space, approve)).statusCode).toBe(409);
    expect((await request(b, space, { ...approve, revision: 0 })).statusCode).toBe(409);
    const attempts = await Promise.all([request(b, space, approve), request(b, space, approve)]);
    expect(attempts.map(r => r.statusCode).sort()).toEqual([200, 409]);
    expect((await request(a, space)).json()).toMatchObject({ tokens: 86, revision: 2, proposal: null,
      items: [{ itemId: "vase" }, vanity] });
  });
});
