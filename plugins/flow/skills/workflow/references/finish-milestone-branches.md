# finish-milestone: rare branches

`/flow:finish-milestone` points to this file for paths that most runs skip.
The command keeps the condition. This file keeps the steps to do. `$REPO`,
`$ARGUMENTS`, `MILESTONE_NUM`, `NOTES_PATH` and `RELEASES` have the meaning
that the command gives them.

## finish-milestone Step 5.5: Investigate every mismatch

- **"moved out of milestone since release notes were written"** — the
  issue moved after its entry was written, or Step 2 left it out. Check
  where it lives now:

  ```bash
  gh issue view <N> --repo $REPO --json milestone,state
  ```

  If it is in a different milestone, or has no milestone, remove its
  "Issues Resolved" entry and its changelog bullet (New Features,
  Improvements, Bug Fixes). Then check that the release's "Type" line and
  summary still make sense without it. An entry marked "Carried from …"
  (work carried from a different milestone) also shows here. It is
  intended. Keep it.

- **"still has WIP prefix in release notes"** — the issue has an entry.
  Do not draft a new one. Step 6 checks each `WIP:` prefix.

- **"added to milestone, missing from release notes"** — if the issue is
  still open, Step 2 covers it. If it is closed, it is a real gap. Check
  why it has no entry:

  ```bash
  gh issue view <N> --repo $REPO --json state,stateReason,comments \
    --jq '{state, stateReason, comments: [.comments[].body]}'
  ```

  - Comment says **"Consolidated into #X"**: no separate entry is
    needed. Check that the entry of #X covers the scope of this issue.
    `/flow:start-milestone` removes the milestone from an issue that it
    closes as a duplicate, so this case applies only to an issue that
    kept its milestone, for example an issue closed by hand.
  - Comment says **"Superseded by #X"**: check the *current* milestone of
    #X. If #X is in this milestone, its entry covers this issue. **If #X
    is in a different milestone, or its work is not in this milestone
    branch (check with
    `git log milestone/$ARGUMENTS --oneline --grep="<X or a keyword>"`),
    this issue claims credit for work that does not ship here.** Do not
    guess how to resolve it. Show the user the full chain (this issue →
    superseded by #X → the milestone of #X). Ask with AskUserQuestion.
    The options are `Move to #X's milestone` and
    `List with "no code shipped" note`. The user types another answer in
    `Other`.
  - No such comment: genuine gap. Draft an accurate "Issues Resolved"
    entry from the title, body, and closing comment of the issue. Add a
    changelog bullet only if the issue is real shipped behavior. A purely
    operational action (for example "confirmed working after a config
    redeploy") needs no bullet.

## finish-milestone Step 6: Remaining WIP marker

A remaining marker means that the `/flow:finish-issue` run of that issue did
not strip it. Either the PR never merged (this contradicts the Step 2 check,
so investigate first) or the run skipped the strip step. First check that the
issue is closed and merged (cross-check with the merged-PR list of Step 4).
The prefix is the only signal that tells "planned" from "shipped".

## finish-milestone Step 9.5: Critical or High finding

Do not go to Step 9.7. Show each finding. Fix each one in this session as a
commit on the milestone branch, after the user approves the fix. Then do this
check again on the new diff. If the user wants to fix them outside this
session, stop. End with plain text: commit the fixes on the milestone branch,
then type `/flow:finish-milestone $ARGUMENTS`. It skips the steps whose
results exist for the current tip (see "Running the command again").

## finish-milestone Step 9.7: Critical or Important finding

Do not go on to Step 9.8 or 9.9. Fix each one in this session as a commit on
the milestone branch, after the user approves the fix. Then launch the same
agents again on the new diff. If the user wants to fix them outside this
session, stop. End with plain text: commit the fixes on the milestone branch,
then type `/flow:finish-milestone $ARGUMENTS`. It skips the steps whose
results exist for the current tip (see "Running the command again").

## finish-milestone Step 9.8: Local deep review

Step 9.7 reviews single files by type. This step runs the same
**aggregate, milestone-level** analysis as the CI `milestone-review` job,
but locally, before the PR exists.

Build the inputs (the merged PR list from Step 4 and the diff from Step 5
are already available):

```bash
gh pr list --base milestone/$ARGUMENTS --state merged --limit 100 \
  --json number,title,mergedAt,author \
  --jq '.[] | "#\(.number) \(.title) (by @\(.author.login))"'
git diff main...milestone/$ARGUMENTS
```

Launch a single agent via the Agent tool with
`subagent_type: "flow:senior-architect"` and `model: "fable"` (the tier of
the CI job). Give it:

- The merged PR list (from the command above)
- The full diff `main...milestone/$ARGUMENTS`
- The finalized release notes at `NOTES_PATH` (if the `release_notes` key
  is present)
- The resolved-findings list from Steps 9.5 and 9.7 (or "none"), with the
  instruction not to report those as new findings. This step catches only
  what per-file review cannot (cross-PR interactions, aggregate surface).

Ask it to perform the same five checks as the CI job:

1. **Release notes accuracy** — compare the merged PR list against the release
   notes. Flag missing, duplicated, or mis-categorized entries.
2. **Architecture drift** — is the aggregated shape coherent with the
   project's CLAUDE.md? Do cross-cutting changes need to appear in its docs?
3. **Cross-issue integration** — interactions between merged PRs: shared
   types, shared DB schema, shared JS globals, API contract drift between
   endpoints touched by different PRs.
4. **Security surface of the aggregate** — does the *sum* introduce a new
   vector that no single PR would have shown in isolation?
5. **Deployment readiness** — any new env vars, migrations, feature flags, or
   pre-deploy steps missing from the release notes or from the project's
   deploy procedure (`deploy` key)?

**This step blocks on any finding, not just Critical or High.** Show every
finding to the user, whatever its severity. For each one: **fix it** (apply
the fix, launch this step's agent again on the corrected diff), or **the
user explicitly accepts the risk**. No PR exists yet, so record each
accepted finding as one line in `RELEASES/$ARGUMENTS-accepted-risks.md`, in
exactly this form:

```text
- <finding> — <reason> (<follow-up>)
```

`<follow-up>` is the follow-up issue as `#<N>`, or `no follow-up`.
`/flow:review-milestone` Step 3 copies each line unchanged into the PR
body's "Accepted Risks" section. Do not go to Step 9.9 until every finding
is resolved or explicitly accepted. The CI job (`/flow:review-milestone`
Step 4) is a backstop, not a substitute decision point.

## finish-milestone Step 9.9: Smoke test in a scratch worktree

Find the install and build commands of the project in its CLAUDE.md or in
the procedure that the `deploy` key names. If you find none, ask the user
for the commands as plain text. Do not guess them.

Use a scratch worktree, not your working checkout, so that nothing is left
over on disk. Run from the repo root. `--detach` is necessary: Step 3
checked out `milestone/$ARGUMENTS` here, and git does not check out one
branch in two worktrees. An earlier run can leave a worktree at the path, so
remove it first:

```bash
git worktree prune
if [ -e /tmp/milestone-smoke-$ARGUMENTS ]; then
  git worktree remove --force /tmp/milestone-smoke-$ARGUMENTS
fi
git worktree add --detach /tmp/milestone-smoke-$ARGUMENTS milestone/$ARGUMENTS
```

If `git worktree remove` fails, the path is not a worktree. Stop. Ask with
AskUserQuestion before you delete it. The options are `Delete it` and
`Stop`.

Run the install and build commands in a subshell, so the session stays in
the repo root:

```bash
(
  cd /tmp/milestone-smoke-$ARGUMENTS &&
  <install command> &&
  <build command>
)
```

Check the exit code AND the file listing of the expected build output under
`/tmp/milestone-smoke-$ARGUMENTS`. A run can exit non-zero after it made
some files. A clean exit with missing output is the bug this step exists to
catch.

If anything fails or the output is incomplete, fix it on the milestone
branch (the fix-then-check loop of Step 9.7). Then do this smoke test again
against the fixed commit. A fix commit moves the branch, so make the
worktree again with the commands above. Clean up the worktree when done.
`--force` removes it even when the build left files in it:

```bash
git worktree remove --force /tmp/milestone-smoke-$ARGUMENTS
```
