#!/usr/bin/env bash
# Install the kaizen skill globally: symlink it into ~/.claude/skills and
# ~/.cursor/skills, and write ~/.config/kaizen-backlog/repo so the skill can
# find this backlog from any project. Never commits, never touches other skills.
set -euo pipefail

FORCE=0
if [[ "${1:-}" == "--force" ]]; then
  FORCE=1
elif [[ -n "${1:-}" ]]; then
  echo "Usage: $0 [--force]" >&2
  exit 1
fi

die() {
  echo "install-global: $*" >&2
  exit 1
}

die_conflict() {
  echo "install-global: $*" >&2
  exit 2
}

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not a git repository. Run this from a kaizen-backlog clone."
[[ -f "$ROOT/ENGINE_MANIFEST" ]] || die "no ENGINE_MANIFEST at $ROOT. Run this from a kaizen-backlog clone."

TARGET="$ROOT/.cursor/skills/kaizen"
[[ -d "$TARGET" ]] || die "skill directory missing at $TARGET"

POINTER_DIR="$HOME/.config/kaizen-backlog"
POINTER="$POINTER_DIR/repo"
LINKS=("$HOME/.claude/skills/kaizen" "$HOME/.cursor/skills/kaizen")

check_link() {
  local link="$1"
  if [[ -L "$link" ]]; then
    if [[ "$(readlink "$link")" != "$TARGET" && "$FORCE" -eq 0 ]]; then
      die_conflict "$link points at $(readlink "$link"). Pass --force to replace it."
    fi
  elif [[ -e "$link" && "$FORCE" -eq 0 ]]; then
    die_conflict "$link exists and is not a symlink. Pass --force to replace it."
  fi
}

apply_link() {
  local link="$1"
  if [[ -L "$link" && "$(readlink "$link")" == "$TARGET" ]]; then
    echo "install-global: $link already points at the skill"
    return 0
  fi
  rm -rf "$link"
  mkdir -p "$(dirname "$link")"
  ln -s "$TARGET" "$link"
  echo "install-global: linked $link -> $TARGET"
}

# Validate both links before mutating anything, so a refusal changes nothing.
for link in "${LINKS[@]}"; do check_link "$link"; done
for link in "${LINKS[@]}"; do apply_link "$link"; done

mkdir -p "$POINTER_DIR"
printf '%s\n' "$ROOT" > "$POINTER"
echo "install-global: wrote $POINTER"
echo "Done. Engine updates pulled by scripts/update-engine.sh reach the global install automatically (symlinks)."
