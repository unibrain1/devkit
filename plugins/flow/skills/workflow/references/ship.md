# Ship

## Release when the theme is true

Release when the theme sentence is true. Do not wait for an empty list.

- If open issues remain and the theme is true, ship. Return the open issues to the backlog.
- If the list is empty and the theme is false, the milestone is not done.
- The user judges whether the theme is true. Ask.

## Finish the milestone

`/flow:finish-milestone <version>` gates the milestone branch. The command file holds the steps. In short, it:

1. Lists the issues still open in the milestone. For each, the user chooses: finish it first, or remove it from the milestone.
   - If the user chooses to finish any issue, the command stops before it removes anything. Run the per-issue commands, then run `/flow:finish-milestone` again.
   - A removed issue loses its milestone and its `WIP:` release-notes entry.
2. Merges `main` into the milestone branch before the first check. A conflict stops the command, and no check runs.
3. Checks for leftover plan files, runs `verify`, and runs `flow-check-milestone-scope-drift`.
4. Finalizes the release notes. Asks the retrospective questions.
5. Runs `milestone_checks` (`{version}` is the milestone version) and updates the docs.
6. Runs the cross-PR security check, a local multi-agent review, and a milestone-level deep review.
   - Each Medium or Low finding goes to the cleanup ledger (no behavior change) or to a new issue (a defect).
   - When build or install tooling changed, add a fresh-checkout smoke test.
7. Pushes `milestone/<version>` to `origin`.
8. Writes the completion marker `<version>-review.done` in the `plans` folder under `releases/`. The marker records the pushed commit.

## Ship the milestone

`/flow:ship-milestone <version>` checks the branch again. It stops in these cases:

- The release notes have a `WIP:` entry.
- The marker is missing.
- The marker's commit is not the branch tip.

In each case, the user runs `/flow:finish-milestone <version>`.

The command checks that the version is newer than the last tag before it opens a PR. Run `flow-check-version-newer <version>`. The version must start with `v`. The last tag may lack it.

When the checks pass, the command opens the PR to `main`. It reuses the PR if one is open.

It checks that the CI review posted and CI is green. `flow-verify-ci-review` accepts only a review with a verdict for the head commit, and only when the review run that the verdict names confirms it (`docs/ci-workflows.md`, "Where the flow scripts read the verdict").

- The command fixes a Blocking or Important finding on the milestone branch, before the merge approval.
- After each fix passes `verify` and reaches the remote, move the marker's `sha:` line to the pushed commit.
- A commit that did not go through this loop needs `/flow:finish-milestone`.
- A PR that changes a review workflow file has no Claude verdict (the self-review limit). The command then asks once whether a person reviewed the PR. The review check fails for such a PR until each changed file is a workflow file, or a user who can write to the repo adds the `person-reviewed` label (`docs/ci-workflows.md`, "When the caller file changes").

Then the command checks these items before it merges:

- No Blocking or Important finding is open. The person review replaces this check when the PR has no Claude verdict.
- The milestone scope matches the release notes.
- If the `release_checks` key exists, the command passes. `{version}` in the value is the milestone version.
- If the `required_checks` key exists, `flow-check-required-checks` passes on the milestone PR. A skipped check does not pass.

The command asks one merge approval: `Stop` or `Merge and release`. After the user approves, `flow-release-milestone` merges the PR, tags the merge commit, creates a GitHub release, and closes the milestone. In devkit, it moves `stable` to the release commit after the tag push. It removes the `milestone/*` branch. Before the merge, it waits until the required checks of `main` and the checks in the `required_checks` key pass on the PR head that it pushed.

The script reads the branch protection and the rulesets of `main` to choose the merge method:

- `main` requires linear history: `--squash`. The tag and the commit are one-to-one.
- `main` does not require linear history, or the GitHub plan has no branch protection (a private repo on GitHub Free): `--merge`.
- The script cannot read the protection or the rulesets: it exits 1 and changes nothing. The classic protection read needs admin read access.

The `release` key sets the release type:

- `publish`, or no key: the release is published and marked Latest.
- `draft`: the release is a draft. The deploy procedure publishes it.
- Any other value: the command stops before the merge and the tag.

No flow command makes or checks a deploy sheet. A project can check one with `milestone_checks` or `release_checks`. Put `{version}` in the value if the check needs the milestone version.

Deploy with the procedure from `flow-project-fact deploy`. If the key is missing, ask the user. Update the `release_notes` file in a PR before the release.

## Rerun the commands

- `/flow:finish-milestone` starts at the top after a stop or a branch change. It skips each step whose result exists for the current branch tip. A new commit runs the review steps again. The retrospective is not redone.
- `/flow:ship-milestone` reuses an open PR, and the release script skips the work it already completed.
- If the script stopped after the merge, the milestone branch is gone. `/flow:ship-milestone <version>` finds the merged PR and resumes at the tag step.
- If the script stopped after it removed the release notes and before the merge, `/flow:ship-milestone <version>` finds the removal commit and resumes at the merge.

## Retrospective

The retrospective has three questions. One line per answer is enough. Write the answers to `<version>-retro.md` in the `plans` folder under `releases/`.

1. What did we ship that nobody needed? Name the issue.
2. What did we learn about this theme's audience?
3. What signal arrived that we ignored, and was that right?

`/flow:plan-milestone` reads the newest retro file. Question 1 is the only feedback loop that improves the gate.
