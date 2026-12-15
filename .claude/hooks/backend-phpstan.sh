#!/usr/bin/env bash
# Stop: run PHPStan on the whole backend (incremental via its result cache) when backend
# PHP files have uncommitted changes. Errors block the stop and go back to Claude once;
# stop_hook_active prevents a loop. Skips when the stack is down.
set -u
input=$(cat)
[ "$(jq -r '.stop_hook_active // false' <<<"$input")" = true ] && exit 0
root="${CLAUDE_PROJECT_DIR:-$(pwd)}"
cd "$root" || exit 0
[ -n "$(git -C backend status --porcelain -- '*.php' 2>/dev/null)" ] || exit 0
docker compose ps --status running --services 2>/dev/null | grep -qx backend || exit 0
out=$(docker compose exec -T backend vendor/bin/phpstan analyse --no-progress --error-format=raw 2>&1)
case $? in
  0) exit 0 ;;
  1) printf 'PHPStan found errors in backend/; fix them before finishing:\n%s\n' "$out" >&2; exit 2 ;;
  *) printf 'PHPStan did not run cleanly:\n%s\n' "$out" >&2; exit 1 ;;
esac
