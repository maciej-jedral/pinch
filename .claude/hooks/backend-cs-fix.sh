#!/usr/bin/env bash
# PostToolUse (Edit|Write): fix the code style of the edited backend PHP file.
# Silent and non-blocking; skips anything outside backend/ and when the stack is down.
set -u
root="${CLAUDE_PROJECT_DIR:-$(pwd)}"
file=$(jq -r '.tool_input.file_path // empty')
case "$file" in "$root"/backend/*.php) ;; *) exit 0 ;; esac
cd "$root" || exit 0
docker compose ps --status running --services 2>/dev/null | grep -qx backend || exit 0
docker compose exec -T backend vendor/bin/php-cs-fixer fix --quiet --path-mode=intersection \
  "${file#"$root"/backend/}" >/dev/null 2>&1 || true
