# Architecture decision records

An ADR records one architectural decision: the context, what was chosen, what was rejected and why, and
what follows from it. ADRs are the project's decision history; the `AGENTS.md` files describe only the
current state.

## Where an ADR goes

| The decision affects | Folder |
|---|---|
| more than one repo, or the meta repo itself (Compose, local dev, domain, shared conventions) | `docs/adr/` (meta repo) |
| only the backend | `backend/docs/adr/` |
| only the frontend | `frontend/docs/adr/` |
| only the infrastructure | `terraform/docs/adr/` |

When in doubt, it affects more than one repo. Link related ADRs in other repos with relative paths.

## When to write one

When choosing or changing a technology, a hosting or deployment approach, a pipeline, a data store, or a
cross-cutting convention: anything a future reader would ask "why is it like this?" about. Routine code
choices do not need one, and decisions that matter only to one change stay in that change's spec
(`docs/specs/README.md`).

## How

1. Take the next number in the target folder: `NNNN-short-kebab-title.md`. Numbers are per folder.
2. Copy the template below. Keep it to about half a page.
3. Status starts as `Proposed`; it becomes `Accepted` once the user agrees.
4. An accepted ADR is never rewritten. To change a decision, write a new ADR and set the old one's status
   to `Superseded by [NNNN](NNNN-title.md)`. Only the status line of the old ADR changes.
5. Update the relevant `AGENTS.md` if the current state changed.

## Template

```markdown
# NNNN. Title in sentence case

- **Status:** Proposed | Accepted | Superseded by [NNNN](NNNN-title.md)
- **Date:** YYYY-MM-DD

## Context

The forces at play: the problem, constraints, facts that make this decision necessary.

## Decision

What was chosen, stated in the present tense.

## Alternatives considered

- **Option** — why not.

## Consequences

What becomes easier, harder, or required because of this decision.
```

The ADRs numbered up to 0006 in each folder were recorded retroactively on 2026-12-15 from the former
decision log in `AGENTS.md`; their exact decision dates are not known.
