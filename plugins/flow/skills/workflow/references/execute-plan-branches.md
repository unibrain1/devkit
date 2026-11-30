# execute-plan branches

`/flow:execute-plan` reads this file for the rare branches. Each heading names the command step that points here.

## execute-plan Step 1: No plan file

Stop. Tell the user: "No plan file found for this issue in this checkout. The `plans` folder is git-ignored, so each clone and worktree has its own copy. If you planned this issue in a different clone or worktree, run `/flow:execute-plan` there. Otherwise, run `/flow:start-issue <NUMBER>` first."

## execute-plan Step 2: Status is not Approved

Read the plan file's `**Status:**` line:

- **`Draft — pending approval`**: stop. Tell the user: "This plan is not approved yet. Type `/flow:start-issue <NUMBER>`. It finds the existing branch and plan and continues at its approval step (Step 9)."
- **`Implemented — pending commit/PR`**: a previous run reached Step 8. Run Step 3. If every item is verified done or marked N/A (Step 8, "The N/A marker"), and the release notes have this issue's entry (Step 6.7), go to Step 9. For a hotfix plan (it has the line ``**PR base:** `main` ``) and when the `release_notes` key is absent, check only the items. If an item is not done, set the status line back to `**Status:** Approved — ready for /execute-plan` and continue from Step 4.
- **Anything else** (for example `complete`, or an unknown value): stop and show the user the status line. Ask how to proceed, as plain text.

## execute-plan Step 5: Deviation rule

Stop all implementation. Do not make the change. Then:

1. Add a `## Deviation` section to the plan file, below the header. State the change, why the plan cannot work without it, and the checklist items it adds or changes. Write each added item in the checklist item form, with its file and its parallel-safety annotation. Do not edit the Implementation Checklist. `/flow:start-issue` merges the items, as the `flow:workflow` skill, `references/plan-file.md`, "Merge a deviation", says. Then the user approves the merged plan.
2. Post a comment on the issue that states the deviation and asks for re-approval: `gh issue comment <NUMBER> -R <repo> --body "<text>"`.
3. Set the plan's status line to `**Status:** Draft — pending approval`.
4. Tell the user as plain text: "The plan needs re-approval. The plan file holds the state, so you may run `/clear` first. Type `/flow:start-issue <NUMBER>`. It continues at its approval step. Then type `/flow:execute-plan <NUMBER>`." Then stop. Leave the work done so far uncommitted.

## execute-plan Step 6: Risk classes

A careful code-review pass misses these bugs, because nothing ran the risky path.

- **New or changed database queries**: run the query against a real local database before you mark the item done. Zero matching rows is enough to prove that the query is valid under the project's SQL mode and column types. A query that looks correct can still fail on the real schema (for example, comparing a `DATE` column to `''` under a strict SQL mode). Include the exact command and output as evidence when you check off the item.
- **Any new public method that accepts structured input** (an array, a DB row, JSON-decoded data) from a caller that might build it dynamically: tell the `flow:senior-test-engineer` to add, besides the tests in the plan's Test Plan, at least one test for each structured parameter that passes a **malformed or wrong-typed** value (not only a missing key). The test asserts the method's own documented failure mode, not merely "no crash." For example, a method that takes a record with a string `label` needs a test that passes a number as `label`. A wrong-typed value can reach a strictly-typed helper and throw a generic type error instead of the documented exception.

## execute-plan Step 6.6: Ledger check exit codes

- **Exit 2** — the ledger file is missing or unreadable. Treat it as "can't verify," not "clean". Tell the user and continue.
- **Exit 1** — usage error. Correct the input and run it again.
- **Exit 3** — no merge base. Stop and tell the user. The base ref from Step 6.4 is wrong, or the branch does not share history with it.
- **Exit 10** — no `ledger` key. Step 0 skips this step already.
- **Any other exit code** — a `git` command failed. Treat it as "can't verify". Show the user the stderr and continue.

## execute-plan Step 7: Round two and the two-round ceiling

**A fresh agent triages round two's findings, not this session.** This session wrote round one's fix, so it has a stake in the fix being correct. Launch a fresh `general-purpose` agent (not a fork, because a fork inherits the belief that the fix worked). Give it round two's raw findings, the corrected diff, and the triage table in Step 7. Ask it for the Blocking/Advisory/Note class of each finding. Use its classes, not your own read, to decide whether round two is clean. Launch the triage agent only when round two has findings.

**The two-round ceiling.** If a third round is needed, stop. Three rounds of fixes mean the plan was wrong. Use AskUserQuestion to re-gate the plan (the `flow:workflow` skill, `references/review.md`, "Two-round ceiling"):

- Question: "This is the third review round on #NNN. What's the call?"
- Options: `Re-scope the plan` (recommended: the remaining findings suggest that the approach is the problem), `Split the rest into a follow-up issue`, `Keep fixing in this PR` (say why)

## execute-plan Step 8: Red first

This is the fallback for Step 6, "Every new test". If the plan has a `## Bug Escape Analysis` section and no `**Red first:**` line, launch `flow:senior-test-engineer` to run its red-first check. Write its result as `**Red first:** <failure line>` or `**Red first:** not checked — <cause>`, at the start of its own line. `/flow:commit-push-pr` copies the line into the PR body.
