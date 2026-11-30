---
description: Merge a milestone PR into main, tag the release, and publish a GitHub release
model: sonnet
---

# Release Milestone

Keep output brief — terse status lines, no preamble, no restating of steps.

Merge a milestone PR into main, create an annotated tag, push to origin, and
publish a GitHub release. This command picks up where
`/flow:review-milestone` left off — after the milestone PR has been created,
CI-reviewed, and confirmed green.

The method is in the `flow:workflow` skill, `references/ship.md`, "Release
the milestone".

## Arguments

- `$ARGUMENTS` — (optional) the milestone version number (e.g., `v2.17.0`).
  If omitted, auto-detect from the open `milestone/*` → `main` PR.

## Important

- **Confirmation is required before Step 6.** Do not run the script without
  explicit user approval — it is the point of no return.
- This command assumes `/flow:finish-milestone` and `/flow:review-milestone`
  already ran.
- **Push only to `origin`.** `flow-release-milestone` pushes only to
  `origin`. This command never pushes to another remote.
- The `release` key sets the release type:
  - `publish`, or no key: the script publishes the release and marks it
    Latest.
  - `draft`: the script makes a draft release. The deploy procedure
    publishes it (see Step 7).
  - Any other value: the script stops with exit 2 before the merge or the
    tag. The message names `publish` and `draft`.
- The merge method depends on `main`. If `main` requires linear history,
  the script squash-merges. Else it makes a merge commit. If the script
  cannot read the branch protection or the rulesets, it stops (Step 6).
- This command deletes the `milestone/*` branch after the merge (Step 6). A
  branch that stays keeps the milestone count up (the `flow:workflow` skill,
  `references/plan.md`, "Milestone limit").

## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output. Tell the user to
   fix `.claude/project.md` or run `/flow:setup`. Stop.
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
   If `deploy` is absent, ask the
   user for the deploy procedure when Step 7 needs it.
6. Keep the `release` case. Exit 1 from `flow-project-fact release` means
   the key is absent.
   - Absent or `publish`: the case is **publish**.
   - `draft`: the case is **draft**.
   - Any other value: stop. Tell the user: "The `release` key must be
     `publish` or `draft`. Fix `.claude/project.md`."

## Workflow

### Step 0a: Initialize TaskList

Create one tracking task per step using TaskCreate: find PR, verify
preconditions, check version, run release checks, check required checks,
confirm, run
`flow-release-milestone`, output summary. Set each to `in_progress`
then `completed`. On failure, leave it `in_progress` and surface the error.

### Step 1: Find the milestone PR

```bash
gh pr list --base main --state open \
  --json number,title,headRefName,url
```

- Filter for PRs where `headRefName` starts with `milestone/`
- If `$ARGUMENTS` is given, match against `milestone/$ARGUMENTS`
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
  milestone lookup below, use `state=all` instead of `state=open` (the
  milestone can already be closed). Then follow "Resume after the merge"
  below. No merged PR → stop. Tell the user that no open or merged
  milestone PR exists.
- Extract the version from the branch name (e.g., `milestone/v2.17.0` →
  `v2.17.0`) and the milestone number from the PR's milestone field.
- The milestone PR often has no milestone set (`milestone: null`). If so,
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

#### Resume after the merge

The milestone branch is deleted and its release notes are gone, so the
checks in Steps 2–4 cannot run. The script checked them before the merge.

1. The working tree must be clean (`git status --porcelain` prints
   nothing). If it is not, stop and tell the user to commit or stash.
2. Run `gh pr view <number> --json headRefOid --jq .headRefOid`. Record
   the result as `<reviewed-sha>`. Step 6 needs it. The PR is merged, so
   the script does not compare it with the PR head. A script in the work
   tree uses it only to copy itself.
3. Skip Steps 2, 3, 4 and 4.5.
4. In Step 5, show the PR, the version, and the steps that remain: tag the
   merge commit, push the tag, create the release, close the
   milestone. Ask with AskUserQuestion: `Stop` or `Merge and release`.
5. Go to Step 6. The script skips the steps that are already done.

### Step 2: Verify preconditions

- The PR must be mergeable (no conflicts, checks passing).
- The working tree must be clean (`git status --porcelain`).
- Must be on `main` or the milestone branch. The scope-drift check below
  switches to the milestone branch.
- **No unresolved Blocking/Important review findings.** This command does
  not fix problems — it only merges/tags/publishes what
  `/flow:finish-milestone` and `/flow:review-milestone` already fully
  vetted.

```bash
gh pr view <number> --json mergeable,mergeStateStatus,statusCheckRollup,headRefOid
flow-check-blocking-findings <number> --include-important
```

Record `headRefOid` as `<reviewed-sha>`. It is the commit that the review
and CI passed. Step 6 gives it to the release script, which refuses to
merge any other commit.

- **Exit 0** — clean, proceed.
- **Exit 1** — an unresolved Blocking or Important finding exists. **Stop.**
  Do not proceed to Step 5 and do not fix it here. This command's next steps
  are irreversible merge/tag/publish actions. The PR is still open. Do not
  tell the user to fix the finding by hand and push: that skips the
  verification, and the review marker no longer matches the branch.
  End with plain text: run `/clear`, then type
  `/flow:review-milestone <version>`. Its Step 4 fixes each finding, runs the
  verification, pushes, moves the marker, and starts a new CI review.
  After it ends, type `/flow:release-milestone <version>`.
- **Exit 2** — can't verify: no review comment with a verdict for the head
  commit was found, or the `gh` call failed. Treat as "can't
  verify," not "clean." Stop and report the error. For a `gh` failure, tell
  the user to fix the cause, then type `/flow:release-milestone <version>`.
  If the stderr says "No review comment with a verdict", first do the
  self-review check below. If that check does not continue the release,
  tell the user to type `/flow:review-milestone <version>`. It reuses the
  open PR and starts the CI review.

**Self-review check.** A milestone PR that changes a review workflow file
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
  Show the output, and tell the user as above.

This is a second, independent check on the same requirement
`/flow:review-milestone` Step 4 already enforces — it exists so a PR that
sat open a while, or reached this command by another path, still gets
caught.

**The milestone scope must still match the release notes.** The script
reads the release notes from the working tree, and only the milestone
branch has that file (`main` does not). Check out the milestone branch and
bring it up to date first, so the check reads the notes that will merge:

```bash
git checkout milestone/<version>
git pull --ff-only origin milestone/<version>
flow-check-milestone-scope-drift <version> <milestone-number>
```

If the checkout or the pull fails, stop and report the error. Do not run
the check against a stale or wrong checkout.

- **Exit 0** — scope matches, proceed.
- **Exit 1** — the script printed one or more mismatched issues. Do not go
  to Step 3 yet. Show each line to the user. Some mismatches are intended:
  - An issue carried from a different milestone ("Carried from …" in its
    release-notes entry) shows as "moved out of milestone".
  - An issue closed as consolidated into or superseded by another issue
    (see `/flow:finish-milestone` Step 5.5) shows as "added to milestone,
    missing from release notes". A consolidated issue shows only when it
    kept its milestone, for example when someone closed it by hand. The
    flow commands remove the milestone from a duplicate.

  A "still has WIP prefix in release notes" line is never intended here.
  `/flow:review-milestone` Step 1 stops on it. Stop and tell the user to type
  `/flow:finish-milestone <version>`.

  For each other line, ask the user whether the mismatch is intended, with
  AskUserQuestion. Put one line in each question, and at most 4 questions
  in one call. The options are `Intended` and `Not intended`. If the
  answer for every line is `Intended`, go to Step 3. Otherwise stop. Do
  not fix the release notes here, and do not tell the user to fix them by
  hand and push. A hand push skips the verification, and the review marker's
  `sha:` line no longer matches the branch, so `/flow:review-milestone` Step
  1 stops. End with plain text: list the lines to fix in the "Issues
  Resolved" section of `NOTES_PATH`. Then tell the user to run `/clear` and
  type `/flow:finish-milestone <version>`. Its Step 5.5 runs the same check
  and fixes the notes as a commit, it skips the steps whose results are
  still current, and its Step 10 pushes and writes a new marker. Then type
  `/flow:review-milestone <version>` (it reuses the open PR), then
  `/flow:release-milestone <version>`.
- **Exit 1 with no issue lines printed** — treat as exit 2.
- **Exit 2 with "No release notes"** — check whether an earlier run of
  the script already removed the file:

  ```bash
  git log -1 --full-history --format=%H --diff-filter=D \
    milestone/<version> -- "$NOTES_PATH"
  ```

  A SHA means the script removed the notes after an earlier confirmed
  Step 5, and then stopped before the merge. This is a resume. Skip this
  check and go to Step 3. No SHA → handle it as the exit 2 below.
- **Exit 2** — can't verify: bad arguments, no release-notes file, no
  "Issues Resolved" entries in it, a milestone with no issues (usually a
  wrong milestone number), the `gh` call failed, or a tool failed
  mid-check. Treat as "can't verify," not "clean." Stop and report the
  error. A missing notes file or a missing "Issues Resolved" section needs
  `/flow:finish-milestone <version>` (it finalizes the notes). For a wrong
  milestone number or a `gh` failure, fix the cause, then type
  `/flow:release-milestone <version>`.

`/flow:finish-milestone` Step 5.5 calls the same script earlier. This check
runs again here because the milestone PR can stay open for a while after
`/flow:finish-milestone`, and an issue's milestone assignment can change in
that window.

### Step 3: Check version consistency

```bash
flow-check-version-newer <version>
```

A milestone version has three parts. A hotfix tag also has three parts:
`flow-release-hotfix` adds one to the patch number (for example `v2.30.4`
to `v2.30.5`). The script also reads an older four-part tag (for example
`v2.30.4.1`) as the last tag.

- **Exit 0** — newer than the last tag. Proceed.
- **Exit 1** — not newer. Stop. Show the version and the last tag. Tell
  the user that the version is not newer than the last tag. A wrong
  version needs a fix to the milestone branch name and the release notes.
  A tag `<version>` on an open PR needs investigation.
  After the fix, tell the user to type `/flow:release-milestone <version>`.
- **Exit 2** — the script could not read a version. Recover in this order:
  1. If stderr says `git describe` failed, the tags are probably not
     fetched. Run `git fetch origin '+refs/tags/v*:refs/tags/v*'`, then
     run the script again.
  2. If stderr says it could not parse the candidate version, the version
     from Step 1 is wrong. Stop and tell the user.
  3. If stderr says it could not parse the last tag, find the newest
     release tag and pass it as the second argument:

     ```bash
     git tag --list 'v*' --sort=-v:refname | head -5
     flow-check-version-newer <version> <newest-release-tag>
     ```

     Use the newest tag in the form `vX.Y.Z` or `vX.Y.Z.N`. Show the user
     which tag you used. Exit 0 or 1 from this run applies as above. If no
     tag has that form, stop and tell the user.

### Step 4: Run the release checks

Run these checks before the merge. The merge cannot be undone by running
this command again.

If the `release_checks` key is absent, add "release_checks: no key in
.claude/project.md" to the skipped list. Go to Step 4.5.

Replace `{version}` in the `release_checks` value with the version. Run the
result as a shell command from the repo root, on the milestone branch.

- **Exit 0** — the checks pass. Proceed.
- **Non-zero exit** — stop. Show the output. Do not go to Step 5. End with
  plain text: fix each failure as a commit on the milestone branch through
  `/flow:finish-milestone <version>`, then `/flow:review-milestone
  <version>`, then type `/flow:release-milestone <version>`. Do not fix it
  here, and do not push by hand.

### Step 4.5: Check the required checks

A repo without branch protection (for example a private repo on GitHub
Free) has no required status checks. Then the wait in Step 6 has no check
to wait for. This step checks the names in the `required_checks` key on
the milestone PR:

```bash
flow-check-required-checks <pr-number>
```

- **Exit 0** — each listed check passed. Go to Step 5.
- **Exit 10** — no `required_checks` key. The skipped list has it already
  (Step 0). Go to Step 5.
- **Exit 1** — one or more listed checks did not pass. Each output line
  names a check and its state: `missing`, `skipping`, `pending`, `fail`, or
  `cancel`. Stop. Show the output. Do not go to Step 5. If a check is
  `pending`, tell the user to wait for it, then type
  `/flow:release-milestone <version>`. For each other state, end with plain
  text: fix the cause as a commit on the milestone branch through
  `/flow:finish-milestone <version>`, then `/flow:review-milestone
  <version>`, then type `/flow:release-milestone <version>`.
- **Any other exit code** — stop. Show the stderr. Do not go to Step 5.
  Tell the user that the required checks could not be verified. This is
  not the same as "the checks passed". Tell them to fix the cause, then
  type `/flow:release-milestone <version>`.

The script reads the checks of the PR head when it runs. Step 6 pushes a
new head (the release-notes removal), and its wait reads only the required
checks of `main`. So this step checks the head from before that push.

### Step 5: Show summary and ask for confirmation

Display:

- PR number, title, and URL
- Number of commits that will be merged
- Version that will be tagged
- Release notes file path (`NOTES_PATH`)
- After `A person reviewed the PR — continue` in Step 2: "CI review: none
  (self-review limit). A person reviewed the PR."
- Remind: "This will merge the PR, delete the `milestone/<version>` branch,
  create a tag, push to origin, and create a GitHub release." Then add the
  merge method and the release case:
  - Merge method: squash if `main` requires linear history. Else a merge
    commit. The script chooses the method in Step 6 and prints it.
  - Release, **publish** case: "The release is published and marked
    Latest."
  - Release, **draft** case: "The release is a draft. The project's deploy
    procedure (`deploy` key) publishes it."
  - Deployment is a separate manual step: the project's deploy procedure
    (`deploy` key).

**Ask with AskUserQuestion before you continue. This is the point of no
return** — everything after this step is `flow-release-milestone` running
the merge, which cannot be undone by re-running the command.

The options are `Stop` and `Merge and release`, in that order. Do not mark
an option `(Recommended)`. On `Stop`, stop.

### Step 6: Run the release script

Run it with the Bash tool `run_in_background: true`. The wait for the
required checks (item 4 below) can take longer than the 10-minute limit of
a foreground Bash call. Wait for the notice that the script exited. Then
read its output:

```bash
flow-release-milestone --reviewed-sha <reviewed-sha> <version> <pr-number> <milestone-number>
```

`--checks-timeout <minutes>` sets the time limit of the wait. The default
is 30.

**A `--plugin-dir` session.** In devkit, `claude --plugin-dir plugins/flow`
runs the script from the work tree, and the script checks out other
branches. So the script first extracts its own `bin` folder at
`<reviewed-sha>` to a temp folder and runs that copy. The output starts
with `Running the release script from <sha>`. A run from the work tree
with no `--reviewed-sha` stops with exit 1. A script from the plugin cache
runs as it is. The session reads this command text when it starts. If the
release changes this command, start the session on the milestone branch,
so that the session uses the new text.

If the script exits 1 with "not the reviewed commit", a commit landed on the
milestone branch after the review. Stop. Nothing changed. End with plain
text: run `/clear`, then type `/flow:review-milestone <version>`.

The script does these steps in this order:

1. It stops if local `main` has commits that `origin/main` does not have.
2. It chooses the merge method (below), and reads the names of the
   required status checks of `main` from the same two sources.
3. It saves the release notes to
   `<plans>/releases/<version>-release-notes.md`. It removes the
   release-notes file in a commit on the milestone branch and pushes it.
   The removal is then in the PR, never a bare push to `main` after the
   merge.
4. It syncs local `main` to `origin/main`. Then it waits until each
   required check passes on the PR head, because the push in item 3 made a
   new head. While GitHub shows the head from before the push, each check
   is pending. On a rerun with `--reviewed-sha`, the reviewed commit is
   also a head from before the push. A required check with no run yet is
   pending. A skipped check counts as passed, and a cancelled check counts
   as failed. A check that the `required_checks` key lists is different:
   Step 4.5 counts a skipped check as not passed. With no required checks,
   there is no wait. A failed check, or no pass in
   `--checks-timeout` minutes, stops the run with exit 2 and names the
   check. Nothing merges. Run the script again when the checks pass. The
   rerun does not push a second notes removal.
   A PR head that the script did not push stops the run at once with exit
   2 and "A commit landed after the review". Nothing merges. Stop. End
   with plain text: run `/clear`, then type
   `/flow:review-milestone <version>`. A PR that is not open also stops
   the run with exit 2.
5. It merges the PR with `--delete-branch`, and pulls the merge commit.
6. It deletes the local milestone branch, if `gh` did not.
7. It tags the PR's merge commit (from `gh pr view --json mergeCommit`, not
   `HEAD`) with `<version>`, and checks that the tag points at it.
8. It pushes the tag.
9. It creates the GitHub release from the saved notes, with `--verify-tag`.
10. It closes the GitHub milestone.

**Merge method.** Before it changes anything, the script reads the classic
branch protection and the rulesets for `main`.

- `main` requires linear history: the script runs `gh pr merge --squash`.
  Then `main` has one commit for each release. The tag and the commit are
  one-to-one, and the history of `main` reads as a list of releases. The
  per-issue commits stay on the milestone PR.
- `main` does not require linear history: the script runs
  `gh pr merge --merge`, a regular merge.
- The GitHub plan of the repo has no branch protection (a private repo on
  GitHub Free): GitHub answers "Upgrade to GitHub Pro". Such a repo cannot
  require linear history, so the script runs `gh pr merge --merge`.
- The script cannot read the branch protection or the rulesets for another
  reason: it exits 1 and changes nothing. The classic protection read needs
  admin read access to the repo. Do not guess a merge method.

`--match-head-commit` and the reviewed-commit checks apply to each method.

The merge (item 5 above) uses `--delete-branch`, so `gh` normally deletes
the local milestone branch too. If the branch is still there (item 6), for
example on a rerun after `gh` could not delete it, the script deletes it
with `git branch -D` when its tip is the PR head commit. A squash merge
needs `-D`, because `git branch -d` refuses a branch that is not in `main`.
If the tip is another commit, the script keeps the branch and says why. If
the delete fails, the script says so and continues. When `gh` could not
delete the local branch, the remote milestone branch may also remain on
`origin`. The script does not delete it. Delete it by hand.

If the saved notes copy is missing (item 9 above), the script finds the
notes removal commit in the history of the PR head commit. It restores the
notes from the parent of that commit. If the PR head commit is not local,
the script fetches `refs/pull/<number>/head` from `origin`.

**Release type.** The script reads the `release` key itself. The Step 0
case sets only the text of Steps 5 and 7.

- **publish** (key absent, or `publish`): the script creates the release
  with `--latest`. The release is published and marked Latest.
- **draft** (`draft`): the script creates a draft release with `--draft`.
- Any other value: the script exits 2 before the merge and the tag. The
  message names `publish` and `draft`.

The last message of the script says which case applied.

Exit 0 means every step above completed. Exit 1 means a check stopped the
run before it changed anything (bad args, closed PR, missing release notes,
stray local commits on `main`, unreadable branch protection or rulesets,
a run from the work tree with no `--reviewed-sha`, no script at the
reviewed commit — the script's own output says which). The script checks
local `main` before it pushes the notes removal. Every pull is
`--ff-only`. Exit 2 means a step failed (merge conflict, push rejected, a
required check failed or timed out, the PR head or its checks cannot be
read, a new PR head or a PR that is not open during the wait, tag on the
wrong commit), the
`release_notes` or `plans` key is absent, or the `release` value is not
allowed.

If the script exits non-zero, report its exact output and stop. Do not
do the remaining steps by hand. Find the cause from the output. Ask the
user as plain text before you change anything to fix it. Then run the
same script command again. If the session ended, the user types
`/flow:release-milestone <version>`: Step 1 finds the open or merged PR.
The script can resume: it skips each step whose work is already done (notes
already removed, PR already merged, tag already on the merge commit, release
already created). If the saved notes copy is missing, it restores the notes
from the history of the PR head commit. The confirmation in Step 5 covers
the resumed run.

After exit 0, make sure the milestone branch is gone from `origin`:

```bash
git ls-remote --heads origin milestone/<version>
```

- **Nothing prints** — the branch is deleted. Proceed.
- **A line prints** — the merge did not delete the branch. Delete it:

  ```bash
  git push origin --delete milestone/<version>
  ```

  If the delete fails, report the error and stop.

Then run `flow-milestone-count`. Show the count of milestones in progress.

### Step 7: Output summary and deploy

```text
Release <version> created
- GitHub Release (<published, Latest | draft>): <URL>
- Merge method: <squash | merge commit>
- Tag: <version> → <merge-commit>
- Milestone: closed
- Branch: milestone/<version> deleted
```

The merge method comes from the script's `Merge method:` line. A resumed
run after the merge prints no such line. Then write `not checked (resumed
after the merge)`.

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
