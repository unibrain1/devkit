# Interrupts

## Interrupts and the hotfix track

Only one thing interrupts a milestone: production is broken, data is at risk, or a security exposure exists. That work is a hotfix.

- A hotfix branches from `main`.
- It ships as a patch release, outside the milestone. Its tag is the newest `vX.Y.Z` tag on `main`, plus one patch number (for example `v1.4.0` to `v1.4.1`).
- It does not join the milestone or change its scope.
- The procedure is in the `hotfix` skill (`flow:hotfix`).

Everything else queues. Acknowledge the request. Capture it with `/flow:new-issue`. Let it wait for the next planning session. Do not reorder the release.

### Entry points

Choose the entry point by the state of the current work.

| State | Run | Then |
| --- | --- | --- |
| No issue in progress | `/flow:new-issue` with `signal:defect`. Labels: `bug`, `triage`. | Its last step names `/flow:start-issue <N> --hotfix`. |
| An issue in progress | `/flow:found`. It creates the hotfix issue with labels `bug`, `triage`, `signal:defect`. It writes `Paused for hotfix: #<N>` in the hotfix issue body. | Save the paused work. Then run `/clear`. Then run `/flow:start-issue <N> --hotfix`. |

Do not use `/flow:found` when no issue is in progress. It is for finds made during an issue.

### Save the paused work

- Commit the work on the issue branch. Prefer this. `/flow:start-issue` stops while uncommitted changes exist.
- Or stash the work. Before the paused issue resumes, check out its branch and run `git stash pop` on that branch.

### Hotfix rules

- `/flow:start-issue <N> --hotfix` branches from `origin/main`.
- It stops before the branch when an open milestone or a `milestone/*` branch on `origin` has the next patch version. `flow-release-hotfix` runs the same check (`flow-check-hotfix-version`) at the tag step.
- The plan gate applies.
- The `Paused for hotfix: #<N>` line in a hotfix issue body names the paused issue. `/flow:start-issue` does not treat it as a combine group or a scope-down.
- The branch name uses the milestone-mode prefixes (`bug/`, `feature/`, `issue/`). The PR base `main` marks the hotfix, not the prefix.
- The issue gets no release-notes entry.
- The plan records `none (hotfix)` as the milestone and `main` as the PR base.
- The command skips the readiness check.
- The command writes the acceptance criteria in the plan. It posts them to the issue on approval.
- A hotfix takes no cleanup ledger edits. `/flow:start-issue`, `/flow:execute-plan`, and `/flow:review-pr` skip the ledger.
- A deferred finding on a hotfix PR has two outcomes: a new issue (defects only), or skip.
- `/flow:commit-push-pr` reads the PR base line in the plan. It opens the PR against `main`.
- `/flow:finish-issue` sees the `main` base and runs its hotfix mode. It merges into `main`. It skips the release-notes update.
- If the PR base is wrong, `/flow:finish-issue` asks the user to retarget the PR or proceed as a hotfix.

### After the hotfix merges

1. Do steps 3 to 5 of the `hotfix` skill: tag with `flow-release-hotfix <PR>`, deploy, and merge `main` into the open milestone branch.
2. Run `/clear`.
3. Type the command that `/flow:finish-issue` names. The command depends on the paused issue, if the hotfix issue has a `Paused for hotfix:` line:
   - The paused issue has an open PR: `/flow:address-pr-comments <paused-PR>`. The implementation finished. Do not run `/flow:start-issue` again.
   - The paused issue has no open PR: `/flow:start-issue <paused-N>`. It resumes the plan at its approval step, or tells the user to run `/flow:execute-plan`.
   - No `Paused for hotfix:` line: `/flow:start-issue <next>`.

The milestone work resumes after the patch release.
