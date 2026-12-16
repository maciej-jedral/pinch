# 0001. Code review agent in GitHub Actions

- **Status:** Implemented
- **Date:** 2026-12-16
- **Implemented in:** maciej-jedral/pinch-backend#6, maciej-jedral/pinch-backend#8,
  maciej-jedral/pinch-frontend#4; verified on pinch-backend#7 and pinch-frontend#5

## Problem

PRs in `pinch-backend` and `pinch-frontend` get no review besides the user's own. CI catches what tools
catch (PHPStan, php-cs-fixer, tests; Vercel's build for the frontend), but nothing checks logic, design,
or whether a change follows the ADRs, specs and domain model.

## Goals

- An AI reviewer that comments on backend and frontend PRs, judged against Pinch's own docs.
- It runs rarely: once when a PR becomes reviewable, then only on request.
- Paid by the user's Claude subscription, no separate API bill.

## Non-goals

- `pinch-terraform` and the meta repo.
- A CI checks workflow for the frontend (lint, typecheck, tests).
- Fork PRs.
- Blocking merges, approving, or pushing fixes.

## Requirements

- **R1.** When a non-draft PR is opened, or a draft PR is marked ready for review, in `pinch-backend` or
  `pinch-frontend`, one review runs.
- **R2.** Pushing commits to an open PR, or opening a draft PR, starts no review.
- **R3.** When the repo owner comments `@claude review` on a PR, a review runs. The same comment from
  anyone else, or on an issue, starts nothing.
- **R4.** A new review on a PR cancels one still running on that PR.
- **R5.** The reviewer judges the whole PR diff against the repo's `AGENTS.md` and the meta repo's
  `AGENTS.md`; it opens ADRs, specs and `docs/domain/domain-model.md` when the diff touches what they
  cover, and applies the repo's `.github/review-rules.md` when the file exists.
- **R6.** It does not report what the repo's tools already enforce (type errors, lint, PHPStan, code
  style).
- **R7.** Findings are inline comments, each tagged **must-fix**, **should-fix** or **nit**, at most 10
  per run, plus one summary comment. A PR with no findings gets a one-line summary and no inline comments.
- **R8.** On a re-review, the summary comment is updated in place, and findings already raised on
  unchanged code are not repeated.
- **R9.** The reviewer only reads and comments: it never approves, requests changes, commits, pushes or
  runs shell commands other than the allowed `gh` reads and comment. Its job is not a required check.
- **R10.** PRs from forks start nothing.

## Design

```
pinch (meta)
  .github/workflows/code-review.yml   reusable workflow (on: workflow_call) — the whole job
  .github/code-review/prompt.md       the review prompt
pinch-backend, pinch-frontend
  .github/workflows/code-review.yml   caller: triggers, filters, concurrency (~20 lines)
  .github/review-rules.md             repo-specific rules (optional)
```

**Caller** (same file in both repos):
- `on: pull_request: [opened, ready_for_review]` and `issue_comment: [created]`.
- Job `if`: for PR events, not a draft and not from a fork; for comments, the issue is a PR, the body
  contains `@claude review`, and `author_association == 'OWNER'`.
- `concurrency: code-review-<PR number>`, `cancel-in-progress: true`.
- Calls `maciej-jedral/pinch/.github/workflows/code-review.yml@main` with the PR number, passing the
  `CLAUDE_CODE_OAUTH_TOKEN` secret.

**Reusable workflow** (one job, `timeout-minutes: 15`):
- Permissions: `contents: read`, `pull-requests: write`, `id-token: write` (the Claude GitHub App token).
- Checks out the PR head (`refs/pull/<n>/head`, needed for comment-triggered runs, which otherwise get
  `main`) and the meta repo at `main` into `pinch-meta/`.
- Runs `anthropics/claude-code-action@v1` with:
  - `claude_code_oauth_token` from the secret;
  - `prompt`: `prompt.md` with the repo and PR number filled in;
  - `claude_args`: `--model sonnet`, `--permission-mode default`, and
    `--allowedTools "mcp__github_inline_comment__create_inline_comment,Bash(gh pr diff:*),Bash(gh pr view:*),Bash(gh pr comment:*),Bash(gh api repos/<repo>/pulls/<n>/comments:*)"`
    (the last one reads earlier inline comments, for R8).
    Default mode denies anything not listed (the action's default auto mode could run more); Read, Grep
    and Glob stay available.

**Prompt** (`prompt.md`), in order: read `pinch-meta/AGENTS.md` and the repo's `AGENTS.md`, then
`.github/review-rules.md` if present; read the diff with `gh pr diff` and the earlier comments with
`gh pr view --comments` and the PR's inline comments API; open ADRs, specs or the domain model only when the diff touches them; skip what
tools enforce; post inline comments with `confirmed: true` (posted at once, so a cancelled run keeps
them); write the summary with `gh pr comment --edit-last --create-if-none`, so it is updated in place.

**Setup the user does** (dashboards and secrets):
1. Install the Claude GitHub App on `pinch-backend` and `pinch-frontend`.
2. Run `claude setup-token` locally (needs Pro or Max).
3. Add the token as the `CLAUDE_CODE_OAUTH_TOKEN` Actions secret in both repos.

## Decisions

- **`claude-code-action` in our own workflow**, not Claude's managed Code Review (a Team/Enterprise GitHub
  App with little control) or a third-party bot (CodeRabbit, Copilot): the prompt is ours and can point at
  our docs.
- **Subscription token** (`claude setup-token`) instead of an API key: no extra bill. Reviews share the
  subscription's usage limits with interactive sessions, so runs are kept rare.
- **Run on ready, then on request**, not on every push: GitHub has no debounce, and drafts cover the
  iterating phase.
- **Whole diff on every run**, not only new commits: catches interactions between old and new commits.
- **One reusable workflow and prompt in the meta repo**, not a copy per repo: one prompt to tune.
  Repo-specific rules go in `.github/review-rules.md` rather than `AGENTS.md`, which is loaded into every
  session.
- **Sonnet**: enough for PRs this size and lighter on usage limits than Opus.
- **No ADR**: this spec is the record. It becomes one only if other pipelines start depending on the
  reusable workflow.

## Verification

- R1, R5–R7: a demo PR in each repo containing a planted logic bug and a planted ADR or domain-term
  violation gets inline findings for both, tagged, plus a summary.
- R2: opening a draft PR and pushing to an open PR show no new run in Actions.
- R3, R8: an `@claude review` comment from the owner starts a run that updates the same summary comment
  and does not repeat earlier findings; the comment on an issue starts nothing.
- R4: two `@claude review` comments in a row leave one finished run and one cancelled run.
- R9: the run log shows only allowed tools used; the PR shows no approval and no commits from the bot.
- R10: covered by the job `if` and the action's default `allow_fork_prs: false`; not tested live.

## Tasks

- [x] T1. Reusable workflow (`pinch: .github/workflows/code-review.yml`)
- [x] T2. Review prompt (`pinch: .github/code-review/prompt.md`)
- [x] T3. User: install the Claude GitHub App, create the token, add the secret to both repos
- [x] T4. Caller workflow on a branch, PR (`pinch-backend: .github/workflows/code-review.yml`)
- [x] T5. Backend review rules, starting with a few drawn from `backend/AGENTS.md`
      (`pinch-backend: .github/review-rules.md`)
- [x] T6. User merges the backend PR (the action refuses to run on a PR that changes its own workflow
      file); verify on a demo PR (R1–R9); tune the prompt
- [x] T7. Caller workflow and review rules on a branch, PR (`pinch-frontend: .github/...`); user merges;
      verify on a demo PR
- [x] T8. Update `AGENTS.md` in meta, backend and frontend to describe the reviewer
- [x] T9. User merges both PRs; bump submodules in the meta repo; set this spec to `Implemented`
