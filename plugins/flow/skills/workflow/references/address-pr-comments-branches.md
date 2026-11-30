# address-pr-comments rare branches

`/flow:address-pr-comments` reads one heading of this file when it takes a
rare branch. Do each step of the heading, then go back to the command.

## address-pr-comments Step 1.5: Exit 4

The review did not post after the poll and one recovery attempt, or a review
workflow file at the PR head differs from `main`. Report it.

- If stderr contains `requires a merge to main first`, say so: this branch
  or its base branch changed the file, and a re-run does not help until the
  change merges to `main`.
- If stderr contains `is an old copy`, say so: only `main` changed the file,
  so update the PR branch.

## address-pr-comments PR body records: Delta and risk flag

Find the plan:

```bash
flow-check-plan-state
```

Exit codes `1` (no plan), `2` (plan not approved), `3` (no issue number) and
`10` (no `plans` key) are normal results. For exit `10`, add "plan file: no
`plans` key in .claude/project.md" to the skipped list. Use only the `path:`
line. If there is no `path:` line, or it is `(none)`, there is no plan. Do
not change the PR body. If the line lists more than one file, use the first
one.

List the files that the branch changes:

```bash
BASE=$(gh pr view <pr-number> --repo "$(flow-repo)" --json baseRefName --jq .baseRefName)
git diff --name-only --merge-base "origin/$BASE"
```

Then change the copy of the body:

1. Replace the bullets under `## Delta from plan`. Use the rules in the
   `flow:workflow` skill, `references/build.md`, `Delta from plan`, with this
   file list. If the heading is not there, add it with the list at the end
   of the body.
2. Set the risk flag again over every file in the list. Use the rule in the
   `flow:workflow` skill, `references/build.md`, `Plan rules` (the "Risk
   flag" item): `yes` when the change touches auth, sessions or permissions,
   a database migration, an API endpoint contract, or payments. Otherwise
   `no`. Do not change `yes` to `no` without the user's answer. Ask with
   AskUserQuestion: `Keep yes` or `Change to no`.
3. Replace the `**Risk flag:**` line with `**Risk flag:** yes` or
   `**Risk flag:** no`, at the start of its own line. `/flow:finish-issue`
   matches `^**Risk flag:**`. If the body has no such line, add it as the
   first line of the body.

Then send the new body as the command says.
