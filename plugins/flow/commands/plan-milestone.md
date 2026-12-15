---
description: Signal review, theme selection, and gate — seal a milestone's issue list before branching
model: opus
argument-hint: "<version>"
---

# Plan Milestone

Keep output brief — terse status lines, no preamble, no restating of steps.

This is the planning session from the `flow:workflow` skill,
`references/plan.md`, "2. Plan". It seals a milestone: a theme description
and a gated issue list. Each issue has acceptance criteria and
`status:ready`. This command does not create a branch, touch release notes,
or write code.

## Arguments

- `$ARGUMENTS` — the milestone version (for example `v2.17.0`). If no open
  milestone has this version, Step 1 offers to create it.

## Candidate filter

A candidate is an open issue, not a pull request, with no milestone. Each
issue query in this command uses `--paginate` (`gh api`) or `--limit 500`
(`gh issue list`).

## Important

- This command changes only issue metadata and the milestone description.
- Never infer `signal:owner` or `signal:analytics`. If a label looks wrong,
  tell the user. Do not relabel it (the `flow:workflow` skill,
  `references/capture.md`, "The signal records origin, not every later
  measurement").
- `/flow:start-milestone` skips its Steps 4.4 and 4.5 when it finds what
  Step 4 here leaves: a theme-sentence milestone description and
  `status:ready` on every open issue.

## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output and stop. The
   output names the fix: a `.claude/project.md` key, or the one-line update
   for an old flow plugin.
2. Read each fact that this command needs with `flow-project-fact <key>`:
   `plans`.
3. Run `flow-repo`. Keep the result as `REPO`. Use `$REPO` in each command
   below.

## Context check

Do this after Step 0 and before Step 0a. If this conversation already holds
work on an earlier milestone or issue, read
`${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/plan-milestone-branches.md`,
"plan-milestone Context check", and follow it. Otherwise say nothing and
continue.

## Step 0a: Initialize TaskList

Create one task for each: signal review, theme, gate, seal, output.

## Step 0b: Check the version

Do this before Step 1, so that a bad version stops the command before any
GitHub or git change. Check the version form, and check that the version is
newer than the last release tag. Keep the quotes: an extra word in
`$ARGUMENTS` then fails the form check.

```bash
flow-check-version-newer "$ARGUMENTS"
```

- **Exit 0** — continue.
- **Exit 1** — stop. Tell the user: "`$ARGUMENTS` is not newer than the last
  tag `<last tag>`. Type the command again with a newer version." The
  script's stderr names the last tag.
- **Exit 2** — read stderr:
  1. `Could not parse candidate version` — stop. Tell the user:
     "`$ARGUMENTS` is not a milestone version. Use the form
     `vX.Y.Z`, for example `v2.17.0`. Then type the command again."
     A hotfix does not get a milestone version.
  2. `git describe --tags --abbrev=0 failed` — run
     `git fetch origin '+refs/tags/v*:refs/tags/v*'`. If the fetch fails,
     stop and show its stderr. Then run the check again. If it fails again and
     `git tag --list 'v*'` prints nothing, the repo has no release yet. Run
     `flow-check-version-newer "$ARGUMENTS" v0.0.0` and read its exit code as
     above. If `git tag --list 'v*'` prints a tag, stop and show the stderr.
  3. `Could not parse last tag` (the last tag is not `vX.Y.Z` or `vX.Y.Z.N`) — read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/plan-milestone-branches.md`, "plan-milestone Step 0b: Last tag not parseable", and follow it.
  4. Any other stderr — stop and show the stderr.
- **Any other exit code** — stop and show the stderr.

## Step 1: Read the signals

Find the milestone number and full title:

```bash
gh api "repos/$REPO/milestones?state=open&per_page=100" --paginate \
  --jq '.[] | select(.title | test("^$ARGUMENTS([: ]|$)")) | [.number, .title] | @tsv'
```

A milestone title can have a suffix after the version, for example
`v2.31.0: Reachable Owners and Findable Cars`.

- **One line** → record the number as `MILESTONE_NUM` and the full title as
  `MILESTONE_TITLE`. Step 4 uses both.
- **More than one line** → stop. Show the titles. Tell the user: "Rename or
  close the extra milestone on GitHub, then type
  `/flow:plan-milestone $ARGUMENTS`."
- **No line** → ask with AskUserQuestion: "No open milestone has the
  version `$ARGUMENTS`. Create it?" The options are `Create it` and `Stop`.
  On `Stop`, stop. Tell the user: "Create the milestone on GitHub, then type
  `/flow:plan-milestone $ARGUMENTS`." On `Create it`, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/plan-milestone-branches.md`, "plan-milestone Step 1: Create the milestone", and follow it.

Read the newest release retrospective, if one exists. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/plan-milestone-branches.md`, "plan-milestone Step 1: Read the retrospective", and follow it. Show all three answers to the user before Step 2. Step 3 uses the first.

Pull every candidate (see "Candidate filter"), newest first:

```bash
gh api "repos/$REPO/issues?state=open&sort=created&direction=desc&per_page=100" --paginate \
  --jq '.[] | select(.pull_request == null) | select(.milestone == null) | {number, title, labels: [.labels[].name], created_at}'
```

Group by `signal:*` label. Read `signal:owner` and `signal:analytics` issues
in full. They are the strongest evidence. Note each `signal:operator` issue
that lacks a second reason to exist. It has a higher bar.

## Step 2: Pick the theme

State what this release is *for*, in one sentence that names an audience and
an outcome. A category is not a theme:

> ✅ "An owner can manage their own car photos without emailing an admin."
> ❌ "Photo improvements."

Ask the user as plain text:

> "State this milestone's theme in one sentence — who it's for, and what
> they can do afterwards that they can't do now."

Record the answer. It is the yardstick for Step 3 and the milestone
description.

## Step 3: Gate every candidate

`/flow:start-milestone` Step 4.5 is a lighter fallback of this gate (the
`flow:workflow` skill, `references/plan.md`, "Unsealed milestone"). Change
both together.

Pull the backlog issues that could serve the theme. The theme is the
filter:

```bash
gh api "repos/$REPO/issues?state=open&per_page=100" --paginate \
  --jq '.[] | select(.pull_request == null) | select(.milestone == null) | {number, title, labels: [.labels[].name], body}'
```

First, sort out the `signal:defect` candidates. Decide from the body
whether a user can see the defect: an owner, a visitor, or an admin or
editor in the site UI. A user-visible defect stays in. It skips the theme
test, the questions, and the edge-case test below. It counts toward the 3–6
theme issues in Step 4. Put it in the "surviving" table with the signal
`signal:defect (user-visible)`. Any other defect goes through the gate.

For each other candidate, apply the three questions (the `flow:workflow`
skill, `references/plan.md`, "Gate each candidate"):

1. **Who noticed?** Name the signal. "Nobody, I thought of it" → out.
2. **What do they do today instead?** Acceptable workaround → out.
3. **What breaks if this never ships?** Nothing → close it.

If the retrospective names work that nobody needed, a candidate of the same
kind must show a stronger signal to survive. Say which candidates.

For the survivors, apply the edge-case test (the `flow:workflow` skill,
`references/plan.md`, "Edge-case test"):

> How many real users take this path in a year? If we don't handle it,
> does it fail gracefully or badly?

- Many users, fails badly → build it.
- Few users, fails badly → only the guard is in scope, not the full
  feature. The issue stays, scoped down. Step 4 records the reduced scope.
- Few users, fails gracefully → **out.** Do not add it to the milestone.

Produce two lists:

```text
## Candidates surviving the gate
| # | Title | Signal | Why it serves the theme |
|---|-------|--------|--------------------------|

## Candidates cut
| # | Title | Reason (who noticed / workaround / edge-case) |
|---|-------|--------------------------------------------------|
```

Two more kinds of work skip this gate. Take only candidates.

- **`signal:forced`** — at most one per milestone (the housekeeping slot in
  Step 4). If more than one is a candidate, the user picks which ships now.
- **`gate-critical`** — include every candidate. These sit outside the
  Step 4 cap and do not use the housekeeping slot.

```bash
gh issue list --repo $REPO --label "signal:forced" --state open --limit 500 \
  --json number,title,milestone \
  --jq '.[] | select(.milestone == null) | {number, title}'
gh issue list --repo $REPO --label "gate-critical" --state open --limit 500 \
  --json number,title,milestone \
  --jq '.[] | select(.milestone == null) | {number, title}'
```

## Step 4: Seal the milestone

Cap: **3–6 theme issues (user-visible `signal:defect` issues count here),
plus at most one housekeeping issue, plus every `gate-critical` candidate**
(uncapped, see Step 3). If more than six theme candidates survived Step 3,
ask the user as plain text which six take priority. The rest stay in the
backlog.

Recommend a split for an issue that touches more than about 15 files, or
that adds a new role plus live steps.

For each selected issue:

1. Write the acceptance criteria. Base them on the issue body and Step 3.
   Each criterion is one testable line. If the body already has an
   `## Acceptance criteria` section, check it against the theme and the
   Step 3 scope, and correct it.
2. Add the criteria to the issue body as an `## Acceptance criteria`
   section of `- [ ]` lines. Keep the rest of the body. Save the body to a
   file, edit the file, and write it back:

   ```bash
   gh issue view NNN --repo $REPO --json body --jq .body > <body-file>
   gh issue edit NNN --repo $REPO --body-file <body-file>
   ```

   Do not apply `status:ready` without this section.
3. Give the title its scoped type. Change a `bug:` prefix ("not yet
   scoped") to the type of the work that ships:
   `fix:`, `feat:`, `test:`, `chore:`, `docs:`, `refactor:`, `tech-debt:`,
   `security:`, or `seo:`. If the project's CLAUDE.md or its `standards`
   files name another title convention, use it. Then assign the milestone,
   apply `status:ready`, and remove `triage`:

   ```bash
   gh issue edit NNN --repo $REPO --title "<type>: <description>" \
     --milestone "<MILESTONE_TITLE>" --add-label "status:ready" --remove-label "triage"
   ```

   `--milestone` takes the full title from Step 1. If the issue has no
   `triage` label, leave out `--remove-label "triage"`. If the title has the
   correct scoped type, leave out `--title`.

4. If Step 3 scoped the issue down to the guard only, write acceptance
   criteria for the guard only. Then read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/plan-milestone-branches.md`, "plan-milestone Step 4: Reduced scope comment", and follow it.

Then find combine groups among the selected issues: issues that must land as
one PR. Show the groups to the user. For each group, ask with
AskUserQuestion: `Combine` or `Keep apart`. For each approved group, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/plan-milestone-branches.md`, "plan-milestone Step 4: Combine comment", and follow it.

For cut candidates that failed all three questions, close them outright:

```bash
# No milestone to remove: the cut candidates have no milestone.
gh issue close NNN --repo $REPO --reason "not planned" \
  --comment "Closing as low-value / make-work during milestone planning. Can be reopened if prioritized."
```

Leave the other cut candidates open. Do not change their milestone or
labels. Add one comment with the reason from the "Candidates cut" table:

```bash
gh issue comment NNN --repo $REPO \
  --body "Not in $ARGUMENTS: <reason from the Step 3 table>."
```

Set the milestone description to the theme sentence (not an issue list):

```bash
gh api repos/$REPO/milestones/<MILESTONE_NUM> -X PATCH \
  -f description="<theme sentence>"
```

## Step 5: Output summary

- The theme sentence
- The full milestone title, and "created" if Step 1 created it
- Sealed issue list (number, title, signal), in these groups: theme
  issues, user-visible defects, the housekeeping issue, and `gate-critical`
  issues
- Combine groups commented on (Step 4), or "none"
- Cut candidates and why
- Any issues closed outright
- Skipped steps as a list ("Skipped steps:", then `- <step>: <reason>`), or
  "Skipped steps: none"
- Next step, as plain text: "Run `/clear`, then type
  `/flow:start-milestone $ARGUMENTS` to create the branch and begin
  building." The sealed milestone on GitHub holds the result. Do not start
  it through the Skill tool (the `flow:workflow` skill, `SKILL.md`,
  "Hand-offs between commands").
