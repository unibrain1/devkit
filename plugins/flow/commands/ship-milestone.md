---
description: Open the milestone PR, wait for the CI review, fix the findings, ask one merge approval, then merge, tag, and publish the release
model: sonnet
argument-hint: "<version>"
---

# Ship Milestone

Keep output brief. Write terse status lines.

Ship a gated milestone branch in one command. Open the PR to `main`, check
that the CI milestone-level review posted, and fix each Blocking or
Important finding. Then ask one merge approval, and run
`flow-release-milestone`. The script merges the PR, tags the merge commit,
pushes the tag, publishes the GitHub release, and closes the milestone.

This command picks up where `/flow:finish-milestone` ended (its Step 10
pushed the branch and wrote the review marker).

The method is in the `flow:workflow` skill, `references/ship.md`, "Ship the
milestone".

The user can type `/flow:ship-milestone $ARGUMENTS` again after a run stops.
Step 1 finds a PR that an earlier run merged. Step 3 reuses an open PR.

## Arguments

- `$ARGUMENTS` — the milestone version number (for example `v2.17.0`).
  Required.

## Important

- **The merge approval (Step 7) comes before the merge.** Do not run the
  release script without the explicit approval of the user. It is the point
  of no return.
- **Closing keywords are critical.** Without them in the PR body, issues do
  not close on merge. Use them only for issues that a merged PR resolved.
- The PR MUST target `main`, not any other branch.
- Push only `milestone/$ARGUMENTS`, only to `origin`, and only for finding
  fixes in Step 4. After each verified fix push, Step 4 moves the `sha:`
  line of the marker to the new tip. In the devkit repo, Step 8.5 also
  pushes the new branch `devkit-pin/$ARGUMENTS`, only to `origin`. Never
  push `main`. Only `flow-release-milestone` changes `main`, and it pushes
  only to `origin`. In the caller repos, `flow-devkit-pins --bump` makes the
  branch `devkit-pin/$ARGUMENTS` and the PR through the GitHub API.
- This command does not finalize release notes. Send the user to
  `/flow:finish-milestone` if they are incomplete.
- The `release` key sets the release type. `publish`, or no key, publishes
  the release as Latest. `draft` makes a draft. The deploy procedure
  publishes it (Step 9). Any other value stops the command in Step 0.
- The script picks the merge method from the rules of `main`. If it cannot
  read the branch protection or the rulesets, it stops (Step 8).
- The script deletes the `milestone/*` branch after the merge (Step 8). A
  branch that stays keeps the milestone count up (the `flow:workflow` skill,
  `references/plan.md`, "Milestone limit").

## Step 0: Project facts

0. If `$ARGUMENTS` does not match `^v[0-9]+\.[0-9]+\.[0-9]+$`, stop. Tell
   the user: "Give the milestone version, for example `v2.17.0`." Step 1
   uses the value in shell commands and in a file path.
1. Run `flow-project-check`. If it fails, show its output and stop. The
   output names the fix: a `.claude/project.md` key, or the one-line update
   for an old flow plugin.
2. Read each fact that this command needs with `flow-project-fact <key>`:
   `plans`, `release_notes`, `milestone_checks`, `verify`, `release_checks`,
   `required_checks`, `release`, `deploy`.
3. If `plans` or `release_notes` is absent, stop. Tell the user: "This
   command reads the review marker in the `plans` folder and needs the
   `plans` key. `flow-release-milestone` needs the `release_notes` key. Add
   them to `.claude/project.md`."
4. Call `<plans>/releases` the `RELEASES` folder. Replace `{version}` in the
   `release_notes` value with `$ARGUMENTS`. Call the result `NOTES_PATH`.
5. Run `flow-repo`. Keep the result as `REPO`. Use `$REPO` in each command
   below.
6. If `release_checks` is absent, add "release_checks: no key in
   .claude/project.md" to the skipped list. If `required_checks` is absent,
   add "required_checks: no key in .claude/project.md" to the skipped list.
   If `deploy` is absent, ask the user as plain text for the deploy
   procedure when Step 9 needs it. If another key is absent, add its step
   to the skipped list when you reach that step.
7. Keep the `release` case. Exit 1 from `flow-project-fact release` means
   the key is absent.
   - Absent or `publish`: the case is **publish**.
   - `draft`: the case is **draft**.
   - Any other value: stop. Tell the user: "The `release` key must be
     `publish` or `draft`. Fix `.claude/project.md`."

## Workflow

### Step 0a: Initialize TaskList

Before any other action, use TaskCreate to make one task for each step:
find the state and check the branch, check the version and the milestone
checks, create or reuse the PR, check the CI review and CI status, check
the release preconditions, run the release checks and the required checks,
ask the merge approval, run `flow-release-milestone`, open the pin PRs
(devkit only), output the summary.
Set each task to `in_progress` when you begin it and `completed` on
success. On failure, leave it `in_progress` and show the error.

### Step 1: Find the state and re-verify that the branch is review-ready

```bash
git status --porcelain
```

If this prints anything, stop. Show the list and tell the user to commit or
stash the changes. A checkout carries them onto the milestone branch.

Look for a milestone PR that an earlier run merged:

```bash
gh pr list --base main --head milestone/$ARGUMENTS --state merged \
  --json number,title,url
```

- **The `gh` call failed** — stop and report the error. An empty result from
  a failed call is not "no merged PR".
- **One merged PR** — this is a **resume after the merge**. Read
  `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`,
  "ship-milestone Step 1: Resume after the merge", and follow it.
- **More than one merged PR** — stop and ask the user which PR to use, with
  AskUserQuestion. Put each PR in an option. Use at most 4 options.
- **No merged PR** — go on below.

```bash
git branch -a | grep "milestone/$ARGUMENTS"
git checkout milestone/$ARGUMENTS
git pull --ff-only origin milestone/$ARGUMENTS
```

If the branch does not exist, stop and report the error. If the checkout or
the pull fails, stop and report the error.

**Do not trust that `/flow:finish-milestone` finished.** Check the repo
state:

- Release notes have no remaining `WIP:` markers:

  ```bash
  flow-check-wip-markers $ARGUMENTS
  ```

  Exit 1 or 2 means markers remain or the notes file is missing. Stop.
  Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 1: Marker or notes check failed", and follow it.

- **The verification and review steps (3.7, 9.5, 9.7, 9.8, 9.9) ran.**
  Clean release notes only prove that Step 6 finished. An interrupted
  `/flow:finish-milestone` run can leave clean notes with no review done.
  Check for the completion marker:

  ```bash
  cat "$RELEASES/$ARGUMENTS-review.done"
  ```

  If the marker is missing, or a line of one of the five steps is missing or
  is not `clean`, `findings-fixed`, `ran-clean`, or `not-applicable`, stop.
  Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 1: Marker or notes check failed", and follow it.

- **The marker covers the branch as it is now.** Its `sha:` line records the
  last reviewed tip. `/flow:finish-milestone` Step 10 writes it, and Step 4
  here moves it to each fix commit that Step 4 verified and pushed. A commit
  after that tip had no review:

  ```bash
  grep '^sha: ' "$RELEASES/$ARGUMENTS-review.done"
  git rev-parse origin/milestone/$ARGUMENTS
  git rev-list --count origin/milestone/$ARGUMENTS..milestone/$ARGUMENTS
  ```

  The `sha:` value must equal the `origin` tip, and the count must be `0`
  (`gh pr create --head` in Step 3 does not push). If not, stop.
  Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 1: Marker or notes check failed", and follow it.

### Step 2: Check the version, the merged-PR list, and the milestone checks

Check the version first. A wrong version stops the command before it opens
a PR:

```bash
flow-check-version-newer $ARGUMENTS
```

- **Exit 0** — newer than the last tag. Go on.
- **Exit 1** — not newer. Stop. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 2: Version not newer or unreadable", and follow it.
- **Exit 2** — the script could not read a version. If stderr says
  `git describe` failed, run
  `git fetch origin '+refs/tags/v*:refs/tags/v*'`, then run the script
  again. For any other cause, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 2: Version not newer or unreadable", and follow it.

Run these again. The branch can have changed since the
`/flow:finish-milestone` run:

```bash
gh pr list --base milestone/$ARGUMENTS --state merged --json number,title,url
git log main..milestone/$ARGUMENTS --oneline
git diff --stat main..milestone/$ARGUMENTS
```

If a command fails, stop and show the error. An empty result from a failed
call is not "no merged PR". Step 3 builds the `Closes #<N>` lines from it.

Run the milestone checks again. If the `milestone_checks` key is absent, add
"milestone_checks: no key in .claude/project.md" to the skipped list and go
to Step 3. Otherwise, replace `{version}` in the `milestone_checks` value with
`$ARGUMENTS`. Run the result as a shell command from the repo root.

- **Exit 0** — the checks pass. Go to Step 3.
- **Non-zero exit** — stop. Show the output. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 2: Milestone checks failed", and follow it.

### Step 3: Create the PR targeting main, or reuse the open one

Look for an open milestone PR from an earlier run first:

```bash
gh pr list --base main --head milestone/$ARGUMENTS --state open \
  --json number,url,body
```

If the `gh` call fails, stop and report the error. An empty result from a
failed call is not "No PR".

- **One PR** — reuse it. Record its number and URL. Build the body below
  from the data of Step 2. If the "Issues Resolved" or "Accepted Risks"
  section differs from the PR's body, replace the body:
  `gh pr edit <pr-number> --body-file <file> --repo $REPO`.
  Then go to Step 4.
- **More than one PR** — stop and ask the user which PR to use, with
  AskUserQuestion. Put each PR in an option. Use at most 4 options. The user
  types another one in `Other`.
- **No PR** — create it:

```bash
gh pr create \
  --base main \
  --head milestone/$ARGUMENTS \
  --title "$ARGUMENTS — <milestone name>" \
  --body "$(cat <<'EOF'
## Summary

<1-2 sentence description of the milestone's purpose>

## Issues Resolved

<One line for each issue that a merged PR resolved>

Closes #NNN — Issue title (PR #NN)
Closes #NNN — Issue title (PR #NN)

## Release Notes

See `<NOTES_PATH>` for complete release notes.

<!-- Include this section ONLY if RELEASES/$ARGUMENTS-accepted-risks.md
     exists (written by /flow:finish-milestone Step 9.8 when that step ran).
     When the file is absent, leave this section out. Copy its lines
     unchanged. Each line has the form below. <follow-up> is #<N> or
     "no follow-up". -->

## Accepted Risks

- <finding> — <reason> (<follow-up>)

## Test Plan

- [ ] All issue PRs were reviewed and merged into milestone branch
- [ ] Milestone checks pass (`milestone_checks`, if the project has them)
- [ ] Verification passed on the merged tree (`verify`, if the project has
      it; `/flow:finish-milestone` Step 3.7)
- [ ] Manual verification of key user flows
- [ ] Cross-PR security check completed (finish-milestone Step 9.5)

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
```

Replace `<NOTES_PATH>` with the path from Step 0. Fill in the data from
Step 2.

**CRITICAL**: The PR body MUST include `Closes #NNN` for every issue that a
merged PR in the list of Step 2 resolved, and for no other issue. Issue PRs
target the milestone branch, so only this PR, merged into main, closes
them. Do not write a `Closes` line for an issue with no merged PR.

### Step 4: Verify CI milestone review posted, with zero unresolved findings

The CI review workflow posts a milestone-level analysis as a PR comment.
`/flow:finish-milestone` Step 9.8 runs the same analysis locally only when
the PR changes a review workflow file. A job `conclusion: success` is not
proof that the comment posted. Check the comment and its content in one
call.

Run it with the Bash tool `timeout: 600000`:

```bash
flow-verify-ci-review <pr-number> 30 300 --trigger=label \
  --include-important --check-skip-tag
```

(30s/5min: milestone reviews run longer than per-push reviews.)

- **Exit 0** — comment confirmed, zero unresolved Blocking or Important
  findings. Note "posted normally" for the Step 7 summary and go on.
- **Exit 1** — the script could not check (`gh` auth, network, or rate
  limit). Stop. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 4: Exit 1, the script could not check", and follow it.
- **Exit 2** — comment confirmed, but an unresolved Blocking or Important
  finding remains. Fix it here, before the merge approval. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 4: Exit 2, fix the findings", and follow it.
- **Exit 3** — the PR title carries `[skip-review]` or `[WIP]`. The review job fails
  for this tag, so the required check fails (issue #86). Stop. Tell the
  user: "Remove the tag (`[skip-review]` or `[WIP]`) from the PR title. Then add the
  `deep-review` label to the PR (remove it first if it is there). Then type
  `/flow:ship-milestone $ARGUMENTS`."
- **Exit 4** — no review comment for the head commit, even after the
  script's one recovery attempt. Show the stderr of the script. Check
  whether the milestone branch changed a review workflow file (the `edited`
  case of the CI step "Check workflow match"; `docs/ci-workflows.md` in
  devkit). Run this on the milestone branch, because the script reads the
  caller from the work tree:

  ```bash
  (
    files=$(flow-review-workflow-files) || exit 2
    pr_files=$(gh api "repos/$REPO/pulls/<pr-number>/files" --paginate --jq '.[].filename') || exit 2
    grep -Fx -f <(printf '%s\n' "$files") <<< "$pr_files"
  )
  echo "file check exit: $?"
  ```

  The subshell stops only this check. `exit 2` does not end the session shell. A failed step gives exit 2, the
  same code as a `grep` error. Only `grep` exit 1 means "no match".

  - **A warning prints, or the exit is not 0 or 1** — stop.
    Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 4: Exit 4, the file check failed", and follow it.
  - **Exit 0, a file path prints, and no warning prints** — the workflow-file guard of the action skips
    the review until this change is on `main` (the self-review limit,
    `docs/ci-workflows.md` in devkit, "When the caller file changes"). The
    PR has no Claude verdict, so a person reviews it. Ask with
    AskUserQuestion: "PR #`<pr-number>` changes `<file>`, so it has no
    Claude review. Did a person review the PR?" The options are
    `A person reviewed the PR — continue` and `Stop`. This is the only
    person-review question of this command.
    - On `A person reviewed the PR — continue`, record the person review
      for Steps 5 and 7. Tell the user: "The required check fails for this
      PR until a user who can write to the repo adds the `person-reviewed`
      label. Remove the label and add it again after each push." Then go
      on to the CI checks below.
    - On `Stop`, end with plain text: when ready, type
      `/flow:ship-milestone $ARGUMENTS`.
  - **Exit 1, and no file path or warning prints** — no review workflow
    file changed. Stop. Show the latest `milestone-review` run:
    `gh run list --workflow "$(basename "$(flow-review-workflow-files | head -n 1)")" --branch milestone/$ARGUMENTS --limit 3`.
    End with plain text: wait until that run finishes, or fix the cause
    that its log shows. Then type `/flow:ship-milestone $ARGUMENTS`.
- **Any other exit code** — stop. Show the stderr. This is not "clean."

**All CI checks must be green, not only the review.** Run
`gh pr checks <pr-number>`. A check skipped by design is fine.

- **A required check is pending** — wait for it:
  `gh pr checks <pr-number> --watch`, run with the Bash tool
  `timeout: 600000`. Then run `gh pr checks <pr-number>` again.
- **A check failed, and Step 4 recorded a person review** — the failed check
  is the review check of the workflow (`milestone-review`). It fails by
  design until a user who can write to the repo adds the `person-reviewed`
  label. Ask the user as plain text to add the label, or to remove it and add
  it again after a push. Then wait for the check
  (`gh pr checks <pr-number> --watch`, Bash tool `timeout: 600000`) and run
  `gh pr checks <pr-number>` again. A different failed check goes to the next
  item.
- **A check failed** — Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 4: A CI check failed", and follow it.

  Do not go to Step 5 until every check is green or skipped by design.

After this step, the milestone branch needs no more code changes.

### Step 5: Verify the release preconditions

```bash
gh pr view <pr-number> --json mergeable,mergeStateStatus,statusCheckRollup,headRefOid
```

- The PR must be mergeable (no conflicts, checks passing).
- Record `headRefOid` as `<reviewed-sha>`. It is the commit that the review
  and CI passed. Step 8 gives it to the release script, which refuses to
  merge any other commit.

**No unresolved Blocking or Important review findings.** If Step 4 recorded
a person review, skip this check: the PR has no Claude verdict, and the
person review replaces it. Otherwise run:

```bash
flow-check-blocking-findings <pr-number> --include-important
```

- **Exit 0** — clean. Go on.
- **Exit 1** — an unresolved Blocking or Important finding exists. Do not
  go to Step 7. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 5: Exit 1, unresolved finding", and follow it.
- **Exit 2** — the script could not check. This is not "clean." Stop and
  report the error. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 5: Exit 2, check failed", and follow it.
- **Any other exit code** — stop. Show the stderr. This is not "clean."

**Find the milestone number.** The milestone PR often has no milestone set
(`milestone: null`). Find the number from the open milestone whose title
starts with the version:

```bash
gh api "repos/$REPO/milestones?state=open&per_page=100" \
  --jq '.[] | select(.title | test("^<version>([: ]|$)")) | .number'
```

Exactly one number → use it. Zero → stop. Tell the user that no open
milestone matches. More than one → stop. Ask with AskUserQuestion. Put each
number in an option. Use at most 4 options. The user types another one in
`Other`. The scope check below and Step 8 use this `<milestone-number>`.

**The milestone scope must still match the release notes.** The scope check
reads the release notes from the working tree. Step 1 checked out the
milestone branch. Bring it up to date first, because Step 4 can have pushed
fixes:

```bash
git pull --ff-only origin milestone/$ARGUMENTS
flow-check-milestone-scope-drift $ARGUMENTS <milestone-number>
```

If the pull fails, stop and report the error.

- **Exit 0** — scope matches. Go on.
- **Exit 1** — mismatched issues printed. Do not go to Step 6 yet. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 5: Scope check exit 1", and follow it.
- **Exit 1 with no issue lines printed** — treat as exit 2.
- **Exit 2** — the script could not check. This is not "clean." Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 5: Scope check exit 2", and follow it.

### Step 6: Run the release checks

Run these checks before the merge. Running this command again cannot undo
the merge.

If the `release_checks` key is absent, the skipped list has it already
(Step 0). Go to Step 6.5.

Replace `{version}` in the `release_checks` value with the version. Run the
result as a shell command from the repo root, on the milestone branch.

- **Exit 0** — the checks pass. Go on.
- **Non-zero exit** — stop. Show the output. Do not go to Step 7. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 6: Release checks failed", and follow it.

### Step 6.5: Check the required checks

A repo without branch protection (for example a private repo on GitHub
Free) has no required status checks. This step checks the names in the
`required_checks` key on the milestone PR head. The Step 8 wait checks
them again on the same PR head:

```bash
flow-check-required-checks <pr-number>
```

- **Exit 0** — each listed check passed. Go to Step 7.
- **Exit 10** — no `required_checks` key. The skipped list has it already
  (Step 0). Go to Step 7.
- **Exit 1** — a listed check did not pass. Stop. Show the output. Do not
  go to Step 7. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 6.5: Required checks not passed", and follow it.
- **Any other exit code** — stop. Show the stderr. Do not go to Step 7.
  Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 6.5: Required checks not passed", and follow it.

### Step 7: Show the summary and ask the merge approval

Display:

- PR number, title, and URL
- List of merged issue PRs included
- Milestone checks status (passed, or skipped)
- CI milestone review status (from Step 4): "posted normally" / "no run was
  triggered — re-triggered via deep-review label, now posted" / "none
  (self-review limit). A person reviewed the PR." / etc. Never omit this
  line.
- Number of commits that will be merged
- Version that will be tagged
- Release notes file path (`NOTES_PATH`)
- Remind: "This will merge the PR, delete the `milestone/<version>` branch,
  create a tag, push to origin, and create a GitHub release." In the devkit
  repo (its `marketplace.json` is named `devkit`), add: "It also moves the
  `stable` branch to the release commit, after the tag push. It also opens a
  PR that moves the template pins, and, when a reusable workflow changed, the
  devkit pin PRs in the caller repos." Then add the
  merge method and the release case:
  - Merge method: squash if `main` requires linear history. Else a merge
    commit. The script chooses the method in Step 8 and prints it.
  - Release, **publish** case: "The release is published and marked
    Latest."
  - Release, **draft** case: "The release is a draft. The project's deploy
    procedure (`deploy` key) publishes it."
  - Deployment is a separate manual step: the project's deploy procedure
    (`deploy` key).

**Ask with AskUserQuestion before you continue. This is the point of no
return.** After this step, `flow-release-milestone` runs the merge, which
running the command again cannot undo. This is the one merge approval of
the command.

The options are `Stop` and `Merge and release`, in that order. Do not mark
an option `(Recommended)`. On `Stop`, stop. Tell the user as plain text that
`/flow:ship-milestone $ARGUMENTS` reuses the open PR. Add: "To re-run the
deep review later, label the PR `deep-review` or comment
`@claude deep-review`."

### Step 8: Run the release script

Run it with the Bash tool `run_in_background: true`. The wait for the
required checks can take longer than the 10-minute limit of a foreground
Bash call. Wait for the notice that the script exited. Then read its
output:

```bash
flow-release-milestone --reviewed-sha <reviewed-sha> <version> <pr-number> <milestone-number>
```

The script merges the PR, tags the merge commit, pushes the tag, creates the
GitHub release, and closes the milestone. In the devkit repo, it moves
`stable` to the release commit after the tag push (Step 12b of the script).
It waits for the required checks of `main` and the checks in the
`required_checks` key on the PR head. `--checks-timeout
<minutes>` sets the time limit of the wait. The default is 30.

The header of `plugins/flow/bin/flow-release-milestone` lists each step
and each exit code. It also explains the merge method, the release type,
the required-check wait, the resume rules, and the `--plugin-dir` copy. The
session reads this command text when it starts. If the release changes this
command, start the session on the milestone branch.

- **Exit 0** — every step completed.
- **Exit 1** — a check stopped the run before it changed anything.
- **Exit 2** — a step failed, or a key or value is not allowed.

If the output stops at Step 12b (`flow-move-stable`), the tag is already on
`origin` and the GitHub release does not exist. Exit 1 there means that
`stable` is not an ancestor of the release commit. Check `origin/stable`
and fix it by hand. Then run the script again: it skips the steps that
are done. After the fix, run the two pin commands of Step 8.5.

On a non-zero exit, report the exact output and stop. Do not do the
remaining steps by hand. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "ship-milestone Step 8: Script exits 1 or 2",
and follow it.

After exit 0, check that the milestone branch is gone from `origin`:

```bash
git ls-remote --heads origin milestone/<version>
```

If `git ls-remote` exits non-zero, stop and report the error. An empty
result from a failed call does not show that the branch is gone. If a line
prints, the merge did not delete the branch. Read
`${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`,
"ship-milestone Step 8: Branch remains on origin", and follow it.

Then run `flow-milestone-count`. Show the count of milestones in progress.

### Step 8.5: Open the pin PRs (devkit only)

Run this step only in the devkit repo (its `marketplace.json` is named
`devkit`). Otherwise, go to Step 9. The script also skips by itself in
another repo. Run it after Step 8 exit 0 and the branch check:

```bash
flow-devkit-pins --templates <version>
flow-devkit-pins --bump <version>
```

`--templates` opens one PR that moves the template pins to the new tag.
`--bump` opens a `devkit-pin` PR in each caller repo that has an old pin. It
does this only when a reusable workflow changed since the previous tag.
Run both commands, also when the first one exits non-zero. Show the output
of both commands. Keep the template PR line and the `--bump` result for
Step 9.

On a non-zero exit of one or both commands, tell the user to run each failed
command again by hand after the fix. The release is done. Do not run
`flow-release-milestone` again.

List each `manual` line and each `exists` line of the `--bump` output as an
open item, with what the user must do. For a `manual` line, the user edits
the caller repo by hand. For an `exists` line, the user merges or deletes
the branch.

### Step 9: Output summary and deploy

```text
Release <version> created
- GitHub Release (<published, Latest | draft>): <URL>
- Merge method: <squash | merge commit>
- Tag: <version> → <merge-commit>
- stable: <version> → <merge-commit> (devkit repo only; otherwise omit)
- Milestone: closed
- Branch: milestone/<version> deleted
- CI review: <the Step 4 status>
- Pin PRs: <template PR or message>, <N> caller PRs (<the --bump result>) (devkit repo only; otherwise omit)
```

The merge method comes from the `Merge method:` line of the script. A
resumed run after the merge prints no such line. Then write `not checked
(resumed after the merge)`.

If Step 8.5 listed an open item (a `manual` or `exists` line), show each
one again after the summary, with what the user must do.

Tell the user that the project's deploy procedure (`deploy` key) deploys the
tag, never the current `main`. If the `deploy` key is present, name its
value. Otherwise, ask the user as plain text for the deploy procedure. Do
not run it here.

**Publishing the release** applies only to the **draft** case (`release:
draft`). This command does not publish it. After the user deploys the tag,
they run:

```bash
gh release edit <version> --draft=false --repo $REPO
```

In a container repo, publish first, because the publish builds the image.

In the **publish** case, the release is already public. Do not tell the
user to publish it.

Skipped steps, as this list:

```markdown
Skipped steps:
- <step>: <reason>, for example "release_checks: no key in .claude/project.md"
```

Write "Skipped steps: none" when no step skipped.

End with plain text, not a question: this milestone is done. Tell the user
to run `/clear` before the next `/flow:plan-milestone`, because this is a
milestone boundary (the `flow:workflow` skill, `SKILL.md`, "Hand-offs
between commands").
