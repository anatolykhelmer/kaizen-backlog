#!/usr/bin/env bash
# Test scripts/update-engine.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/scripts/update-engine.sh"
FIXTURE="$(mktemp -d "${TMPDIR:-/tmp}/update-engine-test.XXXXXX")"
trap 'rm -rf "$FIXTURE"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

assert_eq() {
  local got="$1" expected="$2" msg="$3"
  [[ "$got" == "$expected" ]] || fail "$msg (got '$got', expected '$expected')"
}

git_init() {
  git init -q "$1"
  git -C "$1" config user.email "test@example.com"
  git -C "$1" config user.name "Test"
  git -C "$1" checkout -q -b main
}

# --- not a git repo → exit 1 ---
not_git="$(mktemp -d "$FIXTURE/not-git.XXXXXX")"
cp "$SCRIPT" "$not_git/update-engine.sh"
chmod +x "$not_git/update-engine.sh"
set +e
(cd "$not_git" && bash ./update-engine.sh) >/dev/null 2>"$FIXTURE/not-git.err"
status=$?
set -e
assert_eq "$status" "1" "not a git repo should exit 1"

# --- git repo without upstream and without UPSTREAM_URL → exit 1 ---
no_up="$FIXTURE/no-upstream"
git_init "$no_up"
touch "$no_up/README"
git -C "$no_up" add README
git -C "$no_up" commit -q -m "init"
cp "$SCRIPT" "$no_up/update-engine.sh"
chmod +x "$no_up/update-engine.sh"
set +e
(cd "$no_up" && bash ./update-engine.sh) >/dev/null 2>"$FIXTURE/no-up.err"
status=$?
set -e
assert_eq "$status" "1" "missing upstream remote should exit 1"

# --- fake upstream + user clone ---
upstream="$FIXTURE/upstream.git"
git_init "$upstream"

mkdir -p "$upstream/.cursor/skills/procedures" \
  "$upstream/.cursor/rules" \
  "$upstream/.claude/skills" \
  "$upstream/templates" \
  "$upstream/scripts" \
  "$upstream/tasks/process"

cat > "$upstream/ENGINE_MANIFEST" <<'EOF'
ENGINE_MANIFEST
.cursor/skills/procedures/
.cursor/rules/procedures.mdc
.claude/skills/procedures
templates/task.md
scripts/update-engine.sh
EOF

echo "ENGINE_MARKER=upstream-v2" > "$upstream/.cursor/skills/procedures/SKILL.md"
echo "rule-v2" > "$upstream/.cursor/rules/procedures.mdc"
ln -sfn ../../.cursor/skills/procedures "$upstream/.claude/skills/procedures"
echo "template-v2" > "$upstream/templates/task.md"
# The script under test is copied into upstream as the "new" engine script
cp "$SCRIPT" "$upstream/scripts/update-engine.sh"
chmod +x "$upstream/scripts/update-engine.sh"

git -C "$upstream" add -A
git -C "$upstream" commit -q -m "engine v2"

user="$FIXTURE/user"
git_init "$user"
mkdir -p "$user/.cursor/skills/procedures" \
  "$user/.cursor/rules" \
  "$user/.claude/skills" \
  "$user/templates" \
  "$user/scripts" \
  "$user/tasks/process"

echo "ENGINE_MARKER=old" > "$user/.cursor/skills/procedures/SKILL.md"
echo "rule-old" > "$user/.cursor/rules/procedures.mdc"
ln -sfn ../../.cursor/skills/procedures "$user/.claude/skills/procedures"
echo "template-old" > "$user/templates/task.md"
cp "$SCRIPT" "$user/scripts/update-engine.sh"
chmod +x "$user/scripts/update-engine.sh"

cat > "$user/ENGINE_MANIFEST" <<'EOF'
ENGINE_MANIFEST
.cursor/skills/procedures/
.cursor/rules/procedures.mdc
.claude/skills/procedures
templates/task.md
scripts/update-engine.sh
EOF

echo "USER_TASK_BODY" > "$user/tasks/process/001-keep-me.md"

git -C "$user" add -A
git -C "$user" commit -q -m "user instance with old engine"
git -C "$user" remote add upstream "$upstream"

# dirty engine without --force → exit 2
echo "local-dirty" >> "$user/.cursor/skills/procedures/SKILL.md"
set +e
(cd "$user" && bash ./scripts/update-engine.sh) >/dev/null 2>"$FIXTURE/dirty.err"
status=$?
set -e
assert_eq "$status" "2" "dirty engine without --force should exit 2"

# --force should succeed and replace engine, keep the user task
(cd "$user" && bash ./scripts/update-engine.sh --force) >/dev/null

grep -q "ENGINE_MARKER=upstream-v2" "$user/.cursor/skills/procedures/SKILL.md" \
  || fail "skill was not updated from upstream"
grep -q "USER_TASK_BODY" "$user/tasks/process/001-keep-me.md" \
  || fail "user task content was lost"
test -f "$user/tasks/process/001-keep-me.md" \
  || fail "user task file missing after update"

if git -C "$user" status --porcelain -- "tasks/process/001-keep-me.md" | grep -q '^D'; then
  fail "user task was staged as deleted"
fi

# clean run: reset user engine to old, commit, update without --force
echo "ENGINE_MARKER=old" > "$user/.cursor/skills/procedures/SKILL.md"
git -C "$user" add -A
git -C "$user" commit -q -m "revert skill to old"
(cd "$user" && bash ./scripts/update-engine.sh) >/dev/null
grep -q "ENGINE_MARKER=upstream-v2" "$user/.cursor/skills/procedures/SKILL.md" \
  || fail "clean update did not pull upstream skill"
grep -q "USER_TASK_BODY" "$user/tasks/process/001-keep-me.md" \
  || fail "user task content was lost on clean update"

echo "PASS"
