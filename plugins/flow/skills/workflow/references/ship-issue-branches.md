# ship-issue: rare branches

`/flow:ship-issue` points to this file for paths that most runs skip. The
command keeps the condition. This file keeps the steps to do. `<repo>`,
`<issue-number>`, `<pr-number>`, `<issue-branch>`, `<base-branch>`,
`<reviewed-sha>` and `<group-issues>` have the meaning that the command gives
them. "Stop" and "rerun" also have the meaning of the command.

## ship-issue Step 1: No base in a plan

Run `flow-resolve-base-branch`. If it prints a `milestone/*` branch, use that
branch without the `origin/` prefix.

If it prints `origin/main`, check it. Before the first commit, HEAD can be at
the tip of the milestone branch, and the script then picks `origin/main`. Run:

```bash
git branch -r --list 'origin/milestone/*' --sort=-version:refname
```

Use the first branch for which `git merge-base --is-ancestor <branch> HEAD`
exits `0`, without the `origin/` prefix. If there is none, or the script
fails, ask the user which base to use with AskUserQuestion. Put each
`milestone/*` branch and `main` in an option. Use at most 4 options. The user
types another one in `Other`.

## ship-issue Step 1: PR targets main

An issue PR targets a milestone branch. Only a hotfix targets `main`. Ask with
AskUserQuestion: `Stop and retarget to the milestone branch (Recommended)` or
`Proceed as a hotfix`. On the first option, stop. Tell the user to run
`gh pr edit <pr-number> --base milestone/<version>`, then rerun.

## ship-issue Step 4: Exit 4

Read the stderr of `flow-verify-ci-review`:

- **It contains `requires a merge to main first`** — a review workflow file at
  the PR head differs from `main`, so no review can post before the merge.
  This is not a stop. Record "no CI review: the branch changes a review
  workflow file". Go on with Step 4, item 2. Question 2 of Step 6 states this
  first. The Gate passes this PR only when each changed file is a workflow
  file (issue #199). If the check fails in item 2, read its message. A PR that
  changes a review workflow file and a code file must be split. A PR whose
  base branch changed the file needs a person review. Then a user who can
  write to the repo adds the `person-reviewed` label. Stop and tell the
  user.
- **It contains `is an old copy`** — only `main` changed the file. The CI Gate
  fails for this PR. Stop. Tell the user to bring the `main` copy of the file
  onto `<base-branch>`, to update `<issue-branch>` from it, then rerun.
- **Any other stderr** — no review posted, also after one recovery attempt.
  Stop. Show the stderr.

## ship-issue Step 5: Only false positives

The review gate stays red until a new review reads the PR comment that Step 5,
part 1 posted. Run the failed review again on the same commit. This counts as
one round. Each project has the same caller file name:

```bash
gh run list --repo <repo> --commit "$(git rev-parse HEAD)" --status failure \
  --workflow claude-code-review.yml \
  --limit 1 --json databaseId --jq '.[0].databaseId // empty'
```

If the command fails, stop and show the stderr. If it prints no ID, the finding did not come from the review gate. Go to
Step 4. Otherwise, run these two commands. Use the Bash tool
`timeout: 600000` for the second one:

```bash
gh run rerun <run-id> --repo <repo> --failed
```

```bash
gh run watch <run-id> --repo <repo> --interval 30
```

Then go to Step 4. The newest verdict counts. If the review still reports the
item as Blocking, stop. Name the item and the recorded reason. Do not merge
over it.

## ship-issue Step 7: The merge failed

Read the PR state first:

```bash
gh pr view <pr-number> --repo <repo> --json state,isDraft,headRefOid,mergeStateStatus
```

- **`state` is `MERGED`** — the merge worked, and a later part of the command
  failed (for example the branch delete). Go to Step 8.
- **`headRefOid` is not `<reviewed-sha>`** — a commit landed after the
  approval. The approval does not cover it. Stop. Tell the user that a rerun
  checks the new commit and asks again.
- **A required check is pending** — `gh pr ready` started the review again,
  and the repo requires that check. Wait one time with the Step 4,
  item 2 command. If all checks pass, run the Step 7 merge command again for
  the same `<reviewed-sha>`. Do not ask again. If a check fails, stop and
  name it.
- **Any other cause** (a merge conflict, missing rights, a `gh` failure) —
  stop. Show the stderr. The PR can be ready for review now. Nothing merged.

## ship-issue Step 9: Hotfix mode

Find the issue that `/flow:found` paused for this hotfix, if any:

```bash
gh issue view <issue-number> --repo <repo> --json body --jq .body
```

A line `Paused for hotfix: #<N>` gives `<paused-issue>`. With no such line, no
issue was paused. If the command fails, say that the paused issue could not be
read.

End with plain text, not a question. The fix is on `main` but not in
production. Tell the user to do the patch release with the `flow:hotfix`
skill, in this order:

1. Tag the patch release: `flow-release-hotfix <pr-number>`. It tags the merge
   commit with the next patch version and creates the GitHub release. In a
   container repo, the published release starts the image publish. A draft
   release publishes nothing until you publish it.
2. Deploy with the `deploy` procedure. In a container repo, wait until
   `image / Build` passes, then pin the new `X.Y.Z` on the host. `latest` alone deploys nothing.
3. Merge `main` into the open milestone branch, if one exists.

Then tell the user to run `/clear` first, and to type one of these commands:

- `/flow:ship-issue <paused-issue>` if the paused issue has an open PR. It
  continues from the state of the PR.
- `/flow:start-issue <paused-issue>` if the paused issue has no open PR. It
  resumes its plan.
- `/flow:start-issue <next-issue>` if no issue was paused.

## ship-issue Step 9: Blocked issues

Find the issues that waited for this one. Run this for `<issue-number>` and
for each issue in `<group-issues>`:

```bash
gh issue list --repo <repo> --state open --label "status:blocked" \
  --search "\"Blocked by #<issue-number>\" in:comments" --json number,title
```

Search can match more than the exact phrase, so read the comment on each
result. For each issue that waited for this one, tell the user that its
blocker closed and that they can remove the label:
`gh issue edit <N> --repo <repo> --remove-label "status:blocked"`. Do not
remove it yourself. The issue can have other blockers.

If every open issue is blocked, name the blocked issues and both paths. When
the blocker of issue `<N>` is gone, remove its label, then type
`/flow:start-issue <N>`. If the blocked issues can wait for a later milestone,
type `/flow:finish-milestone <version>`.
