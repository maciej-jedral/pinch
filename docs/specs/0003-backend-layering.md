# 0003. Backend layering: bounded contexts, layers, deptrac

- **Status:** Implemented
- **Date:** 2026-12-16
- **Implemented in:** maciej-jedral/pinch-backend#10 and meta-repo commits (hook, docs)

## Problem

The first domain code (Food) is next, and `src/` is still Symfony's default flat layout. Without an agreed
structure and a check that holds it, the first slice would set the shape by accident.

## Goals

- `src/` and `tests/` follow [backend ADR 0007](../../backend/docs/adr/0007-layers-inside-bounded-contexts.md):
  contexts `Nutrition` and `Platform`, layers `Domain`, `Application`, `Infrastructure`, `UI`.
- The existing endpoints live in `Platform` and obey the layer rules.
- deptrac fails CI and the Claude Code Stop hook on any layer, library or context violation.
- Domain code is written test-first from the next slice on.

## Non-goals

- Any domain code: Food, IDs, value-object storage. They come with the Food spec.
- `doctrine:schema:validate` in CI: nothing to validate before the first entity.
- Messenger or any bus.
- Splitting `Nutrition` into several contexts.

## Requirements

- **R1.** `GET /api/hello` and `GET /api/health` return exactly what they return today.
- **R2.** `src/Controller/`, `src/Entity/`, `src/Repository/` are gone; the controllers are in
  `src/Platform/UI/Http/`, their tests in `tests/Platform/UI/Http/`.
- **R3.** `HelloController` no longer uses Doctrine: it calls a `DatabaseStatus` interface
  (`Platform/Application`), implemented with DBAL in `Platform/Infrastructure`.
- **R4.** `composer deptrac` passes on the new tree, and fails when a planted violation is added: a Domain
  class using Symfony, an Application class using Doctrine, a UI class using Infrastructure, or `Platform`
  using `Nutrition`.
- **R5.** The `Lint, analyse, test` CI job runs `composer deptrac`; a violation fails it.
- **R6.** When Claude finishes a turn with uncommitted backend PHP changes and the stack running, deptrac
  runs; violations go back to Claude once. Otherwise nothing runs.
- **R7.** Doctrine maps entities with attributes from `src/Nutrition/Domain` (prefix
  `App\Nutrition\Domain`); the app boots with the folder empty.

## Design

**Tree after this change** (`backend/`):

```
src/
├── Kernel.php
├── Nutrition/Domain/.gitkeep
└── Platform/
    ├── Application/DatabaseStatus.php              interface: isReachable(): bool
    ├── Infrastructure/Persistence/DbalDatabaseStatus.php
    └── UI/Http/{HealthController,HelloController}.php
tests/Platform/UI/Http/{HealthControllerTest,HelloControllerTest}.php
deptrac.yaml
```

**deptrac** (`deptrac/deptrac` ^4.7, dev). One layer per context × layer (`NutritionDomain`,
`PlatformApplication`, …), plus library layers (`Symfony`, `Doctrine`, `DoctrineMapping`). Ruleset per
ADR 0007:
- `*Domain` → own context's Domain, `PlatformDomain`, `DoctrineMapping`.
- `*Application` → its Domain, `PlatformDomain`, `PlatformApplication`.
- `*Infrastructure` → its Domain + Application, the matching Platform layers, `Symfony`, `Doctrine`.
- `*UI` → its Domain + Application, the matching Platform layers, `Symfony`.
- `Platform*` → never `Nutrition*`.
Other vendor code (PSR interfaces, etc.) is added to a layer only when first used. `composer deptrac` =
`deptrac analyse --no-progress`.

**Doctrine** (`config/packages/doctrine.yaml`): the `App` mapping becomes `Nutrition`, `type: attribute`,
`dir: src/Nutrition/Domain`, `prefix: App\Nutrition\Domain`.

**CI** (`backend: .github/workflows/deploy.yml`, job `check`): `composer deptrac` after `composer stan`.

**Hook** (meta: `.claude/hooks/backend-deptrac.sh`, Stop): same skips as `backend-phpstan.sh`
(`stop_hook_active`, no uncommitted backend PHP, stack down); runs
`docker compose exec -T backend composer -q deptrac`; on violations prints them to stderr and exits 2.
Registered in `.claude/settings.json` after the PHPStan hook.

## Decisions

All from the grilling on 2026-12-16; the lasting ones are in
[backend ADR 0007](../../backend/docs/adr/0007-layers-inside-bounded-contexts.md).
- **Context first, one context `Nutrition`; `Platform` for non-domain code** — see ADR 0007, including when
  to revisit the single context.
- **Attributes, not XML mapping** — the column types are visible next to the properties; the cost is a
  deptrac exception for `Doctrine\ORM\Mapping` in the Domain.
- **`/api/hello` goes through an interface** — rather than a deptrac exception; it is the first example of
  the pattern in the codebase.
- **Test-first** — the test layout is in ADR 0007; the working rule goes in `backend/AGENTS.md`.

## Verification

- R1: the moved `HealthControllerTest` and `HelloControllerTest` pass unchanged apart from namespace; the
  homepage still shows the database as connected.
- R2, R7: tree inspection; `composer test` boots the kernel.
- R3, R4: `composer deptrac` green; each planted violation turns it red (reverted, not committed).
- R5: the PR's `Lint, analyse, test` log shows the deptrac step.
- R6: a planted violation makes the Stop hook report it; a clean tree runs nothing.

## Tasks

- [x] T1. Backend branch: move controllers and tests into `Platform`, add `DatabaseStatus` +
      `DbalDatabaseStatus`, remove the default folders, Doctrine mapping, `.gitkeep` (`pinch-backend:
      src/`, `tests/`, `config/packages/doctrine.yaml`); `composer test` and `composer stan` green
- [x] T2. Add deptrac, `deptrac.yaml`, `composer deptrac`; check the planted violations (R4)
      (`pinch-backend: composer.json`, `composer.lock`, `deptrac.yaml`)
- [x] T3. CI step (`pinch-backend: .github/workflows/deploy.yml`)
- [x] T4. Docs: `backend/AGENTS.md` (layout, deptrac, test-first rule), ADR 0007 → `Accepted`
      (`pinch-backend`); open the PR, confirm R5
- [x] T5. Hook: `.claude/hooks/backend-deptrac.sh`, `.claude/settings.json`; meta `AGENTS.md` hooks line;
      `docs/domain/domain-model.md` Scope: one context, link to ADR 0007's split triggers (`pinch`); verify R6
- [x] T6. User: merge the backend PR. Bump the backend submodule; set this spec to `Implemented`
