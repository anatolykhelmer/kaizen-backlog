# `verifying` Status and Origin Sync Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `verifying` task status, and make every kaizen skill change pull from and push to `origin` via a new `scripts/sync.sh`.

**Architecture:** The engine is prose (skill, rule, template) plus bash scripts. Status work is text edits to the skill, rule, template and board. Sync is a new bash script with a bash test modeled on `scripts/test-update-engine.sh`; the skill calls the script before and after each commit.

**Tech Stack:** bash, git, Markdown.

**Spec:** `docs/superpowers/specs/2026-12-06-verifying-status-and-sync-design.md`

## Global Constraints

- Sync touches `origin` only — never `upstream`.
- `sync.sh` never commits on its own and never edits files other than via `git pull --rebase` resolution of `BOARD.md`.
- Network/auth/push-rejected failures are warnings: exit 0, one line on stderr.
- Status name is exactly `verifying`; board section title `Verifying`; empty text `_No tasks being verified._`.
- Template criteria become exactly `- [ ] Deliverable is created` and `- [ ] Verified on a real case (see Decision Log)`.
- New engine path `scripts/sync.sh` goes into `ENGINE_MANIFEST` and `DEFAULT_PATHS` in `scripts/update-engine.sh`.
- Script style matches `update-engine.sh`: `set -euo pipefail`, a `die` helper, message prefix `sync:`.

## Review Focus

1. Detached HEAD → `pull` and `push` print a warning and exit 0 without touching anything.
2. A rebase already in progress in the backlog (left from a manual session) → `pull` exits 3 with a message and does not abort or continue someone else's rebase.
3. Conflicts in `BOARD.md` **and** a task file at the same time → whole rebase aborted, exit 3; no partial auto-resolution.
4. Several unpushed local commits that each conflict only in `BOARD.md` → every stop is resolved, exit 0.
5. Backlog-root argument that is not a git repo → exit 1 with a clear message.

---

## File Structure

- Create `scripts/sync.sh` — `sync.sh {pull|push} [backlog-root]`.
- Create `scripts/test-sync.sh` — bare `origin` + two clones.
- Modify `ENGINE_MANIFEST`, `scripts/update-engine.sh` (`DEFAULT_PATHS`) — register the new script.
- Modify `templates/task.md` — split the first criterion.
- Modify `.cursor/rules/kaizen.mdc` — transitions, sync line.
- Modify `.cursor/skills/kaizen/SKILL.md` — status checks, board generation, Sync section. (`.claude/skills/kaizen` is a symlink to it.)
- Modify `BOARD.md` — add the Verifying section and summary row.
- Modify `README.md` — Daily use sync note, engine table row.

---

### Task 1: `scripts/sync.sh` with tests

**Files:**
- Create: `scripts/sync.sh`
- Create: `scripts/test-sync.sh`
- Modify: `ENGINE_MANIFEST` (add `scripts/sync.sh` after `scripts/install-global.sh`)
- Modify: `scripts/update-engine.sh` (`DEFAULT_PATHS`: add `scripts/sync.sh`)

**Interfaces:**
- Produces: `scripts/sync.sh pull [ROOT]`, `scripts/sync.sh push [ROOT]`. `ROOT` defaults to `git rev-parse --show-toplevel` of CWD; all git calls use `git -C "$ROOT"`.
- Exit codes: `0` success, no-op or soft failure; `1` usage error or `ROOT` not a git repo; `3` conflict outside `BOARD.md`, or a rebase already in progress.
- After resolving a `BOARD.md` conflict, `pull` prints exactly `sync: BOARD.md conflict resolved — regenerate BOARD.md` on stdout. Task 3 relies on this line.

- [ ] **Step 1: Write `scripts/test-sync.sh`**

Same helpers as `test-update-engine.sh` (`fail`, `assert_eq`, `git_init`, `FIXTURE` with `trap` cleanup). Setup per case: `git init --bare origin.git`, clone into `a` and `b` (configure user, branch `main`), seed one commit with `BOARD.md` and `tasks/process/001-x.md` from `a`, push, then `git -C b pull`. Run the script as `bash "$SCRIPT" <cmd> "<clone>"`, capturing status, stdout and stderr.

Cases and assertions:
- `no_origin`: repo with no remotes → `pull` and `push` exit 0, `git -C repo log` unchanged.
- `not_git`: `pull /nonexistent-dir-in-fixture` → exit 1.
- `usage`: no subcommand → exit 1.
- `push_then_pull`: `a` commits a new file and `push` → exit 0; `b` `pull` → exit 0 and file exists in `b`.
- `board_only_conflict`: `a` and `b` each commit a different `BOARD.md` line; `a` pushes; `b` `pull` → exit 0, stdout contains `sync: BOARD.md conflict resolved — regenerate BOARD.md`, `b` has no rebase in progress (`[[ ! -d .git/rebase-merge && ! -d .git/rebase-apply ]]`), `b`'s log contains both commits.
- `board_only_conflict_multi`: like above but `b` has two local commits each changing `BOARD.md` → exit 0, no rebase in progress.
- `task_conflict`: both change line 1 of `tasks/process/001-x.md`; `a` pushes; `b` `pull` → exit 3, no rebase in progress, `b`'s HEAD equals its pre-pull HEAD, stderr lists `tasks/process/001-x.md`.
- `mixed_conflict`: both change `BOARD.md` and the task file → exit 3, HEAD unchanged.
- `unreachable`: `git -C b remote set-url origin "$FIXTURE/missing.git"` → `pull` exit 0 and `push` exit 0, both with non-empty stderr starting with `sync:`.
- `autostash`: uncommitted edit to the task file in `b`, `a` pushed an unrelated new file → `pull` exit 0, edit still present in the working tree.
- `detached`: `git -C b checkout -q --detach` → `pull` and `push` exit 0, stderr non-empty, HEAD unchanged.
- `rebase_in_progress`: create a real stopped rebase in `b` (local conflicting commit, `git -C b pull --rebase` by hand, ignore failure) → `sync.sh pull` exit 3, rebase still in progress afterwards.
- `no_remote_branch`: `b` on new branch `feature` → `pull` exit 0 (no-op); `push` exit 0 and `git ls-remote origin feature` is non-empty.

End with `echo "OK: test-sync"`.

- [ ] **Step 2: Run the test to confirm it fails**

Run: `bash scripts/test-sync.sh`
Expected: FAIL (script missing).

- [ ] **Step 3: Implement `scripts/sync.sh`**

Order of checks in `pull`: resolve ROOT (exit 1) → no `origin` (exit 0, silent) → detached HEAD (warn, exit 0) → rebase in progress (exit 3) → `git ls-remote --exit-code --heads origin <branch>` fails with code 2 → no-op exit 0; any other failure → network warning, exit 0 → `GIT_EDITOR=true git pull --rebase --autostash origin <branch>`. On failure, loop while a rebase is in progress: if `git diff --name-only --diff-filter=U` is exactly `BOARD.md`, `git checkout --theirs BOARD.md && git add BOARD.md && GIT_EDITOR=true git rebase --continue`, set a flag; otherwise `git rebase --abort`, print `sync: conflict in:` plus the files on stderr, exit 3. If the flag is set, print the resolved line on stdout.

`push`: ROOT → no `origin` (exit 0) → detached (warn, exit 0) → `git push origin HEAD`; on failure print `sync: push failed — <first line of git's stderr>`; if it was a rejection (`rejected` / `non-fast-forward` in stderr) add `sync: run the kaizen operation again to pull and retry`; exit 0.

`chmod +x scripts/sync.sh`.

- [ ] **Step 4: Run tests**

Run: `bash scripts/test-sync.sh && bash scripts/test-update-engine.sh && bash scripts/test-install-global.sh`
Expected: `OK: test-sync` and the other two pass.

- [ ] **Step 5: Register in engine**

Add `scripts/sync.sh` to `ENGINE_MANIFEST` and `DEFAULT_PATHS`. Re-run `bash scripts/test-update-engine.sh` → passes.

- [ ] **Step 6: Commit**

```bash
git add scripts/sync.sh scripts/test-sync.sh ENGINE_MANIFEST scripts/update-engine.sh
git commit -m "feat: add sync.sh to pull from and push to origin"
```

---

### Task 2: `verifying` status

**Files:**
- Modify: `templates/task.md:34`
- Modify: `.cursor/rules/kaizen.mdc:32-42` (Status Transitions)
- Modify: `.cursor/skills/kaizen/SKILL.md:56-75` (Status changes, Board Generation)
- Modify: `BOARD.md`

**Interfaces:**
- Produces: status value `verifying`; board order `Open`, `In Progress`, `Verifying`, `Done`, `Superseded`.

- [ ] **Step 1: Template** — replace `- [ ] Deliverable is created and tested` with the two criteria from Global Constraints.

- [ ] **Step 2: Rule** — replace the transitions block with the spec's block (Part 1). Replace the two "When moving to…" lines with the four checks from the spec's table, worded as rules.

- [ ] **Step 3: Skill, Status changes** — rewrite the section to the spec's four checks:
  - `in-progress → verifying`: `deliverable` filled.
  - `verifying → done`: Decision Log entry describing the real case (what, when, how the fix behaved); all criteria checked.
  - `in-progress → done`: as today, plus ask "Was it verified on a real case?" and record the answer in the Decision Log entry; if not, suggest `verifying`; if the user still closes, check the criterion as `n/a: {reason}`.
  - `verifying → in-progress`: refuse without a Decision Log entry giving why verification failed.
  - Keep the `superseded` line.

- [ ] **Step 4: Skill, Board Generation** — state the section order from Interfaces, the summary row `Verifying`, and the empty text `_No tasks being verified._`.

- [ ] **Step 5: Regenerate `BOARD.md`** — add the `Verifying | 0` summary row and the `## Verifying` section between In Progress and Done; set `Last updated` to today.

- [ ] **Step 6: Verify** — `grep -n "verifying" .cursor/rules/kaizen.mdc .cursor/skills/kaizen/SKILL.md` shows every transition from the spec; `grep -c "Deliverable is created and tested" templates/task.md` prints `0`.

- [ ] **Step 7: Commit**

```bash
git add templates/task.md .cursor/rules/kaizen.mdc .cursor/skills/kaizen/SKILL.md BOARD.md
git commit -m "feat: add verifying status"
```

---

### Task 3: Wire sync into the skill and docs

**Files:**
- Modify: `.cursor/skills/kaizen/SKILL.md` (new `## Sync` section; Create step 3 and 6, Update steps 1 and 5 reference it)
- Modify: `.cursor/rules/kaizen.mdc` (Commit Format section)
- Modify: `README.md` (Daily use; engine table)

**Interfaces:**
- Consumes: `scripts/sync.sh` contract from Task 1, including the exact resolved-board line and exit code `3`.

- [ ] **Step 1: Skill `## Sync` section** — three numbered steps from the spec (pull before reading tasks/computing ID; non-zero exit → stop and show output; always regenerate `BOARD.md` if pull printed the resolved line; push after commit and relay any `sync:` warning in one line). Commands use `<backlog-root>/scripts/sync.sh pull <backlog-root>` so they work from the global install. Create step 3 and Update step 1 start with "Run Sync pull"; Create step 6, Update step 5 and board-only regen end with "Run Sync push".

- [ ] **Step 2: Rule** — under Commit Format add: "Every skill commit is preceded by `scripts/sync.sh pull` and followed by `scripts/sync.sh push`."

- [ ] **Step 3: README** — in Daily use add two sentences: the skill pulls from `origin` before each change and pushes after, so the backlog stays in sync across machines; no `origin` or no network is fine — work stays local until the next push. Add `scripts/sync.sh` row to the engine table.

- [ ] **Step 4: Verify** — `bash scripts/test-sync.sh && bash scripts/test-update-engine.sh && bash scripts/test-install-global.sh` all pass; `grep -n "sync.sh" .cursor/skills/kaizen/SKILL.md .cursor/rules/kaizen.mdc README.md ENGINE_MANIFEST` shows each file.

- [ ] **Step 5: Commit**

```bash
git add .cursor/skills/kaizen/SKILL.md .cursor/rules/kaizen.mdc README.md
git commit -m "feat: pull and push origin around every kaizen change"
```
