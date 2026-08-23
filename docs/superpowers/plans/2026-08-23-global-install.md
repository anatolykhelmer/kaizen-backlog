# Global Install Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the `kaizen` skill installable globally (Claude Code + Cursor) via symlinks and a pointer file, so `"create kaizen task"` works from any project.

**Architecture:** A new `scripts/install-global.sh` symlinks `.cursor/skills/kaizen` into `~/.claude/skills/` and `~/.cursor/skills/` and writes the backlog path to `~/.config/kaizen-backlog/repo`. The skill resolves the backlog root pointer-file-first, with an `ENGINE_MANIFEST` content check as the in-repo fallback, replacing the weak `templates/task.md` + `tasks/` heuristic. Because the install is symlinks, `update-engine.sh` updates propagate globally with no re-install.

**Tech Stack:** bash (`set -euo pipefail`), git, markdown. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-08-23-global-install-design.md`

## Global Constraints

- Scripts must run on macOS and Linux bash: no GNU-only flags (no `readlink -f`, no `cp -t`).
- Exit codes mirror `scripts/update-engine.sh`: `1` = environment/usage error, `2` = conflict/refusal (its "dirty" analogue).
- Pointer file path is literally `$HOME/.config/kaizen-backlog/repo` — one line, absolute path, no `~` and no XDG variables.
- The installer never commits and never touches any file except its two symlinks and the pointer file.
- Error message prefix matches the script name (`install-global: ...`), like `update-engine: ...` in the existing script.
- Tests run against a fake `$HOME` inside a `mktemp -d` fixture; the real home directory must never be touched.
- On macOS, `git rev-parse --show-toplevel` may return `/private/var/...` for a fixture created under `/var/...`. Tests must compare against `git -C "$fixture" rev-parse --show-toplevel`, never against the raw `mktemp` path.
- SKILL.md is instructions for an AI agent: English, imperative, same tone as the existing sections.

---

### Task 1: install-global.sh with tests

**Files:**
- Create: `scripts/install-global.sh`
- Create: `scripts/test-install-global.sh`

**Interfaces:**
- Consumes: repo layout (`.cursor/skills/kaizen/`, `ENGINE_MANIFEST` at the git root).
- Produces: `scripts/install-global.sh [--force]` — exit 0 on success/no-op, 1 on environment or usage error, 2 on conflict without `--force`. Side effects: symlinks `~/.claude/skills/kaizen` and `~/.cursor/skills/kaizen` → `<root>/.cursor/skills/kaizen`; pointer file `~/.config/kaizen-backlog/repo` containing `<root>`. Tasks 2–4 reference this script by path and behavior.

- [ ] **Step 1: Write the failing test**

Create `scripts/test-install-global.sh` with exactly this content:

```bash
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
```

Then: `chmod +x scripts/test-install-global.sh`

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash scripts/test-install-global.sh`
Expected: FAIL — the first `cp "$SCRIPT" ...` errors because `scripts/install-global.sh` does not exist yet.

- [ ] **Step 3: Write the implementation**

Create `scripts/install-global.sh` with exactly this content:

```bash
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
```

Then: `chmod +x scripts/install-global.sh`

- [ ] **Step 4: Run the test to verify it passes**

Run: `bash scripts/test-install-global.sh`
Expected: `PASS`

- [ ] **Step 5: Commit**

```bash
git add scripts/install-global.sh scripts/test-install-global.sh
git commit -m "feat: add global install script with tests"
```

---

### Task 2: Register install-global.sh as engine

**Files:**
- Modify: `ENGINE_MANIFEST`
- Modify: `scripts/update-engine.sh:27-34` (the `DEFAULT_PATHS` array)

**Interfaces:**
- Consumes: `scripts/install-global.sh` from Task 1 (path only).
- Produces: `scripts/install-global.sh` listed as an engine path, so `update-engine.sh` replaces it on engine updates.

- [ ] **Step 1: Add the script to ENGINE_MANIFEST**

In `ENGINE_MANIFEST`, after the line `scripts/update-engine.sh`, add:

```
scripts/install-global.sh
```

- [ ] **Step 2: Add the script to DEFAULT_PATHS in update-engine.sh**

In `scripts/update-engine.sh`, change the array:

```bash
DEFAULT_PATHS=(
  ENGINE_MANIFEST
  .cursor/skills/kaizen/
  .cursor/rules/kaizen.mdc
  .claude/skills/kaizen
  templates/task.md
  scripts/update-engine.sh
  scripts/install-global.sh
)
```

- [ ] **Step 3: Run both test suites**

Run: `bash scripts/test-update-engine.sh && bash scripts/test-install-global.sh`
Expected: `PASS` twice. (The update-engine test uses its own fixture manifests, so it must still pass unchanged.)

- [ ] **Step 4: Commit**

```bash
git add ENGINE_MANIFEST scripts/update-engine.sh
git commit -m "chore: register install-global.sh as an engine path"
```

---

### Task 3: SKILL.md root resolution and cross-project rules

**Files:**
- Modify: `.cursor/skills/kaizen/SKILL.md` (the **Repo root** paragraph at lines 13–16; new section before `## Important`; one new bullet in `## Important`)

**Interfaces:**
- Consumes: pointer file `~/.config/kaizen-backlog/repo` and `scripts/install-global.sh` behavior from Task 1.
- Produces: the skill text Task 4's README references (`Install globally` must match what the skill actually does).

- [ ] **Step 1: Replace the Repo root paragraph**

In `.cursor/skills/kaizen/SKILL.md`, replace this paragraph:

```markdown
**Repo root:** the git top-level (`git rev-parse --show-toplevel`), or the nearest
ancestor of the current directory that contains both `templates/task.md` and
`tasks/`. Never hardcode a home-directory path. If neither method finds a root,
ask the user where the kaizen-backlog repo is.
```

with:

```markdown
**Backlog root** — resolve in this order; first match wins:

1. **Pointer file.** If `~/.config/kaizen-backlog/repo` exists, read it: one line,
   the absolute path to the backlog repo. That path is the backlog root. If the
   path does not contain `templates/task.md`, the global install is stale — tell
   the user and suggest re-running `scripts/install-global.sh` from the backlog
   clone.
2. **Inside the backlog.** Otherwise, if the git top-level of the current
   directory (`git rev-parse --show-toplevel`) contains an `ENGINE_MANIFEST` file
   with the line `.cursor/skills/kaizen/`, that git top-level is the backlog root.
3. **Ask.** Otherwise ask the user where the kaizen-backlog repo is, and offer to
   write the path to `~/.config/kaizen-backlog/repo` so the question is not asked
   again.

Never hardcode a home-directory path to the backlog in this skill.
```

- [ ] **Step 2: Add the cross-project section**

In the same file, insert a new section between `## Deliverable Paths` and `## Important`:

```markdown
## Working From Another Project

When the current working directory is not inside the backlog (global install):

- Use absolute paths under the backlog root for every file operation.
- Run git as `git -C <backlog-root> ...` for staging and commits. Never commit to
  the project you happen to be in.
- Regenerate `BOARD.md` at the backlog root, not in the current project.
- Claude Code may ask permission to write outside the current project. This is
  expected — approve it for the backlog path.
```

- [ ] **Step 3: Add the install bullet to Important**

In `## Important`, after the bullet ending `(requires an `upstream` remote; does not touch `tasks/`)`, add:

```markdown
- To install the skill globally (usable from any project): `./scripts/install-global.sh`
```

- [ ] **Step 4: Verify the edits**

Run: `grep -c "kaizen-backlog/repo" .cursor/skills/kaizen/SKILL.md && ! grep -q "nearest" .cursor/skills/kaizen/SKILL.md && echo OK`
Expected: a count ≥ 2, then `OK` (old heuristic wording is gone).

- [ ] **Step 5: Commit**

```bash
git add .cursor/skills/kaizen/SKILL.md
git commit -m "feat: resolve backlog root via pointer file with in-repo fallback"
```

---

### Task 4: README install section

**Files:**
- Modify: `README.md` (new section after `## Daily use`; the engine sentence and table in `## Pull engine updates`)

**Interfaces:**
- Consumes: `scripts/install-global.sh` behavior from Task 1 (symlink paths, pointer path, `--force`).
- Produces: user-facing docs; nothing downstream.

- [ ] **Step 1: Add the Install globally section**

In `README.md`, insert after the `## Daily use` section (before `## Pull engine updates`):

````markdown
## Install globally (optional)

To use the skill from any project — not only inside this repo:

```bash
./scripts/install-global.sh
```

It symlinks the skill into `~/.claude/skills/kaizen` and `~/.cursor/skills/kaizen`, and writes this repo's path to `~/.config/kaizen-backlog/repo` so the skill can find the backlog from anywhere. Because the install is symlinks, `./scripts/update-engine.sh` updates the global install automatically — no re-install needed. If something else already sits at those paths, the script refuses; pass `--force` to replace it.
````

- [ ] **Step 2: Update the engine sentence and table**

In `## Pull engine updates`, replace:

```markdown
The **engine** is the skill, the project rule, `templates/task.md`, and `scripts/update-engine.sh`. Your **instance** is `tasks/` and `BOARD.md`.
```

with:

```markdown
The **engine** is the skill, the project rule, `templates/task.md`, and the scripts (`update-engine.sh`, `install-global.sh`). Your **instance** is `tasks/` and `BOARD.md`.
```

In the engine/instance table, after the row `| `scripts/update-engine.sh` | |`, add:

```markdown
| `scripts/install-global.sh` | |
```

- [ ] **Step 3: Verify**

Run: `grep -c "install-global.sh" README.md`
Expected: ≥ 3 (section command, engine sentence, table row).

- [ ] **Step 4: Commit**

```bash
git add README.md
git commit -m "docs: document global install"
```
