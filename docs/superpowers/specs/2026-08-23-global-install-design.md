# kaizen-backlog — Global Install Design

**Date:** 2026-08-23
**Status:** Approved
**Origin:** Conversation about installing the `kaizen` skill globally (for Claude Code and Cursor) so it works from any project, not only inside the backlog repo.

---

## Purpose

Let a user install the `kaizen` skill globally so `"create kaizen task"` works from any project. Today the skill is project-scoped: it resolves the backlog root via the current git top-level, which breaks the moment the skill is invoked from another project. The design adds an install script, a pointer file the skill reads to find the backlog, and cross-project operating instructions in the skill.

## Non-goals

- Multiple backlogs per machine. One global backlog per user; a second clone of the same backlog is out of scope.
- A Claude Code plugin / marketplace package. Symlinks cover both Claude Code and Cursor with one mechanism.
- Installing a global always-on rule. `.cursor/rules/kaizen.mdc` stays project-scoped; the skill already carries the essential discipline (Decision Log, board sync, commit format).
- Touching or migrating any other globally installed skills. Removing a superseded personal skill (e.g. `anatoly-procedures`) is a manual step outside the template.

## Backlog root resolution (SKILL.md)

Ordered; first hit wins:

1. **Inside a backlog** (template user who never ran the install): if the git top-level of the current directory contains an `ENGINE_MANIFEST` file with a line `.cursor/skills/kaizen/`, that git root is the backlog. This is a content check, not a directory-shape heuristic — the earlier `templates/task.md` + `tasks/` check could false-positive in an unrelated project and is replaced by this. Being inside a backlog wins over the pointer, so a second template instance — e.g. a team backlog — never sends tasks to the personal one.
2. **Otherwise, pointer file** `~/.config/kaizen-backlog/repo` — plain text, a single line with the absolute path to the backlog repo. If the file exists, its path is the backlog root. If the path is broken (no `templates/task.md` there), tell the user the global install is stale and suggest re-running `scripts/install-global.sh`.
3. **Ask** the user for the backlog path and offer to run `scripts/install-global.sh` (or at least write the pointer file, with the user's consent).

When the current directory is inside the pointed-to backlog itself, both mechanisms resolve to the same path.

## Pointer file

- Path: `~/.config/kaizen-backlog/repo`
- Format: one line, absolute path to the backlog repo root. No expansion of `~` required of readers — the installer writes an absolute path.
- Written only by `install-global.sh`, or by the skill in resolution step 3 after explicit user consent.

## `scripts/install-global.sh`

- Must be run from inside a backlog clone. Root = `git rev-parse --show-toplevel`; sanity check that `ENGINE_MANIFEST` exists at that root, else die.
- Writes the pointer file (`mkdir -p ~/.config/kaizen-backlog`).
- Creates symlinks, making parent directories as needed:
  - `~/.claude/skills/kaizen` → `<root>/.cursor/skills/kaizen`
  - `~/.cursor/skills/kaizen` → `<root>/.cursor/skills/kaizen`
- Idempotent: a symlink already pointing at the right target is left alone silently. A symlink pointing elsewhere, or a real file/directory at the target path, causes a refusal with a clear message; `--force` replaces it (same style and exit-code discipline as `update-engine.sh`).
- Never commits, never touches any other skill or file outside the two symlinks and the pointer file.
- Because the global install is symlinks into the repo, `update-engine.sh` updates propagate globally automatically — no re-install needed after pulling engine updates.
- Added to `ENGINE_MANIFEST` and to `DEFAULT_PATHS` in `update-engine.sh`, so the installer itself is updatable engine.

## SKILL.md changes

- Replace the current **Repo root** paragraph with the three-step resolution above.
- Add a short **Working from another project** section:
  - All file operations use absolute paths under the backlog root.
  - Git operations use `git -C <backlog-root>` (the CWD is another project — never commit there).
  - `BOARD.md` is regenerated at the backlog root, not in the current project.
  - Claude Code may prompt for permission to write outside the current project; this is expected.
- Everything else (commands, board generation, template reference, commit formats) is unchanged.

## Tests

`scripts/test-install-global.sh`, modeled on `test-update-engine.sh`:

- Runs against a temp `$HOME` so the real global dirs are never touched.
- Covers: fresh install creates both symlinks and the pointer file with the right content; re-run is a no-op (idempotence); a foreign symlink or real directory at the target refuses without `--force` and is replaced with `--force`; running outside a backlog clone dies.

## README

New **Install globally** section: the one command (`./scripts/install-global.sh`), two sentences on what it does (symlinks + pointer file), and a note that `./scripts/update-engine.sh` updates the global install automatically because the install is symlinks. The existing engine-vs-instance table gains a `scripts/install-global.sh` row.

## Engine vs instance (delta)

New engine entries: `scripts/install-global.sh`. The pointer file and the global symlinks are per-machine state, not part of the repo.
