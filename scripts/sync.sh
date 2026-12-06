#!/usr/bin/env bash
# Keep the backlog in sync with its `origin` remote (never `upstream`).
#   sync.sh pull [backlog-root]  — rebase local commits onto origin before a change
#   sync.sh push [backlog-root]  — push after a change
# Exit codes: 0 ok / no-op / soft failure (offline, auth, rejected push)
#             1 usage error or backlog root is not a git repository
#             3 conflict outside BOARD.md, or a rebase/merge is already in progress
# Never commits on its own.
set -euo pipefail

RESOLVED_LINE="sync: BOARD.md conflict resolved — regenerate BOARD.md"

die() {
  echo "sync: $*" >&2
  exit 1
}

warn() {
  echo "sync: $*" >&2
}

usage() {
  die "usage: $0 {pull|push} [backlog-root]"
}

CMD="${1:-}"
[[ "$CMD" == "pull" || "$CMD" == "push" ]] || usage

ARG_ROOT="${2:-.}"
ROOT="$(git -C "$ARG_ROOT" rev-parse --show-toplevel 2>/dev/null)" \
  || die "not a git repository: $ARG_ROOT"

g() {
  git -C "$ROOT" "$@"
}

# No origin → nothing to sync.
g remote get-url origin >/dev/null 2>&1 || exit 0

GIT_DIR="$(g rev-parse --absolute-git-dir)"

operation_in_progress() {
  [[ -d "$GIT_DIR/rebase-merge" || -d "$GIT_DIR/rebase-apply" || -f "$GIT_DIR/MERGE_HEAD" ]]
}

rebase_in_progress() {
  [[ -d "$GIT_DIR/rebase-merge" || -d "$GIT_DIR/rebase-apply" ]]
}

first_line() {
  printf '%s\n' "$1" | grep -v '^[[:space:]]*$' | head -n 1
}

require_branch() {
  BRANCH="$(g symbolic-ref -q --short HEAD 2>/dev/null)" || {
    warn "detached HEAD — skipping $CMD. Check out a branch to sync."
    exit 0
  }
}

do_pull() {
  # Checked before the branch: a stopped rebase also detaches HEAD.
  if operation_in_progress; then
    echo "sync: a rebase or merge is already in progress in $ROOT. Finish or abort it first." >&2
    exit 3
  fi
  require_branch

  local out status
  set +e
  out="$(g ls-remote --exit-code --heads origin "$BRANCH" 2>&1)"
  status=$?
  set -e
  if [[ $status -eq 2 ]]; then
    exit 0 # branch not on origin yet — nothing to pull
  elif [[ $status -ne 0 ]]; then
    warn "cannot reach origin — working offline ($(first_line "$out"))"
    exit 0
  fi

  if out="$(GIT_EDITOR=true g pull -q --rebase --autostash origin "$BRANCH" 2>&1)"; then
    exit 0
  fi

  if ! rebase_in_progress; then
    warn "pull failed — working offline ($(first_line "$out"))"
    exit 0
  fi

  local resolved=0 conflicts
  while rebase_in_progress; do
    conflicts="$(g diff --name-only --diff-filter=U)"
    if [[ "$conflicts" != "BOARD.md" ]]; then
      g rebase --abort >/dev/null 2>&1 || true
      {
        echo "sync: conflict with origin in:"
        if [[ -n "$conflicts" ]]; then
          printf '  %s\n' $conflicts
        else
          echo "  (rebase stopped without conflicted files: $(first_line "$out"))"
        fi
        echo "sync: rebase aborted; nothing changed. Resolve by hand: git -C \"$ROOT\" pull --rebase origin $BRANCH"
      } >&2
      exit 3
    fi
    g checkout -q --theirs BOARD.md
    g add BOARD.md
    resolved=1
    out="$(GIT_EDITOR=true g rebase --continue 2>&1)" || true
  done

  [[ $resolved -eq 1 ]] && echo "$RESOLVED_LINE"
  exit 0
}

do_push() {
  local out
  require_branch
  if out="$(g push -q origin HEAD 2>&1)"; then
    exit 0
  fi
  warn "push failed — $(first_line "$out")"
  if [[ "$out" == *rejected* || "$out" == *non-fast-forward* ]]; then
    warn "run the kaizen operation again to pull and retry"
  fi
  exit 0
}

case "$CMD" in
  pull) do_pull ;;
  push) do_push ;;
esac
