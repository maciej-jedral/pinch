# Pinch — agent briefing

This file is loaded into every session and holds what every task needs. Area details sit next to the code
and load when you work there: `backend/AGENTS.md`, `frontend/AGENTS.md`, `terraform/AGENTS.md`. Keep all of
them current: update them at the end of every session that changes what they describe. They describe the
current state only; the reasons live in ADRs. Written for AI agents; per-repo READMEs hold the human-facing
docs and the ops how-to.

## What this is

Pinch is a learning/portfolio project: a Symfony API + Next.js frontend, deployed for real. Four public
MIT repos under `github.com/maciej-jedral`, linked as git submodules of this meta repo:

| Repo | Holds | Live |
|---|---|---|
| `pinch` (this) | `docker-compose.yml`, `install.sh`, `docs/domain/`, `docs/adr/`, `docs/specs/`, `.github/` (shared code review), this file | — |
| `pinch-backend` → `backend/` | Symfony 7.4 / PHP 8.4 on FrankenPHP; Dockerfile, deploy workflow | `https://api.pinchapp.fyi` |
| `pinch-frontend` → `frontend/` | Next.js 16 (App Router, TS strict, Tailwind v4) on Vercel | `https://pinchapp.fyi` |
| `pinch-terraform` → `terraform/` | AWS EC2 + Neon Postgres + Porkbun DNS, Terraform via `./tf` (Docker) | — |

Local dev: `./install.sh` once (it also migrates and loads the seed Meals), then `docker compose up -d`
(Postgres 18, backend on :8000, frontend on :3000). The app is a cookbook of Meals with nutrition per
serving, calculated in the backend, and a chef: an AI assistant (Groq) that finds Meals, answers questions
about one, estimates a new Food's nutrition and drafts a Meal from a recipe, typed or spoken. Anyone can
add a Meal; per-IP day limits only. Terms: `docs/domain/domain-model.md`; what each feature does: the
specs in `docs/specs/`. Locally the chef needs a Groq key in `backend/.env.dev.local`; without one it is
"off" and the rest works.

**End-to-end tests** (Playwright) live in `frontend/e2e/` and run on every non-draft PR in both repos
(`frontend/.github/workflows/e2e.yml`, spec 0012); locally, with the stack up: `docker compose run --rm e2e`.

**AI code review** runs on backend and frontend PRs (`docs/specs/0001-code-review-agent.md`): the prompt
is `.github/code-review/prompt.md`, each repo's own rules are its `.github/review-rules.md`.

**What an `AGENTS.md` holds**: what an agent can't find by reading the code — conventions, gotchas, where
things live, which docs to read. Request shapes, limits and UI behaviour stay in the code and the specs. A
folder gets its own `AGENTS.md` (with a `CLAUDE.md` of `@AGENTS.md` beside it) only when it is a stable
boundary, such as a bounded context or `migrations/`, with more than a few rules that apply only while
editing it; otherwise they are lines in its repo's `AGENTS.md`.

## Parallel worktrees

A workspace is a git worktree at `.claude/worktrees/<name>` with its own Docker stack on ports from its
root `.env` (ADR 0006; how-to in `README.md`, commands in `./worktree.sh`). In a workspace, `docker
compose` and the hooks act on its own stack, and `backend/`/`frontend/` are on branch `<name>`. Submodule
pointers are bumped only on `main` in the main checkout, after the PRs merge. `./worktree.sh rm --force`
is for the user only. Subagents don't get worktrees.

## Rules for agents

- **Grill, spec, confirm, build.** For anything non-trivial run the grilling interview (numbered rounds
  with recommendations), write a spec, get it accepted, then implement. Where specs go, their statuses
  and the template: `docs/specs/README.md`.
- **Respect deferrals.** When the user says something is out of scope, leave it out entirely — no
  "small additions".
- **Domain work uses `docs/domain/domain-model.md`.** When adding or changing anything in the domain
  (entities, API fields, UI labels, calculations), read it first and use its terms.
- **Architecture changes go through ADRs.** Before changing an architectural decision, read the relevant
  ADR; a new or changed decision gets a new ADR. Where it goes and how to write it: `docs/adr/README.md`.
- **Nothing runs on the host.** No php/composer/node/npm/terraform/aws binaries: `docker compose exec
  backend composer …`, `docker compose exec frontend npm …`, `terraform/tf …`.
- **Hooks** (`.claude/settings.json`): each edited `backend/` PHP file gets php-cs-fixer and each edited
  `frontend/` file Prettier; on Stop, PHPStan + deptrac (backend) and typecheck + lint (frontend) run
  where there are uncommitted changes, and errors block. All skip when the stack is down.
- **Submodule change = three steps**: commit+push inside `backend/`/`frontend/`/`terraform/` → in `pinch`:
  `git add <submodule> && git commit -m "Bump … submodule" && git push`. Skipping the second step leaves
  `install.sh` checking out stale code.
- **Merging to `main` is releasing** for backend (Actions → deploy) and frontend (Vercel). Work on a
  branch and open a PR there; PRs run checks/previews only. The user merges PRs in the browser.
- **A PR is handed over only when it is ready to merge.** After opening one, wait for the checks and the
  AI code review (`gh pr checks <n> --watch`; the review lands about a minute after opening). Fix the
  valid findings and push, then confirm the checks pass again. Reply under every inline review comment
  (`gh api -X POST repos/maciej-jedral/<repo>/pulls/<n>/comments/<id>/replies -f body=…`) with what
  was fixed, in which commit and with which test, or why it was not. Sign the reply `— Claude Code`.
  Only then tell the user it can be merged. Pushes do not re-trigger the review; only the user's
  `@claude review` comment does. The same reply rule applies to a code review you do yourself.
- **Dashboards** (Vercel, Neon, Porkbun, AWS, GitHub settings) are the user's — hand them numbered steps.
