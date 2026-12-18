---
description: Gate a milestone branch — verify it, review it, and bring documentation up to date before /flow:ship-milestone opens a PR
model: fable
argument-hint: "<version>"
---

# Finish Milestone

Keep output brief. Write terse status lines.

Check that a milestone branch is complete, run every review pass, and bring
release notes up to date. This command ends when the branch is fully vetted.
No PR exists yet. `/flow:ship-milestone` picks up from here.

The method is in the `flow:workflow` skill, `references/ship.md`, "Finish
the milestone".

## Arguments

- `$ARGUMENTS` — the milestone version number (for example `v2.17.0`)

## Important

- Push only `milestone/$ARGUMENTS`, only to `origin`, and only in Step 10.
  Do not create a PR. That is the job of `/flow:ship-milestone`.
- If release notes still have WIP markers, flag this prominently before
  the hand-off.
- Deployment procedure content belongs in the project's deploy procedure
  (`deploy` key), not in the release notes file. That file is a changelog
  for users and admins, plus a one-sentence-per-issue index.

## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output and stop. The
   output names the fix: a `.claude/project.md` key, or the one-line update
   for an old flow plugin.
2. Read each fact that this command needs with `flow-project-fact <key>`:
   `plans`, `release_notes`, `verify`, `milestone_checks`, `ledger`.
3. If `plans` is absent, stop. Tell the user: "This command writes the
   review marker in the `plans` folder. Add the `plans` key to
   `.claude/project.md`."
4. Call `<plans>/releases` the `RELEASES` folder. Replace `{version}` in the
   `release_notes` value with `$ARGUMENTS`. Call the result `NOTES_PATH`. If
   `release_notes` is absent, add each step that needs `NOTES_PATH` to the
   skipped list.
5. Run `flow-repo`. Keep the result as `REPO`. Use `$REPO` in each command
   below.
6. If another key is absent, add its step to the skipped list when you reach
   that step.

## Running the command again

The user can type `/flow:finish-milestone $ARGUMENTS` again after a run
stops or after the branch changes. The new run starts at Step 0. It skips a
step when that step's result already exists for the current branch tip. The
files are in `RELEASES`:

- Steps 3.7, 9.5, 9.7, 9.8 and 9.9 skip when the `sha:` line of
  `$ARGUMENTS-review.prev` (Step 0a makes it) equals
  `git rev-parse milestone/$ARGUMENTS` at the start of the step. Step 10
  copies each skipped step's line from that file. A new commit changes the
  tip, so these steps run again. The merge of `main` in Step 3 is such a
  commit when `main` moved.
- Step 6.5 skips when `$ARGUMENTS-retro.md` exists.
- All other steps run again. They read the current state.

When a step skips, set its task to `completed` and report "skipped — result
exists for `<short sha>`".

## Workflow

### Step 0a: Initialize TaskList

Before any other action, use TaskCreate to make one task for each step
below. Name each task with the step number and title: Steps 1, 2, 3, 3.5,
3.6, 3.7, 4, 5, 5.5, 6, 6.5, 9.5, 9.7, 9.8 (runs only when CI gives the
milestone PR no review), 9.9 (if build or install steps changed), and 10.
Set each task to `in_progress` when you begin it and `completed` on
success.

Then move the completion marker of an earlier run out of the way.
`/flow:ship-milestone` trusts only `$ARGUMENTS-review.done`, so a run that
stops before Step 10 must not leave the old one in place. The `.prev` copy
keeps the earlier results for the skip rules in "Running the command
again":

```bash
if [ -f "$RELEASES/$ARGUMENTS-review.done" ]; then
  mv "$RELEASES/$ARGUMENTS-review.done" "$RELEASES/$ARGUMENTS-review.prev"
fi
```

### Step 1: Verify the milestone branch exists

- Check `git branch -a | grep "milestone/$ARGUMENTS"`
- If not found, stop. Tell the user that `milestone/$ARGUMENTS` does not
  exist. If the version is wrong, type `/flow:finish-milestone <version>`
  with the correct version. If the milestone has no branch yet, type
  `/flow:start-milestone $ARGUMENTS`.
- Get the GitHub milestone number. Find the open milestone whose title
  starts with the version:

  ```bash
  gh api "repos/$REPO/milestones?state=open&per_page=100" \
    --jq '.[] | select(.title | test("^$ARGUMENTS([: ]|$)")) | .number'
  ```

  Exactly one number → record it as `MILESTONE_NUM`. Zero → stop, and tell the
  user that no open milestone has the version. More than one → ask the user
  which to use with AskUserQuestion. Put each milestone in an option. Use at
  most 4 options. The user types another one in `Other`. Steps 2 and 5.5 use it.

### Step 2: Check for open issues still in the milestone

Use the direct API, not `gh issue list --milestone` (the `flow:workflow`
skill, `references/github.md`, "gh CLI gotchas"). Use `MILESTONE_NUM` from
Step 1:

```bash
gh api "repos/$REPO/issues?milestone=<MILESTONE_NUM>&state=open&per_page=100" \
  --paginate --jq '.[] | {number, title}'
```

- If open issues remain, warn the user and list them. Ask about all of them
  in one batched question with AskUserQuestion, as the `flow:workflow`
  skill, `references/review.md`, "Decision rounds", says. Each line of the
  list gives the issue number and title. The recommended action is
  `Finish it first`, because it removes nothing from the release. The
  other action is `Leave it out`. Never recommend `Leave it out`. The
  options are `Accept all recommended (Recommended)` and `Accept, except`.
  Act on the answers only after the call.
- If the user wants to finish any issue first, stop now. Do not remove
  anything yet: the next run asks again about each issue that is still
  open. End with plain text: for each issue to finish, run `/clear`, then
  type `/flow:start-issue <N>` and follow the per-issue commands through
  `/flow:ship-issue`. Then run `/clear` and type
  `/flow:finish-milestone $ARGUMENTS`.
- Otherwise, for each issue the user leaves out, remove its milestone, so
  `/flow:plan-milestone` sees it again as unplanned work:

  ```bash
  gh issue edit <N> --repo $REPO --remove-milestone
  ```

  After Step 3 checks out the milestone branch, remove the issue's `WIP:`
  entry from "Issues Resolved" in `NOTES_PATH`, and any changelog bullet for
  it. Commit the change. If `release_notes` is absent, skip this edit.

### Step 3: Switch to the milestone branch and merge main

Check for uncommitted changes first:

```bash
git status --porcelain
```

If it prints anything, stop. Show the list and tell the user to commit or
stash the changes. A checkout carries them onto the milestone branch.

```bash
git checkout milestone/$ARGUMENTS
git pull --ff-only origin milestone/$ARGUMENTS
```

If the checkout or the pull fails, stop and report the error.

Then merge `main` into the milestone branch, before Step 3.5. The checks,
the reviews, and the marker then see the tip that the milestone PR merges.
If the merge waits until after the PR opens, strict branch protection
blocks the PR. Then you must merge `main`, and the tests and the review run
again.

The fetch moves the local `main` to `origin/main`. The `main` diffs in later
steps then show only the milestone's changes:

```bash
git fetch origin main:main
git merge --no-edit main
```

- **The fetch fails** — for any reason. Two examples: the local `main` has
  commits that `origin/main` lacks, or another worktree has `main` checked
  out. Stop. Show the error. Nothing is merged.
- **The merge exits 0** — go to Step 3.5. "Already up to date" keeps the
  branch tip. Any other merge changes it. See "Running the command again".
- **The merge exits non-zero** — list the conflicted files, then abort the
  merge, so the tree is clean:

  ```bash
  git diff --name-only --diff-filter=U
  git merge --abort
  ```

  If `git merge --abort` fails with "no merge to abort", ignore the error.
  The merge did not start.

  - **The list has files** — a conflict. Stop. Do not run Step 3.5 or any
    later step, and do not write the marker. Show the file list. End with
    plain text: merge `main` into `milestone/$ARGUMENTS`, fix the conflict
    in each file, commit the merge, then type
    `/flow:finish-milestone $ARGUMENTS`.
  - **The list is empty** — the merge failed for another reason, for example
    an untracked file that the merge would overwrite. Stop. Show the output
    of the merge. End with plain text: fix the cause, then type
    `/flow:finish-milestone $ARGUMENTS`.

### Step 3.5: Run the milestone checks

If the `milestone_checks` key is absent, add "milestone_checks: no key in
.claude/project.md" to the skipped list. Go to Step 3.6.

Replace `{version}` in the `milestone_checks` value with `$ARGUMENTS`. Run
the result as a shell command from the repo root.

- **Exit 0** — the checks pass. Go to Step 3.6.
- **Non-zero exit** — stop. Show the output. End with plain text: fix each
  failure as a commit on the milestone branch, then type
  `/flow:finish-milestone $ARGUMENTS`. If a failure is acceptable, the user
  must change the check in the project. This command does not accept a
  failed check.

### Step 3.6: Check for leftover plan files

Each `/flow:ship-issue` run deletes the plan file of its issue in
`<plans>/issues/`. A file still here means that step was skipped. The cause
is an issue whose PR merged some other way, or an interrupted run. The
`plans` folder is git-ignored, so these files never reach the PR. List them:

```bash
find "$(flow-project-fact plans)" -maxdepth 2 \( -name 'issue-*.md' \
  -o -path '*/issues/issue-*.md' \)
```

**If any files are found:** show them to the user. Ask about all of them in
one batched question with AskUserQuestion, as the `flow:workflow` skill,
`references/review.md`, "Decision rounds", says. Each line of the list gives
the file and the recommended action: `Delete it` or `Investigate first`.
Recommend `Delete it` only when the issue is closed and its PR is merged.
The options are `Accept all recommended (Recommended)` and
`Accept, except`. Act on the answers only after the call. Do not delete a
file with no answer. A plan file can mean unfinished work.

**If none found:** go on silently. This is the expected state.

### Step 3.7: Run the verification command on the merged tree

Skip this step when the `sha:` line of `$ARGUMENTS-review.prev` equals the
branch tip (see "Running the command again").

If the `verify` key is absent, add "verify: no key in .claude/project.md"
to the skipped list. Go to Step 4.

Each issue ran its own tests on its own branch. This is the one full run on
the merged milestone tree. Run the value of `verify` as a shell command from
the repo root. Run it with the Bash tool `timeout: 600000`.

- **Exit 0** — passed. Go to Step 4.
- **Non-zero exit** — blocking. Show the output. If a component could not
  run (for example, a stopped service), the result is not clean. Fix the
  environment and run the command again. If a component failed, fix the
  failure as a commit on the milestone branch, then run the command again.
  Do not continue until it exits 0.

If a later step commits a code change (not only docs), Step 10 runs the
command again.

### Step 4: Gather all merged PRs targeting the milestone branch

```bash
gh pr list --base milestone/$ARGUMENTS --state merged --json number,title,url
```

### Step 5: Get the full diff against main

```bash
git log main..milestone/$ARGUMENTS --oneline
git diff --stat main..milestone/$ARGUMENTS
```

### Step 5.5: Verify milestone scope vs. release notes

Issues move in and out of a milestone. The release notes show the scope at
the time each issue was worked. They can differ from the current membership.
No later review step catches this, because each takes the release notes as
true.

1. Compare the milestone's current membership (all states) with the
   "Issues Resolved" entries. Use `MILESTONE_NUM` from Step 1:

   ```bash
   flow-check-milestone-scope-drift $ARGUMENTS <MILESTONE_NUM>
   ```

   - **Exit 0** — scope matches. Go to the last paragraph of this step.
   - **Exit 1** — the script printed one or more mismatched issues, each
     with what is wrong. Investigate each one (item 2). Exit 1 with no
     issue lines printed counts as exit 2.
   - **Exit 2** — the script could not check: no release-notes file, no
     "Issues Resolved" entries, a milestone with no issues (usually a wrong
     milestone number), or a `gh` or tool failure. This is not "scope
     matches". Stop and fix the cause, then run the script again.
   - **Exit 10** — no `release_notes` key. Add "scope drift check: no
     `release_notes` key in .claude/project.md" to the skipped list. Go to
     Step 6.5.

2. Investigate every mismatch. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/finish-milestone-branches.md`, "finish-milestone Step 5.5: Investigate every mismatch", and follow it.

3. **Show every discrepancy to the user before you edit anything.** Apply
   an unambiguous case directly (confirmed moved to another milestone, or
   confirmed consolidated with an entry present) and note it in the summary.
   An ambiguous case (the superseded-elsewhere pattern) needs the explicit
   decision of the user.

4. Apply the agreed changes to `NOTES_PATH` and commit them. If the
   resolution reassigns a GitHub milestone:

   ```bash
   gh issue edit <N> --repo $REPO --milestone "<target milestone title>"
   ```

   Run the script again. Each line it still prints must be one the user
   confirmed as intended.

If no discrepancies are found, note that in the summary and go on.

### Step 6: Finalize release notes at `NOTES_PATH`

If the `release_notes` key is absent, add "release notes: no `release_notes`
key in .claude/project.md" to the skipped list. Go to Step 6.5.

- Check for remaining `WIP:` prefixes in the "Issues Resolved" section:

  ```bash
  flow-check-wip-markers $ARGUMENTS
  ```

  Exit 0 means none remain. Exit 1 prints each remaining marker (see
  stdout). Exit 2 means the release notes file is missing. Fix that first.

  A remaining marker means that the `/flow:ship-issue` run of that issue
  did not strip it. Do not strip the prefix as a shortcut. Read
  `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/finish-milestone-branches.md`,
  "finish-milestone Step 6: Remaining WIP marker", and follow it.
- Use the `flow:technical-documentation-writer` agent to finalize:
  - Fill in any remaining template placeholders.
  - Apply the release notes template's "Be brief" rule, if it has one, to
    the whole file. The file is the GitHub release body. Cut the summary to
    at most 2 sentences. Merge entries until each issue has at most one
    entry in the user-facing or admin-facing changes. Cut each entry to one
    sentence of at most 20 words. Delete entries for changes no one can see.
    Full detail lives in the issue or PR.
  - Step 5.5 checked scope accuracy. This pass is for completeness and
    wording only.
  - Deployment steps do **not** belong in this file. They belong in the
    project's deploy procedure (`deploy` key).
- Commit the finalized release notes if changes were made (or amend the
  Step 5.5 commit). Nothing is pushed before Step 10.

### Step 6.5: Release retrospective — three questions

Skip this step when `RELEASES/$ARGUMENTS-retro.md` exists.

One line for each answer is enough. The answers go to the git-ignored
`RELEASES/$ARGUMENTS-retro.md`, not to the release notes (the `flow:workflow`
skill, `references/ship.md`, "Retrospective").

Ask the three questions in one AskUserQuestion call (at most 4 questions
in one call), as the `flow:workflow` skill, `references/review.md`,
"Decision rounds", says. Act on the answers only after the call.

1. > "What did we ship in this release that nobody needed?"

   Be specific. Name the issue.

2. > "What did we learn about this theme's audience?"

3. > "What signal arrived during this milestone that we ignored — and was that
   > right?"

For each question, draft 2 or 3 candidate answers from the milestone's
issues, their signal labels, and the release notes. Put the recommended
candidate first, with `(Recommended)` in its label. Its description gives
the reason, with the issue numbers that support it. The user picks a
candidate or types an answer with `Other`. A note on an answer is part of
the answer.

Write the answers to `RELEASES/$ARGUMENTS-retro.md`. Write the chosen
candidate, or the `Other` text, for each question. The next
`/flow:plan-milestone` Step 1 reads that file before it chooses the theme.
`/flow:start-milestone` Step 4.4 reads it too, but only for a milestone that
is not sealed.

### Step 9.5: Cross-PR Security Integration Check

Skip this step when the `sha:` line of `$ARGUMENTS-review.prev` equals the
branch tip (see "Running the command again").

Each issue PR already passed `flow:security-reviewer` in
`/flow:execute-plan` and the project's CI checks. Do **not** run a full
OWASP pass again. Run a targeted cross-PR integration check. Get the full
diff:

```bash
git diff main...milestone/$ARGUMENTS
```

Launch the `flow:security-reviewer` agent with this scoped prompt:
> "Review only for cross-PR security interactions introduced by combining
> these changes. Focus on: (1) new code paths where output from one changed
> file flows into input handling in another changed file; (2) changes to
> shared auth, session, or CSRF middleware; (3) any file touched by 3+ PRs
> that may have accumulated risk across changes. Skip file-level OWASP
> checks — those were done per-issue. Report only findings that could not
> have been caught by reviewing each PR in isolation."

- If **Critical or High** cross-integration findings are found, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/finish-milestone-branches.md`, "finish-milestone Step 9.5: Critical or High finding", and follow it.
- If there are Medium or Low findings, handle each one as "Medium and Low
  findings" below says. Then go to Step 9.7.
- If there are no findings, go to Step 9.7.

**Medium and Low findings.** Do not only note them in the summary. Send
each one to one place:

- **Cleanup ledger** — a finding that changes no behaviour (dead code,
  duplication, naming, comments, types, lint noise). If the `ledger` key is
  present, add one line to the ledger file under the heading for its file,
  as the ledger's own rules say (the `flow:workflow` skill,
  `references/plans-and-ledger.md`, "Cleanup ledger"). End the line with
  `(found in /flow:finish-milestone $ARGUMENTS)`. Commit the edit on the
  milestone branch. If the `ledger` key is absent, add "ledger: no key in
  .claude/project.md" to the skipped list. Send the finding to a new GitHub
  issue instead.
- **New GitHub issue** — a defect. Follow `/flow:found`'s "Defer" steps
  (`bug:` title, labels `bug,triage,signal:discovered`, no milestone). In
  the body, write `Found by /flow:finish-milestone $ARGUMENTS.` in place of
  the `#CURRENT_ISSUE` line.

Add each finding to the resolved-findings list that Step 9.8 receives when
it runs: `file:line`, one line of description, and `ledger` or
`issue #<N>`.

### Step 9.7: Local multi-agent review (before opening the PR)

Skip this step when the `sha:` line of `$ARGUMENTS-review.prev` equals the
branch tip (see "Running the command again").

Launch the review agents below on the milestone diff against `main`. Do not
run the `/flow:review-pr` command (the `flow:workflow` skill, `SKILL.md`,
"Command order"). Scope the agents to the file types changed. Do not run all
agents unconditionally.

Find the agents that apply from
`git diff --name-only main...milestone/$ARGUMENTS`:

| Changed file types | Agents to run |
| --- | --- |
| Source code files | `flow:code-reviewer`, `flow:silent-failure-hunter` |
| Source code with forms, queries, or input handling | + `flow:security-reviewer` (file-level review only, because Step 9.5 covered cross-PR effects) |
| New classes or types | + `flow:type-design-analyzer` |
| Test files changed | `flow:pr-test-analyzer` |
| Docs/comments changed | `flow:comment-analyzer` + independent fact-check (see `/flow:review-pr` Step 4.5: a fresh, context-free agent re-derives each factual claim from source) |

Launch only the applicable agents in parallel.

Focus areas at milestone level:

- Cross-issue integration (did two PRs introduce contradictions?)
- Release-notes accuracy vs. the merged PR list
- Aggregated security surface

If Critical or Important issues surface, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/finish-milestone-branches.md`, "finish-milestone Step 9.7: Critical or Important finding", and follow it.

Handle each lower-severity finding (a Suggestion, Medium, or Low) as
Step 9.5 "Medium and Low findings" says.

Once the local review is clean, add what Step 9.7 found to the
resolved-findings list that Step 9.5 started: `file:line`, one line of
description, and `fixed`, `ledger`, or `issue #<N>`. Write "none" when
Steps 9.5 and 9.7 found nothing. Step 9.8 needs this list so that it does
not report the same items as new findings.

Go to Step 9.8.

### Step 9.8: Local milestone-level deep review (only when CI gives the PR no review)

Skip this step when the `sha:` line of `$ARGUMENTS-review.prev` equals the
branch tip (see "Running the command again").

CI reviews the milestone PR, unless the PR changes a review workflow file.
Then the self-review limit gives the PR no Claude review. Check for that
case first. Run this on the milestone branch, because
`flow-review-workflow-files` reads the caller from the work tree:

```bash
files=$(flow-review-workflow-files) || { echo "flow-review-workflow-files failed" >&2; exit 1; }
changed=$(git diff --name-only main...milestone/$ARGUMENTS) || { echo "git diff failed" >&2; exit 1; }
[ -n "$changed" ] && grep -Fx -f <(printf '%s\n' "$files") <<< "$changed" || [ $? -eq 1 ]
```

If the block exits 1, stop and show the message. Do not skip Step 9.8 on an
error. Exit 0 with no output means that no review workflow file changed.

Delete `RELEASES/$ARGUMENTS-accepted-risks.md` if it exists. Its findings
belong to an earlier branch tip, and this run decides each one again.

- **No file path prints** — print "Step 9.8 skipped: CI reviews the
  milestone PR." Write `not-applicable` as the 9.8 line in Step 10. Go on to
  Step 9.9.
- **A file path prints** — warn "This milestone PR gets no CI review,
  because it changes `<file>`. Its required check fails until a person
  reviews it and a user who can write to the repo adds the `person-reviewed`
  label." Then ask with AskUserQuestion. The options
  are `Run the local deep review` (Recommended) and `Skip`. On `Skip`,
  write `not-applicable` as the 9.8 line in Step 10 and go on to Step 9.9.
  On `Run the local deep review`, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/finish-milestone-branches.md`, "finish-milestone Step 9.8: Local deep
  review", and follow it.

This step blocks on any finding. Do not go to Step 9.9 until each finding is
fixed or the user accepts it.

### Step 9.9: Fresh-checkout smoke test (only when build/install steps changed)

Skip this step when the `sha:` line of `$ARGUMENTS-review.prev` equals the
branch tip (see "Running the command again").

Every review above reads diffs and files. None *runs* anything on a clean
checkout. A build bug can hide from every diff review, because existing
checkouts already have the generated files on disk.

**Run this step when the milestone touched**: build or install tooling,
dependency manifests, the ignore file (new ignored generated-output paths),
or deploy-hook logic. Otherwise skip it. It is not a general smoke test.

Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/finish-milestone-branches.md`, "finish-milestone Step 9.9: Smoke test in a scratch worktree", and follow it.

Once clean, go to Step 10.

### Step 10: Push the milestone branch, output summary, and hand off to `/flow:ship-milestone`

If any step after Step 3.7 committed a code change (not only docs), and the
`verify` key is present, run its value again (run with the Bash tool
`timeout: 600000`). Handle its exit codes as in Step 3.7.

Push the milestone branch. The commits of this run (the merge of Step 3
and the commits of the later steps) are local until now.
`/flow:ship-milestone` opens the PR with `gh pr create --head`, which does
not push:

```bash
git status --porcelain
git push origin milestone/$ARGUMENTS
git rev-list --count origin/milestone/$ARGUMENTS..milestone/$ARGUMENTS
```

The status must print nothing and the count must be `0`. If the push is
rejected or either check fails, stop and report the error. Do not write the
marker below.

Write a completion marker before the summary. `/flow:ship-milestone`
Step 1 checks for it. Without it, a crashed or cancelled run could leave
clean release notes (written in Step 6) with no review done:

```bash
cat > "$RELEASES/$ARGUMENTS-review.done" <<EOF
sha: $(git rev-parse origin/milestone/$ARGUMENTS)
3.7: <ran-clean|not-applicable>
9.5: <clean|findings-fixed>
9.7: <clean|findings-fixed>
9.8: <clean|findings-fixed|not-applicable>
9.9: <ran-clean|not-applicable>
EOF
```

The `sha:` line is the pushed tip. `/flow:ship-milestone` Step 1 checks
that it still equals `origin/milestone/$ARGUMENTS`.
`/flow:ship-milestone` Step 4 moves it to each finding fix that it
verifies and pushes. Any other commit after this tip needs a new run of this
command. For a step that skipped under "Running the command again", copy its
line from `$ARGUMENTS-review.prev`. Then delete the old marker:

```bash
rm -f "$RELEASES/$ARGUMENTS-review.prev"
```

Use `not-applicable` for 3.7 only when the `verify` key is absent. Use
`not-applicable` for 9.8 only when CI reviews the milestone PR, or when the
user chooses `Skip` at Step 9.8. Use `not-applicable` for 9.9 only when the
trigger conditions of Step 9.9 did not apply to this milestone. Do not use
it when the step should have run.

Then summarize:

- Milestone checks (Step 3.5): passed, or skipped
- Verification (Step 3.7): passed on the merged tree, or skipped
- Milestone-scope corrections from Step 5.5 (none found, or list issues added/removed/reassigned and why)
- Release notes status (finalized or needs attention)
- Review results (Steps 9.5, 9.7, 9.8, 9.9): clean, or each finding with its
  outcome (`fixed`, `ledger`, or `issue #<N>`)
- Accepted risks from Step 9.8 (none, the path of the accepted-risks file, or none when Step 9.8 skipped)
- Push status: `milestone/$ARGUMENTS` is on `origin` at `<short sha>`
- Skipped steps, as this list:

  ```markdown
  Skipped steps:
  - <step>: <reason>, for example "milestone_checks: no key in .claude/project.md"
  ```

  Write "Skipped steps: none" when no step skipped.

End with plain text, not a menu. Tell the user to run `/clear` first, then
type `/flow:ship-milestone $ARGUMENTS` (it opens the PR, or reuses the
open one, waits for the CI review, fixes the findings, asks one merge
approval, and releases). This context is very large, and
`/flow:ship-milestone` reads everything it
needs from the repo and the marker file. Do not start it through the Skill
tool: it declares `model: sonnet`, and a Skill-tool start runs it on this
command's model (the `flow:workflow` skill, `SKILL.md`, "Hand-offs between
commands").
