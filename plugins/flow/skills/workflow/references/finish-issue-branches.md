# finish-issue: rare branches

`/flow:finish-issue` points to this file for paths that most runs skip. The
command keeps the condition. This file keeps the steps to do. `<repo>`,
`<issue-number>`, `<pr-number>`, `<issue-branch>`, `<base-branch>` and
`<group-issues>` have the meaning that the command gives them.

## finish-issue Step 1: No open PR

Check whether the merge already happened (a second run after a later step
failed):

```bash
gh pr list --repo <repo> --state merged --limit 200 \
  --json number,headRefName,baseRefName \
  --jq '.[] | select(.headRefName | test("^(issue|bug|feature)/<issue-number>-"))'
```

If a merged PR exists, tell the user that Step 5 already ran. Use that PR's
number and `baseRefName`. Do Step 2 next, then go to Step 6. Skip each later
step whose result is in place: the issue is closed, or the release notes have
this issue's entry (it contains `[#<issue-number>]`) with no `WIP:` prefix.

If no merged PR exists, stop. Tell the user to type `/flow:commit-push-pr`,
then rerun.

## finish-issue Step 2: PR targets main

Check the plan file:

```bash
flow-check-plan-state <issue-number>
```

Continue with the `path:` line. If it names a file, look for the hotfix line
in it:

```bash
grep -F '**PR base:** `main`' <plan-file>
```

Exit `0` means hotfix mode (`/flow:start-issue <N> --hotfix`). On any other
result, or if the `path:` line is `(none)`, warn the user. An issue PR targets
a milestone branch. Only a hotfix targets `main`. Ask with AskUserQuestion:
`Retarget to the milestone branch` (stop, and tell the user to run
`gh pr edit <pr-number> --base milestone/<version>`, then rerun) or
`Proceed as a hotfix`.

## finish-issue Step 2.5: Exit 4, old copy

A review workflow file at the PR head is an old copy. Only `main` changed it.
The CI Gate fails for this PR, and a merge to `main` does not help. Stop. The
PR stays draft. Tell the user to do these steps:

1. Bring the `main` copy of the file onto the base branch.
2. Update the PR branch from its base branch.
3. Rerun.

## finish-issue Step 2.5: Exit 4, any other stderr

No comment posted, even after the script's one recovery attempt. Show the
stderr. Stop. The PR stays draft.

## finish-issue Step 4: A check failed

- List the checks that failed.
- For each failed check, get the logs:

  ```bash
  gh run view <run-id> --log-failed
  ```

- Report which check failed and why, the relevant error messages, and a
  suggested fix.
- Stop. Tell the user to fix the issue (or run `/flow:address-pr-comments`)
  and push the fix, then rerun.

## finish-issue Step 4.1: Exit 1 or another exit code

- **Exit 1** — one or more listed checks did not pass. Each output line names
  a check and its state: `missing`, `skipping`, `pending`, `fail`, or
  `cancel`. Stop. Show the output. Tell the user to make each check pass on
  the PR head.
- **Any other exit code** — stop. Show the stderr. Tell the user that the
  required checks could not be checked. This is not the same as "the checks
  passed".

## finish-issue Step 4.6: A doc needs an update

Update the doc in this PR. Do not file a follow-up. Do these steps:

1. Edit the doc. Run the documentation check command again, if there is one.
2. Commit and push the doc change:

   ```bash
   git add <doc-file>
   git commit -m "docs: update <doc-file> for #<issue-number>"
   git push origin <issue-branch>
   ```

3. Wait for CI on the new push. Use the Step 3 commands.
4. If a check fails, do the "If any check fails" list in Step 4. Stop there.
   Do not merge.
5. When all checks pass, run `flow-check-required-checks <pr-number>` again.
   Use the exit codes of Step 4.1, but exit 0 and exit 10 go to Step 4.7.

## finish-issue Step 5: The head moved

The merge failed because the head moved. Stop. Tell the user that a commit
landed after the checks passed. Tell them to rerun, so that Step 3 waits for
CI on the new commit.

## finish-issue Step 6: Combine group

A PR can cover a combine group: several issues in one branch. Read the PR
body first:

```bash
gh pr view <pr-number> --repo <repo> --json body --jq .body \
  | grep -E '^\*\*Combine group:\*\*' | grep -oE '#[0-9]+' | tr -d '#'
```

No output → read the plan file instead. Run
`flow-check-plan-state <issue-number>`. If the `path:` line names a file, run:

```bash
grep -E '^\*\*Combine group:\*\*' <plan-file> | grep -oE '#[0-9]+' | tr -d '#'
```

The printed numbers, without `<issue-number>`, are `<group-issues>`. No output
from both commands → `<group-issues>` is empty.

## finish-issue Step 7: Pull failed

The local branch and `origin` have diverged. Stop. Do not merge or rebase.
Tell the user to make the local branch match `origin`.

## finish-issue Step 7: Dirty tree

Stop. Tell the user to commit or stash the changes, then rerun. Step 1 finds
the merged PR, Step 2 sets the mode, and the run continues at Step 6.

## finish-issue Step 9: Hotfix mode

Find the issue that `/flow:found` paused for this hotfix, if any.
`/flow:found` writes a `Paused for hotfix: #<N>` line in the hotfix issue
body:

```bash
gh issue view <issue-number> --repo <repo> --json body --jq .body \
  | grep -oE '^Paused for hotfix: #[0-9]+' | grep -oE '[0-9]+$'
```

The printed number is `<paused-issue>`. No output means no issue was paused.
If one exists, look for its open PR:

```bash
gh pr list --repo <repo> --state open --limit 200 \
  --json number,headRefName \
  --jq '.[] | select(.headRefName | test("^(issue|bug|feature)/<paused-issue>-")) | .number'
```

The printed number is `<paused-pr>`. No output means no open PR.

End with plain text, not a question. The fix is on `main` but not in
production. Tell the user to do the patch release with the `flow:hotfix`
skill, in this order:

1. Tag the patch release: `flow-release-hotfix <pr-number>`. It tags the
   merge commit with the next patch version and creates the GitHub release.
   In a container repo, the tag moves the image tag `latest`.
2. Deploy with the `deploy` procedure.
3. Merge `main` into the open milestone branch, if one exists.

The milestone work resumes after it. Tell the user to run `/clear` first, then
type:

- `/flow:address-pr-comments <paused-pr>` if the paused issue has an open PR.
  Name the issue. Do not run `/flow:start-issue` again, because the
  implementation is done. `/flow:address-pr-comments` prepares the PR for
  `/flow:finish-issue <paused-issue>`.
- `/flow:start-issue <paused-issue>` if the paused issue has no open PR. Name
  the issue. It resumes its plan.
- Otherwise (no paused issue), `/flow:start-issue <next-issue>` for the next
  open milestone issue. Do not list the milestone issues.

Stop here.

## finish-issue Step 9: Blocked issues

`/flow:start-milestone` marks an issue that must wait for another one with
`status:blocked` and a `Blocked by #N` comment. Find the issues that waited
for this one. Run this command for `<issue-number>` and for each issue in
`<group-issues>`:

```bash
gh issue list --repo <repo> --state open --label "status:blocked" \
  --search "\"Blocked by #<issue-number>\" in:comments" --json number,title
```

Search can match more than the exact phrase, so read the comment on each
result. For each issue that waited for this one, tell the user that its
blocker is closed and that they can remove the label:
`gh issue edit NNN --repo <repo> --remove-label "status:blocked"`. Do not
remove it yourself. The issue can have other blockers.

## finish-issue Step 9: Every open issue is blocked

Name the blocked issues. Name both paths in the next command. When the blocker
of issue `<N>` is gone, remove its label with
`gh issue edit <N> --repo <repo> --remove-label "status:blocked"`, then type
`/flow:start-issue <N>`. If the blocked issues can wait for a later milestone,
type `/flow:finish-milestone <version>`.
