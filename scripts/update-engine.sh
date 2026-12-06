#!/usr/bin/env bash
# Replace engine files from the template upstream. Does not touch tasks/ or BOARD.md.
# Does not commit — review the index and commit yourself.
set -euo pipefail

FORCE=0
if [[ "${1:-}" == "--force" ]]; then
  FORCE=1
elif [[ -n "${1:-}" ]]; then
  echo "Usage: $0 [--force]" >&2
  exit 1
fi

die() {
  echo "update-engine: $*" >&2
  exit 1
}

die_dirty() {
  echo "update-engine: $*" >&2
  exit 2
}

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not a git repository. Run this from a kaizen-backlog clone."
cd "$ROOT"

DEFAULT_PATHS=(
  ENGINE_MANIFEST
  .cursor/skills/kaizen/
  .cursor/rules/kaizen.mdc
  .claude/skills/kaizen
  templates/task.md
  scripts/update-engine.sh
  scripts/install-global.sh
  scripts/sync.sh
)

read_manifest() {
  local file="$1"
  local line
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    printf '%s\n' "$line"
  done < "$file"
}

engine_paths_from_local() {
  if [[ -f "$ROOT/ENGINE_MANIFEST" ]]; then
    read_manifest "$ROOT/ENGINE_MANIFEST"
  else
    printf '%s\n' "${DEFAULT_PATHS[@]}"
  fi
}

if [[ "$FORCE" -eq 0 ]]; then
  dirty="$(git status --porcelain -- $(engine_paths_from_local | tr '\n' ' '))"
  if [[ -n "$dirty" ]]; then
    die_dirty "engine paths have uncommitted changes. Commit them, stash, or pass --force.
$dirty"
  fi
fi

REF=""
if [[ -n "${UPSTREAM_URL:-}" ]]; then
  git fetch --quiet -- "$UPSTREAM_URL" "+refs/heads/main:refs/kaizen-backlog/upstream-main" \
    || git fetch --quiet -- "$UPSTREAM_URL" "+refs/heads/master:refs/kaizen-backlog/upstream-master" \
    || die "failed to fetch UPSTREAM_URL ($UPSTREAM_URL)"
  if git rev-parse --verify --quiet refs/kaizen-backlog/upstream-main >/dev/null; then
    REF="refs/kaizen-backlog/upstream-main"
  else
    REF="refs/kaizen-backlog/upstream-master"
  fi
else
  git remote get-url upstream >/dev/null 2>&1 || die "no upstream remote.
Add one:
  git remote add upstream https://github.com/anatolykhelmer/kaizen-backlog.git
Or set UPSTREAM_URL."
  git fetch --quiet upstream
  if git rev-parse --verify --quiet upstream/main >/dev/null; then
    REF="upstream/main"
  elif git rev-parse --verify --quiet upstream/master >/dev/null; then
    REF="upstream/master"
  else
    die "upstream has neither main nor master"
  fi
fi

manifest_tmp="$(mktemp)"
trap 'rm -f "$manifest_tmp"' EXIT
if ! git show "$REF:ENGINE_MANIFEST" > "$manifest_tmp" 2>/dev/null; then
  die "ENGINE_MANIFEST not found on $REF"
fi

paths=()
while IFS= read -r line || [[ -n "$line" ]]; do
  paths+=("$line")
done < <(read_manifest "$manifest_tmp")

if [[ ${#paths[@]} -eq 0 ]]; then
  die "ENGINE_MANIFEST on $REF is empty"
fi

git checkout "$REF" -- "${paths[@]}"
echo "update-engine: checked out ${#paths[@]} engine path(s) from $REF"
echo "Review with git diff --cached, then commit if it looks right."
echo "tasks/ and BOARD.md were not touched."
