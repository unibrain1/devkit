# found rare branches

`/flow:found` reads one heading of this file when it takes a rare branch.
Do each step of the heading, then go back to the command.

## found Step 4: Deviation

If the plan is still a draft in `/flow:start-issue`, add the file to the
draft plan. Then resume (Step 5).

Otherwise, follow the `flow:workflow` skill, `references/build.md`,
"Deviation", items 1 to 3: add a `## Deviation` section to the plan, ask
for re-approval on the issue, and set the plan status to
`Draft — pending approval`. Then stop, and tell the user as plain text: "The
plan needs re-approval. The plan file holds the state, so you may run
`/clear` first. Type `/flow:start-issue CURRENT_ISSUE`. It continues at its
approval step. Then type `/flow:execute-plan CURRENT_ISSUE`."

## found Step 4: Hotfix track

The fix branches from `main` and ships as a patch release outside the
current milestone.

Prefix `CONCISE_TITLE` with `bug:` (or the closest matching type, for
example `security:`). The issue has no acceptance criteria yet, so it gets
no `fix:` prefix. If the project's CLAUDE.md or its `.claude/rules/` name
other title rules, follow them.

The hotfix pauses `CURRENT_ISSUE`. The `Paused for hotfix:` line records
it. `/flow:finish-issue` reads that line after the hotfix merges. Keep the
line at the start of its own line. Use `--body-file` with a quoted
heredoc, so the shell does not change the text:

```bash
gh issue create \
  --repo <repo> \
  --title "bug: CONCISE_TITLE" \
  --label "bug,triage,signal:defect" \
  --body-file - <<'EOF'
Pre-existing issue found while working on #CURRENT_ISSUE.

Paused for hotfix: #CURRENT_ISSUE

DESCRIPTION
EOF
```

Tell the user:

> "Created issue #NNN on the hotfix track — the current milestone is
> unchanged. #CURRENT_ISSUE is paused."

## found Step 4: Ledger

The format is in the `flow:workflow` skill, `references/plans-and-ledger.md`,
"Cleanup ledger". Add the item with the Edit tool. Do not use a script.

1. Read the ledger file.
2. Write the file's repo-relative path: no `:line` suffix and no leading
   `./` or `/`.
3. Find the level-3 heading under `## Items` that matches the path. Each
   backticked token in a heading names a path, and a heading can name more
   than one. A token matches when it is the exact path, or when it ends in
   `/` and the path starts with it. This is the rule that
   `flow-ledger-items-for-files` uses. Text outside the backticks is
   a note.
4. If that heading already has an item with the same text, add nothing.
   Tell the user: "Already in the cleanup ledger under `<heading>`."
5. If a heading matches, add the item as the last `- [ ]` line under it.
6. If no heading matches, add `` ### `path/to/file` `` with the item
   under it. Put the new group in path order among the other groups.
7. Write the item on one line, in this form:

   ```markdown
   - [ ] ONE_LINE_ITEM (found in #CURRENT_ISSUE)
   ```

On an issue branch, the edit goes in that branch's PR. Tell the user:

> "Added to the cleanup ledger under `<heading>`. The edit goes in this
> branch's PR."

On any other branch, tell the user that the edit is not committed, and
name the branch.

## found Step 5: Hotfix hand-off

See the `flow:workflow` skill, `references/interrupts.md`, "Interrupts and
the hotfix track". Report the new issue number. Tell the user that the
current issue (#CURRENT_ISSUE) is paused, and that `/flow:start-issue` stops
while uncommitted changes exist. Tell the user to save the in-progress work
first:

- **Commit it on the issue branch.** Prefer this. `/flow:start-issue` and
  `/flow:execute-plan` resume from a committed branch.
- **Or stash it.** Then, before the paused issue resumes, check out its
  branch and run `git stash pop` on it.

Then give the user the hotfix sequence as plain text. Tell them to run
`/clear` first, because the hotfix is a new issue:

1. `/flow:start-issue NNN --hotfix` — branches from `origin/main` and writes
   the plan. The plan gate applies.
2. `/flow:execute-plan` → `/commit` → `/flow:review-pr` →
   `/flow:commit-push-pr` → `/flow:address-pr-comments`. The PR opens
   against `main`, from the plan's PR base line.
3. `/flow:finish-issue NNN` — merges into `main` and skips the
   milestone-only steps.
4. The patch release: the `flow:hotfix` skill. It tags the merge commit
   with `flow-release-hotfix <PR>`, deploys, and ends with a merge of
   `main` into the open milestone branch.
5. Resume the paused issue. `/flow:finish-issue` (hotfix end) names
   the command: `/flow:address-pr-comments` if the paused issue already has
   an open PR, otherwise `/flow:start-issue CURRENT_ISSUE`. Run `/clear`
   first.
