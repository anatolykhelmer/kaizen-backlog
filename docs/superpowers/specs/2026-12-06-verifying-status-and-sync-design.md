# kaizen-backlog — `verifying` Status and Remote Sync Design

**Date:** 2026-12-06
**Status:** Approved
**Origin:** Conversation about (1) a status for tasks whose fix is shipped but not yet proven on a real case, and (2) keeping one backlog in sync across several machines.

---

## Purpose

1. **`verifying` status.** A fix (skill, rule, checklist) is often shipped before a real situation proves it works. Today such a task is either left `in-progress` (looks unfinished) or closed as `done` (looks proven). A separate status makes "shipped, waiting for a real case" visible on the board.
2. **Sync with `origin`.** The user works with the same backlog from several machines. Every skill change must pull first and push after, so tasks are not lost and two machines never hand out the same task ID.

## Non-goals

- Syncing with `upstream` (the public template). Sync touches `origin` only.
- Automatic resolution of conflicts inside task files. Those go to the user.
- Changing `update-engine.sh` behaviour — it still never commits.
- Git hooks. They are not versioned and would need a per-machine install; they also cannot pull before the ID is computed.

## Part 1 — `verifying` status

**Name:** `verifying`. Not `testing` (collides with the default category `testing` on the board), not `staging` (reads as a deploy environment). *My call; user did not object.*

**Meaning:** the deliverable exists and is in use; the task waits for a real situation that shows whether the fix works.

**Transitions** (replace the block in `kaizen.mdc`, mirror in `SKILL.md`):

```
open → in-progress → verifying → done
in-progress → done            (allowed; see check below)
verifying → in-progress       (verification failed)
open → superseded
in-progress → superseded
verifying → superseded
done → superseded
```

**Checks the skill performs:**

| Transition | Check |
|---|---|
| `in-progress → verifying` | `deliverable` is filled. |
| `verifying → done` | Decision Log has an entry describing the real case (what happened, when, how the fix behaved). All Acceptance Criteria checked. |
| `in-progress → done` | `deliverable` filled, all criteria checked (as today). **Plus** the skill asks "Was it verified on a real case?" and records the answer in the Decision Log entry. *(Decided with user: direct transition allowed, with the question.)* If not verified, the skill suggests `verifying`; if the user still closes it, the "Verified on a real case" criterion is checked with "n/a: {reason}". *(My call.)* |
| `verifying → in-progress` | Decision Log entry explaining why verification failed is required; the skill does not change status without it. *(Decided with user.)* |

**Template (`templates/task.md`):** split the first criterion into two:

```
- [ ] Deliverable is created
- [ ] Verified on a real case (see Decision Log)
```

No existing tasks, so no migration.

**Board:** new section `## Verifying` between `In Progress` and `Done`; new `Verifying` row in the summary table; empty text `_No tasks being verified._`. Update the Board Generation section of `SKILL.md` and regenerate `BOARD.md` in this repo so the empty board shows the new section.

## Part 2 — Sync via `scripts/sync.sh`

*Approach B, chosen by user* (over: A — prose-only instructions in the skill; C — git `post-commit` hook). Reason: rebase and conflict handling should be deterministic across Cursor and Claude, not depend on how an agent reads prose.

**Script:** `scripts/sync.sh`, bash, same style and exit-code discipline as `update-engine.sh`. Resolves the repo via `git -C "$ROOT"` so it works from the global install; takes the backlog root as an optional argument (default: git top-level of CWD).

- **No `origin` remote** → print nothing, exit 0. Both subcommands are no-ops.
- **`sync.sh pull`**
  - If the current branch has no counterpart on `origin` → no-op, exit 0.
  - `git pull --rebase --autostash origin <current-branch>`. *(`--autostash` is my call: a hand-edited, uncommitted task file must not block the skill.)*
  - Network/auth failure → warning on stderr, exit 0 (work continues offline; the next successful push carries everything).
  - Rebase conflict **only in `BOARD.md`** → take either side, `rebase --continue`, exit 0, and print a line telling the agent to regenerate the board. The skill regenerates `BOARD.md` after every operation anyway.
  - Conflict in any other file → `git rebase --abort`, list the files, exit non-zero. The skill stops and shows this to the user.
- **`sync.sh push`**
  - `git push origin HEAD`.
  - Failure (offline, auth, rejected) → one-line warning with the reason, exit 0. A rejected push (someone pushed meanwhile) prints a hint to run the operation again; no automatic retry. *(My call: keep the script simple.)*

**Skill changes (`SKILL.md`):** a short **Sync** section used by Create, Update, and board-only regeneration:

1. Before reading tasks or computing an ID: run `<backlog-root>/scripts/sync.sh pull`. Non-zero exit → stop and show the output.
2. Make the change, regenerate `BOARD.md` (always, after a pull that resolved a board conflict), commit as today.
3. After the commit: run `<backlog-root>/scripts/sync.sh push`. Relay any warning to the user in one line.

The `kaizen.mdc` rule gets one line: "Every skill commit is preceded by `sync.sh pull` and followed by `sync.sh push`."

**Engine:** add `scripts/sync.sh` to `ENGINE_MANIFEST` and to `DEFAULT_PATHS` in `update-engine.sh`; add a row to the README engine table; README **Daily use** gets two sentences on sync (pull before, push after, only `origin`, offline is fine).

## Tests

`scripts/test-sync.sh`, modeled on `test-update-engine.sh`, using a local bare repo as `origin` and two clones as "machines":

- No `origin` → both subcommands exit 0, nothing happens.
- Clone A commits and pushes; clone B `pull` sees the commit.
- Both clones commit only `BOARD.md` changes offline; B's `pull` resolves automatically and exits 0.
- Both clones change the same task file; B's `pull` aborts the rebase, exits non-zero, working tree is back to pre-pull state.
- Unreachable `origin` → `pull` and `push` warn and exit 0.
- Uncommitted change in a task file survives `pull` (autostash).

Status changes are prose-only (skill/rule/template/board) and are checked by reading, not by tests.

## Left to the builder

- Exact wording in `SKILL.md` and `kaizen.mdc`.
- Which side of `BOARD.md` the script keeps on conflict (irrelevant — it is regenerated).
- Whether `sync.sh` prints a success line or stays silent on success.
