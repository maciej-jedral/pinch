# 0002. Docker-only local development

- **Status:** Accepted (recorded retroactively on 2026-12-15)

## Context

Local development should be reproducible with Docker as the only host requirement, and the IDE should see
the same dependencies the containers run.

## Decision

Nothing runs on the host: no php, composer, node, npm, terraform or aws binaries. All tooling runs through
`docker compose exec` or `terraform/tf`. `vendor/` and `node_modules/` live in the bind-mounted checkout,
installed by `install.sh` via `docker compose run`.

## Alternatives considered

- **Host toolchains** — versions drift between machines and from production.
- **Named volumes seeded from the image for dependencies** — a rebuilt image never refreshed an existing
  volume, and the host IDE could not see the dependencies.

## Consequences

- One copy of the dependencies, used by both the container and the IDE.
- After a dependency change, run `composer install` / `npm install` inside the container.
