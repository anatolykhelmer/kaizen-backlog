# kaizen-backlog Template Implementation Plan

> Renamed from `agent-procedures` on 2026-08-18. Historical steps below still say `procedures` where that was the original filename.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Scaffold the public `agent-procedures` GitHub Template: empty Kaizen board, generic `procedures` skill and rule, and a tested `update-engine.sh` that pulls only engine paths from upstream.

**Architecture:** Instance data (`tasks/`, `BOARD.md`) stays in the user's git history. Engine files listed in `ENGINE_MANIFEST` are the only paths `update-engine.sh` replaces from the `upstream` remote. The skill locates the repo relative to git root — no hardcoded home paths.

**Tech Stack:** Markdown, YAML frontmatter, Git, Cursor project skills/rules, POSIX bash.

## Global Constraints

- No personal backlog, DeepCover tasks, `control_*` fields, or Kaizen control skills.
- Skill name is `procedures`. Trigger phrases use "procedures task", not "anatoly-procedures".
- Repo root is discovered via git / marker files, never `~/MyProjects/...`.
- `update-engine.sh` must never add, delete, or modify files under `tasks/`.
- LICENSE is MIT.

---

### Task 1: Repo skeleton

**Files:**
- Create: `.gitignore`
- Create: `LICENSE`
- Create: `tasks/code-quality/.gitkeep`
- Create: `tasks/ai-workflow/.gitkeep`
- Create: `tasks/deployment/.gitkeep`
- Create: `tasks/testing/.gitkeep`
- Create: `tasks/process/.gitkeep`
- Create: `BOARD.md`

- [ ] **Step 1: Write `.gitignore`**

```
# OS
.DS_Store
.DS_Store?
._*
.Spotlight-V100
.Trashes
Thumbs.db
ehthumbs.db
Desktop.ini

# Editors
*.swp
*.swo
*~
*.bak
*.orig
.idea/
.vscode/
*.code-workspace

# Env and secrets
.env
.env.*
!.env.example

# Logs and caches
*.log
.cache/
tmp/
temp/
```

- [ ] **Step 2: Write `LICENSE` (MIT, Copyright (c) 2026 Anatoly Khelmer)**

- [ ] **Step 3: Create empty category dirs with `.gitkeep` and empty `BOARD.md`** as specified in the design spec (zero counts, `_No … tasks._` placeholders).

- [ ] **Step 4: Commit** `chore: add template skeleton`

---

### Task 2: Task template

**Files:**
- Create: `templates/task.md`

- [ ] **Step 1: Write `templates/task.md`** using original frontmatter only (`id` through `deliverable`). Placeholder tokens `{id}`, `{title}`, etc. No `control_*` keys.

- [ ] **Step 2: Commit** `feat: add task template`

---

### Task 3: Procedures skill and project rule

**Files:**
- Create: `.cursor/skills/procedures/SKILL.md`
- Create: `.cursor/rules/procedures.mdc`
- Create: `.claude/skills/procedures` (symlink to `../../.cursor/skills/procedures`)

- [ ] **Step 1: Write the skill** named `procedures`. Description starts with "Use when...". Locate repo via `git rev-parse --show-toplevel` or by walking up for `templates/task.md` + `tasks/`. Create/update/board/commit flows from the original design. No hardcoded absolute paths. No control-liveness.

- [ ] **Step 2: Write `.cursor/rules/procedures.mdc`** (`alwaysApply: true`) — decision log, board sync, template compliance, commit format, status transitions, task IDs. Generic name.

- [ ] **Step 3: Symlink** `.claude/skills/procedures` → `../../.cursor/skills/procedures`

- [ ] **Step 4: Grep the skill and rule** for `anatoly`, `MyProjects`, `control_`. Expected: no matches.

- [ ] **Step 5: Commit** `feat: add procedures skill and project rule`

---

### Task 4: update-engine.sh (TDD)

**Files:**
- Create: `ENGINE_MANIFEST`
- Create: `scripts/test-update-engine.sh`
- Create: `scripts/update-engine.sh`

**Interfaces:**
- Consumes: a git remote named `upstream`, or env `UPSTREAM_URL`
- Produces: `git checkout <upstream-ref> --` of every non-comment path in `ENGINE_MANIFEST` as it exists on that ref. Exit 0 on success. Exit 2 if engine paths are dirty and `--force` was not passed. Exit 1 if not in a git repo or upstream is missing.

- [ ] **Step 1: Write `ENGINE_MANIFEST`**

```
# Paths replaced by scripts/update-engine.sh. One path per line.
# Comments and blank lines are ignored.
ENGINE_MANIFEST
.cursor/skills/procedures/
.cursor/rules/procedures.mdc
.claude/skills/procedures
templates/task.md
scripts/update-engine.sh
```

- [ ] **Step 2: Write the failing test** `scripts/test-update-engine.sh` that:
  1. Builds a fake upstream repo containing engine files whose skill body includes `ENGINE_MARKER=upstream-v2`, plus `ENGINE_MANIFEST`.
  2. Builds a user repo with older engine files (`ENGINE_MARKER=old`) **and** `tasks/process/001-keep-me.md` with unique content `USER_TASK_BODY`.
  3. Adds `upstream` pointing at the fake upstream.
  4. Runs `update-engine.sh`.
  5. Asserts the skill contains `ENGINE_MARKER=upstream-v2` and `001-keep-me.md` still contains `USER_TASK_BODY` and was not staged as deleted.
  6. Also asserts: running with a dirty engine file exits 2; with `--force` it succeeds.
  7. Asserts: no remote / not a git repo → exit 1.

- [ ] **Step 3: Run the test** — expected FAIL because `scripts/update-engine.sh` does not exist.

- [ ] **Step 4: Write `scripts/update-engine.sh`** meeting the interface above. Fetch `ENGINE_MANIFEST` from the ref with `git show`, then checkout each path. Do not commit. Do not touch `tasks/`.

- [ ] **Step 5: Run `scripts/test-update-engine.sh`** — expected PASS.

- [ ] **Step 6: Commit** `feat: add update-engine.sh to pull engine files from upstream`

---

### Task 5: README

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write README** covering: what it is, Use this template (not fork), first-run, `"create procedures task"`, adding `upstream` + `./scripts/update-engine.sh`, engine vs instance table, LICENSE.

- [ ] **Step 2: Commit** `docs: add README`
