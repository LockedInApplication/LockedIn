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

  const lock = "/api/messaging/conversations/" + conversationId + "/lock-in";
  const { value } = await (await post(first, a, lock, { action: "request" })).json();
  assert.equal((await post(second, b, lock, { action: "confirm", requestId: value.requestId })).status(), 200);
  await first.reload();
  await button(first, "Plan a date").click();
  await first.locator("summary").filter({ hasText: "Date Roulette" }).click();
  await button(first, "Save to Date Jar").click();
  await button(first, "Saved to Our Jar").waitFor();
  const plans = base + "/journey?view=roadmap";
  await first.goto(plans);
  await first.getByText("1 slip ready", { exact: true }).waitFor();
  await button(first, "Shake the jar").click();
  await button(first, "Save for later").click();
  await first.getByText("Saved for later (1)").waitFor();
  const jar = first.getByRole("region", { name: "The Date Jar" });
  for (const width of [320, 393, 1280]) {
    await first.setViewportSize({ width, height: 900 });
    assert(await jar.evaluate(el => el.scrollWidth <= el.clientWidth + 1));
    await jar.screenshot({ path: path.join(artifacts, "date-jar-" + width + ".png") });
  }
  await first.getByLabel("Choose a jar").selectOption("surprise");
  await button(first, "Add an idea").click();
  await first.getByLabel("Idea for Surprise Me").fill("Blueberry waffles");
  await first.getByLabel("Little details").fill("Bring maple syrup");
  await button(first, "Seal surprise").click();
  await first.getByText("Sealed for your partner.", { exact: true }).waitFor();
  await second.goto(plans);
  await second.getByLabel("Choose a jar").selectOption("surprise");
  assert.equal(await second.getByText("Blueberry waffles").count(), 0);
  await button(second, "Shake the jar").click();
  await second.getByRole("heading", { name: "Blueberry waffles" }).waitFor();
  await button(second, "Plan it").click();
  assert.equal(await second.getByLabel("Plan title").inputValue(), "Blueberry waffles");
  assert.equal(await second.getByLabel("Note (optional)").inputValue(), "Bring maple syrup");
  await button(second, "Send suggestion").click();
  await second.getByText("Waiting for their reply").first().waitFor();
  await first.reload();
  await button(first, "Accept").click();
  await button(first, "Mark done").click();
  await button(first, "Save a memory").waitFor();
  console.log("PASS Date Jar winner import, saving, private surprise, editable plan, completion and memory handoff");
}
