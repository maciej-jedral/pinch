#!/usr/bin/env bash
# PostToolUse (Edit|Write): format the edited frontend file with Prettier.
# Silent and non-blocking; skips anything outside frontend/, other file types, and when the stack is down.
set -u
root="${CLAUDE_PROJECT_DIR:-$(pwd)}"
file=$(jq -r '.tool_input.file_path // empty')
case "$file" in
  "$root"/frontend/node_modules/* | "$root"/frontend/.next/*) exit 0 ;;
  "$root"/frontend/*.ts | "$root"/frontend/*.tsx | "$root"/frontend/*.js | "$root"/frontend/*.mjs | \
  "$root"/frontend/*.css | "$root"/frontend/*.json | "$root"/frontend/*.md) ;;
  *) exit 0 ;;
esac
cd "$root" || exit 0
docker compose ps --status running --services 2>/dev/null | grep -qx frontend || exit 0
docker compose exec -T frontend npx prettier --write --log-level silent \
  "${file#"$root"/frontend/}" >/dev/null 2>&1 || true
