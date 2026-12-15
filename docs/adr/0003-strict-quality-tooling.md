# 0003. Strict quality tooling from day one

- **Status:** Accepted (recorded retroactively on 2026-12-15)

## Context

Strictness is cheapest to introduce while the codebase is empty.

## Decision

- Backend: phpstan level 8, php-cs-fixer (`@Symfony` + `@PER-CS2.0`), PHPUnit.
- Frontend: ESLint, Prettier, TypeScript strict, Vitest.

## Alternatives considered

- **Add strictness later** — every later step means fixing an existing codebase.

## Consequences

- Backend checks gate every PR in CI ([backend ADR 0003](../../backend/docs/adr/0003-deploy-with-github-actions.md)).
- Frontend lint and tests are not a merge gate; Vercel's `next build` (typecheck) is the only one.
