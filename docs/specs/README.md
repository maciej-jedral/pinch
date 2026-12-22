# Specs

A spec describes one change before it is built: the problem, what done looks like, and how it will be
built. Specs are dated snapshots that serve as history. The current state lives in the code, the
`AGENTS.md` files, `docs/domain/domain-model.md` and the ADRs, not here.

## Where a spec goes

The same rule as ADRs (`docs/adr/README.md`):

| The change affects | Folder |
|---|---|
| more than one repo, or the meta repo itself | `docs/specs/` (meta repo) |
| only the backend | `backend/docs/specs/` |
| only the frontend | `frontend/docs/specs/` |
| only the infrastructure | `terraform/docs/specs/` |

## Lifecycle

1. Grill the user, starting with "what happens if we don't build this?", then write the spec as
   `NNNN-short-kebab-title.md`. Take the next number in the target folder; numbers are per folder.
   Status: `Draft`.
2. Add the **Tasks** checklist, then run the `spec-reviewer` agent (`.claude/agents/spec-reviewer.md`) once,
   giving it only the spec's path. Check each finding; fix the clear mistakes in the spec. Run it again only
   if the user's answers change the spec a lot.
3. Ask the user to accept the spec and tasks together, listing what the review changed, the findings
   rejected and why, and the decisions left for them. On their yes, Status: `Accepted`. Only then does
   implementation start.
4. Build it on a branch, ticking tasks off in the spec as they are done. The checklist is where a new
   session picks up the work.
5. When the implementation PR is merged, set the status to `Implemented` and fill in **Implemented in**
   with the PR link. A spec that is dropped gets `Abandoned` with a one-line reason.
6. An `Implemented` or `Abandoned` spec is never edited again. A later change gets a new spec that links
   the old one.

If the design changes during implementation, update the spec while it is still `Accepted`, and tell the
user.

## Specs and ADRs

A spec records the decisions behind its own change in its **Decisions** section. A decision becomes an
ADR only when it outlasts the change and other work depends on it: a technology, a pipeline, a hosting
approach, a cross-cutting convention. Link that ADR from the spec.

## Template

Keep it short. Leave out sections that do not apply.

```markdown
# NNNN. Title in sentence case

- **Status:** Draft | Accepted | Implemented | Abandoned (reason)
- **Date:** YYYY-MM-DD
- **Implemented in:** PR link(s)

## Problem

Why this change, and why now.

## Goals

- What this change achieves.

## Non-goals

- What is deliberately left out (deferrals go here).

## Requirements

Each one testable:

- **R1.** When <trigger>, the system <does something observable>.

## Design

How it will be built: components, files, data flow, configuration, secrets.

## Decisions

- **Choice** — why; what was rejected. Link an ADR if one was written.

## Verification

How to show each requirement is met (tests, a manual check, a demo PR).

## Tasks

Ordered, small steps; each names the repo and files it touches.

- [ ] T1. <step> (`repo: path`)
```
