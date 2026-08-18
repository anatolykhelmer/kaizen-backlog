# kaizen-backlog — Template Design

**Date:** 2026-08-18
**Status:** Approved
**Origin:** Conversation about open-sourcing anatoly-procedures as a GitHub Template plus an updatable skill. Renamed from `agent-procedures` to `kaizen-backlog` the same day.

---

## Purpose

A public GitHub Template for a git-native Kaizen process-improvement backlog. A third-party developer creates their own repo from the template (or clones it once). From that moment their `tasks/` history is only theirs. The **engine** — the `kaizen` skill, the project rule, and `templates/task.md` — can be pulled from upstream later without touching their tasks.

This is not a knowledge base and not a dump of anyone's personal backlog. It ships empty.

## Non-goals

- Shipping personal controls (empty-aggregate-check, task-retro, verify-service-contract, DeepCover tasks, `control_*` fields).
- Auto-updating the user's task files or `BOARD.md` from upstream.
- A Cursor/Claude marketplace plugin. The skill lives in the template so one clone is enough.
- Hardcoded home-directory paths (`~/MyProjects/...`) or the name `anatoly-procedures`.

## Layout

```
kaizen-backlog/
├── .cursor/
│   ├── skills/kaizen/SKILL.md       # engine — Cursor project skill
│   └── rules/kaizen.mdc             # engine — always-on project rule
├── .claude/
│   └── skills/kaizen -> ../../.cursor/skills/kaizen
├── tasks/
│   ├── code-quality/.gitkeep
│   ├── ai-workflow/.gitkeep
│   ├── deployment/.gitkeep
│   ├── testing/.gitkeep
│   └── process/.gitkeep
├── templates/
│   └── task.md                      # engine
├── scripts/
│   ├── update-engine.sh             # engine
│   └── test-update-engine.sh
├── ENGINE_MANIFEST                  # engine — paths update-engine.sh replaces
├── BOARD.md                         # generated locally; never fetched from upstream
├── README.md
├── LICENSE
└── .gitignore
```

### Engine vs instance

| Engine (updatable) | Instance (never overwritten) |
|---|---|
| `.cursor/skills/kaizen/` | `tasks/**` |
| `.cursor/rules/kaizen.mdc` | `BOARD.md` |
| `.claude/skills/kaizen` | User commits, remotes, extra files |
| `templates/task.md` | |
| `scripts/update-engine.sh` | |
| `ENGINE_MANIFEST` | |

## Adoption

1. On GitHub, mark the repo as a Template.
2. User clicks **Use this template** (or clones once and deletes `.git` / re-inits). Result: a new repo whose first commit they own. Not a fork.
3. They add tasks with `"create kaizen task"`. All further commits are theirs.
4. To get engine updates: `git remote add upstream <template-url>` once, then `./scripts/update-engine.sh`. The script fetches upstream and checks out only `ENGINE_MANIFEST` paths. It does not commit.

## Skill contract

- **Name:** `kaizen`
- **Triggers:** "create kaizen task", "update kaizen task", plus mentions of a process-improvement / lesson-learned / workflow-gap for this backlog.
- **Repo root:** `git rev-parse --show-toplevel`, or walk up from cwd until `templates/task.md` and `tasks/` exist. Never a hardcoded absolute path.
- **Lifecycle, template, board, commits:** same as the original anatoly-procedures design (create / update / status transitions / BOARD regen / commit message format), without control-liveness.
- **IDs:** `max(existing) + 1`, zero-padded to 3 digits, gaps never reused.

## Task template

Original frontmatter only: `id`, `title`, `status`, `category`, `priority`, `impact`, `effort`, `created`, `origin`, `superseded_by`, `related`, `deliverable`. No `control_*` keys.

## Update script

- Requires a git remote named `upstream` (or `UPSTREAM_URL`).
- `git fetch`, then resolve `upstream/main` or `upstream/master`.
- Read `ENGINE_MANIFEST` from the fetched ref first, then `git checkout <ref> --` each path.
- Refuse to run if engine paths are dirty, unless `--force`.
- Leave changes staged or in the index for the user to review; do not commit.
- Tests: a fixture upstream with a new skill marker, a user clone with an extra task file; after update the marker is present and the task file is unchanged.
