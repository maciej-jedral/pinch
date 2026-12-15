# 0005. Neon free tier for Postgres

- **Status:** Accepted (recorded retroactively on 2026-12-15)

## Context

The AWS account is on the Free plan and auto-closes ~2027-03-14. Application data must outlive it.

## Decision

Production Postgres is Neon free tier (Frankfurt, PostgreSQL 18), provisioned by Terraform. Local
development uses a Postgres 18 container.

## Alternatives considered

- **RDS** — dies with the AWS account.
- **Postgres on the EC2 VM** — dies with the AWS account.
- **Supabase** — pauses idle projects.

## Consequences

- An AWS rebuild does not touch the data.
- Neon's free compute (100 CU-hours/month) must be allowed to scale to zero, so nothing may poll the
  database ([backend ADR 0006](../../backend/docs/adr/0006-no-container-healthcheck.md)).
