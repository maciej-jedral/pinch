#!/usr/bin/env bash
# WorktreeRemove (spec 0011): removing a `claude --worktree` workspace runs ./worktree.sh rm,
# which refuses when work would be lost; the worktree then stays.
set -euo pipefail
path=$(jq -r '.worktree_path // empty')
main=$(dirname "$(git -C "${CLAUDE_PROJECT_DIR:-$PWD}" rev-parse --path-format=absolute --git-common-dir)")
case "$path" in
  "$main"/.claude/worktrees/*) ;;
  *) echo "worktree-remove: $path is not a workspace under $main/.claude/worktrees; leaving it" >&2; exit 1 ;;
esac
cd "$main"
./worktree.sh rm "$(basename "$path")" >&2
