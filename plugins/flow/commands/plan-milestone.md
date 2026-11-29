---
description: Signal review, theme selection, and gate — seal a milestone's issue list before branching
model: opus
---

# Plan Milestone

Keep output brief — terse status lines, no preamble, no restating of steps.

The planning session from the `flow:workflow` skill, `references/plan.md`,
"2. Plan". One sitting, roughly 30 minutes. Produces a sealed milestone
(theme description + gated issue list, each with acceptance criteria written
and `status:ready` applied) that `/flow:start-milestone` then branches from.

This command does not create a branch, touch release notes, or write any
code — it only decides what's in. Run `/flow:start-milestone` after this to
begin building.

## Arguments

- `$ARGUMENTS` — the milestone version number (e.g., `v2.17.0`). If no
  open milestone has this version, Step 1 offers to create it.

## Candidate filter

A candidate is an open issue, not a pull request, with no milestone. An
issue in a milestone belongs to that release and is never a candidate. Every
issue query in this command uses `--paginate` (`gh api`) or `--limit 500`
(`gh issue list`), because a repository can have more than 100 open issues
and each query filters them on the client side.

## Important

- This command never creates branches, commits code, or touches release
  notes — it only changes issue metadata (milestone, labels, body,
  comments) and the milestone description via the GitHub API.
- `signal:owner` and `signal:analytics` are never inferred here — if an
  issue's label looks wrong against its actual content, flag it to the user
  rather than silently relabeling (the `flow:workflow` skill,
  `references/capture.md`, "The signal records origin, not every later
  measurement" — only a rescue or a confirmed mis-classification changes a
  label).
- If `/flow:start-milestone` is run without this command having sealed
  anything first, its own Step 4.4/4.5 still perform an equivalent
  (lighter-weight) gate — this command is the fuller version, meant to run
  first in the typical flow. `/flow:start-milestone` skips Steps 4.4 and 4.5
  when it finds what Step 4 here leaves: a theme-sentence milestone
  description and `status:ready` on every open issue in the milestone.

## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output. Tell the user to
   fix `.claude/project.md` or run `/flow:setup`. Stop.
2. Read each fact that this command needs with `flow-project-fact <key>`:
   `plans`.
3. Run `flow-repo`. Keep the result as `REPO`. Use `$REPO` in each command
   below.

## Context check

Do this after Step 0 and before Step 0a. If this conversation already holds
work on an earlier milestone or issue, say so as plain text and recommend:
"Run `/clear`, then type `/flow:plan-milestone $ARGUMENTS` again." Then stop.
Continue here only if the user replies that they want to. Do not use a menu:
no option can run `/clear` for the user. The reason is in the `flow:workflow`
skill, `SKILL.md`, "Hand-offs between commands". If the conversation holds
no earlier work, say nothing and continue.

## Step 0a: Initialize TaskList

Create one tracking task per step below (signal review, theme, gate,
seal, output) via TaskCreate.

## Step 0b: Check the version

Do this before Step 1, so that a bad version stops the command before any
GitHub or git change. Check the version form, and check that the version is
newer than the last release tag. Keep the quotes: an extra word in
`$ARGUMENTS` then makes the form check fail, and it does not replace the
last tag.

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
     A hotfix does not get a milestone version. `flow-release-hotfix`
     makes its tag.
  2. `git describe --tags --abbrev=0 failed` — run
     `git fetch origin '+refs/tags/v*:refs/tags/v*'`. If the fetch fails,
     stop and show its stderr. Then run the check again. If it fails again and
     `git tag --list 'v*'` prints nothing, the repo has no release yet.
     Run `flow-check-version-newer "$ARGUMENTS" v0.0.0`. This checks the
     form, and that the version is newer than `v0.0.0`. Read its exit code
     as above. If
     `git tag --list 'v*'` prints a tag, stop and show the stderr.
  3. `Could not parse last tag` — the nearest `v*` tag is not in the form
     `vX.Y.Z` (for example `v2.0.0-rc1`). Find the newest tag in the form
     `vX.Y.Z` or `vX.Y.Z.N`. A prerelease tag such as `v2.0.0-rc1` sorts
     first, so filter the list:
     `git tag --list 'v*' --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?$' | head -1`.
     If it prints a tag, pass that tag as the second argument, and show the
     user which tag you used. If it prints nothing, the repo has no release
     yet: pass `v0.0.0`. Read the exit code as above. If this run also
     gives `Could not parse last tag`, stop and show the stderr.
  4. Any other stderr — stop and show the stderr.
- **Any other exit code** — stop and show the stderr.

## Step 1: Read the signals

Find the milestone number and full title:

```bash
gh api "repos/$REPO/milestones?state=open&per_page=100" --paginate \
  --jq '.[] | select(.title | test("^$ARGUMENTS([: ]|$)")) | [.number, .title] | @tsv'
```

A milestone title can have a suffix after the version, for example
`v2.31.0: Reachable Owners and Findable Cars` or `v2.30.6 - Enable
Verification System`.

- **One line** → record the number as `MILESTONE_NUM` and the full title as
  `MILESTONE_TITLE`. Step 4 uses both.
- **More than one line** → stop. Show the titles. Tell the user: "Rename or
  close the extra milestone on GitHub, then type
  `/flow:plan-milestone $ARGUMENTS`."
- **No line** → ask with AskUserQuestion: "No open milestone has the
  version `$ARGUMENTS`. Create it?" The options are `Create it` and `Stop`.
  On `Create it`, ask for the full title as plain text. The title is
  free-text input, not a decision. It must start with `$ARGUMENTS`, for
  example `$ARGUMENTS: <short theme>`. A title typed in `Other` counts too.
  - A title that starts with `$ARGUMENTS` → create the milestone and record
    the two values from the output. Then continue with this step.

    ```bash
    gh api repos/$REPO/milestones -f title="<full title>" \
      --jq '[.number, .title] | @tsv'
    ```

  - A title that does not start with `$ARGUMENTS` → ask for the title
    again.
  - `Stop` → stop. Tell the user: "Create the milestone on GitHub, then type
    `/flow:plan-milestone $ARGUMENTS`."

Read the newest release retrospective, if one exists. If the `plans` key is
absent, add "retrospective: no `plans` key" to the skipped list. Else run:

```bash
find "$(flow-project-fact plans)/releases" -name '*-retro.md' 2>/dev/null | sort -V | tail -1
```

`/flow:finish-milestone` Step 6.5 writes this file. It holds three answers,
in this order: what we shipped that nobody needed, what we learned about the
theme's audience, and which signal we ignored. Show all three answers to the
user before Step 2. Step 3 uses the first answer. No file → say "No
retrospective found." and continue.

Pull every candidate (see "Candidate filter"), newest first:

```bash
gh api "repos/$REPO/issues?state=open&sort=created&direction=desc&per_page=100" --paginate \
  --jq '.[] | select(.pull_request == null) | select(.milestone == null) | {number, title, labels: [.labels[].name], created_at}'
```

Group by `signal:*` label. Read `signal:owner` and `signal:analytics` issues
in full — these are the strongest evidence. Note any `signal:operator`
issues that lack a second reason to exist (per the `flow:workflow` skill,
`references/capture.md`, "The signal records origin, not every later
measurement"). These carry a higher bar.

## Step 2: Pick the theme

State what this release is *for*, in one sentence naming an audience and an
outcome — not a category:

> ✅ "An owner can manage their own car photos without emailing an admin."
> ❌ "Photo improvements." — no audience, no outcome, no finish line.

Themes are **discovered in the signals**, not invented — look for the
cluster from Step 1 rather than picking a topic first and searching for
issues to fit it.

Ask the user as plain text:

> "State this milestone's theme in one sentence — who it's for, and what
> they can do afterwards that they can't do now."

Record the answer. It becomes the yardstick for Step 3, the milestone
description, and the ship criterion.

## Step 3: Gate every candidate

This is the fuller gate — `/flow:start-milestone` Step 4.5 is its
lighter-weight fallback for a milestone that reaches that command without
having been sealed here first (the `flow:workflow` skill, `references/plan.md`,
"Unsealed milestone"). If this gate's criteria change, check whether
`/flow:start-milestone` Step 4.5 needs the same change — the two describe
one decision, not two.

Pull candidate issues from the backlog that could serve the theme (not just
those already loosely related — scan broadly, the theme is the filter):

```bash
gh api "repos/$REPO/issues?state=open&per_page=100" --paginate \
  --jq '.[] | select(.pull_request == null) | select(.milestone == null) | {number, title, labels: [.labels[].name], body}'
```

First, sort out the `signal:defect` candidates. For each one, decide from
the body whether a user can see the defect: an owner, a visitor, or an
admin or editor in the site UI. A user-visible defect stays in. It does not
have to serve the theme, and it skips the questions and the edge-case test
below. It counts toward the 3–6 theme issues in Step 4. Put it in the
"surviving" table with the signal `signal:defect (user-visible)`, so the
user sees it. A defect that no user can see goes through the gate like any
other candidate.

For each other candidate, apply the three questions (the `flow:workflow`
skill, `references/plan.md`, "Gate each candidate"):

1. **Who noticed?** Name the signal. "Nobody, I thought of it" → out.
2. **What do they do today instead?** Acceptable workaround → not a release
   item.
3. **What breaks if this never ships?** Nothing → close it, don't just
   leave it.

If the retrospective from Step 1 names work that nobody needed, compare each
candidate with it. A candidate of the same kind must show a stronger signal
to survive. Say which candidates this applies to.

Then, for the survivors, apply the edge-case test to the issue itself (and
flag it for the plan-gate step in `/flow:start-issue` to re-apply
per-branch). See the `flow:workflow` skill, `references/plan.md`,
"Edge-case test":

> How many real users take this path in a year? If we don't handle it,
> does it fail gracefully or badly?

- Many users, fails badly → build it.
- Few users, fails badly → only the guard is in scope, not the full
  feature. The issue can still be included, scoped down. Step 4 records the
  reduced scope on the issue.
- Few users, fails gracefully → **out.** Don't add to the milestone.

Produce two lists:

```text
## Candidates surviving the gate
| # | Title | Signal | Why it serves the theme |
|---|-------|--------|--------------------------|

## Candidates cut
| # | Title | Reason (who noticed / workaround / edge-case) |
|---|-------|--------------------------------------------------|
```

Two more kinds of work skip this gate entirely — check for both
separately. Take only candidates (no milestone). An issue of
either kind that is in a milestone stays in that milestone.

- **`signal:forced`** — at most one per milestone (the housekeeping slot in
  Step 4). If more than one is a candidate, the user picks which ships now.
- **`gate-critical`** — include every candidate. These sit outside the
  Step 4 cap and do not consume the housekeeping slot: a gate you cannot
  trust makes every other rule decorative, so its repairs never wait.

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
(uncapped — see Step 3). If more than six theme
candidates survived Step 3, ask the user as plain text which six take
priority — the remainder stay in the backlog, not force-added.

For each selected issue:

1. Write the acceptance criteria. `/flow:new-issue` only captures an issue.
   It writes no acceptance criteria, so this step is the first place they
   are written. Base them on the issue body and Step 3's reasoning. Each
   criterion is one testable line. If the body already has an
   `## Acceptance criteria` section, check it against the theme and the
   Step 3 scope, and correct it.
2. Add the criteria to the issue body as an `## Acceptance criteria`
   section of `- [ ]` lines. Keep the rest of the body. Save the body to a
   file, edit the file, and write it back:

   ```bash
   gh issue view NNN --repo $REPO --json body --jq .body > <body-file>
   gh issue edit NNN --repo $REPO --body-file <body-file>
   ```

   Do not apply `status:ready` to an issue without this section.
3. Give the title its scoped type. A captured issue can have a `bug:`
   prefix, which means "not yet scoped". Now it has acceptance criteria, so
   change the prefix to the type of the work that ships: `fix:`, `feat:`,
   `test:`, `chore:`, `docs:`, `refactor:`, `tech-debt:`, `security:`, or
   `seo:`. If the project's CLAUDE.md or its `standards` files name a
   different issue title convention, use that convention. Keep the rest of
   the title. Then assign the milestone, apply `status:ready`, and remove
   `triage`:

   ```bash
   gh issue edit NNN --repo $REPO --title "<type>: <description>" \
     --milestone "<MILESTONE_TITLE>" --add-label "status:ready" --remove-label "triage"
   ```

   `--milestone` takes the full title from Step 1, not the version alone.

   If the issue does not have the `triage` label, leave out
   `--remove-label "triage"`. If the title already has the correct scoped
   type, leave out `--title`.

4. If Step 3 scoped the issue down to the guard only, write acceptance
   criteria for the guard only. Then add a comment that states the reduced
   scope:

   ```bash
   gh issue comment NNN --repo $REPO \
     --body "Scope for $ARGUMENTS: <the guard only, one line>. The full feature is out of scope (few users take this path)."
   ```

Then find combine groups among the selected issues: issues that touch the
same code and must land as one PR. Show the groups to the user. For each
group, ask with AskUserQuestion: `Combine` or `Keep apart`. For each approved
group, post one comment on each issue in the
group. Use exactly this phrase, because `/flow:start-issue` reads it. On each
issue, list the other issues of the group, not the issue itself:

```bash
gh issue comment NNN --repo $REPO \
  --body "Combine into one PR with #A, #B (planned in $ARGUMENTS)."
```

For cut candidates: close outright if they failed all three questions:

```bash
# No milestone to remove: the cut candidates have no milestone.
gh issue close NNN --repo $REPO --reason "not planned" \
  --comment "Closing as low-value / make-work during milestone planning. Can be reopened if prioritized."
```

Otherwise leave the issue open. Do not change its milestone (none) or its
labels. Add one comment with the one-line reason from the "Candidates
cut" table:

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
- The full milestone title (`MILESTONE_TITLE`), and "created" if Step 1
  created it
- Sealed issue list (number, title, signal) — theme issues, user-visible
  defects, the housekeeping issue, and `gate-critical` issues separately
- Combine groups commented on (Step 4), or "none"
- Cut candidates and why
- Any issues closed outright
- Skipped steps, as this list:

  ```markdown
  Skipped steps:
  - <step>: <reason>, for example "retrospective: no `plans` key in .claude/project.md"
  ```

  Write "Skipped steps: none" when no step skipped.
- Next step, as plain text: "Run `/clear`, then type
  `/flow:start-milestone $ARGUMENTS` to create the branch and begin
  building." The sealed milestone on GitHub holds the result, so the next
  command does not need this planning context. Do not start it through the
  Skill tool. The reason is in the `flow:workflow` skill, `SKILL.md`,
  "Hand-offs between commands".
