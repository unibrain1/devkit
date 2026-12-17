# Milestone command branches

Rare branches of `/flow:release-milestone` and `/flow:review-milestone`. Each command names the heading to read.

## release-milestone Step 1: Resume after the merge

An earlier run merged the PR and then stopped. The milestone branch and its release notes are gone, so the checks of Steps 2 to 4 cannot run. The script checked them before the merge.

1. Check that the working tree is clean (`git status --porcelain` prints nothing). If it is not, stop. Tell the user to commit or stash.
2. Run `gh pr view <number> --json headRefOid --jq .headRefOid`. Record the result as `<reviewed-sha>`. Step 6 needs it. The script does not compare it with the PR head, because the PR is merged.
3. Skip Steps 2, 3, 4 and 4.5.
4. In Step 5, show the PR, the version, and the remaining steps: tag the merge commit, push the tag, create the release, close the milestone. Ask with AskUserQuestion: `Stop` or `Merge and release`.
5. Go to Step 6. The script skips the steps that are already done.

## release-milestone Step 2: Exit 1, unresolved finding

An unresolved Blocking or Important finding exists. **Stop.** Do not go to Step 5. Do not fix it here. The next steps cannot be undone. Do not tell the user to fix the finding by hand and push. That skips the verification, and the review marker no longer matches the branch.

End with plain text: run `/clear`, then type `/flow:review-milestone <version>`. Its Step 4 fixes each finding, runs the verification, pushes, moves the marker, and starts a new CI review. After it ends, type `/flow:release-milestone <version>`.

## release-milestone Step 2: Exit 2, check failed

The script could not check: no review comment with a verdict for the head commit, or the `gh` call failed. This is not "clean." Stop and report the error.

- For a `gh` failure, tell the user to fix the cause, then type `/flow:release-milestone <version>`.
- If the stderr says "No review comment with a verdict", first do the self-review check in Step 2. If that check does not continue the release, tell the user to type `/flow:review-milestone <version>`. It reuses the open PR and starts the CI review.

## release-milestone Step 2: Scope check exit 1

The script printed one or more mismatched issues. Do not go to Step 3 yet. Show each line to the user. Some mismatches are intended:

- An issue carried from a different milestone ("Carried from …" in its release-notes entry) shows as "moved out of milestone".
- An issue closed as consolidated into or superseded by another issue (`/flow:finish-milestone` Step 5.5) shows as "added to milestone, missing from release notes". It shows only when it kept its milestone, for example when someone closed it by hand.

A "still has WIP prefix in release notes" line is never intended here. `/flow:review-milestone` Step 1 stops on it. Stop. Tell the user to type `/flow:finish-milestone <version>`.

For the other lines, ask whether each mismatch is intended, in one batched question with AskUserQuestion, as the `flow:workflow` skill, `references/review.md`, "Decision rounds", says. Each line of the list gives the mismatch and the recommended action: `Intended` or `Not intended`. The options are `Accept all recommended (Recommended)` and `Accept, except`. Act on the answers only after the call. If every answer is `Intended`, go to Step 3. Otherwise stop.

Do not fix the release notes here. Do not tell the user to fix them by hand and push. A hand push skips the verification, and the `sha:` line of the review marker no longer matches the branch. End with plain text: list the lines to fix in the "Issues Resolved" section of `NOTES_PATH`. Tell the user to run `/clear` and type `/flow:finish-milestone <version>`. Its Step 5.5 runs the same check and fixes the notes as a commit. Its Step 10 pushes and writes a new marker. Then the user types `/flow:review-milestone <version>` (it reuses the open PR), then `/flow:release-milestone <version>`.

## release-milestone Step 2: Scope check exit 2

- **Exit 2 with "No release notes"** — check whether an earlier run of the script removed the file:

  ```bash
  git log -1 --full-history --format=%H --diff-filter=D \
    milestone/<version> -- "$NOTES_PATH"
  ```

  A SHA means the script removed the notes after an earlier confirmed Step 5, and then stopped before the merge. This is a resume. Skip this check and go to Step 3. With no SHA, handle it as the next item.
- **Exit 2** — the script could not check: bad arguments, no release-notes file, no "Issues Resolved" entries, a milestone with no issues (usually a wrong milestone number), a `gh` failure, or a tool failure. This is not "clean." Stop and report the error. A missing notes file or a missing "Issues Resolved" section needs `/flow:finish-milestone <version>`. For a wrong milestone number or a `gh` failure, fix the cause, then type `/flow:release-milestone <version>`.

`/flow:finish-milestone` Step 5.5 calls the same script earlier. It runs again here because an issue's milestone can change while the PR is open.

## release-milestone Step 3: Version not newer or unreadable

- **Exit 1** — the version is not newer than the last tag. Stop. Show the version and the last tag. A wrong version needs a fix to the milestone branch name and the release notes. A tag `<version>` on an open PR needs investigation. After the fix, tell the user to type `/flow:release-milestone <version>`.
- **Exit 2** — the script could not read a version. Recover in this order:
  1. If stderr says `git describe` failed, the tags are probably not fetched. Run `git fetch origin '+refs/tags/v*:refs/tags/v*'`, then run the script again.
  2. If stderr says it could not parse the candidate version, the version from Step 1 is wrong. Stop and tell the user.
  3. If stderr says it could not parse the last tag, find the newest release tag and pass it as the second argument:

     ```bash
     git tag --list 'v*' --sort=-v:refname | head -5
     flow-check-version-newer <version> <newest-release-tag>
     ```

     Use the newest tag in the form `vX.Y.Z` or `vX.Y.Z.N`. Show the user which tag you used. Exit 0 or 1 from this run applies as above. If no tag has that form, stop and tell the user.

A milestone version has three parts. A hotfix tag also has three parts: `flow-release-hotfix` adds one to the patch number. The script also reads an older four-part tag as the last tag.

## release-milestone Step 4: Release checks failed

Stop. Show the output. Do not go to Step 5. End with plain text: fix each failure as a commit on the milestone branch through `/flow:finish-milestone <version>`, then `/flow:review-milestone <version>`, then type `/flow:release-milestone <version>`. Do not fix it here, and do not push by hand.

## release-milestone Step 4.5: Required checks not passed

- **Exit 1** — one or more listed checks did not pass. Each output line names a check and its state: `missing`, `skipping`, `pending`, `fail`, or `cancel`. Stop. Show the output. Do not go to Step 5.
  - `pending`: tell the user to wait for the check, then type `/flow:release-milestone <version>`.
  - Each other state: end with plain text. Fix the cause as a commit on the milestone branch through `/flow:finish-milestone <version>`, then `/flow:review-milestone <version>`, then type `/flow:release-milestone <version>`.
- **Any other exit code** — stop. Show the stderr. Do not go to Step 5. Tell the user that the required checks could not be checked. This is not the same as "the checks passed". Tell them to fix the cause, then type `/flow:release-milestone <version>`.

The script reads the checks of the PR head when it runs. Step 6 pushes a new head (the release-notes removal), and its wait reads the required checks of `main` and the `required_checks` key on that new head. This step checks the head from before that push.

## release-milestone Step 6: Script exits 1 or 2

- **Exit 1 with "not the reviewed commit"** — a commit landed on the milestone branch after the review. Nothing changed. Stop. End with plain text: run `/clear`, then type `/flow:review-milestone <version>`.
- **Exit 2 with "A commit landed after the review"** — during the wait for required checks, the PR head is a commit that the script did not push. Nothing merges. Stop. End with plain text: run `/clear`, then type `/flow:review-milestone <version>`.
- **Exit 2, required check failed or timed out** — the output names the check. Nothing merges. Fix the cause, then run the script again. The rerun does not push a second notes removal. If the failed check is `claude-review / milestone-review`, the notes-removal push (a `synchronize` event) made it fail (issue #86). Start a review of the new head: remove the `deep-review` label, add it again, wait for the check to pass, then run the script again. The wait includes the checks of the `required_checks` key. A skipped check counts as passed in this wait. Step 4.5 counts a skipped check from the `required_checks` key as not passed.
- **Exit 1, branch protection unreadable** — the script changed nothing. Do not guess a merge method.
- **Any non-zero exit** — report the exact output and stop. Do not do the remaining steps by hand. Find the cause from the output. Ask the user as plain text before you change anything to fix it. Then run the same script command again. If the session ended, the user types `/flow:release-milestone <version>`: Step 1 finds the open or merged PR. The script resumes and skips each step whose work is done. The confirmation in Step 5 covers the resumed run.

If `gh` could not delete the local milestone branch, the remote branch may also remain on `origin`. The script does not delete it. Delete it by hand.

## release-milestone Step 6: Branch remains on origin

The merge did not delete the remote branch. Delete it:

```bash
git push origin --delete milestone/<version>
```

If the delete fails, report the error and stop.

## review-milestone Step 1: Marker or notes check failed

- **`flow-check-wip-markers` exit 1** — markers remain (see stdout). Stop. Tell the user that `/flow:finish-milestone` Step 6 did not finish, and to type `/flow:finish-milestone $ARGUMENTS`.
- **`flow-check-wip-markers` exit 2** — the release notes file is missing. Stop with the same instruction.
- **The marker is missing, or one of the five step lines is not `clean`, `findings-fixed`, `ran-clean`, or `not-applicable`** — stop. Tell the user: "`/flow:finish-milestone` doesn't show as having completed its review steps — type `/flow:finish-milestone $ARGUMENTS` to run it again before opening a PR." Do not assume that the review happened.
- **The `sha:` line is missing or differs from the `origin` tip, or the count is not `0`** — a commit after the marker had no review. Stop. Show the commits after the marker (`git log --oneline <sha>..milestone/$ARGUMENTS`). Tell the user to type `/flow:finish-milestone $ARGUMENTS`. It skips the review steps whose results still match the tip, and reviews the new commits.

## review-milestone Step 2: Milestone checks failed

Stop. Show the output. A fix is a new commit, and Step 1 accepts only reviewed commits. End with plain text: fix each failure as a commit on `milestone/$ARGUMENTS`. Then run `/clear` and type `/flow:finish-milestone $ARGUMENTS`. It reviews the new commit and skips the steps whose results still match.

## review-milestone Step 4: Exit 1, the script could not check

Do not treat it as "no review." Stop and report the error. Tell the user to fix the cause (for example, `gh auth login`), then type `/flow:review-milestone $ARGUMENTS`. Step 3 reuses the open PR.

## review-milestone Step 4: Exit 2, fix the findings

An unresolved Blocking or Important finding remains (see the review comment). Fix it here, because `/flow:release-milestone` does not fix findings. For each fix:

1. Commit it on the milestone branch.
2. If the `verify` key is present, run its value as a shell command (Bash tool `timeout: 600000`). A non-zero exit blocks the push. If a component could not run, fix the environment and run it again. Do not push until it exits 0. If the `verify` key is absent, add "verify: no key in .claude/project.md" to the skipped list.
3. Push it: `git push origin milestone/$ARGUMENTS`.
4. Move the `sha:` line of the marker to the pushed tip. The fix went through this loop (verification, then a new CI review), so Step 1 must accept it when the command runs again:

   ```bash
   f="$RELEASES/$ARGUMENTS-review.done"
   { echo "sha: $(git rev-parse origin/milestone/$ARGUMENTS)"; grep -v '^sha: ' "$f"; } > "$f.tmp" && mv "$f.tmp" "$f"
   ```

   Only this step moves the `sha:` line. A commit that did not go through items 1 to 3 needs `/flow:finish-milestone $ARGUMENTS`.

A push does not start a new review. The `milestone-review` job fails on a `synchronize` event for a `milestone/*` → `main` PR, and `pr-to-milestone-review` does not run for it. Start one with a fresh `deep-review` label. Remove it first, so the add fires a new `labeled` event. If the PR does not have the label, skip the remove:

```bash
gh pr edit <pr-number> --remove-label deep-review --repo $REPO
gh pr edit <pr-number> --add-label deep-review --repo $REPO
```

Wait for the `milestone-review` check to finish (`gh pr checks <pr-number> --watch`, Bash tool `timeout: 600000`). Then run the script again. The script accepts only a review comment that has a verdict for the head commit. It waits for that comment and ignores the old one. Repeat until it exits 0.

If a finding needs user judgment or access only the user has (for example, a production-host check), use AskUserQuestion. "Defer to a tracked follow-up" is acceptable, but it must be an explicit recorded choice.

## review-milestone Step 4: Exit 4, the file check failed

- **An error prints** (on stderr) — the script or `gh api` failed. The `&&` chain stops at the failed step. Stop and show the message. End with plain text: fix the cause, then type `/flow:review-milestone $ARGUMENTS`.
- **Only a warning prints** (on stderr, and no file path on stdout) — the caller file is missing from the work tree. The script exits 0, so the chain continues, but the list has the caller path only. Stop and show the warning. End with plain text: fix the cause, then type `/flow:review-milestone $ARGUMENTS`.

## review-milestone Step 4: A CI check failed

Read its log: `gh run view <run-id> --repo $REPO --log-failed`.

- The failure needs a code change: fix it with items 1 to 4 of "review-milestone Step 4: Exit 2, fix the findings". Then start a new review with the `deep-review` label, as that section does. Run `flow-verify-ci-review` again, because the fix commit is a new head and needs its own review.
- The failure is not in the code (a runner or network error): run the failed jobs again with `gh run rerun <run-id> --failed --repo $REPO`. Then wait for the check as for a pending check.
