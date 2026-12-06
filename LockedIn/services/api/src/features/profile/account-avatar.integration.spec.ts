import sharp from "sharp";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createPerson } from "../discovery/test/discovery.fixtures.js";

describe.skipIf(process.env.DISCOVERY_INTEGRATION !== "true")("private account avatar routes", () => {
  let app: Awaited<ReturnType<typeof import("../../app.js").buildServer>>;
  const originalMessaging = process.env.SHARED_MESSAGING_ENABLED;
  beforeAll(async () => {
    process.env.SHARED_MESSAGING_ENABLED = "true";
    app = await (await import("../../app.js")).buildServer();
  });
  afterAll(async () => {
    await app?.close();
    await (await import("../../lib/prisma.js")).prisma.$disconnect();
    if (originalMessaging === undefined) delete process.env.SHARED_MESSAGING_ENABLED;
    else process.env.SHARED_MESSAGING_ENABLED = originalMessaging;
  });

  it("binds the owner and exposes media only in active scopes without changing Discovery", async () => {
    const a = await createPerson();
    const b = await createPerson();
    const outsider = await createPerson();
    const { prisma } = await import("../../lib/prisma.js");
    const root = "/api/profile/account-photo";
    const jpeg = await sharp({ create: { width: 300, height: 300, channels: 3, background: "purple" } }).jpeg().toBuffer();
    const request = (person: typeof a, method: "GET" | "PUT" | "DELETE", url = root, owner = person.id) =>
      app.inject({ method, url, headers: {
        cookie: person.cookie, origin: "http://localhost:3001", "x-profile-owner": owner,
        ...(method === "PUT" ? { "content-type": "image/jpeg" } : {}),
      }, ...(method === "PUT" ? { payload: jpeg } : {}) });

    expect((await app.inject(root)).statusCode).toBe(401);
    expect((await request(b, "GET")).statusCode).toBe(204);
    expect((await request(outsider, "PUT", root, b.id)).statusCode).toBe(409);
    expect((await request(b, "PUT")).statusCode).toBe(200);
    const own = await request(b, "GET");
    expect(own.headers["cache-control"]).toBe("private, no-store");
    expect(own.headers["content-type"]).toBe("image/jpeg");
    expect(await sharp(own.rawPayload).metadata()).toMatchObject({ width: 256, height: 256 });
    expect(await prisma.discoveryProfile.findUnique({ where: { ownerId: b.id } })).toBeNull();

    const space = await prisma.relationship.create({ data: {
      directLockedInAt: new Date(), members: { create: [{ userId: a.id }, { userId: b.id }] },
    } });
    const [userLowId, userHighId] = [a.id, b.id].sort() as [string, string];
    const chat = await prisma.chatConversation.create({ data: {
      userLowId, userHighId, origin: "LEGACY_RELATIONSHIP", accessMode: "RELATIONSHIP", relationshipId: space.id,
    } });
    for (const url of [`${root}/chat/${chat.id}`, `${root}/together/${space.id}`]) {
      expect((await request(a, "GET", url)).rawPayload).toEqual(own.rawPayload);
      expect((await request(outsider, "GET", url)).statusCode).toBe(404);
    }
    expect((await request(b, "DELETE")).statusCode).toBe(204);
    expect((await request(a, "GET", `${root}/chat/${chat.id}`)).statusCode).toBe(204);
    expect((await request(b, "PUT")).statusCode).toBe(200);
    await prisma.invitationBlock.create({ data: { blockerId: b.id, blockedId: a.id } });
    expect((await request(a, "GET", `${root}/chat/${chat.id}`)).statusCode).toBe(404);
    expect((await request(a, "GET", `${root}/together/${space.id}`)).statusCode).toBe(404);
  });
});
