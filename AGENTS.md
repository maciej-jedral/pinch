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

Local dev: `./install.sh` once, then `docker compose up -d` (Postgres 18, backend on :8000, frontend on
:3000). The app is a cookbook with a chef: the homepage lists Meals from `GET /api/meals`,
`/meals/{id}` shows one from `GET /api/meals/{id}` with its nutrition per serving, calculated in the backend
domain. The search field also asks the chef (spec 0005): typed or spoken requests go from the browser to
`POST /api/chef` (backend context Assistant, Groq for speech and the chat model), which answers with the
Meals that match. On a Meal's page the chef answers spoken questions about that Meal (spec 0006): the
answer shows and the browser reads it aloud; the Conversation stays in the browser. Anyone can add a
Meal at `/meals/new` (spec 0007): Ingredients come from the Food catalog (`GET /api/foods`), a missing
Food is added by name (`POST /api/foods`) with its nutrition estimated by the chef on the server, and the
Meal is saved with `POST /api/meals`; per-IP day limits only. Above the form the chef fills or changes it from a pasted, typed or spoken recipe (spec 0008, `POST /api/chef/meal-draft`; Ingredients are matched to Foods by name in the backend); the form stays in the browser until saved. Each Food has Food Categories (plant, dairy, egg, honey, fish, meat; set by the seed data or by the chef), and each Meal's Diet (vegan, vegetarian or none) is worked out from them in the backend: a sprout or a leaf in the list and on the Meal's page, and the chef searches and answers by it (spec 0009). Locally the chef needs a Groq key in `backend/.env.dev.local`; without one it is "off"
and the rest works. `install.sh` migrates the database and loads the Meals with `bin/console app:import-meals
data/meals.json`, which only fills an empty database. `GET /api/hello` (a `SELECT 1`) and `GET /api/health` (DB-free) remain.

**AI code review** on backend and frontend PRs: Claude reviews when a PR is opened non-draft or marked
ready, and again when the owner comments `@claude review`; pushes trigger nothing. Each repo's
`.github/workflows/code-review.yml` (triggers) calls `.github/workflows/code-review.yml` here (the job);
the prompt is `.github/code-review/prompt.md`, repo-specific rules are each repo's `.github/review-rules.md`.
Auth: `CLAUDE_CODE_OAUTH_TOKEN` secret (subscription token) in both repos. Spec:
`docs/specs/0001-code-review-agent.md`.

## Parallel worktrees

Several sessions can work at once, each in its own workspace ([ADR 0006](docs/adr/0006-one-stack-per-worktree.md),
spec 0011): a git worktree of `pinch` at `.claude/worktrees/<name>` on branch `worktree-<name>` (never
pushed), with `backend/` and `frontend/` on branch `<name>` from their `origin/main` (`terraform/` stays at
the pinned commit), and its own Docker stack `pinch-<name>` on ports `8000+N`/`3000+N` from a gitignored root
`.env`. Its database starts clean (migrations and the Meals). The main checkout has no `.env` and keeps
8000/3000.

- Create: `./worktree.sh new <name>` in the main checkout, or `claude --worktree <name>` (the
  `WorktreeCreate` hook runs the same script; an existing workspace is opened again). Takes a few minutes.
- `./worktree.sh list` shows the workspaces, ports, submodule branches and stacks.
- Remove: `./worktree.sh rm <name>`, or choose remove when leaving a `claude --worktree` session
  (`WorktreeRemove` hook). It refuses, naming what would be lost, while the worktree or a submodule has
  uncommitted or untracked files or unpushed commits; otherwise it deletes the stack, its database volume,
  the worktree and `worktree-<name>`. `rm --force` is for the user only. `git worktree move` does not work with submodules; workspaces are
  only created and removed through `./worktree.sh`.
- In a workspace, `docker compose` and the Claude Code hooks act on that workspace's stack.
- Submodule pointer bumps in `pinch` happen only on `main`, after the PRs merge.
- Subagents work in the folder of the session that started them, without `isolation: worktree`.
- Composer and npm downloads are cached in the shared volumes `pinch-composer-cache` and
  `pinch-npm-cache`; `vendor/` and `node_modules/` stay per checkout.

## Rules for agents

- **Grill, then confirm, then build.** For anything non-trivial run the grilling interview (numbered
  rounds with recommendations), get an explicit go-ahead, then implement.
- **Respect deferrals.** When the user says something is out of scope, leave it out entirely — no
  "small additions".
- **Non-trivial changes get a spec first.** After grilling, write a spec, get it accepted, then build.
  Where specs go, their statuses and the template: `docs/specs/README.md`.
- **Domain work uses `docs/domain/domain-model.md`.** When adding or changing anything in the domain
  (entities, API fields, UI labels, calculations), read it first and use its terms.
- **Architecture changes go through ADRs.** Before changing an architectural decision, read the relevant
  ADR; a new or changed decision gets a new ADR. Where it goes and how to write it: `docs/adr/README.md`.
- **Nothing runs on the host.** No php/composer/node/npm/terraform/aws binaries: `docker compose exec
  backend composer …`, `docker compose exec frontend npm …`, `terraform/tf …`.
- **Claude Code hooks** (`.claude/settings.json`, scripts in `.claude/hooks/`): after each Edit/Write,
  php-cs-fixer fixes the edited `backend/` PHP file and Prettier formats the edited `frontend/` file; on
  Stop, PHPStan and deptrac run on the backend when its PHP files have uncommitted changes, and typecheck
  + lint run on the frontend when its source files do; errors block. All skip when the stack is down.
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
