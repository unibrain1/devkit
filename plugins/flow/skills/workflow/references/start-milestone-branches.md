# start-milestone rare branches

`/flow:start-milestone` reads one heading of this file when it takes a rare
branch. Do each step of the heading, then go back to the command.

## start-milestone Step 0b: Last tag not parseable

Stderr is `Could not parse last tag`. The nearest `v*` tag is not in the
form `vX.Y.Z` (for example `v2.0.0-rc1`).

1. Find the newest tag in the form `vX.Y.Z` or `vX.Y.Z.N`. Filter the list,
   because a prerelease tag sorts first:
   `git tag --list 'v*' --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?$' | head -1`.
2. If it prints a tag, pass it as the second argument to
   `flow-check-version-newer "$ARGUMENTS"`. Tell the user which tag you used.
3. If it prints nothing, pass `v0.0.0`.
4. Read the exit code as in Step 0b.
5. If this run also gives `Could not parse last tag`, stop and show the
   stderr.

## start-milestone Step 3: Branch exists

A `milestone/$ARGUMENTS` branch exists, locally, on `origin`, or both. Do
not create a duplicate. Check it out locally. Do not use a `git worktree`
of another clone. Get it from `origin`:

```bash
git fetch origin milestone/$ARGUMENTS
git checkout -b milestone/$ARGUMENTS origin/milestone/$ARGUMENTS
```

If the branch also exists locally, skip the `checkout -b` line. Run
`git checkout milestone/$ARGUMENTS` and pull.

## start-milestone Step 3: At the milestone limit

The repo is at its limit: 1 milestone in progress for a private repo, 2 for
a public repo. Stop. Show the count from stdout and the reason from stderr.
Tell the user: "Run `/flow:release-milestone` for a milestone in progress,
then type `/flow:start-milestone $ARGUMENTS`."

## start-milestone Step 4.4: Read the retrospective

If the `plans` key is absent, add "retrospective: no `plans` key" to the
skipped list. Otherwise run:

```bash
find "$(flow-project-fact plans)/releases" -name '*-retro.md' 2>/dev/null | sort -V | tail -1
```

`/flow:finish-milestone` Step 6.5 writes this file. It holds three answers,
in this order: what we shipped that nobody needed, what we learned about the
theme's audience, and which signal we ignored. Show all three before you ask
for the theme. Step 4.5 uses the first. If no file exists, say "No
retrospective found." and continue.

## start-milestone Step 6.5: Clean check failed

Show the output of both commands. Tell the user: "Commit or push the
changes shown, then type `/flow:start-milestone $ARGUMENTS`. Step 3 finds
the existing branch and Step 6 keeps the existing release notes."

## start-milestone Step 5: Record conflicts and combine groups

Record on GitHub what the order needs:

- For each order conflict, add `status:blocked` and a comment that names
  the blocker. Remove the label when the blocker closes.

  ```bash
  gh issue edit NNN --repo $REPO --add-label "status:blocked"
  gh issue comment NNN --repo $REPO --body "Blocked by #BLOCKER (planned in $ARGUMENTS)."
  ```

- For each new combine group, post one comment on each issue in the group.
  Use exactly this phrase, because `/flow:start-issue` reads it. Skip an
  issue that already has the comment. List the other issues of the group,
  not the issue itself.

  ```bash
  gh issue comment NNN --repo $REPO --body "Combine into one PR with #A, #B (planned in $ARGUMENTS)."
  ```
