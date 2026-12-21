#!/usr/bin/env bash
# WorktreeCreate (spec 0011): `claude --worktree <name>` makes a workspace through
# ./worktree.sh new. All output goes to stderr; only the path reaches stdout.
set -euo pipefail
name=$(jq -r '.name // empty')
[ -n "$name" ] || { echo "worktree-create: no name in the hook input" >&2; exit 1; }
main=$(dirname "$(git -C "${CLAUDE_PROJECT_DIR:-$PWD}" rev-parse --path-format=absolute --git-common-dir)")
wt="$main/.claude/worktrees/$name"
# An existing workspace is opened again, as Claude Code does without this hook.
if [ ! -d "$wt" ]; then
  (cd "$main" && ./worktree.sh new "$name") >&2
fi
printf '%s\n' "$wt"
