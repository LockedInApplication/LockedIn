# Live Den Workshop Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use checkbox syntax for tracking.

**Goal:** Let locked-in couples decorate one persistent Little Pal den on mobile web and desktop.

**Architecture:** A pure server-side catalog and rules module is the authority on prices, finishes, and positions. A relationship-locked transaction stores versioned room state and one immutable approval proposal. The web feature consumes the published catalog and composes a request hook, editor state, accessible controls, and a layered art renderer.

**Tech Stack:** TypeScript, Fastify/Zod, Prisma/PostgreSQL, React/Next.js, Sass, Canvas, Vitest.

**Spec:** [Live Den Workshop — mobile-friendly web](../specs/2026-12-09-live-den-workshop-web-design.md)

## Global Constraints

- Start from current `origin/production` in an isolated `codex/` worktree. Do not rewrite the standalone prototype branch or introduce a new application runtime.
- **100 Den Tokens** once per den, no real money or game-treat conversion. One of each of the 11 prototype furnishings. Copy exact catalog IDs, prices, placement zones, palette values and art from the approved `room-styles/` prototype.
- No native iPhone editor, 3D adventure, real-money purchases, new notifications, or new pet types in this release. Keep adoption, cushions, the existing game, notes, and the Little Pal landing intact.
- Do not merge or deploy implicitly. Release order: additive migration, API, web.

## Review Focus

- A pending purchase can be approved only by the other partner and only once, even with concurrent requests.
- An outsider, former partner, blocked user, or account that changed mid-request must not receive private decor data.
- Initial data comes from server defaults; an existing adopted fox sees 100 tokens without any backfill or read-side write.
- Partner preview never renders an unrelated draft. If another revision wins, preserve an unsubmitted draft without automatically resending it.
- Phone and keyboard users can place things without dragging; a successful drag sends at most one write. Revocation or switching spaces clears active drafts and pending responses.

### Task 1: Establish the catalog and room rules

**Files:** `LockedIn/services/api/src/features/little-pal/den-catalog.ts`, `den-workshop.rules.ts`, and `den-workshop.rules.spec.ts` in that feature directory.

- [ ] Write failing tests for `createDefaultDen()` (100 tokens, original finishes and one vase at the table) and `resolveDenPlacement(itemId, input)`. Assert 11 unique IDs, the vase resolves to the named table/sill only, the frame stays in the wall zone, and invalid item IDs, finishes, coordinates, and snap-point IDs are rejected. Assert the initial catalog's total positive price is 94 tokens.
- [ ] Run `npm test -- den-workshop.rules.spec.ts` in `LockedIn/services`; observe the missing rules implementation.
- [ ] Export `DEN_CATALOG`, `DenColors`, `DenPlacement`, `DenState`, `DenProposal`, `createDefaultDen()`, `resolveDenPlacement(itemId, input)`, and `applyDenCommand(state, command, actor, newProposalId)`. Use integer canvas coordinates, optional named spot ID, and `finishId` on placements. `DenProposal` is immutable paint `{id, proposerId, colors}` or purchase `{id, proposerId, placement, quotedCost}`. `applyDenCommand` is pure: return checked next state or a typed invalid/conflict result; write no database code here.
- [ ] Add and run rule tests for direct owned edits, free placement, `proposePaint`, `proposePurchase`, `approve`, `decline`, and `withdraw`; approval must use the stored proposal and price, preserve other installed items, reject unchanged or invalid commands, and return no second debit for an already-consumed proposal. Commit the rules slice only after green.

### Task 2: Persist a private, versioned den

**Files:** `LockedIn/services/api/prisma/schema.prisma`, new `prisma/migrations/<timestamp>_little_pal_den_workshop/migration.sql`; `LockedIn/services/api/src/features/little-pal/den-workshop.service.ts`, `little-pal.routes.ts`, and `den-workshop.integration.spec.ts`.

- [ ] Write failing HTTP tests in the existing locked-Together integration style: lazy defaults without row creation; no fox and outsider return 404; account-owner mismatch returns 409; stale write and self-approval cannot change room; two parallel approvals yield one 200 and one conflict, leaving 86 tokens after one rose vanity purchase; closing or blocking the relationship revokes access. Assert the existing `/little-pal` payload is unchanged.
- [ ] Run the focused suite with `DISCOVERY_INTEGRATION=true` against a disposable local PostgreSQL using the existing integration fixtures. Never point migration or test commands at a live database.
- [ ] Add `LittlePalDen` keyed by `relationshipId` with a cascading relation to `LittlePal`, room revision, tokens, validated JSON for colors and items, and nullable validated proposal JSON. Add a tokens check constraint and no backfill. Register GET/POST `<little-pal>/den-workshop` with private/no-store responses and existing owner guards. Mutations are strict discriminated commands with `revision`; review commands also require `proposalId`. Use `withLockedTogether`, verify the adopted fox, and update proposal, tokens and arrangement atomically. Return `{revision, colors, items, tokens, proposal, catalog}`; present only a `yours` flag for proposal authorship and use 409 `DEN_CHANGED` for stale writes.
- [ ] Generate the Prisma client, apply the migration to the disposable database, and rerun the focused integration suite and `npm test` from `LockedIn/services`. Commit the persistence slice only after green.

### Task 3: Assemble the mobile-web room editor

**Files:** `LockedIn/apps/web/src/features/journey/components/LittlePalRoom.tsx`; create `LockedIn/apps/web/src/features/den-workshop/{DenWorkshop.tsx,DenScene.tsx,den-workshop.client.ts,den-workshop-state.ts,den-workshop.module.scss}` with focused `.spec` files beside them. Store production scene, vessel, furniture and fox art under `LockedIn/apps/web/public/little-pal/den-workshop/`.

- [ ] Write failing reducer/client tests: a draft doesn't leak into review, outfit/paint controls derive supported values from the GET catalog, a 409 retains the staged choice without automatic resubmission, and stale response data from account A is ignored after switching to account B. Undo only your own last direct edit if its revision remains current.
- [ ] Implement `den-workshop.client.ts` to GET/POST Task 2's snapshot contract and honor owner identity. Use an account/relationship-keyed `DenWorkshop` with request cancellation and foreground refresh. Route errors and unsupported API versions to an isolated in-editor status; keep the existing Little Pal surface working.
- [ ] Add **Decorate the den** beside the existing adopted-fox interactions. `DenScene` renders the approved art by stable catalog item ID; no duplicated prices or placement rule tables in the DOM or canvas. Build presets, wall/bed/quilt selectors, furniture choice and editable finishes from server data. Use shared position actions for pointer and arrow/spot controls, and write once after a completed direct move. Proposal preview draws only saved state plus that proposal. Validate manifest coverage of all 11 catalog items in a test.
- [ ] Run focused web tests, then `npm test` and `npm run build` from `LockedIn/apps/web`. Test at narrow phone width with two controlled accounts: tap-place vase, propose palette, counter a stale attempt by refreshing, review and buy a vanity, reload both accounts, undo an owned move, and verify keyboard-only placement. Record untested flows rather than inferring a pass. Commit the web slice only after green.

### Task 4: Review the completed branch

- [ ] Get independent review of the authorization, atomic balance/revision changes, and the catalog → renderer boundary. Fix Critical/Important findings, simplify any duplicated editor behavior, and rerun app and service tests. The review must explicitly answer whether adding an item or palette requires modifying editor control flow.
- [ ] Verify the deployment sequence against the checked-in migration and scope. Report the branch/commit, test evidence, and migration location. No implicit push, PR, merge, or deploy.
