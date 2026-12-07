import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createPerson } from "../discovery/test/discovery.fixtures.js";

describe.skipIf(process.env.DISCOVERY_INTEGRATION !== "true")("Atlas shared pause", () => {
  let app: Awaited<ReturnType<typeof import("../../app.js").buildServer>>;
  let db: typeof import("../../lib/prisma.js").prisma;
  beforeAll(async () => {
    ({ prisma: db } = await import("../../lib/prisma.js"));
    app = await (await import("../../app.js")).buildServer();
  });
  afterAll(async () => { await app?.close(); await db?.$disconnect(); });

  async function pair() {
    const a = await createPerson(), b = await createPerson();
    const { id } = await db.relationship.create({ data: {
      directLockedInAt: new Date(), members: { create: [{ userId: a.id }, { userId: b.id }] },
    } });
    const url = "/api/journey/relationships/" + id + "/atlas/pause";
    const call = (person: typeof a, payload?: object, owner = person.id) => app.inject({
      url, method: payload ? "POST" : "GET",
      headers: { cookie: person.cookie, origin: "http://localhost:3001", "x-together-owner": owner },
      ...(payload ? { payload } : {}),
    });
    const enable = () => db.meaningChapter.create({ data: {
      relationshipId: id, createdById: a.id, wordKey: "space", status: "SHARED", sharedDefinition: "Time to take a breath",
    } });
    return { a, b, id, call, enable };
  }

  it("requires the current account and a shared Space agreement", async () => {
    const { a, b, id, call, enable } = await pair();
    const request = { action: "propose", revision: 0, checkInAt: new Date(Date.now() + 900_000).toISOString() };
    expect((await call(a, request, b.id)).statusCode).toBe(409);
    expect((await call(await createPerson())).statusCode).toBe(404);
    expect((await call(a)).json()).toMatchObject({ eligible: false, pause: null });
    expect((await call(a, request)).statusCode).toBe(409);
    await enable();
    await db.meaningChapter.create({ data: { relationshipId: id, createdById: b.id, wordKey: "space" } });
    expect((await call(a)).json()).toMatchObject({ eligible: true, pause: null });
    expect((await call(a, request)).statusCode).toBe(200);
    await db.relationship.update({ where: { id }, data: { status: "ENDED" } });
    expect((await call(b)).statusCode).toBe(404);
  });

  it("negotiates and reconnects without accepting stale updates", async () => {
    const { a, b, call, enable } = await pair();
    await enable();
    const at = (offset: number) => new Date(Date.now() + offset).toISOString();
    for (const checkInAt of ["invalid", "2035-01-01T12:00:00+04:00", at(-1000)]) {
      expect((await call(a, { action: "propose", revision: 0, checkInAt })).statusCode).toBe(400);
    }
    const checkInAt = at(900_000);
    expect((await call(a, { action: "propose", revision: 0, checkInAt, note: "I want to finish this later." })).json())
      .toMatchObject({ revision: 1, pause: { status: "proposed", proposalIsYours: true } });
    expect((await call(a, { action: "accept", revision: 1 })).statusCode).toBe(409);
    const later = at(1_800_000);
    expect((await call(b, { action: "propose", revision: 1, checkInAt: later })).json())
      .toMatchObject({ revision: 2, pause: { proposedCheckInAt: later, proposalIsYours: true } });
    expect((await call(a, { action: "accept", revision: 2 })).json())
      .toMatchObject({ revision: 3, pause: { status: "paused", agreedCheckInAt: later } });
    await call(a, { action: "ready", revision: 3 });
    expect((await call(a, { action: "unready", revision: 4 })).json()).toMatchObject({ revision: 5, pause: { youReady: false } });
    await call(a, { action: "ready", revision: 5 });
    const ready = await call(b, { action: "ready", revision: 6 });
    expect(ready.json()).toMatchObject({ revision: 7, pause: { status: "completed", youReady: true, partnerReady: true } });
    expect((await call(a, { action: "propose", revision: 6, checkInAt })).statusCode).toBe(409);
    expect((await call(a, { action: "propose", revision: 7, checkInAt })).json()).toMatchObject({ revision: 8, pause: { status: "proposed", partnerReady: false } });
  });

  it("delivers only actionable pause notices through the web bell", async () => {
    const { a, b, id, call, enable } = await pair();
    await enable();
    const inbox = async (person: typeof a) => {
      const result = await app.inject({ url: "/api/journey/notifications", headers: { cookie: person.cookie } });
      expect(result.statusCode).toBe(200);
      const rows = result.json().items as Array<{ kind: string; message: string; resolvedAt: string | null }>;
      return rows.filter(row => row.kind.startsWith("ATLAS_PAUSE_") && !row.resolvedAt);
    };
    const propose = (revision: number) => ({ action: "propose", revision,
      checkInAt: new Date(Date.now() + 900_000).toISOString(), note: "This stays off the bell." });
    await call(a, propose(0));
    expect(await inbox(a)).toEqual([]);
    expect(await inbox(b)).toEqual([expect.objectContaining({ kind: "ATLAS_PAUSE_PROPOSED" })]);
    expect(JSON.stringify(await inbox(b))).not.toContain("This stays off the bell");
    await call(b, { action: "accept", revision: 1 });
    expect(await inbox(b)).toEqual([]);
    await db.atlasSharedPause.update({ where: { relationshipId: id }, data: { agreedCheckInAt: new Date(Date.now() - 1000) } });
    await db.user.update({ where: { id: a.id }, data: { inAppActivity: false } });
    expect(await inbox(a)).toEqual([]);
    const expected = [expect.objectContaining({ kind: "ATLAS_PAUSE_CHECK_IN" })];
    expect(await Promise.all([inbox(b), inbox(b)])).toEqual([expected, expected]);
    await call(a, propose(2));
    expect(await inbox(b)).toEqual([expect.objectContaining({ kind: "ATLAS_PAUSE_PROPOSED" })]);
    await call(b, { action: "decline", revision: 3 });
    expect(await inbox(b)).toEqual([]);
    await call(a, propose(4));
    await call(b, { action: "accept", revision: 5 });
    await db.atlasSharedPause.update({ where: { relationshipId: id }, data: { agreedCheckInAt: new Date(Date.now() - 1000) } });
    expect(await inbox(b)).toEqual(expected);
    await call(b, { action: "ready", revision: 6 });
    expect(await inbox(b)).toEqual([]);
    await call(a, { action: "ready", revision: 7 });
    expect(await inbox(b)).toEqual([]);
  });

  it("retires a pending invitation after either partner blocks", async () => {
    const { a, b, call, enable } = await pair();
    await enable();
    await call(a, { action: "propose", revision: 0, checkInAt: new Date(Date.now() + 900_000).toISOString() });
    const bell = async () => (await app.inject({ url: "/api/journey/notifications",
      headers: { cookie: b.cookie } })).json().items;
    expect(await bell()).toContainEqual(expect.objectContaining({ kind: "ATLAS_PAUSE_PROPOSED", resolvedAt: null }));
    await db.invitationBlock.create({ data: { blockerId: b.id, blockedId: a.id } });
    expect((await call(b)).statusCode).toBe(404);
    expect(await bell()).not.toContainEqual(expect.objectContaining({ kind: "ATLAS_PAUSE_PROPOSED", resolvedAt: null }));
  });
});
