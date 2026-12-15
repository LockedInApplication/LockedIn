import assert from "node:assert/strict";
import path from "node:path";
import { fileURLToPath } from "node:url";

export async function verifyAlmost({ prisma, base, a, b, pageFor, artifacts }) {
  const first = await pageFor(a), second = await pageFor(b);
  const invite = await prisma.relationshipInvite.create({ data: {
    inviterId: a.id, inviteeId: b.id, inviteeEmail: b.id + "@example.test", expiresAt: new Date(Date.now() + 60000),
  } });
  const post = (page, owner, path, data) => page.request.post(base + path, {
    headers: { origin: base, "x-messaging-owner": owner.id }, data,
  });
  const accepted = await post(second, b, "/api/journey/invites/" + invite.token + "/accept");
  assert.equal(accepted.status(), 201);
  const { conversationId } = await accepted.json();
  const endpoint = "/api/messaging/conversations/" + conversationId;
  const button = (page, name) => page.getByRole("button", { name, exact: true }).first();
  const refresh = async page => {
    const done = page.waitForResponse(r => r.url().endsWith(endpoint + "/almost") && r.request().method() === "GET");
    await button(page, "Refresh choices").click();
    assert.equal((await done).status(), 200);
    await button(page, "Refresh choices").waitFor();
  };
  for (const page of [first, second]) {
    await page.goto(base + "/messages/" + conversationId);
    await page.getByText("The Almost Question", { exact: true }).click();
    await button(page, "I’d like that").waitFor();
  }
  await button(first, "I’d like that").click();
  await first.getByText("Chosen privately").waitFor();
  await refresh(second);
  assert.equal(await second.getByRole("button", { name: "I’d like that", exact: true }).count(), 3);
  assert.equal(await second.getByText(/Chosen privately|You both said yes/).count(), 0);
  await button(second, "I’d like that").click();
  await second.getByText("You both said yes").waitFor();
  await refresh(first);
  await first.getByText("You both said yes").waitFor();
  await first.route("**" + endpoint + "/almost", route => route.fulfill({ status: 503, json: {} }), { times: 1 });
  await button(first, "Withdraw").click();
  await first.getByText(/last confirmed choices/).waitFor();
  assert(await first.getByText("You both said yes").isVisible());
  await refresh(first);
  await button(first, "Withdraw").click();
  await button(first, "Withdraw").waitFor({ state: "detached" });
  await refresh(second);
  await second.getByText("Chosen privately").waitFor();
  assert.equal(await prisma.discoveryMessage.count({ where: { conversationId } }), 0);
  const chat = await prisma.chatConversation.findUniqueOrThrow({ where: { id: conversationId } });
  assert.equal(chat.lockInRequestId, null);
  assert.equal(chat.relationshipId, null);
  console.log("PASS private choice, mutual reveal, temporary outage, withdrawal and unchanged chat");

  const request = await post(first, a, endpoint + "/lock-in", { action: "request" });
  const { value } = await request.json();
  const confirmation = await post(second, b, endpoint + "/lock-in", { action: "confirm", requestId: value.requestId });
  assert.equal(confirmation.status(), 200);
  assert.equal(await prisma.almostChoice.count({ where: { conversationId } }), 0);
  const sharedAt = new Date(Date.now() - 7 * 86400000).toISOString();
  await first.route("**/home-notes", route => route.fulfill({ json: {
    yours: null, partner: { text: "See you at our usual spot.", updatedAt: sharedAt },
  } }));
  await first.route("**/our-week", route => route.fulfill({ json: {
    startsOn: sharedAt.slice(0, 10), endsOn: sharedAt.slice(0, 10), plans: [], topic: null,
    memories: [{ id: "photo", title: "Coffee for two", sharedAt, envelopeTitle: null }],
  } }));
  await first.route("**/thumbnail", route => route.fulfill({
    path: fileURLToPath(new URL("../../apps/web/public/together/two-coffees.webp", import.meta.url)),
    contentType: "image/webp",
  }));
  await first.goto(base + "/journey");
  const home = first.getByRole("navigation", { name: "Together sections" });
  await home.waitFor();
  await first.getByText(/See you at our usual spot/).waitFor();
  const print = first.getByRole("link", { name: /Coffee for two/ });
  await print.scrollIntoViewIfNeeded();
  await print.locator("img").waitFor();
  await first.evaluate(() => document.fonts.ready);
  for (const width of [320, 393, 768, 1280]) {
    await first.setViewportSize({ width, height: 900 });
    await first.evaluate(() => window.scrollTo({ top: 0, behavior: "instant" }));
    assert(await home.evaluate(el => {
      const pictures = [...el.querySelectorAll("img")];
      return pictures.length === 4 && pictures.every(img => img.naturalWidth > 0)
        && document.documentElement.scrollWidth <= innerWidth + 1;
    }), "Illustrated shortcuts fit at " + width);
    assert((await print.boundingBox()).width < 215, "Preview stays thumbnail sized");
    await first.screenshot({ path: path.join(artifacts, `together-home-${width}.png`) });
    await print.evaluate(el => el.scrollIntoView({ block: "center", behavior: "instant" }));
    await first.screenshot({ path: path.join(artifacts, `together-week-${width}.png`) });
  }
  await first.getByRole("link", { name: "Manage Together" }).click();
  await first.getByRole("heading", { name: "Manage Together", exact: true }).waitFor();
  console.log("PASS Together home layout, settings and bounded photo preview");
  await first.goto(base + "/journey?view=little-pal");
  const settings = button(first, "Settings");
  for (const width of [320, 393]) {
    await first.setViewportSize({ width, height: 852 });
    await settings.waitFor();
    assert(await settings.evaluate(el => {
      const rect = el.getBoundingClientRect();
      return rect.x >= 0 && rect.right <= innerWidth && rect.height >= 44 && document.documentElement.scrollWidth <= innerWidth;
    }), "Settings fits at " + width);
    await settings.click();
    await first.getByRole("region", { name: "Little Pal settings" }).waitFor();
    await settings.click();
  }
  console.log("PASS promotion cleanup and Little Pal settings at 320 and 393 px");
}
