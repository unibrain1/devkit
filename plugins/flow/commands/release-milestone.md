---
description: Merge a milestone PR into main, tag the release, and publish a GitHub release
model: sonnet
argument-hint: "[version]"
---

# Release Milestone

Keep output brief. Write terse status lines.

Merge a milestone PR into main, create an annotated tag, push to origin, and
publish a GitHub release. This command picks up where
`/flow:review-milestone` ended: the milestone PR exists, CI reviewed it, and
CI is green.

The method is in the `flow:workflow` skill, `references/ship.md`, "Release
the milestone".

## Arguments

- `$ARGUMENTS` — (optional) the milestone version number (for example
  `v2.17.0`). If it is absent, find the open `milestone/*` → `main` PR.

## Important

- **Confirmation is required before Step 6.** Do not run the script without
  explicit user approval. It is the point of no return.
- This command assumes that `/flow:finish-milestone` and
  `/flow:review-milestone` already ran.
- **Push only to `origin`.** `flow-release-milestone` pushes only to
  `origin`. This command never pushes to another remote.
- The `release` key sets the release type. `publish`, or no key, publishes
  the release as Latest. `draft` makes a draft. The deploy procedure
  publishes it (Step 7). Any other value stops the script with exit 2.
- The script picks the merge method from the rules of `main`. If it cannot
  read the branch protection or the rulesets, it stops (Step 6).
- This command deletes the `milestone/*` branch after the merge (Step 6). A
  branch that stays keeps the milestone count up (the `flow:workflow` skill,
  `references/plan.md`, "Milestone limit").

## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output and stop. The
   output names the fix: a `.claude/project.md` key, or the one-line update
   for an old flow plugin.
2. Read each fact that this command needs with `flow-project-fact <key>`:
   `plans`, `release_notes`, `release_checks`, `required_checks`,
   `release`, `deploy`.
3. If `plans` or `release_notes` is absent, stop. Tell the user:
   "`flow-release-milestone` needs the `plans` and `release_notes` keys. Add
   them to `.claude/project.md`."
4. Run `flow-repo`. Keep the result as `REPO`. Use `$REPO` in each command
   below.
5. If `release_checks` is absent, add "release_checks: no key in
   .claude/project.md" to the skipped list. If `required_checks` is absent,
   add "required_checks: no key in .claude/project.md" to the skipped list.
   If `deploy` is absent, ask the user as plain text for the deploy
   procedure when Step 7 needs it.
6. Keep the `release` case. Exit 1 from `flow-project-fact release` means
   the key is absent.
   - Absent or `publish`: the case is **publish**.
   - `draft`: the case is **draft**.
   - Any other value: stop. Tell the user: "The `release` key must be
     `publish` or `draft`. Fix `.claude/project.md`."

## Workflow

### Step 0a: Initialize TaskList

Use TaskCreate to make one task for each step: find PR, check preconditions,
check version, run release checks, check required checks, confirm, run
`flow-release-milestone`, output summary. Set each to `in_progress`, then
`completed`. On failure, leave it `in_progress` and show the error.

### Step 1: Find the milestone PR

```bash
gh pr list --base main --state open \
  --json number,title,headRefName,url
```

- Filter for PRs where `headRefName` starts with `milestone/`.
- If `$ARGUMENTS` is given, match against `milestone/$ARGUMENTS`.
- Exactly one match → use it. Multiple → stop. Ask with AskUserQuestion. Put
  each PR in an option. Use at most 4 options. The user types another one in
  `Other`.
- Zero matches → an earlier run may have merged the PR and then stopped.
  Without `$ARGUMENTS`, stop. Ask the user as plain text for the version.
  With it, look for the merged PR:

  ```bash
  gh pr list --base main --head milestone/<version> --state merged \
    --json number,title,url
  ```

  One merged PR → this is a **resume after the merge**. Use that PR. In the
  milestone lookup below, use `state=all` (the milestone can be closed).
  Then read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 1: Resume after the merge", and follow it. No
  merged PR → stop. Tell the user that no open or merged milestone PR
  exists.
- Take the version from the branch name (`milestone/v2.17.0` → `v2.17.0`)
  and the milestone number from the milestone field of the PR.
- The milestone PR often has no milestone set (`milestone: null`). Then
  find the number from the open milestone whose title starts with the
  version:

  ```bash
  gh api "repos/$REPO/milestones?state=open&per_page=100" \
    --jq '.[] | select(.title | test("^<version>([: ]|$)")) | .number'
  ```

  Exactly one number → use it. Zero → stop. Tell the user that no open milestone
  matches. More than one → stop. Ask with AskUserQuestion. Put each number in an
  option. Use at most 4 options. The user types another one in `Other`. Steps 2
  and 6 use this `<milestone-number>`.

Replace `{version}` in the `release_notes` value with the version. Call the
result `NOTES_PATH`.

### Step 2: Verify preconditions

- The PR must be mergeable (no conflicts, checks passing).
- The working tree must be clean (`git status --porcelain`).
- You must be on `main` or the milestone branch. The scope-drift check below
  switches to the milestone branch.
- **No unresolved Blocking or Important review findings.** This command
  does not fix problems. It only merges, tags, and publishes what
  `/flow:finish-milestone` and `/flow:review-milestone` already vetted.

```bash
gh pr view <number> --json mergeable,mergeStateStatus,statusCheckRollup,headRefOid
flow-check-blocking-findings <number> --include-important
```

Record `headRefOid` as `<reviewed-sha>`. It is the commit that the review
and CI passed. Step 6 gives it to the release script, which refuses to
merge any other commit.

- **Exit 0** — clean. Go on.
- **Exit 1** — an unresolved Blocking or Important finding exists. Stop.
  Do not go to Step 5. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 2: Exit 1, unresolved finding", and follow it.
- **Exit 2** — the script could not check. This is not "clean." Stop and
  report the error. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 2: Exit 2, check failed", and follow it.

**Self-review check.** Do this check only when `flow-check-blocking-findings`
exits 2 with "No review comment with a verdict". On Exit 0, go to the scope
check below. A milestone PR that changes a review workflow file
gets no Claude verdict (the self-review limit, `docs/ci-workflows.md` in
devkit, "When the caller file changes"). A person reviews that PR. This is
the same check as `/flow:review-milestone` Step 4, Exit 4. Run it on the
milestone branch, because `flow-review-workflow-files` reads the caller
from the work tree:

```bash
git checkout milestone/<version>
git pull --ff-only origin milestone/<version>
files=$(flow-review-workflow-files) \
  && pr_files=$(gh api "repos/$REPO/pulls/<number>/files" --paginate --jq '.[].filename') \
  && grep -Fx -f <(printf '%s\n' "$files") <<< "$pr_files"
```

- **A file path prints** — ask with AskUserQuestion: "PR #`<number>` changes
  `<file>`, so it has no Claude review. Did a person review the PR?" The
  options are `A person reviewed the PR — continue` and `Stop`. On
  `A person reviewed the PR — continue`, go on to the scope check below.
  The person review replaces the Blocking and Important findings check,
  because no Claude verdict exists. Step 5 shows this choice. On `Stop`,
  stop.
- **Nothing prints, only a warning prints, or an error prints** — stop.
  Show the output. Tell the user to type `/flow:review-milestone <version>`.
  It reuses the open PR and starts the CI review.

This check is independent of `/flow:review-milestone` Step 4. It catches a
PR that sat open, or reached this command by another path.

**The milestone scope must still match the release notes.** The script
reads the release notes from the working tree. Check out the milestone
branch and bring it up to date first:

```bash
git checkout milestone/<version>
git pull --ff-only origin milestone/<version>
flow-check-milestone-scope-drift <version> <milestone-number>
```

If the checkout or the pull fails, stop and report the error.

- **Exit 0** — scope matches. Go on.
- **Exit 1** — mismatched issues printed. Do not go to Step 3 yet. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 2: Scope check exit 1", and follow it.
- **Exit 1 with no issue lines printed** — treat as exit 2.
- **Exit 2** — the script could not check. This is not "clean." Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 2: Scope check exit 2", and follow it.

### Step 3: Check version consistency

```bash
flow-check-version-newer <version>
```

- **Exit 0** — newer than the last tag. Go on.
- **Exit 1** — not newer. Stop. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 3: Version not newer or unreadable", and follow it.
- **Exit 2** — the script could not read a version. If stderr says
  `git describe` failed, run
  `git fetch origin '+refs/tags/v*:refs/tags/v*'`, then run the script
  again. For any other cause, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 3: Version not newer or unreadable", and follow it.

### Step 4: Run the release checks

Run these checks before the merge. Running this command again cannot undo
the merge.

If the `release_checks` key is absent, add "release_checks: no key in
.claude/project.md" to the skipped list. Go to Step 4.5.

Replace `{version}` in the `release_checks` value with the version. Run the
result as a shell command from the repo root, on the milestone branch.

- **Exit 0** — the checks pass. Go on.
- **Non-zero exit** — stop. Show the output. Do not go to Step 5. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 4: Release checks failed", and follow it.

### Step 4.5: Check the required checks

A repo without branch protection (for example a private repo on GitHub
Free) has no required status checks. This step checks the names in the
`required_checks` key on the milestone PR head from before Step 6. The
Step 6 wait checks them again on the head that the script pushes:

```bash
flow-check-required-checks <pr-number>
```

- **Exit 0** — each listed check passed. Go to Step 5.
- **Exit 10** — no `required_checks` key. The skipped list has it already
  (Step 0). Go to Step 5.
- **Exit 1** — a listed check did not pass. Stop. Show the output. Do not
  go to Step 5. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 4.5: Required checks not passed", and follow it.
- **Any other exit code** — stop. Show the stderr. Do not go to Step 5.
  Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 4.5: Required checks not passed", and follow it.

### Step 5: Show summary and ask for confirmation

Display:

- PR number, title, and URL
- Number of commits that will be merged
- Version that will be tagged
- Release notes file path (`NOTES_PATH`)
- After `A person reviewed the PR — continue` in Step 2: "CI review: none
  (self-review limit). A person reviewed the PR."
- Remind: "This will merge the PR, delete the `milestone/<version>` branch,
  create a tag, push to origin, and create a GitHub release." In the devkit
  repo (its `marketplace.json` is named `devkit`), add: "It also moves the
  `stable` branch to the release commit." Then add the merge method and the
  release case:
  - Merge method: squash if `main` requires linear history. Else a merge
    commit. The script chooses the method in Step 6 and prints it.
  - Release, **publish** case: "The release is published and marked
    Latest."
  - Release, **draft** case: "The release is a draft. The project's deploy
    procedure (`deploy` key) publishes it."
  - Deployment is a separate manual step: the project's deploy procedure
    (`deploy` key).

**Ask with AskUserQuestion before you continue. This is the point of no
return.** After this step, `flow-release-milestone` runs the merge, which
running the command again cannot undo.

The options are `Stop` and `Merge and release`, in that order. Do not mark
an option `(Recommended)`. On `Stop`, stop.

### Step 6: Run the release script

Run it with the Bash tool `run_in_background: true`. The wait for the
required checks can take longer than the 10-minute limit of a foreground
Bash call. Wait for the notice that the script exited. Then read its
output:

```bash
flow-release-milestone --reviewed-sha <reviewed-sha> <version> <pr-number> <milestone-number>
```

The script waits for the required checks of `main` and the checks in the
`required_checks` key on the head that it pushes. `--checks-timeout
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
are done.

On a non-zero exit, report the exact output and stop. Do not do the
remaining steps by hand. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "release-milestone Step 6: Script exits 1 or 2",
and follow it.

After exit 0, check that the milestone branch is gone from `origin`:

```bash
git ls-remote --heads origin milestone/<version>
```

If a line prints, the merge did not delete the branch. Read
`${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`,
"release-milestone Step 6: Branch remains on origin", and follow it.

Then run `flow-milestone-count`. Show the count of milestones in progress.

### Step 7: Output summary and deploy

```text
Release <version> created
- GitHub Release (<published, Latest | draft>): <URL>
- Merge method: <squash | merge commit>
- Tag: <version> → <merge-commit>
- stable: <version> → <merge-commit> (devkit repo only; otherwise omit)
- Milestone: closed
- Branch: milestone/<version> deleted
```

The merge method comes from the `Merge method:` line of the script. A
resumed run after the merge prints no such line. Then write `not checked
(resumed after the merge)`.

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
