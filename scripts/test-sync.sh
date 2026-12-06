#!/usr/bin/env bash
# Test scripts/sync.sh — a bare "origin" and two clones acting as two machines.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/scripts/sync.sh"
FIXTURE="$(mktemp -d "${TMPDIR:-/tmp}/sync-test.XXXXXX")"
trap 'rm -rf "$FIXTURE"' EXIT

RESOLVED_LINE="sync: BOARD.md conflict resolved — regenerate BOARD.md"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_eq() {
  local got="$1" expected="$2" msg="$3"
  [[ "$got" == "$expected" ]] || fail "$msg (got '$got', expected '$expected')"
}

configure() {
  git -C "$1" config user.email "test@example.com"
  git -C "$1" config user.name "Test"
}

# make_pair NAME → $FIXTURE/NAME/{origin.git,a,b}, both clones on main with one shared commit
make_pair() {
  local dir="$FIXTURE/$1"
  mkdir -p "$dir"
  git init -q --bare -b main "$dir/origin.git"
  git clone -q "$dir/origin.git" "$dir/a" 2>/dev/null
  configure "$dir/a"
  git -C "$dir/a" checkout -q -b main 2>/dev/null || true
  mkdir -p "$dir/a/tasks/process"
  printf 'board v1\n' > "$dir/a/BOARD.md"
  printf 'task line 1\ntask line 2\n' > "$dir/a/tasks/process/001-x.md"
  git -C "$dir/a" add -A
  git -C "$dir/a" commit -q -m "seed"
  git -C "$dir/a" push -q origin main
  git clone -q "$dir/origin.git" "$dir/b"
  configure "$dir/b"
}

commit_file() {
  local repo="$1" file="$2" content="$3" msg="$4"
  mkdir -p "$(dirname "$repo/$file")"
  printf '%s\n' "$content" > "$repo/$file"
  git -C "$repo" add -A
  git -C "$repo" commit -q -m "$msg"
}

# run_sync CMD [ARGS...] → sets STATUS, OUT, ERR
run_sync() {
  set +e
  bash "$SCRIPT" "$@" >"$FIXTURE/out" 2>"$FIXTURE/err"
  STATUS=$?
  set -e
  OUT="$(cat "$FIXTURE/out")"
  ERR="$(cat "$FIXTURE/err")"
}

no_rebase_in_progress() {
  local gitdir
  gitdir="$(git -C "$1" rev-parse --git-dir)"
  [[ "$gitdir" != /* ]] && gitdir="$1/$gitdir"
  [[ ! -d "$gitdir/rebase-merge" && ! -d "$gitdir/rebase-apply" ]]
}

# --- usage: no subcommand → exit 1 ---
run_sync
assert_eq "$STATUS" "1" "usage: no subcommand should exit 1"

# --- not_git: root is not a git repo → exit 1 ---
mkdir -p "$FIXTURE/not-git"
run_sync pull "$FIXTURE/not-git"
assert_eq "$STATUS" "1" "not_git: pull should exit 1"

# --- no_origin: both subcommands are silent no-ops ---
solo="$FIXTURE/solo"
git init -q -b main "$solo"
configure "$solo"
commit_file "$solo" README "x" "init"
before="$(git -C "$solo" rev-parse HEAD)"
run_sync pull "$solo"
assert_eq "$STATUS" "0" "no_origin: pull should exit 0"
run_sync push "$solo"
assert_eq "$STATUS" "0" "no_origin: push should exit 0"
assert_eq "$(git -C "$solo" rev-parse HEAD)" "$before" "no_origin: HEAD unchanged"

# --- push_then_pull ---
make_pair p1
a="$FIXTURE/p1/a"; b="$FIXTURE/p1/b"
commit_file "$a" tasks/process/002-y.md "new task" "add 002"
run_sync push "$a"
assert_eq "$STATUS" "0" "push_then_pull: push should exit 0"
run_sync pull "$b"
assert_eq "$STATUS" "0" "push_then_pull: pull should exit 0"
[[ -f "$b/tasks/process/002-y.md" ]] || fail "push_then_pull: b should have 002-y.md"

# --- board_only_conflict ---
make_pair p2
a="$FIXTURE/p2/a"; b="$FIXTURE/p2/b"
commit_file "$a" BOARD.md "board from a" "a board"
git -C "$a" push -q origin main
commit_file "$b" BOARD.md "board from b" "b board"
run_sync pull "$b"
assert_eq "$STATUS" "0" "board_only_conflict: pull should exit 0 ($ERR)"
[[ "$OUT" == *"$RESOLVED_LINE"* ]] || fail "board_only_conflict: stdout should contain resolved line (got '$OUT')"
no_rebase_in_progress "$b" || fail "board_only_conflict: rebase still in progress"
subjects="$(git -C "$b" log --format=%s)"
[[ $'\n'"$subjects"$'\n' == *$'\n'"a board"$'\n'* ]] || fail "board_only_conflict: a's commit missing"
[[ $'\n'"$subjects"$'\n' == *$'\n'"b board"$'\n'* ]] || fail "board_only_conflict: b's commit missing"

# --- board_only_conflict_multi ---
make_pair p3
a="$FIXTURE/p3/a"; b="$FIXTURE/p3/b"
commit_file "$a" BOARD.md "board from a" "a board"
git -C "$a" push -q origin main
commit_file "$b" BOARD.md "board from b 1" "b board 1"
commit_file "$b" BOARD.md "board from b 2" "b board 2"
run_sync pull "$b"
assert_eq "$STATUS" "0" "board_only_conflict_multi: pull should exit 0 ($ERR)"
no_rebase_in_progress "$b" || fail "board_only_conflict_multi: rebase still in progress"
assert_eq "$(git -C "$b" rev-list --count HEAD)" "4" "board_only_conflict_multi: seed + a + 2 b commits"

# --- task_conflict ---
make_pair p4
a="$FIXTURE/p4/a"; b="$FIXTURE/p4/b"
commit_file "$a" tasks/process/001-x.md "a edit" "a task"
git -C "$a" push -q origin main
commit_file "$b" tasks/process/001-x.md "b edit" "b task"
before="$(git -C "$b" rev-parse HEAD)"
run_sync pull "$b"
assert_eq "$STATUS" "3" "task_conflict: pull should exit 3"
no_rebase_in_progress "$b" || fail "task_conflict: rebase should be aborted"
assert_eq "$(git -C "$b" rev-parse HEAD)" "$before" "task_conflict: HEAD back to pre-pull"
[[ "$ERR" == *"tasks/process/001-x.md"* ]] || fail "task_conflict: stderr should list the file (got '$ERR')"

# --- mixed_conflict ---
make_pair p5
a="$FIXTURE/p5/a"; b="$FIXTURE/p5/b"
printf 'board a\n' > "$a/BOARD.md"
commit_file "$a" tasks/process/001-x.md "a edit" "a both"
git -C "$a" push -q origin main
printf 'board b\n' > "$b/BOARD.md"
commit_file "$b" tasks/process/001-x.md "b edit" "b both"
before="$(git -C "$b" rev-parse HEAD)"
run_sync pull "$b"
assert_eq "$STATUS" "3" "mixed_conflict: pull should exit 3"
no_rebase_in_progress "$b" || fail "mixed_conflict: rebase should be aborted"
assert_eq "$(git -C "$b" rev-parse HEAD)" "$before" "mixed_conflict: HEAD back to pre-pull"

# --- unreachable origin ---
make_pair p6
b="$FIXTURE/p6/b"
git -C "$b" remote set-url origin "$FIXTURE/missing.git"
commit_file "$b" BOARD.md "offline" "offline change"
run_sync pull "$b"
assert_eq "$STATUS" "0" "unreachable: pull should exit 0"
[[ "$ERR" == sync:* ]] || fail "unreachable: pull stderr should start with 'sync:' (got '$ERR')"
run_sync push "$b"
assert_eq "$STATUS" "0" "unreachable: push should exit 0"
[[ "$ERR" == sync:* ]] || fail "unreachable: push stderr should start with 'sync:' (got '$ERR')"

# --- autostash: uncommitted edit survives pull ---
make_pair p7
a="$FIXTURE/p7/a"; b="$FIXTURE/p7/b"
commit_file "$a" tasks/process/002-y.md "unrelated" "a unrelated"
git -C "$a" push -q origin main
printf 'local uncommitted edit\n' >> "$b/tasks/process/001-x.md"
run_sync pull "$b"
assert_eq "$STATUS" "0" "autostash: pull should exit 0 ($ERR)"
grep -q "local uncommitted edit" "$b/tasks/process/001-x.md" || fail "autostash: edit lost"
[[ -f "$b/tasks/process/002-y.md" ]] || fail "autostash: pulled file missing"

# --- detached HEAD ---
make_pair p8
b="$FIXTURE/p8/b"
git -C "$b" checkout -q --detach
before="$(git -C "$b" rev-parse HEAD)"
run_sync pull "$b"
assert_eq "$STATUS" "0" "detached: pull should exit 0"
[[ -n "$ERR" ]] || fail "detached: pull should warn"
run_sync push "$b"
assert_eq "$STATUS" "0" "detached: push should exit 0"
[[ -n "$ERR" ]] || fail "detached: push should warn"
assert_eq "$(git -C "$b" rev-parse HEAD)" "$before" "detached: HEAD unchanged"

# --- rebase already in progress → exit 3, rebase left alone ---
make_pair p9
a="$FIXTURE/p9/a"; b="$FIXTURE/p9/b"
commit_file "$a" tasks/process/001-x.md "a edit" "a task"
git -C "$a" push -q origin main
commit_file "$b" tasks/process/001-x.md "b edit" "b task"
git -C "$b" pull -q --rebase origin main >/dev/null 2>&1 || true
no_rebase_in_progress "$b" && fail "rebase_in_progress: setup should leave a stopped rebase"
run_sync pull "$b"
assert_eq "$STATUS" "3" "rebase_in_progress: pull should exit 3"
no_rebase_in_progress "$b" && fail "rebase_in_progress: rebase should be left in progress"

# --- branch with no counterpart on origin ---
make_pair p10
b="$FIXTURE/p10/b"
git -C "$b" checkout -q -b feature
commit_file "$b" BOARD.md "feature board" "feature"
before="$(git -C "$b" rev-parse HEAD)"
run_sync pull "$b"
assert_eq "$STATUS" "0" "no_remote_branch: pull should exit 0"
assert_eq "$(git -C "$b" rev-parse HEAD)" "$before" "no_remote_branch: pull is a no-op"
run_sync push "$b"
assert_eq "$STATUS" "0" "no_remote_branch: push should exit 0"
[[ -n "$(git -C "$b" ls-remote --heads origin feature)" ]] || fail "no_remote_branch: push should create origin/feature"

# --- autostash_conflict: uncommitted edit clashes with origin → exit 3, not silent ---
make_pair p11
a="$FIXTURE/p11/a"; b="$FIXTURE/p11/b"
commit_file "$a" tasks/process/001-x.md "a edit" "a task"
git -C "$a" push -q origin main
printf 'b uncommitted\n' > "$b/tasks/process/001-x.md"
run_sync pull "$b"
assert_eq "$STATUS" "3" "autostash_conflict: pull should exit 3"
[[ "$ERR" == *"tasks/process/001-x.md"* ]] || fail "autostash_conflict: stderr should list the file (got '$ERR')"
[[ "$ERR" == *"stash"* ]] || fail "autostash_conflict: stderr should say the changes are in git stash (got '$ERR')"

# --- untracked_collision: pull fails while origin is reachable → exit 3, not "offline" ---
make_pair p12
a="$FIXTURE/p12/a"; b="$FIXTURE/p12/b"
commit_file "$a" tasks/process/002-y.md "from a" "a 002"
git -C "$a" push -q origin main
printf 'untracked in b\n' > "$b/tasks/process/002-y.md"
run_sync pull "$b"
assert_eq "$STATUS" "3" "untracked_collision: pull should exit 3"
[[ "$ERR" != *offline* ]] || fail "untracked_collision: must not claim offline (got '$ERR')"

# --- cherry_pick_in_progress → exit 3 ---
make_pair p13
a="$FIXTURE/p13/a"; b="$FIXTURE/p13/b"
git -C "$b" checkout -q -b side
commit_file "$b" tasks/process/001-x.md "side edit" "side"
git -C "$b" checkout -q main
commit_file "$b" tasks/process/001-x.md "main edit" "main"
git -C "$b" cherry-pick side >/dev/null 2>&1 || true
[[ -f "$(git -C "$b" rev-parse --absolute-git-dir)/CHERRY_PICK_HEAD" ]] || fail "cherry_pick_in_progress: setup should leave a stopped cherry-pick"
run_sync pull "$b"
assert_eq "$STATUS" "3" "cherry_pick_in_progress: pull should exit 3"

# --- board_modify_delete: BOARD.md deleted locally, changed on origin → abort, exit 3 ---
make_pair p14
a="$FIXTURE/p14/a"; b="$FIXTURE/p14/b"
commit_file "$a" BOARD.md "board from a" "a board"
git -C "$a" push -q origin main
git -C "$b" rm -q BOARD.md
git -C "$b" commit -q -m "b deletes board"
before="$(git -C "$b" rev-parse HEAD)"
run_sync pull "$b"
assert_eq "$STATUS" "3" "board_modify_delete: pull should exit 3"
no_rebase_in_progress "$b" || fail "board_modify_delete: rebase should be aborted"
assert_eq "$(git -C "$b" rev-parse HEAD)" "$before" "board_modify_delete: HEAD back to pre-pull"

# --- duplicate_ids: two machines created the same ID offline → exit 3 after pull ---
make_pair p15
a="$FIXTURE/p15/a"; b="$FIXTURE/p15/b"
commit_file "$a" tasks/process/002-foo.md $'---\nid: "002"\n---' "a 002"
git -C "$a" push -q origin main
commit_file "$b" tasks/testing/002-bar.md $'---\nid: "002"\n---' "b 002"
run_sync pull "$b"
assert_eq "$STATUS" "3" "duplicate_ids: pull should exit 3"
[[ "$ERR" == *"002"* && "$ERR" == *"002-foo.md"* && "$ERR" == *"002-bar.md"* ]] \
  || fail "duplicate_ids: stderr should name the ID and both files (got '$ERR')"

# --- opt_out: git config kaizen.sync false → both subcommands are no-ops ---
make_pair p16
a="$FIXTURE/p16/a"; b="$FIXTURE/p16/b"
git -C "$b" config kaizen.sync false
commit_file "$a" tasks/process/002-y.md "from a" "a 002"
git -C "$a" push -q origin main
run_sync pull "$b"
assert_eq "$STATUS" "0" "opt_out: pull should exit 0"
[[ ! -f "$b/tasks/process/002-y.md" ]] || fail "opt_out: pull should not fetch"
commit_file "$b" BOARD.md "b local" "b local"
run_sync push "$b"
assert_eq "$STATUS" "0" "opt_out: push should exit 0"
[[ "$(git -C "$b" ls-remote origin refs/heads/main | cut -f1)" != "$(git -C "$b" rev-parse HEAD)" ]] \
  || fail "opt_out: push should not send commits"

echo "OK: test-sync"
