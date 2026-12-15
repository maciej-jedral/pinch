# 0001. Meta repo with submodules

- **Status:** Accepted (recorded retroactively on 2026-12-15)

## Context

The backend (Symfony), frontend (Next.js) and infrastructure (Terraform) have different toolchains and
deploy to different targets: EC2, Vercel, and AWS/Neon/Porkbun.

## Decision

Four public MIT repos under `github.com/maciej-jedral`. `pinch` is the meta repo: it holds the Docker
Compose setup, `install.sh` and cross-repo docs, and links `pinch-backend`, `pinch-frontend` and
`pinch-terraform` as git submodules.

## Alternatives considered

- **Single monorepo** — backend, frontend and infra could not version and deploy independently.

## Consequences

- Each repo has its own history, CI and deploy.
- A change inside a submodule needs three steps: commit and push in the submodule, then commit the
  pointer bump in the meta repo and push. Skipping the bump leaves `install.sh` on stale code.
- Cross-repo docs (domain model, cross-repo ADRs) live in the meta repo.
