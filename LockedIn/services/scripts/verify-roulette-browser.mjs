import assert from "node:assert/strict";
import path from "node:path";

export async function verifyRoulette({ prisma, base, a, b, pageFor, artifacts }) {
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

  const button = (page, name) => page.getByRole("button", { name, exact: true }).first();
  for (const page of [first, second]) {
    await page.goto(base + "/messages/" + conversationId);
    await button(page, "Plan a date").click();
    await page.locator("summary").filter({ hasText: "Date Roulette" }).click();
    for (const choice of ["Free", "Relaxed", "Outdoors", "Evening", "Romantic"]) {
      await page.getByRole("radio", { name: choice, exact: true }).check();
    }
    await page.screenshot({ path: path.join(artifacts, "roulette-form.png") });
    await button(page, "Save my picks").click();
    if (page === first) await page.getByText(/Picks saved/).waitFor();
  }
  await button(first, "Refresh round").click();
  const votes = page => page.getByRole("button", { name: /^Vote for / });
  for (const page of [first, second]) {
    await votes(page).first().waitFor();
    assert.equal(await votes(page).count(), 3);
  }
  assert.deepEqual(await votes(first).allTextContents(), await votes(second).allTextContents());
  await first.screenshot({ path: path.join(artifacts, "roulette-vote.png") });
  await votes(first).first().click();
  await first.getByText(/Vote saved/).waitFor();
  await votes(second).first().click();
  await second.getByText(/Your winning date/).waitFor();
  await first.getByText(/Your winning date/).waitFor();
  for (const width of [320, 393, 1280]) {
    await first.setViewportSize({ width, height: 850 });
    assert(await first.getByRole("dialog").evaluate(el => el.scrollWidth <= el.clientWidth + 1));
    await first.screenshot({ path: path.join(artifacts, "roulette-win-" + width + ".png") });
  }
  await button(first, "Continue to places ↓").click();
  assert.equal(await first.getByText(/Your winning date/).isVisible(), false);
  console.log("PASS Date Roulette private picks, ballot, reveal and venue handoff");
}
