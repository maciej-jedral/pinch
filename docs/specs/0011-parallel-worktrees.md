# 0011. Parallel worktrees

- **Status:** Implemented
- **Date:** 2026-12-21
- **Implemented in:** meta-repo commits (`worktree.sh`, compose, hooks, docs)

## Problem

Several agents should work on different features at the same time, regularly. Today there is one
checkout and one stack: `docker-compose.yml` hard-codes ports 8000 and 3000, there is one database, and
the submodules are checked out once. A second agent would edit the same files, hit the same ports and
migrate the same database. Git worktrees separate the code but not what runs, and a fresh worktree of
`pinch` has empty submodule folders and none of the gitignored files (env files, `vendor/`,
`node_modules/`). The decision behind this spec is [ADR 0006](../adr/0006-one-stack-per-worktree.md).

## Goals

- One command, or `claude --worktree <name>`, gives a workspace that is ready to work in: code on its own
  branches, its own running app on its own ports, a migrated database with the Meals, the chef on.
- The main checkout works exactly as today: `claude` in `~/projects/pinch` uses the existing stack on
  8000/3000 with no setup cost.
- Removing a workspace never loses work.

## Non-goals

- Copying main's database into a workspace. A workspace's database starts clean.
- Worktrees for subagents (`isolation: worktree`).
- Running workspaces anywhere but this machine (cloud sandboxes, devcontainers).
- A branch or PR in `terraform/` from a workspace. It stays at the commit `pinch` points to.
- Bumping submodule pointers inside a workspace.
- Moving or renaming a workspace.

## Requirements

**Compose**

- **R1.** Without a root `.env`, `docker compose up -d` in the main checkout publishes the backend on
  8000 and the frontend on 3000, as today.
- **R2.** A root `.env` with `BACKEND_PORT`, `FRONTEND_PORT` and `COMPOSE_PROJECT_NAME` moves both ports
  and names the stack. The browser's API URL (`NEXT_PUBLIC_API_URL`) follows `BACKEND_PORT`.
- **R3.** Composer and npm keep their download caches in two Docker volumes shared by every stack, so a
  second install reuses what the first downloaded.

**Creating a workspace**

- **R4.** `./worktree.sh new <name>`, run in the main checkout, creates a worktree of `pinch` at
  `.claude/worktrees/<name>` on branch `worktree-<name>` from `main`. Then it:
  - initializes `backend/`, `frontend/` and `terraform/` at the commits `pinch` points to;
  - creates branch `<name>` in `backend/` and `frontend/` from their `origin/main`;
  - copies the git identity (`user.name`, `user.email`) of the main checkout's submodules into the new
    submodule checkouts;
  - copies `backend/.env.dev.local` and `frontend/.env.local` from the main checkout;
  - writes the root `.env` with `COMPOSE_PROJECT_NAME=pinch-<name>` and the lowest free port pair
    `8000+N`/`3000+N`, N ≥ 1, not used by another workspace;
  - runs `./install.sh` inside the worktree (images, dependencies, stack, migrations, Meals).
- **R5.** When R4 finishes, `http://localhost:<FRONTEND_PORT>` lists the Meals and the chef answers, while
  the main stack on 8000/3000 keeps running.
- **R6.** `./worktree.sh new` refuses a name that already exists or is not a valid branch name, and
  refuses to run outside the main checkout. A failed setup leaves no half-made worktree behind.
- **R7.** `claude --worktree <name>` produces the same workspace as R4 through the `WorktreeCreate` hook.
  Only the path reaches stdout.

**Using a workspace**

- **R8.** In a workspace, the Claude Code hooks (php-cs-fixer, Prettier, PHPStan, deptrac, typecheck,
  lint) run against that workspace's stack, not main's.
- **R9.** `./worktree.sh list` shows each workspace with its ports, its submodule branches and whether
  its stack is running.

**Removing a workspace**

- **R10.** `./worktree.sh rm <name>` refuses, naming what would be lost, when the worktree, `backend/` or
  `frontend/` has uncommitted or untracked files, or when `backend/` or `frontend/` has commits that are
  neither pushed nor in `origin/main`.
- **R11.** Otherwise it stops the workspace's stack and deletes its volumes (database only; the shared
  caches stay), removes the worktree with its submodule checkouts, and deletes branch `worktree-<name>`
  in `pinch`. Branches pushed to GitHub stay there.
- **R12.** Leaving a `claude --worktree` session and choosing to remove the worktree runs R10/R11 through
  the `WorktreeRemove` hook. When R10 refuses, the worktree stays.
- **R13.** `./worktree.sh rm` never touches the main checkout or its stack.

## Design

**`docker-compose.yml`.** Ports become `"${BACKEND_PORT:-8000}:8000"` and `"${FRONTEND_PORT:-3000}:3000"`.
The frontend's `environment` sets `NEXT_PUBLIC_API_URL: http://localhost:${BACKEND_PORT:-8000}`, which
wins over `frontend/.env.local`. The backend gets `COMPOSER_CACHE_DIR=/cache/composer` and the frontend
`npm_config_cache=/cache/npm`, each on an external volume (`pinch-composer-cache`, `pinch-npm-cache`).
External, so one stack's `down -v` never deletes them. `install.sh` creates both with
`docker volume create` (a no-op when they exist). Compose reads the root `.env` on its own.

**`worktree.sh`** (repo root, bash, next to `install.sh`) with `new`, `list` and `rm`. It finds the main
checkout through `git rev-parse --git-common-dir`. Submodule git folders of a linked worktree live under
`.git/worktrees/<name>/modules/`, so they go away with the worktree. Taken ports are read from the `.env`
of every worktree that `git worktree list` shows. `rm` runs `docker compose down -v` inside the
workspace, then `git worktree remove --force`, but only after its own R10 checks pass. Git needs
`--force` for worktrees with submodules. `rm --force` skips the R10 checks and is only for the user.

**`install.sh`** stays the one place that builds and seeds a stack. It creates the cache volumes and
prints the ports from `.env`. Running it in the main checkout does what it does today.

**Claude Code hooks.** `.claude/settings.json` gets:
- `WorktreeCreate` → `.claude/hooks/worktree-create.sh`. It reads `name` from the input, runs
  `./worktree.sh new <name>` with all output on stderr, and prints the path. Timeout 900 s.
- `WorktreeRemove` → `.claude/hooks/worktree-remove.sh`. It runs `./worktree.sh rm` for the workspace at
  `worktree_path`.

The existing hooks already run `docker compose` in `$CLAUDE_PROJECT_DIR`. That is the workspace in a
workspace session, so its `.env` picks its stack (R8), to be checked in T6.

**Gitignore.** `pinch/.gitignore` gets `/.env` and `/.claude/worktrees/`.

**Docs.** `AGENTS.md` gets a short "Parallel worktrees" part:
- how to create, list and remove a workspace, and its ports;
- submodule pointer bumps only on `main` after the PRs merge;
- subagents work without `isolation: worktree`.

`README.md` gets the human how-to.

## Decisions

- **Git worktree of `pinch`, submodules initialized inside** — keeps one Claude auto memory and works
  with `claude --worktree`; separate clones were rejected (ADR 0006).
- **Full stack at creation, not on first use** — the app and the Stop hooks work from the first prompt.
  The cost (minutes, about 1 GB) is paid only by workspaces, never by the main checkout. Subagents don't
  get worktrees, so they don't pay it either.
- **Clean database per workspace** — predictable and independent of main's state; cloning main's
  database was rejected.
- **Shared dependency caches, separate `vendor/` and `node_modules/`** — a branch that changes the
  lockfiles stays correct; copying main's folders was rejected.
- **Ports `8000+N`/`3000+N`** — easy to read off; main keeps 8000/3000.
- **Branch names** — `<name>` in `backend/` and `frontend/`, where the PRs are opened. `worktree-<name>`
  in `pinch`, which follows Claude Code's convention and is never pushed.
- **Submodule pointers only on `main`** — two features never conflict in `pinch`.

## Verification

- R1: in the main checkout without `.env`, `docker compose config` shows 8000 and 3000; the running app
  works as before.
- R2–R5: `./worktree.sh new wt-check` while main runs. `curl localhost:8001/api/meals` lists the Meals,
  `localhost:3001` loads in the browser, and the chef answers there. The second install is visibly faster
  than the first, from the shared cache.
- R6: `new` with an existing name, a name with a space, and from inside a workspace all refuse.
  Interrupt a `new` mid-way and check nothing is left in `git worktree list` or `docker compose ls`.
- R7, R12: `claude --worktree wt-hook` makes the same workspace. Leaving the session and choosing remove
  deletes it. Leaving with an uncommitted file keeps it.
- R8: in a workspace session, a PHP style error in `backend/` is fixed by the hook, and `docker compose
  ps` in the workspace shows only its own containers.
- R9: `./worktree.sh list` with two workspaces, one stopped.
- R10–R11, R13: `rm` refuses with an uncommitted file, then with an unpushed commit. After pushing, it
  removes the worktree, its containers and its volume. The main stack, its volume and the cache volumes
  are untouched.

## Tasks

- [x] T1. Ports, `NEXT_PUBLIC_API_URL`, cache volumes (`pinch: docker-compose.yml`, `install.sh`)
- [x] T2. Ignore the root `.env` and the worktrees folder (`pinch: .gitignore`)
- [x] T3. `worktree.sh new`: worktree, submodules, branches, git identity, env files, ports, install
      (`pinch: worktree.sh`)
- [x] T4. `worktree.sh list` and `rm` with the safety checks (`pinch: worktree.sh`)
- [x] T5. `WorktreeCreate` and `WorktreeRemove` hooks (`pinch: .claude/hooks/worktree-create.sh`,
      `.claude/hooks/worktree-remove.sh`, `.claude/settings.json`)
- [x] T6. Check that the existing hooks act on the workspace's stack; fix them if not (`pinch:
      .claude/hooks/`)
- [x] T7. Run the Verification list
- [x] T8. Docs (`pinch: AGENTS.md`, `README.md`); ADR 0006 linked from them
