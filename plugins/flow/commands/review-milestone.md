---
description: Open the milestone PR, verify CI review posted, and confirm CI is fully green
model: sonnet
argument-hint: "<version>"
---

# Review Milestone

Keep output brief. Write terse status lines.

Open the PR for a gated milestone branch. Check that the CI milestone-level
review posted a comment. Fix each Blocking or Important finding before the
hand-off to `/flow:release-milestone`.

This command picks up where `/flow:finish-milestone` ended (Step 10 pushed
the branch).

The method is in the `flow:workflow` skill, `references/ship.md`, "Review
the milestone".

The user can type `/flow:review-milestone $ARGUMENTS` again after a run
stops. Step 3 reuses an open milestone PR.

## Arguments

- `$ARGUMENTS` — the milestone version number (for example `v2.17.0`)

## Important

- **Closing keywords are critical.** Without them in the PR body, issues do
  not close on merge. Use them only for issues that a merged PR resolved.
- The PR MUST target `main`, not any other branch.
- Push only `milestone/$ARGUMENTS`, only to `origin`, and only for finding
  fixes in Step 4. After each verified fix push, Step 4 moves the `sha:`
  line of the marker to the new tip. Never push `main`.
- This command does not finalize release notes. Send the user to
  `/flow:finish-milestone` if they are incomplete.

## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output and stop. The
   output names the fix: a `.claude/project.md` key, or the one-line update
   for an old flow plugin.
2. Read each fact that this command needs with `flow-project-fact <key>`:
   `plans`, `release_notes`, `milestone_checks`, `verify`.
3. If `plans` is absent, stop. Tell the user: "This command reads the review
   marker in the `plans` folder. Add the `plans` key to
   `.claude/project.md`."
4. Call `<plans>/releases` the `RELEASES` folder. Replace `{version}` in the
   `release_notes` value with `$ARGUMENTS`. Call the result `NOTES_PATH`.
5. Run `flow-repo`. Keep the result as `REPO`. Use `$REPO` in each command
   below.
6. If another key is absent, add its step to the skipped list when you reach
   that step.

## Workflow

### Step 0a: Initialize TaskList

Before any other action, use TaskCreate to make one task for each step: find
the milestone branch and check it is review-ready, re-derive the merged-PR
list and the milestone-check status, create or reuse the PR, check the CI
review and CI status, output the summary. Set each task to `in_progress`
when you begin it and `completed` on success.

### Step 1: Locate the milestone branch and re-verify it's review-ready

```bash
git branch -a | grep "milestone/$ARGUMENTS"
git status --porcelain
```

If the branch does not exist, stop and report the error. If `git status`
prints anything, stop. Show the list and tell the user to commit or stash
the changes. A checkout carries them onto the milestone branch.

```bash
git checkout milestone/$ARGUMENTS
git pull --ff-only origin milestone/$ARGUMENTS
```

If the checkout or the pull fails, stop and report the error.

**Do not trust that `/flow:finish-milestone` finished.** Check the repo
state:

- Release notes have no remaining `WIP:` markers:

  ```bash
  flow-check-wip-markers $ARGUMENTS
  ```

  Exit 1 or 2 means markers remain or the notes file is missing. Stop.
  Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "review-milestone Step 1: Marker or notes check failed", and follow it.
  Exit 10 means the `release_notes` key is absent. Add "WIP marker check: no
  `release_notes` key in .claude/project.md" to the skipped list and go on.

- **The verification and review steps (3.7, 9.5, 9.7, 9.8, 9.9) ran.**
  Clean release notes only prove that Step 6 finished. An interrupted
  `/flow:finish-milestone` run can leave clean notes with no review done.
  Check for the completion marker:

  ```bash
  cat "$RELEASES/$ARGUMENTS-review.done"
  ```

  If the marker is missing, or a line of one of the five steps is missing or
  is not `clean`, `findings-fixed`, `ran-clean`, or `not-applicable`, stop.
  Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "review-milestone Step 1: Marker or notes check failed", and follow it.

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
  Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "review-milestone Step 1: Marker or notes check failed", and follow it.

### Step 2: Re-derive merged-PR list, diff, and milestone-check status

Run these again. The branch can have changed since the
`/flow:finish-milestone` run:

```bash
gh pr list --base milestone/$ARGUMENTS --state merged --json number,title,url
git log main..milestone/$ARGUMENTS --oneline
git diff --stat main..milestone/$ARGUMENTS
```

Run the milestone checks again. If the `milestone_checks` key is absent, add
"milestone_checks: no key in .claude/project.md" to the skipped list and go
to Step 3. Otherwise, replace `{version}` in the `milestone_checks` value with
`$ARGUMENTS`. Run the result as a shell command from the repo root.

- **Exit 0** — the checks pass. Go to Step 3.
- **Non-zero exit** — stop. Show the output. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "review-milestone Step 2: Milestone checks failed", and follow it.

### Step 3: Create the PR targeting main, or reuse the open one

Look for an open milestone PR from an earlier run first:

```bash
gh pr list --base main --head milestone/$ARGUMENTS --state open \
  --json number,url,body
```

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

Replace `<NOTES_PATH>` with the path from Step 0. If the `release_notes` key
is absent, leave out the "Release Notes" section. Fill in the data from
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
  findings. Note "posted normally" for the Step 5 summary and go on.
- **Exit 1** — the script could not check (`gh` auth, network, or rate
  limit). Stop. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "review-milestone Step 4: Exit 1, the script could not check", and follow it.
- **Exit 2** — comment confirmed, but an unresolved Blocking or Important
  finding remains. Fix it here, because `/flow:release-milestone` does not
  fix findings. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "review-milestone Step 4: Exit 2, fix the findings", and follow it.
- **Exit 3** — the PR title carries `[skip-review]` or `[WIP]`. The review job fails
  for this tag, so the required check fails (issue #86). Stop. Tell the
  user: "Remove the tag (`[skip-review]` or `[WIP]`) from the PR title. Then add the
  `deep-review` label to the PR (remove it first if it is there). Then type
  `/flow:review-milestone $ARGUMENTS`."
- **Exit 4** — no review comment for the head commit, even after the
  script's one recovery attempt. Show the stderr of the script. Check
  whether the milestone branch changed a review workflow file (the `edited`
  case of the CI step "Check workflow match"; `docs/ci-workflows.md` in
  devkit). Run this on the milestone branch, because the script reads the
  caller from the work tree:

  ```bash
  files=$(flow-review-workflow-files) \
    && pr_files=$(gh api "repos/$REPO/pulls/<pr-number>/files" --paginate --jq '.[].filename') \
    && grep -Fx -f <(printf '%s\n' "$files") <<< "$pr_files"
  ```

  - **An error prints, or only a warning prints** — stop.
    Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "review-milestone Step 4: Exit 4, the file check failed", and follow it.
  - **A file path prints** — the workflow-file guard of the action skips
    the review until this change is on `main`. Ask with AskUserQuestion:
    `Proceed without the CI review` or `Stop`. On
    `Proceed without the CI review`, tell the user: "The required check
    fails for this PR until a person reviews it and a user who can write to
    the repo adds the `person-reviewed` label. Remove the label and add it
    again after each push." Then go to Step 5. Its CI review line records
    this choice. On `Stop`, end with plain text: when ready, type
    `/flow:review-milestone $ARGUMENTS`.
  - **Nothing prints** — stop. Show the latest `milestone-review` run:
    `gh run list --workflow "$(basename "$(flow-review-workflow-files | head -n 1)")" --branch milestone/$ARGUMENTS --limit 3`.
    End with plain text: wait until that run finishes, or fix the cause
    that its log shows. Then type `/flow:review-milestone $ARGUMENTS`.

**All CI checks must be green, not only the review.** Run
`gh pr checks <pr-number>`. A check skipped by design is fine.

- **A required check is pending** — wait for it:
  `gh pr checks <pr-number> --watch`, run with the Bash tool
  `timeout: 600000`. Then run `gh pr checks <pr-number>` again.
- **A check failed** — Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/milestone-branches.md`, "review-milestone Step 4: A CI check failed", and follow it.

  Do not go to Step 5 until every check is green or skipped by design.

**This command is complete when** the milestone branch needs no more code
changes before `/flow:release-milestone` runs.

### Step 5: Output summary

- The PR number and URL
- List of merged issue PRs included
- Milestone checks status (passed, or skipped)
- CI milestone review status (from Step 4): "posted normally" / "no run was
  triggered — re-triggered via deep-review label, now posted" / "no review
  — self-referential workflow-file change, user chose to proceed without
  the CI review" / etc. Never omit this line.
- Note as plain text (information, not a choice): "To re-run the deep review
  later, label the PR `deep-review` or comment `@claude deep-review`"
- Skipped steps, as this list:

  ```markdown
  Skipped steps:
  - <step>: <reason>, for example "verify: no key in .claude/project.md"
  ```

  Write "Skipped steps: none" when no step skipped.
- Then use AskUserQuestion for the next step. `/flow:release-milestone`
  merges the PR itself (its Step 6), so it can run now. Both commands
  declare `model: sonnet`, so the Skill tool can start it (the
  `flow:workflow` skill, `SKILL.md`, "Hand-offs between commands"):
  - Question: "Milestone PR ready. What next?"
  - Options: `Run /flow:release-milestone $ARGUMENTS` (recommended — merges
    the PR, tags, and publishes the release), `Ask more questions / review
    the PR myself first`
  - If the user picks `/flow:release-milestone`, start it at once through
    the Skill tool. If the user picks the discuss option, talk with the
    user. Do not offer the options again until the user asks what is next.
