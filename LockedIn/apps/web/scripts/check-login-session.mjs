// Exercise the real web app and Better Auth client in fresh browser contexts.
// Only the API is stubbed. Run against a local web instance with a same-origin API.
import assert from "node:assert/strict";

const { chromium } = await import(process.env.LOCKEDIN_PLAYWRIGHT_MODULE || "playwright");
const base = new URL(process.env.LOCKEDIN_WEB_URL || "http://localhost:3001");
assert(["localhost", "127.0.0.1", "[::1]"].includes(base.hostname), "Use a local web instance");
const browser = await chromium.launch({ channel: process.env.LOCKEDIN_BROWSER_CHANNEL || "chrome" });
const time = new Date().toISOString();
const user = { id: "login-fixture", name: "Test Member", email: "login@example.test", emailVerified: true, image: null, createdAt: time, updatedAt: time };
const session = { id: "session-fixture", userId: user.id, token: "browser-fixture", expiresAt: new Date(Date.now() + 3600000).toISOString(), createdAt: time, updatedAt: time, ipAddress: null, userAgent: null };
const overview = { user, relationship: null, session: null, pendingInvites: [], checkInHistory: [], conversationPacks: [], conversationSelection: null, atlas: { words: [] } };
const cookie = "better-auth.session_token=browser-fixture";

try {
  for (const sessionAvailable of [true, false]) {
    const context = await browser.newContext();
    try {
      const page = await context.newPage();
      const errors = [];
      const navigations = [];
      page.on("pageerror", error => errors.push(error.message));
      page.on("framenavigated", frame => {
        if (frame !== page.mainFrame()) return;
        const { pathname } = new URL(frame.url());
        if (pathname !== navigations.at(-1)) navigations.push(pathname);
      });
      let attempts = 0;
      let confirmSession;
      const sessionRequested = new Promise(resolve => { confirmSession = resolve; });
      let releaseSession;
      const delaySession = new Promise(resolve => { releaseSession = resolve; });
      let overviewLoaded = false;
      await context.route("**/api/**", async route => {
        const request = route.request();
        const { pathname } = new URL(request.url());
        const json = (value, status = 200) => route.fulfill({ status, json: value });
        if (pathname === "/api/auth/sign-in/email") {
          attempts++;
          return route.fulfill({ json: { token: session.token, user, redirect: false }, headers: { "set-cookie": cookie + "; Path=/; HttpOnly; SameSite=Lax" } });
        }
        if (pathname === "/api/auth/get-session") {
          confirmSession(await request.headerValue("cookie"));
          await delaySession;
          return json(sessionAvailable && (await request.headerValue("cookie"))?.includes(cookie) ? { user, session } : null);
        }
        if (pathname === "/api/journey/overview") {
          if (!(await request.headerValue("cookie"))?.includes(cookie)) return json({ error: "Unauthorized" }, 401);
          overviewLoaded = true;
          return json(overview);
        }
        if (pathname.endsWith("/stream")) return route.fulfill({ contentType: "text/event-stream", body: ": ready\n\n" });
        return json({ items: [], unreadCount: 0, nextCursor: null });
      });
      const login = new URL("/login?returnTo=%2Fjourney", base);
      await page.goto(login.href);
      assert.deepEqual(await context.cookies(), []);
      await page.getByLabel("Email", { exact: true }).fill(user.email);
      await page.getByLabel("Password", { exact: true }).fill("Local test password only");
      await page.getByRole("button", { name: "Log In", exact: true }).click();
      assert.equal(await Promise.race([sessionRequested, new Promise(resolve => setTimeout(resolve, 15000, "timed out").unref())]), cookie, "The session check uses the cookie set by this sign-in");
      try {
        assert.equal(new URL(page.url()).pathname, "/login", "Do not enter Together while session confirmation is pending");
        assert.equal(overviewLoaded, false);
        assert.equal(await page.getByRole("button", { name: "Signing in…" }).isDisabled(), true);
      } finally {
        releaseSession();
      }
      if (sessionAvailable) {
        await page.waitForURL(new URL("/journey", base).href);
        await page.getByRole("heading", { name: /Make time for someone/ }).waitFor();
        assert.equal(overviewLoaded, true);
        assert.deepEqual(navigations, ["/login", "/journey"], "No bounce back to login");
      } else {
        await page.getByText("Could not confirm your sign-in. Please try again.").waitFor();
        assert.deepEqual(navigations, ["/login"]);
        assert.equal(await page.getByRole("button", { name: "Log In", exact: true }).isEnabled(), true);
      }
      assert.equal(attempts, 1);
      assert.deepEqual(errors, []);
    } finally {
      await context.close();
    }
  }
  console.log("PASS fresh-browser first sign-in and recoverable missing session");
} finally {
  await browser.close();
}
