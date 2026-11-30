# plan-milestone rare branches

`/flow:plan-milestone` reads one heading of this file when it takes a rare
branch. Do each step of the heading, then go back to the command.

## plan-milestone Step 0b: Last tag not parseable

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

## plan-milestone Step 1: Create the milestone

The user selected `Create it`. Ask for the full title as plain text. The
title is free-text input, not a decision. It must start with `$ARGUMENTS`,
for example `$ARGUMENTS: <short theme>`. A title typed in `Other` counts too.

- A title that starts with `$ARGUMENTS` — create the milestone and record the
  number as `MILESTONE_NUM` and the title as `MILESTONE_TITLE`. Then
  continue with Step 1.

  ```bash
  gh api repos/$REPO/milestones -f title="<full title>" \
    --jq '[.number, .title] | @tsv'
  ```

- A title that does not start with `$ARGUMENTS` — ask for the title again.

## plan-milestone Step 1: Read the retrospective

If the `plans` key is absent, add "retrospective: no `plans` key" to the
skipped list. Otherwise run:

```bash
find "$(flow-project-fact plans)/releases" -name '*-retro.md' 2>/dev/null | sort -V | tail -1
```

`/flow:finish-milestone` Step 6.5 writes this file. It holds three answers,
in this order: what we shipped that nobody needed, what we learned about the
theme's audience, and which signal we ignored. If no file exists, say "No
retrospective found." and continue.

## plan-milestone Step 4: Reduced scope comment

Add a comment that states the reduced scope:

```bash
gh issue comment NNN --repo $REPO \
  --body "Scope for $ARGUMENTS: <the guard only, one line>. The full feature is out of scope (few users take this path)."
```

## plan-milestone Step 4: Combine comment

Post one comment on each issue in the group. Use exactly this phrase,
because `/flow:start-issue` reads it. On each issue, list the other issues
of the group, not the issue itself:

```bash
gh issue comment NNN --repo $REPO \
  --body "Combine into one PR with #A, #B (planned in $ARGUMENTS)."
```

## plan-milestone Context check

Say so as plain text and recommend: "Run `/clear`, then type
`/flow:plan-milestone $ARGUMENTS` again." Then stop. Continue only if the
user replies that they want to. Do not use a menu: no option can run
`/clear`. The reason is in the `flow:workflow` skill, `SKILL.md`,
"Hand-offs between commands".
