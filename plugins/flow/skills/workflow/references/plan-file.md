# Plan file

`/flow:start-issue` writes the plan file at Step 9 and resumes it at Step 2.5. This file holds the template and the rare branches.

## Header lines

- `**Milestone:**` is the `milestone/*` branch that Step 3 found. In hotfix mode, write `none (hotfix)`. Then add this line directly below it, so the PR opens and merges against `main`:

  ```markdown
  **PR base:** `main`
  ```

  Write this line only in hotfix mode. `/flow:execute-plan`, `/flow:commit-push-pr` and `/flow:finish-issue` treat a plan that has it as a hotfix plan.
- `**Combine group:**` — write this line only when Step 2 found a `Combine into one PR with …` comment. Write `combined with #A, #B` or `declined — #ISSUE_NUMBER alone`.
- `**Risk flag:**` — `yes` or `no`. The rule is in `build.md`, "Plan rules".

## Template

Include only the sections that apply, per Step 7.4's list. `## Acceptance criteria`, `## Not doing` and the `**Risk flag:**` line are always required.

```markdown
# Issue #<NUMBER>: <Title>

**Branch:** `<branch-name>`
**Milestone:** `<milestone-branch>` (e.g. `milestone/v2.17.0`; hotfix mode: none (hotfix))
**Combine group:** combined with #A, #B | declined — #<NUMBER> alone (only when Step 2 found a combine comment)
**Risk flag:** yes|no
**Sweep:** <terms and file names searched in Step 7.3.5>
**Status:** Draft — pending approval

## Acceptance criteria
<!-- required: copied word for word from the issue, or written at the plan gate -->

- [ ] <one testable criterion>

## Not doing
<!-- required: at least one line. Edge cases and nearby work this plan refuses -->

- <thing this plan does not build> — <one-line reason>

## Bug Escape Analysis
<!-- if bug issue -->

## Existing Functionality
<!-- decision from Step 7.1 -->

## Database & Security Considerations
<!-- from Step 7.2 -->

## Architecture & Design
<!-- your approach, alternatives considered, why this one -->

## Classification values
<!-- if the change adds a classification: each value and the action for it -->

## Implementation Checklist

Each item is one concrete, independently verifiable action. Mark file(s)
touched and parallel-safety so `/flow:execute-plan` can decide fan-out and so any
agent can re-check completion against actual repo state.

- [ ] <Action> — `path/to/file` (parallel-safe)
- [ ] <Action> — `path/to/other-file` (parallel-safe)
- [ ] <Action> — `path/to/file` (depends on: <previous item's short name>)
- [ ] Run the tests that `flow:senior-test-engineer` wrote, verify pass
- [ ] If the `issue_checks` key exists: run the `issue_checks` command and
      fix what it reports (`/flow:execute-plan` runs it too)

## Ledger items
<!-- from the cleanup ledger (Step 9, "Pull ledger items"). Omit when no file this plan edits has open items -->


Copy each open ledger item for a file this plan edits, word for word, as
``- [ ] <item> — `path/to/file` ``. Add each approved item to the
Implementation Checklist too, so `/flow:execute-plan` does it. When
`/flow:execute-plan` fixes an item, it deletes the item's line from the
`ledger` file and ticks the line here (`- [x]`).
`/flow:review-pr` compares this section with the open items for the changed
files.

## Found in passing
<!-- from Step 5.5 and /flow:found; omit when empty -->

- Fixed in this PR: <one line> — `path/to/file`
- Considered, dropped: <one-line reason>

## Review decisions
<!-- written by /flow:review-pr; omit when empty -->

## Test Plan
<!-- from flow:senior-test-engineer, if consulted -->

## Documentation Plan
<!-- from flow:technical-documentation-writer, if consulted -->
```

**Checklist item granularity**: write one item for each action that one agent run can complete and a later check can verify against repo state. Examples: a function exists, a file exists, a test file passes. Do not write one item for a broad phase like "Implementation".

**Parallel-safety annotations**: mark an item `(parallel-safe)` only when both are true:

- Its files do not overlap with the files of any other parallel-safe item.
- It has no ordering dependency on another item's output.

Mark true dependencies with `(depends on: <item>)`. When in doubt, do not mark `(parallel-safe)`. A false `(parallel-safe)` can make two agents corrupt the same file.

## Merge a deviation

Do this when a resumed plan has a `## Deviation` section. `/flow:execute-plan` does only the work in the Implementation Checklist, so the deviation must go into the checklist before approval:

1. Add each checklist item that the deviation adds to `## Implementation Checklist`, in the checklist item form, with its file and its parallel-safety annotation.
2. Change each checklist item that the deviation changes, in place.
3. Keep the `## Deviation` section. The user sees it first at the plan gate.

Then do "Pull ledger items" in Step 9 for the files that the deviation added. Then set the `**Risk flag:**` line again over every file that the Implementation Checklist names. A new file can change the flag from `no` to `yes`. Do not change `yes` to `no` without the user's answer.

## Resume an existing plan

Step 2.5 sends the command here when an issue branch exists. The branch is on this machine or on `origin`.

**No plan file, and an issue branch.** An earlier run stopped before Step 9. Do these steps:

1. If the issue branch is already checked out, go to item 3.
2. Run `git status --porcelain`. If it prints anything, stop, as in Step 3. Check out the branch. If it is only on `origin`, run `git checkout -b BRANCH_NAME origin/BRANCH_NAME`.
3. Do Step 4.5. The earlier run may have stopped before it. Its commands are safe to run again.
4. Go to Step 5. Use this branch name in the plan (Step 9). Hotfix mode comes from `--hotfix` in `$ARGUMENTS`, as on a new start.

**A plan file, and an issue branch.** Resume. Do these steps:

1. If the issue branch is checked out, go to item 3. Uncommitted changes are allowed here, because `/flow:execute-plan` leaves its work uncommitted when it stops on a deviation.
2. Run `git status --porcelain`. If it prints anything, stop, as in Step 3. Check out the branch. If it is only on `origin`, run `git checkout -b BRANCH_NAME origin/BRANCH_NAME`.
3. Read the plan's `**Status:**` line. If it is `Approved — ready for /execute-plan` or later, tell the user to type `/flow:execute-plan ISSUE_NUMBER`. Then stop.
4. Otherwise (`Draft — pending approval`), do not do Steps 3 to 8 again. Go to Step 9 and present the existing plan file. Keep its content. Step 9 changes only the deviation merge, the ledger items, the risk flag, and the gate checks. If the plan has a `## Deviation` section, show it first.
