---
name: kaizen
description: >-
  Use when the user says "create kaizen task", "update kaizen task",
  or mentions adding a process improvement, lesson learned, or workflow gap
  to the kaizen backlog.
---

# Kaizen Task Management

Git-native task backlog for continuous process improvement (Kaizen).

**Backlog root** — resolve in this order; first match wins:

1. **Inside a backlog.** If the git top-level of the current directory
   (`git rev-parse --show-toplevel`) contains an `ENGINE_MANIFEST` file with the
   line `.cursor/skills/kaizen/`, that git top-level is the backlog root. Being
   inside a backlog wins over the pointer file, so working in another backlog
   instance (e.g. a team's) never sends tasks to the personal one.
2. **Pointer file.** Otherwise, if `~/.config/kaizen-backlog/repo` exists, read
   it: one line, the absolute path to the backlog repo. That path is the backlog
   root. If the path does not contain `templates/task.md`, the global install is
   stale — tell the user and suggest re-running `scripts/install-global.sh` from
   the backlog clone.
3. **Ask.** Otherwise ask the user where the kaizen-backlog repo is, and offer to
   write the path to `~/.config/kaizen-backlog/repo` so the question is not asked
   again.

Never hardcode a home-directory path to the backlog in this skill.

## Commands

### Create: "create kaizen task"

1. **Extract context** from the current conversation — what triggered the insight?
2. **Ask the user** to confirm/refine (use AskQuestion when possible):
   - Title (propose one based on context)
   - Category: `code-quality` | `ai-workflow` | `deployment` | `testing` | `process` | new category
   - Impact (1-5): how much damage if this recurs
   - Effort (1-5): estimated effort to implement the fix
   - Priority: `critical` | `high` | `medium` | `low` (default: `medium`, or infer from impact/effort)
   - Expected deliverable type (Cursor skill, rule, checklist, code change, ticket, etc.)
3. **Sync pull** (see Sync below), then **determine next ID**: scan all files matching `tasks/**/*.md` under the backlog root, extract IDs from frontmatter, compute `max + 1` (start at `001`). Zero-pad to 3 digits.
4. **Create task file** at `tasks/{category}/{id}-{slug}.md` using the template at `templates/task.md`. Fill all fields. Write the Trigger section with full context from the conversation. Write a meaningful Problem analysis. Populate initial Decision Log entry.
5. **Regenerate BOARD.md** (see Board Generation below).
6. **Git commit**: `kaizen: add task {id} — {slug}`, then **Sync push**.

### Update: "update kaizen task {id}"

1. **Sync pull** (see Sync below), then **find and read** the task file matching the given ID under the backlog root's `tasks/`.
2. **Add Decision Log entry** with today's date and a summary of the decisions from the current conversation.
3. **Update any affected sections** — Expected Deliverable, Acceptance Criteria, status, priority, etc.
4. **Regenerate BOARD.md** if any board-visible field changed (`status`, `priority`, `impact`, `effort`, `title`, `category`), or if Sync pull asked for it.
5. **Git commit**: `kaizen: update task {id} — {summary}`, then **Sync push**.

### Status changes

Statuses: `open` → `in-progress` → `verifying` → `done`, plus `superseded`.
`verifying` means the deliverable exists and is in use, and the task waits for a
real case that shows whether the fix works.

When changing status:
- `in-progress → verifying`: Verify the `deliverable` field is filled.
- `verifying → done`: Verify the Decision Log has an entry describing the real
  case (what happened, when, how the fix behaved) and all acceptance criteria are
  checked.
- `in-progress → done` (allowed, skipping `verifying`): Verify `deliverable` is
  filled and all acceptance criteria are checked. Ask the user "Was it verified on
  a real case?" and record the answer in the Decision Log entry. If not, suggest
  `verifying` instead; if the user still closes it, check the "Verified on a real
  case" criterion as `n/a: {reason}`.
- `verifying → in-progress` (verification failed): Require a Decision Log entry
  explaining why verification failed. Do not change the status without it.
- `superseded` (from `open`, `in-progress`, `verifying` or `done`): Verify
  `superseded_by` links to the replacement task ID.

## Sync

The backlog may live on several machines. Every skill change is wrapped in a
pull before and a push after, against the `origin` remote only (never
`upstream`). The script does the git work; from another project use absolute
paths:

1. **Pull** — before reading tasks or computing an ID:
   `<backlog-root>/scripts/sync.sh pull <backlog-root>`
   - Exit `0`: continue. If stdout contains
     `sync: BOARD.md conflict resolved — regenerate BOARD.md`, regenerate
     `BOARD.md` as part of this change, even if no board-visible field changed.
   - Any `sync:` line on stderr with exit `0` (offline, detached HEAD): continue
     and tell the user in one line.
   - Non-zero exit: stop. Show the output to the user; do not edit tasks.
2. **Change and commit** as the command describes.
3. **Push** — after the commit:
   `<backlog-root>/scripts/sync.sh push <backlog-root>`
   It always exits `0`. Relay any `sync:` warning to the user in one line (the
   commit is safe locally and goes out with the next successful push).

No `origin` remote, or `git config kaizen.sync false` in the backlog clone: both
steps are silent no-ops.

Pull also exits non-zero when two machines created the same task ID offline; show
the listed files and offer to renumber one of each pair to the next free ID.

A board-only regeneration follows the same pull → commit
(`kaizen: regenerate board`) → push sequence.

## Board Generation

Regenerate `BOARD.md` at the backlog root:

1. Scan all `tasks/**/*.md` files.
2. Parse YAML frontmatter from each file.
3. Compute `score = impact / effort` for each task.
4. Group tasks by `status`.
5. Within each group, sort by: priority tier (`critical` > `high` > `medium` > `low`), then score descending.
6. Write BOARD.md with:
   - Summary table (counts per status), rows in this order: `Open`, `In Progress`, `Verifying`, `Done`, `Superseded`
   - One section per status, in the same order, with a markdown table: `#`, `Task` (linked), `Category`, `Priority`, `Impact`, `Effort`, `Score`
   - Empty status sections show: `_No open tasks._`, `_No tasks in progress._`, `_No tasks being verified._`, `_No completed tasks._`, `_No superseded tasks._`
   - Header: `> Auto-generated — do not edit manually.` and `> Last updated: {today's date}`

## Template Reference

Task template is at `templates/task.md` (backlog-root-relative). All frontmatter keys must be present. `superseded_by` and `deliverable` may be empty until their respective transitions. `related` may be `[]`.

## Deliverable Paths

Prefer a `~/` prefix for artifacts outside the backlog repo (e.g. `~/.cursor/skills/foo/SKILL.md`). Use backlog-root-relative paths for artifacts inside the backlog repo.

## Working From Another Project

When the current working directory is not inside the backlog (global install):

- Use absolute paths under the backlog root for every file operation.
- Run git as `git -C <backlog-root> ...` for staging and commits. Never commit to
  the project you happen to be in.
- Regenerate `BOARD.md` at the backlog root, not in the current project.
- Claude Code may ask permission to write outside the current project. This is
  expected — approve it for the backlog path.

## Important

- Every conversation about a task must update the task's Decision Log — this is non-negotiable
- If the user mentions a category that doesn't exist, create the folder under `tasks/`
- The task document is the single source of truth, not the conversation
- Always commit after creating or updating a task
- To refresh the skill, rule, and task template from the public template: `./scripts/update-engine.sh` (requires an `upstream` remote; does not touch `tasks/`)
- To install the skill globally (usable from any project): `./scripts/install-global.sh`
