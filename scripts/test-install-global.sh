#!/usr/bin/env bash
# Test scripts/install-global.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$ROOT/scripts/install-global.sh"
FIXTURE="$(mktemp -d "${TMPDIR:-/tmp}/install-global-test.XXXXXX")"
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

# Every install lands in a fake HOME
export HOME="$FIXTURE/home"
mkdir -p "$HOME"

# --- not a git repo → exit 1 ---
not_git="$(mktemp -d "$FIXTURE/not-git.XXXXXX")"
cp "$SCRIPT" "$not_git/install-global.sh"
chmod +x "$not_git/install-global.sh"
set +e
(cd "$not_git" && bash ./install-global.sh) >/dev/null 2>&1
status=$?
set -e
assert_eq "$status" "1" "not a git repo should exit 1"

# --- git repo without ENGINE_MANIFEST → exit 1 ---
no_manifest="$FIXTURE/no-manifest"
git_init "$no_manifest"
touch "$no_manifest/README"
git -C "$no_manifest" add README
git -C "$no_manifest" commit -q -m "init"
set +e
(cd "$no_manifest" && bash "$SCRIPT") >/dev/null 2>&1
status=$?
set -e
assert_eq "$status" "1" "missing ENGINE_MANIFEST should exit 1"

# --- backlog clone fixture ---
backlog="$FIXTURE/backlog"
git_init "$backlog"
mkdir -p "$backlog/.cursor/skills/kaizen" "$backlog/scripts"
echo "SKILL_BODY" > "$backlog/.cursor/skills/kaizen/SKILL.md"
cat > "$backlog/ENGINE_MANIFEST" <<'EOF'
ENGINE_MANIFEST
.cursor/skills/kaizen/
scripts/install-global.sh
EOF
cp "$SCRIPT" "$backlog/scripts/install-global.sh"
chmod +x "$backlog/scripts/install-global.sh"
git -C "$backlog" add -A
git -C "$backlog" commit -q -m "backlog fixture"

# git may resolve symlinks in the toplevel (/private/var vs /var on macOS)
backlog_root="$(git -C "$backlog" rev-parse --show-toplevel)"
target="$backlog_root/.cursor/skills/kaizen"
pointer="$HOME/.config/kaizen-backlog/repo"

# --- fresh install creates both symlinks and the pointer ---
(cd "$backlog" && bash ./scripts/install-global.sh) >/dev/null
assert_eq "$(readlink "$HOME/.claude/skills/kaizen")" "$target" "claude symlink target"
assert_eq "$(readlink "$HOME/.cursor/skills/kaizen")" "$target" "cursor symlink target"
assert_eq "$(cat "$pointer")" "$backlog_root" "pointer file content"

# --- rerun is a no-op and succeeds ---
(cd "$backlog" && bash ./scripts/install-global.sh) >/dev/null
assert_eq "$(readlink "$HOME/.claude/skills/kaizen")" "$target" "claude symlink after rerun"
assert_eq "$(cat "$pointer")" "$backlog_root" "pointer content after rerun"

# --- foreign symlink → exit 2 without --force, left untouched ---
ln -sfn "$FIXTURE" "$HOME/.cursor/skills/kaizen"
set +e
(cd "$backlog" && bash ./scripts/install-global.sh) >/dev/null 2>&1
status=$?
set -e
assert_eq "$status" "2" "foreign symlink without --force should exit 2"
assert_eq "$(readlink "$HOME/.cursor/skills/kaizen")" "$FIXTURE" "foreign symlink untouched on refusal"

# --- --force replaces the foreign symlink ---
(cd "$backlog" && bash ./scripts/install-global.sh --force) >/dev/null
assert_eq "$(readlink "$HOME/.cursor/skills/kaizen")" "$target" "cursor symlink after --force"

# --- real directory in the way → exit 2 without --force, replaced with --force ---
rm "$HOME/.claude/skills/kaizen"
mkdir -p "$HOME/.claude/skills/kaizen"
echo "stale" > "$HOME/.claude/skills/kaizen/SKILL.md"
set +e
(cd "$backlog" && bash ./scripts/install-global.sh) >/dev/null 2>&1
status=$?
set -e
assert_eq "$status" "2" "real directory without --force should exit 2"
(cd "$backlog" && bash ./scripts/install-global.sh --force) >/dev/null
assert_eq "$(readlink "$HOME/.claude/skills/kaizen")" "$target" "claude symlink after --force over directory"

# --- unknown flag → exit 1 ---
set +e
(cd "$backlog" && bash ./scripts/install-global.sh --bogus) >/dev/null 2>&1
status=$?
set -e
assert_eq "$status" "1" "unknown flag should exit 1"

echo "PASS"
