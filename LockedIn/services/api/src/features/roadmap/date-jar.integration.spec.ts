import { randomUUID } from "node:crypto";
import { afterAll, beforeAll, describe, expect, it, vi } from "vitest";
import { createPerson } from "../discovery/test/discovery.fixtures.js";

vi.mock("../../lib/email.js", () => ({ sendEmail: async () => {}, sendPasswordResetEmail: async () => {} }));

describe.skipIf(process.env.DISCOVERY_INTEGRATION !== "true")("Date Jar", () => {
  let app: Awaited<ReturnType<typeof import("../../app.js").buildServer>>;
  let db: typeof import("../../lib/prisma.js").prisma;
  beforeAll(async () => {
    ({ prisma: db } = await import("../../lib/prisma.js"));
    app = await (await import("../../app.js")).buildServer();
  });
  afterAll(async () => { await app?.close(); await db?.$disconnect(); });
  const get = (cookie: string, url: string) => app.inject({ url, headers: { cookie } });
  const post = (cookie: string, url: string, payload: object, owner?: string) => app.inject({ method: "POST", url, payload,
    headers: { cookie, origin: "http://localhost:3001", "x-roadmap-owner": owner ?? decodeURIComponent(cookie).split("token-")[1]?.split(".")[0] ?? "" } });

  it("protects sealed slips until a partner draws, serializes adds and clears ended jars", async () => {
    const a = await createPerson(), b = await createPerson(), outsider = await createPerson();
    const space = await db.relationship.create({ data: { members: { create: [{ userId: a.id }, { userId: b.id }] } } });
    const url = "/api/journey/relationships/" + space.id + "/date-jar";
    const where = { relationshipId: space.id };
    const slip = { action: "add", jar: "surprise", id: randomUUID(), title: "Secret picnic", note: "The blue blanket" };
    expect((await get(a.cookie, url)).statusCode).toBe(404);
    await db.relationship.update({ where: { id: space.id }, data: { directLockedInAt: new Date() } });
    expect((await post(outsider.cookie, url, slip)).statusCode).toBe(404);
    expect((await post(a.cookie, url, slip, b.id)).statusCode).toBe(409);
    expect((await post(a.cookie, url, { ...slip, title: " " })).statusCode).toBe(400);
    const add = () => post(a.cookie, url, slip);
    await Promise.all([add(), add()]);
    const hidden = await get(b.cookie, url);
    expect(hidden.headers["cache-control"]).toBe("private, no-store");
    expect(hidden.json().ready).toBe(1);
    for (const value of [slip.title, slip.note, slip.id, a.id]) expect(hidden.body).not.toContain(value);
    const draw = { action: "draw", jar: "surprise" };
    expect((await post(a.cookie, url, draw)).statusCode).toBe(409);
    const save = { action: "save", id: slip.id, saved: true };
    expect((await post(b.cookie, url, save)).statusCode).toBe(404);
    expect((await post(b.cookie, url, draw)).json()).toMatchObject({ last: slip.id, ready: 0 });
    expect((await post(b.cookie, url, draw)).statusCode).toBe(409);
    await post(b.cookie, url, save);
    expect((await get(a.cookie, url)).json().items).toContainEqual(expect.objectContaining({ id: slip.id, saved: true, sealed: false }));
    const remove = { action: "remove", id: slip.id };
    expect((await post(b.cookie, url, remove)).statusCode).toBe(404);
    expect((await post(a.cookie, url, remove)).json().last).toBeNull();
    const ids = [randomUUID(), randomUUID()];
    await Promise.all([a, b].map((person, i) => post(person.cookie, url, { ...slip, jar: "ours", id: ids[i] })));
    const shake = () => post(a.cookie, url, { action: "draw", jar: "ours" });
    expect([(await shake()).json().last, (await shake()).json().last].sort()).toEqual(ids.sort());
    await db.relationship.update({ where: { id: space.id }, data: { status: "ENDED" } });
    expect(await db.dateJar.count({ where })).toBe(0);
    expect((await get(b.cookie, url)).statusCode).toBe(404);
  });
});
