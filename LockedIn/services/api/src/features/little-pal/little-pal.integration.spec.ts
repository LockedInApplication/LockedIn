import { Writable } from "node:stream";
import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { createPerson } from "../discovery/test/discovery.fixtures.js";

vi.mock("../../lib/email.js", () => ({ sendEmail: async () => {}, sendPasswordResetEmail: async () => {} }));

describe.skipIf(process.env.DISCOVERY_INTEGRATION !== "true")("Our Little Pal in a private Together space", () => {
  let app: Awaited<ReturnType<typeof import("../../app.js").buildServer>>;
  let db: typeof import("../../lib/prisma.js").prisma;
  type Person = Awaited<ReturnType<typeof createPerson>>;
  const empty = { pet: null, startDay: null, proposal: null, adoptionVersion: 0, adoptionProposal: null };

  beforeAll(async () => {
    ({ prisma: db } = await import("../../lib/prisma.js"));
    app = await (await import("../../app.js")).buildServer({
      logStream: new Writable({ write: (_, __, done) => done() }),
    });
  });
  afterAll(async () => { await app?.close(); await db?.$disconnect(); });

  const path = (space: string) => `/api/journey/relationships/${space}/little-pal`;
  const headers = (actor: Person, extra = {}) => ({ cookie: actor.cookie, origin: "http://localhost:3001", "x-together-owner": actor.id, ...extra });
  const get = (actor: Person, space: string, extra = {}) => app.inject({ url: path(space), headers: headers(actor, extra) });
  const post = (actor: Person, space: string, payload: object, extra = {}) => app.inject({ method: "POST", url: path(space), headers: headers(actor, extra), payload });

  async function pair(locked = true) {
    const a = await createPerson(), b = await createPerson();
    const space = await db.relationship.create({ data: {
      directLockedInAt: locked ? new Date() : null,
      members: { create: [{ userId: a.id }, { userId: b.id }] },
    } });
    return { a, b, space: space.id };
  }

  it("syncs cushions only between partners and honors leave and expiration", async () => {
    const { a, b, space } = await pair();
    const outsider = await createPerson();
    const url = path(space) + "/cushions";
    const cushion = (actor: Person, action?: "place" | "leave") => app.inject({
      url, headers: headers(actor), ...(action ? { method: "POST" as const, payload: { action } } : {}),
    });
    expect((await cushion(a, "place")).statusCode).toBe(404);
    await db.littlePal.create({ data: { relationshipId: space, name: "Pookie", species: "FOX" } });
    expect((await cushion(outsider)).statusCode).toBe(404);
    expect((await cushion(a, "place")).json()).toEqual({ yours: true, partner: false });
    expect((await cushion(a, "place")).json()).toEqual({ yours: true, partner: false });
    const alerts = () => db.notification.findMany({ where: { relationshipId: space },
      select: { kind: true, recipientId: true, resolvedAt: true } });
    expect(await alerts()).toEqual([{ kind: "LITTLE_PAL_CUSHION", recipientId: b.id, resolvedAt: null }]);
    expect((await cushion(b)).json()).toEqual({ yours: false, partner: true });
    expect((await cushion(b, "place")).json()).toEqual({ yours: true, partner: true });
    expect(await alerts()).toEqual([{ kind: "LITTLE_PAL_CUSHION", recipientId: b.id, resolvedAt: expect.any(Date) }]);
    expect((await cushion(a)).json()).toEqual({ yours: true, partner: true });
    expect((await cushion(a, "leave")).json()).toEqual({ yours: false, partner: true });
    await db.$executeRaw`UPDATE "LittlePalCushion" SET "expiresAt" = CURRENT_TIMESTAMP - INTERVAL '1 second' WHERE "relationshipId" = ${space}`;
    expect((await cushion(a)).json()).toEqual({ yours: false, partner: false });
    expect((await cushion(a, "place")).json()).toEqual({ yours: true, partner: false });
    expect((await cushion(a, "leave")).json()).toEqual({ yours: false, partner: false });
    expect(await alerts()).toEqual(Array.from({ length: 2 }, () => ({
      kind: "LITTLE_PAL_CUSHION", recipientId: b.id, resolvedAt: expect.any(Date),
    })));
  });

  it("shares one Connect Four match, refuses stale moves, and awards a spendable treat once", async () => {
    const { a, b, space } = await pair();
    const play = (actor: Person, payload: object) => app.inject({
      method: "POST", url: path(space) + "/connect-four", headers: headers(actor), payload,
    });
    expect((await play(a, { action: "start", revision: 0 })).statusCode).toBe(409);
    await db.littlePal.create({ data: { relationshipId: space, name: "Maple", species: "FOX" } });
    const started = await play(a, { action: "start", revision: 0 });
    expect(started.statusCode).toBe(200);
    const activeAlerts = () => db.notification.findMany({ where: { relationshipId: space, resolvedAt: null },
      select: { kind: true, recipientId: true } });
    expect(await activeAlerts()).toEqual([{ kind: "LITTLE_PAL_GAME_STARTED", recipientId: b.id }]);
    const partnerBoard = await app.inject({ url: path(space) + "/connect-four", headers: headers(b) });
    expect(partnerBoard.json()).toMatchObject({ revision: 1, player: 2, match: { turn: 1 }, treats: 0 });
    expect((await play(b, { action: "start", revision: 1 })).statusCode).toBe(409);
    expect((await play(b, { action: "drop", revision: 1, column: 0 })).statusCode).toBe(409);
    for (const [i, column] of [0, 1, 0, 1, 0, 1, 0].entries()) {
      expect((await play(i % 2 === 0 ? a : b, { action: "drop", revision: i + 1, column })).statusCode).toBe(200);
      if (i === 0) expect(await activeAlerts()).toEqual([{ kind: "LITTLE_PAL_GAME_TURN", recipientId: b.id }]);
    }
    expect(await activeAlerts()).toEqual([{ kind: "LITTLE_PAL_GAME_WON", recipientId: a.id }]);
    expect((await play(a, { action: "drop", revision: 7, column: 0 })).statusCode).toBe(409);
    const feed = { action: "feed", revision: 8 };
    expect((await play(b, feed)).statusCode).toBe(409);
    const attempts = await Promise.all([play(a, feed), play(a, feed)]);
    expect(attempts.map(result => result.statusCode).sort()).toEqual([200, 409]);
    expect(attempts.find(result => result.statusCode === 200)?.json()).toMatchObject({ treats: 0, feedableTreats: 0, match: { result: 1 } });
    expect(await activeAlerts()).toEqual([]);
  });

  it("rejects a half-written adoption proposal at the database boundary", async () => {
    const { a, space } = await pair();
    for (const fields of [{ adoptionName: "Maple" }, { adoptionById: a.id }]) {
      await expect(db.littlePal.create({ data: { relationshipId: space, ...fields } })).rejects.toThrow(/LittlePal_adoption_fields/);
    }
  });

  it("denies anonymous, unlocked, outsider, mismatched-account and cross-origin requests", async () => {
    const { a, b, space } = await pair(false);
    const outsider = await createPerson();
    expect((await app.inject({ url: path(space) })).statusCode).toBe(401);
    expect((await get(a, space)).statusCode).toBe(404);
    expect((await post(a, space, { action: "adopt", name: "Maple" })).statusCode).toBe(404);
    await db.relationship.update({ where: { id: space }, data: { directLockedInAt: new Date() } });
    expect((await get(outsider, space)).statusCode).toBe(404);
    expect((await post(outsider, space, { action: "adopt", name: "Maple" })).statusCode).toBe(404);
    expect((await get(a, space, { "x-together-owner": b.id })).statusCode).toBe(409);
    expect((await post(a, space, { action: "adopt", name: "Maple" }, { "x-together-owner": b.id })).statusCode).toBe(409);
    expect((await post(a, space, { action: "adopt", name: "Maple" }, { origin: "https://unrelated.example" })).statusCode).toBe(403);
    const allowed = await get(b, space);
    expect(allowed.statusCode).toBe(200);
    expect(allowed.headers["cache-control"]).toBe("private, no-store");
    expect(allowed.json()).toEqual(empty);
  });

  it("requires a current proposal and a separate partner confirmation", async () => {
    const { a, b, space } = await pair();
    for (const name of [" ", "x".repeat(33), "Maple\u0000"]) {
      expect((await post(a, space, { action: "proposeAdoption", name, version: 0 })).statusCode).toBe(400);
    }
    expect((await post(a, space, { action: "adopt", name: "Maple", species: "CAT" })).statusCode).toBe(400);
    const legacy = await post(a, space, { action: "adopt", name: "Maple" });
    expect(legacy.statusCode).toBe(426);
    expect(legacy.json().code).toBe("LITTLE_PAL_UPDATE_REQUIRED");
    const proposed = await Promise.all([
      post(a, space, { action: "proposeAdoption", name: " Maple ", version: 0 }),
      post(b, space, { action: "proposeAdoption", name: "Juniper", version: 0 }),
    ]);
    expect(proposed.map(x => x.statusCode).sort()).toEqual([200, 409]);
    const [owner, reviewer] = proposed[0].statusCode === 200 ? [a, b] : [b, a];
    expect((await db.notification.findMany({ where: { relationshipId: space, kind: "LITTLE_PAL_ADOPTION" } }))
      .map(alert => alert.recipientId)).toEqual([reviewer.id]);
    expect((await get(reviewer, space)).json()).toMatchObject({ pet: null, adoptionProposal: { yours: false, version: 1 } });
    expect((await post(owner, space, { action: "confirmAdoption", version: 1 })).statusCode).toBe(409);
    expect((await post(reviewer, space, { action: "withdrawAdoption", version: 1 })).statusCode).toBe(409);
    expect((await post(reviewer, space, { action: "proposeAdoption", name: "Clover", version: 1 })).statusCode).toBe(200);
    expect((await post(owner, space, { action: "confirmAdoption", version: 1 })).statusCode).toBe(409);
    expect((await post(reviewer, space, { action: "withdrawAdoption", version: 2 })).statusCode).toBe(200);
    expect((await post(owner, space, { action: "confirmAdoption", version: 2 })).statusCode).toBe(409);
    expect((await post(reviewer, space, { action: "proposeAdoption", name: "Clover", version: 3 })).statusCode).toBe(200);
    expect((await post(owner, space, { action: "confirmAdoption", version: 4 })).json().pet).toEqual({ species: "FOX", name: "Clover" });
    expect((await get(reviewer, space)).json()).toMatchObject({ pet: { species: "FOX", name: "Clover" }, adoptionProposal: null });
  });

  it("commits a start day only when the other partner confirms the current proposal", async () => {
    const { a, b, space } = await pair();
    for (const day of ["2025-02-29", "2024-2-29", "2024-02-29T00:00:00Z", "2999-01-01"]) {
      expect((await post(a, space, { action: "proposeDay", day })).statusCode).toBe(400);
    }
    const proposed = await post(a, space, { action: "proposeDay", day: "2024-02-28" });
    expect(proposed.statusCode).toBe(200);
    expect(proposed.json()).toEqual({ ...empty, proposal: { day: "2024-02-28", version: 1, yours: true } });
    expect((await get(b, space)).json().proposal).toEqual({ day: "2024-02-28", version: 1, yours: false });
    await post(a, space, { action: "proposeDay", day: "2024-02-28" });
    const alerts = await db.notification.findMany({ where: { relationshipId: space, kind: "LITTLE_PAL_DATE" } });
    expect(alerts.map(alert => alert.recipientId)).toEqual([b.id]);
    expect((await post(a, space, { action: "confirmDay", version: 1 })).statusCode).toBe(409);
    const replaced = await post(a, space, { action: "proposeDay", day: "2024-02-29" });
    expect(replaced.json().proposal).toEqual({ day: "2024-02-29", version: 2, yours: true });
    expect((await post(b, space, { action: "confirmDay", version: 1 })).statusCode).toBe(409);
    const confirmed = await post(b, space, { action: "confirmDay", version: 2 });
    expect(confirmed.json()).toEqual({ ...empty, startDay: "2024-02-29" });
    await post(a, space, { action: "proposeDay", day: "2024-03-01" });
    expect((await get(b, space)).json()).toEqual({ ...empty, startDay: "2024-02-29", proposal: { day: "2024-03-01", version: 3, yours: false } });
    expect((await post(b, space, { action: "withdrawDay", version: 3 })).statusCode).toBe(409);
    expect((await post(a, space, { action: "withdrawDay", version: 2 })).statusCode).toBe(409);
    const withdrawn = await post(a, space, { action: "withdrawDay", version: 3 });
    expect(withdrawn.statusCode).toBe(200);
    expect(withdrawn.json()).toEqual({ ...empty, startDay: "2024-02-29" });
    expect(await db.notification.count({ where: { relationshipId: space, kind: "LITTLE_PAL_DATE", resolvedAt: null } })).toBe(0);
    expect((await post(b, space, { action: "confirmDay", version: 3 })).statusCode).toBe(409);
  });

  it("revokes both partners on block and leave, then erases the pair record on account deletion", async () => {
    const { a, b, space } = await pair();
    await db.littlePal.create({ data: { relationshipId: space, name: "Maple", species: "FOX" } });
    expect((await get(b, space)).json()).toMatchObject({ pet: { name: "Maple", species: "FOX" }, adoptionProposal: null });
    const blocked = await db.invitationBlock.create({ data: { blockerId: b.id, blockedId: a.id } });
    expect((await get(a, space)).statusCode).toBe(404);
    expect((await get(b, space)).statusCode).toBe(404);
    expect((await post(b, space, { action: "proposeDay", day: "2024-02-29" })).statusCode).toBe(404);
    await db.invitationBlock.delete({ where: { id: blocked.id } });
    const left = await app.inject({ method: "POST", url: `/api/journey/relationships/${space}/leave`, headers: headers(a) });
    expect(left.statusCode).toBe(200);
    expect((await get(b, space)).statusCode).toBe(404);
    expect((await post(a, space, { action: "adopt", name: "Another" })).statusCode).toBe(404);
    const { eraseAccountRows } = await import("../profile/account-deletion.data.js");
    await db.$transaction(tx => eraseAccountRows(tx, a.id, a.email));
    const rows = await db.$queryRaw<Array<{ records: number }>>`SELECT count(*)::int AS records FROM "LittlePal" WHERE "relationshipId" = ${space}`;
    expect(rows[0]?.records).toBe(0);
  });
});
