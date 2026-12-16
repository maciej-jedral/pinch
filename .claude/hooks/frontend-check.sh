#!/usr/bin/env bash
# Stop: run typecheck and lint on the frontend when its source files have uncommitted changes.
# Errors block the stop and go back to Claude once; stop_hook_active prevents a loop.
# Skips when the stack is down. Tests are left to CI.
set -u
input=$(cat)
[ "$(jq -r '.stop_hook_active // false' <<<"$input")" = true ] && exit 0
root="${CLAUDE_PROJECT_DIR:-$(pwd)}"
cd "$root" || exit 0
[ -n "$(git -C frontend status --porcelain -- '*.ts' '*.tsx' '*.js' '*.mjs' 2>/dev/null)" ] || exit 0
docker compose ps --status running --services 2>/dev/null | grep -qx frontend || exit 0
fail=""
for script in typecheck lint; do
  if ! out=$(docker compose exec -T frontend npm run -s "$script" 2>&1); then
    fail+=$'\n'"== npm run $script"$'\n'"$out"
  fi
done
[ -z "$fail" ] && exit 0
printf 'Frontend checks failed; fix them before finishing:%s\n' "$fail" >&2
exit 2
