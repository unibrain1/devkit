---
name: hotfix
description: "Run the hotfix procedure for a production emergency: production is broken, data is at risk, or a security exposure exists. Use when the user starts a hotfix or asks how to handle an urgent production defect."
---

# Hotfix

Use this procedure when production is broken, data is at risk, or a security
exposure exists.

1. Capture the issue with `/flow:new-issue` (`signal:defect`). During another
   issue, use `/flow:found`, which records the paused issue.
2. Run `/flow:start-issue <N> --hotfix`. It branches from `main`. The
   per-issue commands then run as usual, with PR base `main`.
   - The command stops before the branch when the next patch version is
     taken: an open milestone or a `milestone/*` branch on `origin` has
     that version. The hotfix tag would collide with the milestone. Change
     the milestone version first.
   - If the project has a `milestone_setup` key, the app holds its own
     version. In the hotfix PR, set that version by hand to the next patch
     version: the newest `vX.Y.Z` tag on `origin/main`, with the patch
     number plus one. Change the same file that `milestone_setup` writes.
   - Do not run `milestone_setup`. It reads the version from a milestone
     branch name, and a hotfix branch has no version in its name.
3. After `/flow:ship-issue` merges the PR, tag the patch release:
   `flow-release-hotfix <PR>`. It tags the merge commit with the next patch
   version and creates the GitHub release. In the devkit repo, it also
   moves the `stable` branch to the merge commit, so the user-level install
   gets the fix. In a container repo, the
   published release starts the image publish. A draft release publishes
   nothing until you publish it. Wait until `image / Build` passes. The
   host gets the fix only after you pin the new `X.Y.Z` on it. `latest` alone deploys nothing. Run the script
   with `--dry-run` first to see the tag. If the project's deploy procedure makes its own hotfix tag, remove
   that tag step from the deploy procedure first. `flow-release-hotfix`
   makes the tag.
4. Deploy the patch release with the project's deploy procedure. Get it
   with `flow-project-fact deploy`. If the project has no `deploy` key, ask
   the user for the procedure. Do not guess.
   If the hotfix changes a reusable workflow, run
   `flow-devkit-pins --templates <tag>` and `flow-devkit-pins --bump <tag>`
   by hand after the tag.
5. Merge `main` into the open milestone branch, if one exists. The patch
   release ends with this merge.
6. To resume a paused issue, type the command that `/flow:ship-issue`
   names: `/flow:ship-issue <paused-N>` if the paused issue has an open PR,
   otherwise `/flow:start-issue <paused-N>`.

The rules for the hotfix track are in the `flow:workflow` skill,
`references/interrupts.md`.
