# 0012. End-to-end test of adding a Meal

- **Status:** Accepted
- **Date:** 2026-12-21
- **Implemented in:** —

## Problem

The backend and the frontend live in two repos and are released separately: merging to `main` deploys
each one on its own. Each repo's checks test its own side only, so nothing catches a frontend PR that
no longer matches the backend's API on `main`, or a backend PR that breaks the frontend. Adding a Meal
is the flow that uses the most of that API (Foods, Measures, saving, the calculated nutrition), so one
test of it, run on every PR, covers the riskiest seam.

## Goals

- One Playwright test that adds a Meal through the real UI against a real backend and database.
- It runs on every non-draft PR in pinch-backend and pinch-frontend, and is a required check on `main`
  in both, so a PR that breaks the flow cannot be merged and released.
- It never reaches production, Groq or the Vercel previews.
- It runs locally against the developer's stack, with nothing installed on the host.

## Non-goals

- The chef: drafting a Meal, estimating a new Food, voice. The test uses seed Foods only.
- More tests, other flows, other browsers than Chromium (WebKit comes with the first test that needs it).
- Visual or screenshot comparison.
- A separate `pinch-e2e` repo, or tests in the meta repo.
- A merge queue (GitHub offers it only to organization-owned repos; Pinch's are personal).
- Running e2e on push to `main` or as a deploy gate.

## Requirements

**The test**

- **R1.** The test opens `/meals/new`, fills in a name unique to the run, a number of servings and two
  Ingredients from the seed Foods (one in a Measure, one in grams), saves, and checks that the browser
  lands on the new Meal's page showing that name and a kcal-per-serving value greater than 0, and that
  the Meal list includes it.
- **R2.** The test finds elements only by role and accessible name or label (no CSS classes, no
  `data-testid` unless a control has no accessible name).
- **R3.** The test makes no request that reaches the chef (`/api/chef…`, or `POST /api/foods`, the new-Food
  estimate); if one is made, the test fails.

**In CI**

- **R4.** The e2e job runs on a PR in either repo when it is opened as non-draft, marked ready for
  review, or pushed to while not a draft. A newer push cancels the older run on the same PR.
- **R5.** The job tests the PR's code against the other repo's `main`: a backend PR with frontend `main`,
  a frontend PR with backend `main`.
- **R6.** The job starts its own stack: Postgres, the backend from its `prod` Docker target, migrated
  and loaded with `data/meals.json`, and the frontend from `next build` + `next start`, with the API URL
  pointing at that backend. No Groq key, no production secrets.
- **R7.** On failure, the job uploads the Playwright report with its trace as an artifact.
- **R8.** The check (named e.g. `E2E / Add a Meal`) is in the `main` ruleset of both repos as a required
  status check, after about 10 green runs as a non-required check.

**Locally**

- **R9.** One command from the meta repo runs the test against the running local stack, through Docker
  (Playwright's image), with nothing installed on the host.

## Design

**Where things live (pinch-frontend)**

- `e2e/add-a-meal.spec.ts`: the test (R1–R3). Name like `E2E meal <timestamp>`; Foods e.g. *Apple* (Measure
  *apple*) and *Beef mince* (grams). A `page.route` on `**/api/chef**` and on `POST **/api/foods`
  that fails the test enforces R3.
- `playwright.config.ts`: Chromium only, `baseURL` from `E2E_BASE_URL` (default
  `http://localhost:3000`), trace `retain-on-failure`, one retry in CI, none locally.
- `package.json`: `@playwright/test` as a dev dependency, script `e2e`. Vitest's config excludes `e2e/`,
  and ESLint/TS include it.
- `.github/workflows/e2e.yml`: a **reusable workflow** (`on: workflow_call`) with inputs `backend-ref`
  and `frontend-ref`. Steps: check out both repos at those refs; Postgres as a service container; build
  the backend's `prod` image and run it with test-only env (`APP_ENV=prod`, a throwaway `APP_SECRET`,
  `DATABASE_URL` to the service, `CORS_ALLOW_ORIGIN` for `http://localhost:3000`, `SERVER_NAME` for plain
  HTTP on one port, `GROQ_API_KEY` empty); run `doctrine:migrations:migrate` and
  `app:import-meals data/meals.json` in it; `npm ci`, `next build` with `NEXT_PUBLIC_API_URL` at that
  backend, `next start`; install Chromium with the Playwright version from the lockfile; run
  `npm run e2e`; upload `playwright-report/` on failure (R7).
- `.github/workflows/e2e-pr.yml`: on `pull_request` (`opened`, `synchronize`, `reopened`,
  `ready_for_review`), job `if: !github.event.pull_request.draft`, `concurrency` per PR with
  `cancel-in-progress`, calls `./.github/workflows/e2e.yml` with the PR's sha and backend `main` (R4, R5).

**pinch-backend**

- `.github/workflows/e2e.yml`: same triggers, draft rule and concurrency; calls
  `maciej-jedral/pinch-frontend/.github/workflows/e2e.yml@main` with the PR's sha and frontend `main`.
  Both repos are public, so the call needs no token.

**Meta repo**

- `docker-compose.yml`: a service `e2e` under `profiles: [e2e]`, Playwright's image at the version in
  `frontend/package-lock.json`, `./frontend` mounted, `network_mode: host`, running `npm run e2e`. Command:
  `docker compose run --rm e2e` (R9). The browser then reaches `localhost:3000` and `localhost:8000` as
  on the host. To verify early (T1): host networking on this laptop's Docker Desktop; if it doesn't
  work, `E2E_BASE_URL=http://frontend:3000` on the compose network plus a second API URL is the fallback.
- `AGENTS.md`: one line on where e2e lives and how to run it. `frontend/AGENTS.md`: the selector rule (R2)
  and that the test must keep to seed Foods.

**Settings (the user's, numbered steps at the end of the build)**: add the check to the `main` ruleset in
both repos (R8). Note: a check skipped by the draft rule counts as passed, which is fine because a draft
cannot be merged, and marking it ready starts a real run.

## Decisions

- **Tests live in the frontend repo** — a UI change and its test change in the same PR. A separate repo
  (or the meta repo) cannot change atomically with the UI, so a renamed label would leave one side red
  whichever merged first. Backend PRs run the frontend's `main` copy through the reusable workflow.
- **Playwright over Cypress** — TypeScript first, faster and steadier in CI, real WebKit when Safari
  matters (the chef's voice). Cypress's WebKit is experimental.
- **Own stack in CI, never a preview** — Vercel previews call the production API, so a test there would
  write Meals into production and spend that IP's daily limit.
- **Production builds in CI** (`prod` image, `next build`) — `next dev` compiles on first hit, which is slow
  and flaky; the `prod` image is what gets deployed.
- **Run on every non-draft push, cancel older runs** — no merge queue on personal repos; Actions minutes
  are free for public repos, so the only cost is the wait (estimated 4–6 min). Rejected: label- or
  comment-triggered runs (a required check stays pending until someone remembers), path filters (a
  required check that never starts blocks the merge), post-merge runs (broken code is already on
  `main`, and Vercel deploys regardless).
- **Required only after ~10 green runs** — a flaky first version should not block releases.
- **No ADR** — no architectural decision changes; a test job is added next to the existing checks.

## Verification

- R1–R3: the test passes in CI and locally; temporarily renaming a form label in a throwaway branch makes
  it fail with a readable report (R7).
- R4: a draft PR shows the job skipped; marking it ready starts it; two quick pushes leave one finished
  run.
- R5, R6: the job log shows the refs checked out, the migrations and the import, and no Groq or
  production values.
- R8: after merge, a PR with a red e2e cannot be merged in either repo.
- R9: `docker compose run --rm e2e` passes with the local stack up.

## Tasks

- [x] T1. Check host networking from a container on this laptop (`docker run --network host` reaching
      `localhost:3000`); pick the R9 approach. Works (Docker Desktop 29.7): `network_mode: host`.
- [x] T2. Playwright set-up: dev dependency, config, `e2e` script, Vitest/ESLint/TS includes
      (`frontend: package.json, playwright.config.ts, vitest.config.ts, eslint.config.mjs, tsconfig.json`).
- [x] T3. The test (`frontend: e2e/add-a-meal.spec.ts`); passes locally against the dev stack.
- [x] T4. `e2e` compose service (`pinch: docker-compose.yml`).
- [x] T5. Reusable workflow and the frontend PR caller (`frontend: .github/workflows/e2e.yml,
      e2e-pr.yml`); frontend PR green, R4 checked on it.
- [ ] T6. Backend caller (`backend: .github/workflows/e2e.yml`), after T5 is on frontend `main`; backend PR
      green.
- [ ] T7. Docs: `AGENTS.md`, `frontend/AGENTS.md`, `frontend/README.md` (how to run e2e).
- [ ] T8. After ~10 green runs: numbered steps for the user to add the check to both `main` rulesets;
      verify R8; bump submodules; spec → Implemented.
