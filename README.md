# LockedIn

LockedIn gives two people a private place to build a relationship together. They can meet through Discover or connect through a private invitation, talk in Inbox, and choose to **Lock In**. Both people have to agree before Together opens.

## What you can do in Together

- **Make plans and keep memories.** Suggest something to do, agree on a plan, and save photos or captions from the moments you want to remember.
- **Make a room for Little Pal.** On web, decorate a shared den for your fox. Try room colors or furniture before sending a proposal for your partner to review.
- **Find a way to talk.** Use Room to Talk, Check-ins, or the Atlas of Us to explore what support, space, and quality time mean to each of you.
- **Take space or leave.** On web, Quiet Together lets you hide selected reminders from your own view without notifying your partner. Hiding memory throwbacks doesn’t remove the Memories gallery. Leaving Together is a separate choice that ends access to the shared space and linked chat for both people. A goodbye is optional.

## Repository layout

- [`LockedIn/apps/web`](LockedIn/apps/web): Next.js, React, TypeScript, and Sass.
- [`LockedIn/services/api`](LockedIn/services/api): Fastify and Better Auth, backed by PostgreSQL and Prisma. The npm scripts and lockfile live one level up, in `LockedIn/services`.
- [`LockedIn/apps/ios`](LockedIn/apps/ios): SwiftUI development app. See the [iPhone README](LockedIn/apps/ios/README.md) for Xcode setup and sample spaces.
- [`LockedIn/docs`](LockedIn/docs): product behavior, rollout guides, and verification notes.

## Run locally

Use Node.js 22.12 or later, npm, and Docker with Compose (or an existing local PostgreSQL database). Run the following from the repository root. If `api/.env` already exists, keep it and compare it with the example instead of overwriting it.

```sh
cd LockedIn/services
npm ci
cp -n api/.env.example api/.env
```

In `api/.env`, set a fresh `BETTER_AUTH_SECRET` and confirm `DATABASE_URL` points to your **local** database. To test sign-up and verification email, supply valid Resend settings. Keep credentials out of Git. Discover and some messaging flows are gated; see the [Discovery pilot runbook](LockedIn/docs/discovery-pilot-runbook.md) and [shared messaging rollout](LockedIn/docs/shared-messaging-rollout.md) before enabling them.

From `LockedIn/services`, start PostgreSQL and the API:

```sh
docker compose --env-file api/.env -f api/docker-compose.yml up -d --wait postgres
npm run prisma -- migrate deploy
npm run prisma:generate
npm run dev
```

The API health endpoint is [localhost:8000/healthcheck](http://localhost:8000/healthcheck). If you already run PostgreSQL locally, skip the Compose command.

In a second terminal, from the repository root:

```sh
cd LockedIn/apps/web
npm ci
npm run dev -- --port 3001
```

Open [localhost:3001](http://localhost:3001). The web app proxies `/api` to `http://127.0.0.1:8000` by default.

## Verify and release

- **Web:** From `LockedIn/apps/web`, run `npm test`, `npm run lint`, and `npm run build`.
- **API:** From `LockedIn/services`, run `npm test`. Some integration suites are opt-in; use a disposable database for those suites, never production.
- **Shared flows:** Use two test accounts for changes to Lock In, partner approvals, or leaving Together. Check what both accounts can see before and after the action.
- **Render:** For releases with migration dependencies, check and apply pending migrations against the verified target database, deploy the API, then deploy web from the same commit. Wait for each service to go live before moving on. Web-only changes without API or schema dependencies don’t require a database migration.
