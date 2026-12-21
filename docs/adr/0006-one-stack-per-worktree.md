# 0006. One Docker stack per git worktree

- **Status:** Accepted
- **Date:** 2026-12-21

## Context

Several agents should work on different features at the same time. Each needs its own copy of the code
on its own branches and its own running app, with a database that its branch's migrations can change.
Git worktrees separate the code but not what runs: ports, database, containers and gitignored files are
still shared. Pinch is a meta repo with submodules (ADR 0001), and git calls submodule support in linked
worktrees incomplete. Everything runs in Docker (ADR 0002).

## Decision

A parallel workspace is a git worktree of `pinch` under `.claude/worktrees/<name>`, with its own full
Docker Compose stack: its own compose project, Postgres volume, `vendor/`, `node_modules/` and host ports.
`./worktree.sh` creates, lists and removes them. Claude Code's `WorktreeCreate` and `WorktreeRemove`
hooks call it, so `claude --worktree <name>` gets the same setup. The submodules are initialized inside
the worktree with `git submodule update --init`, and the feature branch is made in `backend/` and
`frontend/`. Ports and the compose project name come from a gitignored root `.env`. Without it compose
uses 8000/3000 and the folder name, so the main checkout works as before. Composer and npm caches are
shared Docker volumes. Submodule pointer bumps in `pinch` happen only on `main`.

## Alternatives considered

- **Separate full clones per workspace** — no git submodule-in-worktree limits, but each clone gets its
  own Claude auto memory (memory is per repository, shared across worktrees) and does not plug into
  `claude --worktree`.
- **One shared Postgres, one database per worktree** — lighter, but couples the workspaces to one
  server; a Postgres container is cheap.
- **Devcontainers or container-use (Dagger)** — a second isolation layer on top of what Compose already
  gives; git inside a container breaks on a worktree's `.git` file.
- **Cloud sandboxes (background agents)** — the whole Docker stack and the Groq key would have to run in
  the cloud.
- **Off-the-shelf tools (worktree-compose, Docktree)** — young; Pinch would still script submodules,
  migrations and the Meals import itself.

## Consequences

- A new workspace takes a few minutes and about 1 GB of disk; 3–4 in parallel fit this machine.
- Each workspace's database starts clean (migrations plus `app:import-meals`), not as a copy of main's.
- `git worktree move` does not work with submodules; workspaces are only created and removed through
  `./worktree.sh`.
- Subagents do not get their own worktrees; they work in the folder of the session that started them.
- Two features that both bump a submodule pointer never conflict, because bumps happen on `main` after
  the PRs merge.
