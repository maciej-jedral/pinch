# 0002. Frontend checks in CI and Claude Code hooks

- **Status:** Implemented
- **Date:** 2026-12-16
- **Implemented in:** maciej-jedral/pinch-frontend#6 and meta-repo commits (hooks); rulesets in
  both repos' settings; verified on pinch-frontend#7

## Problem

The frontend has lint, typecheck, format and test scripts, but nothing runs them: no CI workflow (Vercel's
`next build` is the only check) and no Claude Code hooks. The backend has both. And in neither repo does a
failing check stop a merge: `main` is unprotected.

## Goals

- Frontend PRs and pushes to `main` run lint, typecheck, format check and tests.
- A red check blocks merging, in both the frontend and the backend.
- Claude Code formats frontend files as it edits them and fixes type and lint errors before it finishes.
- CI, Vercel and local dev run the same Node major.

## Non-goals

- `next build` in CI: Vercel builds every PR.
- Running tests in the Claude Code hook: CI runs them.
- Changes to the backend's workflow or hooks.
- Required review or approvals on PRs.

## Requirements

- **R1.** Every push to a frontend PR, and every push to `main`, runs one job, **Checks**: `npm ci`,
  `lint`, `typecheck`, `format:check`, `test`. Any failure fails the job.
- **R2.** On `main` in `pinch-frontend` and `pinch-backend`, a PR cannot be merged until its check is green:
  **Checks** in the frontend, **Lint, analyse, test** in the backend.
- **R3.** CI, Vercel and the dev container use Node 24.
- **R4.** After Claude edits or writes a frontend file Prettier handles, that file is formatted. Nothing
  happens for other files, or when the stack is down.
- **R5.** When Claude finishes a turn with uncommitted changes to frontend source files, typecheck and lint
  run; errors go back to Claude to fix, once. With no such changes, or with the stack down, nothing runs.

## Design

**CI** — `pinch-frontend: .github/workflows/checks.yml`:
- `on: pull_request` and `push: branches: [main]`; workflow `CI`, job **Checks** on `ubuntu-24.04`,
  `permissions: contents: read`, `timeout-minutes: 10`.
- Steps: `actions/checkout@v6`; `actions/setup-node@v6` with `node-version-file: package.json` and
  `cache: npm`; `npm ci`; then `npm run lint`, `npm run typecheck`, `npm run format:check`, `npm test`.

**Node** — `package.json` gets `"engines": { "node": "24.x" }`, which both `setup-node` and Vercel read;
the Dockerfile is already `node:24`. `package-lock.json` is refreshed inside the container.

**Merge gate** — the user adds one branch ruleset per repo (GitHub → Settings → Rules → Rulesets): target the
default branch, rule *Require status checks to pass* with the check named above, no bypass list. A side
effect: direct pushes to `main` are refused too, which matches the PR-only workflow.

**Hooks** — meta repo, next to the backend's:
- `.claude/hooks/frontend-format.sh` (PostToolUse, `Edit|Write`): when the path is under `frontend/` with
  extension `ts`, `tsx`, `js`, `mjs`, `css`, `json` or `md`, and the `frontend` service runs:
  `npx prettier --write --log-level silent <file>` in the container. Silent, never blocks.
- `.claude/hooks/frontend-check.sh` (Stop): skip when `stop_hook_active`, when
  `git -C frontend status --porcelain` shows no `ts`/`tsx`/`js`/`mjs` changes, or when the stack is down;
  otherwise `npm run -s typecheck` and `npm run -s lint` in the container; on failure, print the output to
  stderr and exit 2.
- Both registered in `.claude/settings.json`.

## Decisions

- **No build in CI** — Vercel's preview build already covers it; a second build only costs time.
- **Required checks in both repos** — a check that never blocks is easy to ignore; the backend is included
  because it has the same gap. Set by rulesets, not code, so it lives in the user's GitHub settings.
- **Prettier only after edits, not `eslint --fix`** — formatting is safe to apply silently; lint fixes can
  change code and should be seen.
- **Node pinned via `engines`** — one place read by both CI and Vercel.

## Verification

- R1: this spec's frontend PR shows a green **Checks**; a throwaway commit with a type error turns it red.
- R2: with the rulesets on, that red PR shows Merge blocked; green again after reverting the commit. The
  backend's next PR shows its check as required.
- R3: the CI log shows Node 24; the Vercel build log shows Node 24.
- R4: an edit with bad formatting to a frontend file is reformatted; an edit to a backend or docs file
  outside `frontend/` is untouched.
- R5: a planted type error makes the Stop hook report it; with a clean tree, finishing a turn runs nothing.

## Tasks

- [x] T1. Frontend branch: `engines` in `package.json`, refresh the lock file, `.github/workflows/checks.yml`;
      confirm all four checks pass locally first (`pinch-frontend`)
- [x] T2. Open the PR; confirm **Checks** is green and the planted-failure check (R1)
- [x] T3. Hooks: `.claude/hooks/frontend-format.sh`, `.claude/hooks/frontend-check.sh`,
      `.claude/settings.json` (`pinch`); verify R4, R5
- [x] T4. Update `AGENTS.md` in meta (hooks rule) and frontend (CI, Node pin)
- [x] T5. User: merge the frontend PR; add the rulesets in both repos (steps from Claude); verify R2, R3
- [x] T6. Bump the frontend submodule; set this spec to `Implemented`
