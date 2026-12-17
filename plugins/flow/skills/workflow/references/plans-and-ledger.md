# Plans and ledger

## Plan files

The `plans` key names the plans folder. The folder must be git-ignored.

- Never commit a file in the `plans` folder.
- Remove a plan file with `rm`. Do not use `git rm`.
- `issues/` holds one plan per issue: `issues/issue-<NNN>-<slug>.md`.
- `releases/` holds the release files: `<version>-retro.md` and the review marker `<version>-review.done`.
- The `private_paths` key lists paths that must never enter a commit. A guard hook and `/flow:ship-issue` block them.

### Plan header

The header fields and the template are in `plan-file.md`. The `Status` value is `Draft — pending approval`, `Approved — ready for /execute-plan`, or `Implemented — pending commit/PR`. `flow-check-plan-state` matches the approved text exactly. A hotfix plan also has a `**PR base:**` line.

### Plan sections

The section list is in `plan-file.md`, "Template". Other files write three parts:

- `## Deviation` and `## Approved deviation`: see `build.md`, "Deviation".
- `## Review decisions`: declined review findings. See `review.md`.
- The review fingerprint line and the code fingerprint line: written from `flow-review-fingerprint --size`. The first names the clean review lanes. The second hashes the diff without text files.

## Cleanup ledger

The `ledger` key names the cleanup ledger file. A cleanup find does not get its own issue. It goes in the ledger.

The ledger has one heading per file. Each open item is one `- [ ]` line under it.

- Add an item: edit the file. Put the line under the file heading. Add the heading in path order if none exists. Do not add an item whose text already exists. Put the edit in the PR of the current branch.
- Fix an item: remove its line in the PR that fixes it. Remove the file heading too, when no items remain. The file holds no `- [x]` lines. Git history is the record.
- Find the items for a change: `git diff --name-only <base>..HEAD | flow-ledger-items-for-files`. It prints `path: item text`.
- Move or remove a file only with its ledger group. Remove the file heading in the same change.
- Drop a cleanup find that has no named benefit. `/flow:found` writes `Considered, dropped: <reason>` in the plan, so a later review does not raise it again.

Each command uses the ledger at one step:

| Command | Ledger action |
| --- | --- |
| `/flow:found` | Adds a cleanup find with an edit. |
| `/flow:start-issue` | Copies the items for each file the plan edits into `## Ledger items`. The plan gate approves them. Skipped for a hotfix. |
| `/flow:execute-plan` | Removes the line of each item it fixes, and ticks it in the plan. Checks the edited files for items the plan does not list. It asks about all of them in one batched question (`review.md`, "Decision rounds"), with the options fix now, add to the plan and fix, or leave. Checks that no ticked item remains in the file. Skipped for a hotfix. |
| `/flow:review-pr` | Reports each open item for a changed file as a Recommendation. It asks about all items in one batched question (`review.md`, "Decision rounds"). Fix now removes the line. Keep in ledger records `Deferred: ledger` and changes nothing. Other findings go to a new issue (defect) or to the ledger (cleanup). |
| `/flow:ship-issue` | Removes the line of an item that one of its Blocking fixes completes, and commits the edit with the fixes. A deferred Advisory item goes to a new issue (defect) or the ledger (cleanup). Writes each `Deferred: ledger` line after the merge. Reports the open items that remain in the files of the PR. Makes no ledger edit for a hotfix. |

## Release notes

The `release_notes` key gives the path pattern. `{version}` is the milestone version.

- `/flow:start-milestone` writes the draft release notes. Each issue has a `WIP:` prefix under "Issues Resolved". The order of the entries is the approved issue order.
- `/flow:execute-plan` fills in each issue's real changes.
- `/flow:ship-issue` removes that issue's `WIP:` prefix when its PR merges.
- `/flow:execute-plan` keeps the `WIP:` prefix. Only `/flow:ship-issue` removes it.
- `flow-check-wip-markers` finds any `WIP:` prefix left in the release notes. `/flow:review-milestone` stops when a `WIP:` entry remains.
- `flow-check-milestone-scope-drift` compares the release notes with the milestone's current issues.
