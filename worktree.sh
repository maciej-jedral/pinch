#!/usr/bin/env bash
# Parallel workspaces (spec 0011, ADR 0006): a git worktree of pinch under
# .claude/worktrees/<name>, its own submodule checkouts and its own Docker stack.
#
#   ./worktree.sh new <name>     create a workspace (run in the main checkout)
#   ./worktree.sh list           show the workspaces, their ports, branches and stacks
#   ./worktree.sh rm <name>      remove a workspace; refuses if work would be lost
#   ./worktree.sh rm --force <name>   remove it anyway (for the user only)
set -euo pipefail

submodules=(backend frontend terraform)
feature_submodules=(backend frontend)

die() {
  echo "worktree.sh: $*" >&2
  exit 1
}

# The main checkout: the folder that holds the common .git directory.
main_root() {
  local common
  common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || die "not inside the pinch repository"
  dirname "$common"
}

main=$(main_root)
worktrees_dir="$main/.claude/worktrees"

env_value() { # <file> <key>
  sed -n "s/^$2=//p" "$1" 2>/dev/null | tail -n 1
}

workspace_names() {
  git -C "$main" worktree list --porcelain | sed -n "s|^worktree $worktrees_dir/||p"
}

usage() {
  sed -n '5,8p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 1
}

# ---------------------------------------------------------------- new

cmd_new() {
  [ $# -eq 1 ] || usage
  local name=$1
  local here
  here=$(git rev-parse --show-toplevel 2>/dev/null) || die "not inside the pinch repository"
  [ "$here" = "$main" ] || die "run 'new' in the main checkout ($main), not in a workspace"

  [[ $name =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "'$name' is not a valid name: use lowercase letters, digits and '-'"
  git check-ref-format --branch "worktree-$name" > /dev/null 2>&1 || die "'$name' is not a valid branch name"

  local wt="$worktrees_dir/$name"
  [ ! -e "$wt" ] || die "'$name' already exists at $wt"
  ! git -C "$main" show-ref --verify --quiet "refs/heads/worktree-$name" || die "branch worktree-$name already exists in pinch"
  local m
  for m in "${feature_submodules[@]}"; do
    ! git -C "$main/$m" show-ref --verify --quiet "refs/heads/$name" || die "branch $name already exists in $m/"
    [ -z "$(git -C "$main/$m" ls-remote --heads origin "$name")" ] || die "branch $name already exists on GitHub in $m/"
  done

  # Ports: the lowest pair 8000+N/3000+N, N >= 1, that no other workspace uses.
  local taken=" " other
  while read -r other; do
    [ -n "$other" ] || continue
    taken+="$(env_value "$worktrees_dir/$other/.env" BACKEND_PORT) $(env_value "$worktrees_dir/$other/.env" FRONTEND_PORT) "
  done < <(workspace_names)
  local n=1
  while [[ $taken == *" $((8000 + n)) "* || $taken == *" $((3000 + n)) "* ]]; do n=$((n + 1)); done
  local backend_port=$((8000 + n)) frontend_port=$((3000 + n))

  # From here on a failure or an interrupt takes everything made so far away again.
  created=false
  cleanup_new() {
    local code=$?
    trap - EXIT INT TERM
    if [ "$created" != true ]; then
      echo "==> Setup of '$name' failed; removing what was made" >&2
      if [ -f "$wt/.env" ] && [ "$(env_value "$wt/.env" COMPOSE_PROJECT_NAME)" = "pinch-$name" ]; then
        (cd "$wt" && docker compose down -v --remove-orphans > /dev/null 2>&1) || true
      fi
      git -C "$main" worktree remove --force --force "$wt" > /dev/null 2>&1 || rm -rf "$wt"
      git -C "$main" worktree prune
      git -C "$main" branch -D "worktree-$name" > /dev/null 2>&1 || true
      [ "$code" -ne 0 ] || code=1
    fi
    exit "$code"
  }
  trap cleanup_new EXIT
  trap 'exit 130' INT TERM

  echo "==> Creating worktree $wt on branch worktree-$name"
  git -C "$main" worktree add -b "worktree-$name" "$wt" main

  echo "==> Initializing the submodules at the commits pinch points to"
  git -C "$wt" submodule update --init --recursive

  for m in "${submodules[@]}"; do
    local key value
    for key in user.name user.email; do
      if value=$(git -C "$main/$m" config --local "$key"); then
        git -C "$wt/$m" config "$key" "$value"
      fi
    done
  done

  for m in "${feature_submodules[@]}"; do
    echo "==> Creating branch $name in $m/ from origin/main"
    git -C "$wt/$m" fetch --quiet origin main
    git -C "$wt/$m" switch --quiet --no-track -c "$name" origin/main
  done

  local f
  for f in backend/.env.dev.local frontend/.env.local; do
    if [ -f "$main/$f" ]; then
      echo "==> Copying $f from the main checkout"
      cp "$main/$f" "$wt/$f"
    fi
  done

  echo "==> Writing .env (ports $backend_port/$frontend_port)"
  printf 'COMPOSE_PROJECT_NAME=pinch-%s\nBACKEND_PORT=%s\nFRONTEND_PORT=%s\n' \
    "$name" "$backend_port" "$frontend_port" > "$wt/.env"

  (cd "$wt" && PINCH_SKIP_SUBMODULES=1 ./install.sh)

  created=true
  trap - EXIT INT TERM
  cat <<EOF

Workspace '$name' is ready at $wt
  branches: worktree-$name in pinch, $name in backend/ and frontend/
  frontend -> http://localhost:$frontend_port
  backend  -> http://localhost:$backend_port/api/meals
EOF
}

# ---------------------------------------------------------------- list

cmd_list() {
  [ $# -eq 0 ] || usage
  local name wt any=false
  printf '%-20s %-11s %-42s %s\n' NAME PORTS BRANCHES STACK
  while read -r name; do
    [ -n "$name" ] || continue
    any=true
    wt="$worktrees_dir/$name"
    local ports branches stack running
    ports="$(env_value "$wt/.env" BACKEND_PORT)/$(env_value "$wt/.env" FRONTEND_PORT)"
    branches="backend:$(git -C "$wt/backend" branch --show-current 2>/dev/null || echo '?')"
    branches+=" frontend:$(git -C "$wt/frontend" branch --show-current 2>/dev/null || echo '?')"
    running=$(cd "$wt" && docker compose ps --status running --services 2>/dev/null | grep -c . || true)
    if [ "$running" -gt 0 ]; then stack="running ($running)"; else stack="stopped"; fi
    printf '%-20s %-11s %-42s %s\n' "$name" "$ports" "$branches" "$stack"
  done < <(workspace_names)
  [ "$any" = true ] || echo "(no workspaces)"
}

# ---------------------------------------------------------------- rm

# Prints what would be lost in one checkout, nothing when it is safe.
unsaved_work() { # <dir> <label> [--ignore-submodules]
  local dir=$1 label=$2 status commits
  if [ "${3:-}" = --ignore-submodules ]; then
    status=$(git -C "$dir" status --porcelain --ignore-submodules=all)
  else
    status=$(git -C "$dir" status --porcelain)
  fi
  [ -z "$status" ] || printf '%s has uncommitted or untracked files:\n%s\n' "$label" "$status"
  [ "${3:-}" = --ignore-submodules ] && return 0
  commits=$(git -C "$dir" log --oneline HEAD --branches --not --remotes)
  [ -z "$commits" ] || printf '%s has commits that are neither pushed nor in origin/main:\n%s\n' "$label" "$commits"
}

cmd_rm() {
  local force=false
  if [ "${1:-}" = --force ]; then
    force=true
    shift
  fi
  [ $# -eq 1 ] || usage
  local name=$1 wt="$worktrees_dir/$1"
  [[ $name =~ ^[a-z0-9][a-z0-9-]*$ ]] || die "'$name' is not a workspace name"
  grep -qx "$name" <<<"$(workspace_names)" || die "no workspace '$name' (see ./worktree.sh list)"
  [ "$wt" != "$main" ] || die "refusing to touch the main checkout"

  if [ "$force" != true ]; then
    local lost
    lost=$(
      unsaved_work "$wt" "the worktree (pinch)" --ignore-submodules
      for m in "${submodules[@]}"; do
        [ -e "$wt/$m/.git" ] || continue
        unsaved_work "$wt/$m" "$m/"
      done
    )
    if [ -n "$lost" ]; then
      printf 'worktree.sh: not removing %s; this would be lost:\n%s\n' "$name" "$lost" >&2
      exit 1
    fi
  fi

  cd "$main"
  if [ -f "$wt/.env" ] && [ "$(env_value "$wt/.env" COMPOSE_PROJECT_NAME)" = "pinch-$name" ]; then
    echo "==> Stopping the stack pinch-$name and deleting its database volume"
    (cd "$wt" && docker compose down -v --remove-orphans)
  else
    echo "==> No .env naming pinch-$name; leaving Docker alone" >&2
  fi

  echo "==> Removing the worktree $wt"
  git worktree remove --force --force "$wt" 2> /dev/null || {
    # Git refuses some worktrees with submodules; the folder holds nothing to keep by now.
    rm -rf "$wt"
    git worktree prune
  }
  git branch -D "worktree-$name"
  echo "==> Removed '$name'. Branches pushed to GitHub stay there."
}

# ----------------------------------------------------------------

case "${1:-}" in
  new) shift; cmd_new "$@" ;;
  list) shift; cmd_list "$@" ;;
  rm) shift; cmd_rm "$@" ;;
  *) usage ;;
esac
