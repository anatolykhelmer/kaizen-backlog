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

# Opt-out per clone (e.g. the public template repo): git config kaizen.sync false
[[ "$(g config --bool --get kaizen.sync 2>/dev/null || true)" == "false" ]] && exit 0

GIT_DIR="$(g rev-parse --absolute-git-dir)"

operation_in_progress() {
  [[ -d "$GIT_DIR/rebase-merge" || -d "$GIT_DIR/rebase-apply" \
    || -f "$GIT_DIR/MERGE_HEAD" || -f "$GIT_DIR/CHERRY_PICK_HEAD" || -f "$GIT_DIR/REVERT_HEAD" ]]
}

rebase_in_progress() {
  [[ -d "$GIT_DIR/rebase-merge" || -d "$GIT_DIR/rebase-apply" ]]
}

first_line() {
  printf '%s\n' "$1" | grep -v '^[[:space:]]*$' | head -n 1
}

indent() {
  printf '%s\n' "$1" | sed 's/^/  /'
}

require_branch() {
  BRANCH="$(g symbolic-ref -q --short HEAD 2>/dev/null)" || {
    warn "detached HEAD — skipping $CMD. Check out a branch to sync."
    exit 0
  }
}

# Abort the stopped rebase (restores HEAD and any autostash) and exit 3.
abort_rebase() {
  local conflicts="$1" detail="$2"
  g rebase --abort >/dev/null 2>&1 || true
  {
    echo "sync: conflict with origin in:"
    if [[ -n "$conflicts" ]]; then
      indent "$conflicts"
    else
      echo "  ($detail)"
    fi
    echo "sync: rebase aborted; nothing changed. Resolve by hand: git -C \"$ROOT\" pull --rebase origin $BRANCH"
  } >&2
  exit 3
}

# Print "id<TAB>path" for every task file that has an id in its frontmatter.
task_ids() {
  [[ -d "$ROOT/tasks" ]] || return 0
  local file id
  while IFS= read -r -d '' file; do
    id="$(awk '
      NR == 1 && $0 != "---" { exit }
      NR > 1 && $0 == "---" { exit }
      /^id:/ { v = $0; sub(/^id:[[:space:]]*/, "", v); gsub(/["\047[:space:]]/, "", v); print v; exit }
    ' "$file")"
    [[ -n "$id" ]] && printf '%s\t%s\n' "$id" "${file#"$ROOT"/}"
  done < <(find "$ROOT/tasks" -type f -name '*.md' -print0)
  return 0
}

# Checks after the rebase finished. Exit 3 if the tree is not safe to work on.
after_pull() {
  local unmerged dups
  unmerged="$(g -c core.quotePath=false diff --name-only --diff-filter=U)"
  if [[ -n "$unmerged" ]]; then
    {
      echo "sync: your uncommitted changes conflict with origin in:"
      indent "$unmerged"
      echo "sync: your changes are kept in git stash (git -C \"$ROOT\" stash list). Resolve the conflict markers, then git stash drop."
    } >&2
    exit 3
  fi

  dups="$(task_ids | awk -F '\t' '
    { n[$1]++; files[$1] = files[$1] "\n  " $2 }
    END { for (id in n) if (n[id] > 1) print "ID " id ":" files[id] }
  ')"
  if [[ -n "$dups" ]]; then
    {
      echo "sync: duplicate task IDs after pull (tasks created on two machines offline):"
      indent "$dups"
      echo "sync: renumber one of each pair to the next free ID before continuing."
    } >&2
    exit 3
  fi
}

do_pull() {
  # Checked before the branch: a stopped rebase also detaches HEAD.
  if operation_in_progress; then
    echo "sync: a rebase, merge, cherry-pick or revert is already in progress in $ROOT. Finish or abort it first." >&2
    exit 3
  fi
  require_branch

  local out status
  set +e
  out="$(g ls-remote --exit-code --heads origin "refs/heads/$BRANCH" 2>&1)"
  status=$?
  set -e
  if [[ $status -eq 2 ]]; then
    exit 0 # branch not on origin yet — nothing to pull
  elif [[ $status -ne 0 ]]; then
    warn "cannot reach origin — working offline ($(first_line "$out"))"
    exit 0
  fi

  local resolved=0 conflicts
  if ! out="$(GIT_EDITOR=true g pull -q --rebase --autostash origin "$BRANCH" 2>&1)"; then
    if ! rebase_in_progress; then
      # origin answered ls-remote a moment ago, so this is not a network problem.
      echo "sync: pull failed: $(first_line "$out")" >&2
      echo "sync: nothing changed. Fix the cause, then run the kaizen operation again." >&2
      exit 3
    fi

    while rebase_in_progress; do
      conflicts="$(g -c core.quotePath=false diff --name-only --diff-filter=U)"
      [[ "$conflicts" == "BOARD.md" ]] || abort_rebase "$conflicts" "rebase stopped: $(first_line "$out")"
      { g checkout -q --theirs BOARD.md && g add BOARD.md; } >/dev/null 2>&1 \
        || abort_rebase "BOARD.md" "BOARD.md changed on one side and deleted on the other"
      resolved=1
      out="$(GIT_EDITOR=true g rebase --continue 2>&1)" || true
    done
  fi

  after_pull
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
