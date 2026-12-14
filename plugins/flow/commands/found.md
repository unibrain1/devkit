---
description: Capture a pre-existing issue found during development and classify it for immediate fix, deferral, or the cleanup ledger
model: haiku
argument-hint: "<one-line description>"
---

# Found: Capture Pre-Existing Issue

## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output and stop. The
   output names the fix: a `.claude/project.md` key, or the one-line update
   for an old flow plugin.
2. Read each fact that this command needs with `flow-project-fact <key>`.
   This command needs these keys: `plans` and `ledger`. Both are optional
   here. If a key is absent, add the step that needs it to the skipped list.
3. Run `flow-repo`. Keep the result as `<repo>` in the `gh` commands below.

Keep output brief: terse status lines, no preamble.

Capture an issue found during planning or development. Classify it with
the framework in the `flow:workflow` skill, `references/build.md`,
"Discoveries mid-issue". Act on it without disrupting the current task.

Use `/flow:found` only while an issue is in progress. With no issue in
progress, capture a production break with `/flow:new-issue` (signal
`signal:defect`, labels `bug` and `triage`). Then type
`/flow:start-issue <N> --hotfix`.

## Arguments

- `$ARGUMENTS` — one-line description of the found issue (for example,
  "null check missing in the owner lookup")

## Workflow

### Step 1: Gather context

```bash
git branch --show-current
flow-check-plan-state
```

The issue number in the branch name is `CURRENT_ISSUE`. Exits 1, 2, 3 and
10 are normal states, not errors. Read the exit code:

- **0 or 2** — the `path:` line names the plan file. Read it. The files
  that its Implementation Checklist lists are the files in scope. Exit 2
  means that the plan is not approved yet. A
  `**Status:** Draft — pending approval` line means the plan is a draft in
  `/flow:start-issue`.
- **1** — no plan file yet. The files in scope are the files that the
  planning so far names.
- **3** — the branch name gives no issue number. Ask the user for the
  issue number as plain text, and run `flow-check-plan-state <number>`. If no
  issue is in progress, stop. Tell the user to type `/flow:new-issue`.
- **10** — no `plans` key. Add "plan file: no `plans` key in
  .claude/project.md" to the skipped list. Ask the user as plain text which
  files are in scope. Treat the plan as not a hotfix plan.

The plan is a **hotfix plan** when it has the line ``**PR base:** `main` ``.
A hotfix plan takes no cleanup-ledger edits (see "Ledger").

### Step 2: Classify — Containment

Ask each question in Steps 2, 3 and 3b with AskUserQuestion. The answers
under the question are the options. Put the answer that you think is
correct first, with `(Recommended)` in its label. Its description gives
the reason. Ask:

> "Is the fix for this contained to files the plan already lists, or does
> it require touching other files?"

- **In scope** — the fix touches only files that the plan lists
- **Out of scope** — the fix touches a file that the plan does not list.
  This is true also for a file that you already edited by mistake.

Wait for the answer.

### Step 3: Classify — Necessity (in scope) or Emergency (out of scope)

For an **in-scope** find, ask with AskUserQuestion:

> "Can this issue's acceptance criteria be met without fixing this?"

- **No** — the fix is required for the current issue to be done
- **Yes** — the current issue is complete without it

For an **out-of-scope** find, ask with AskUserQuestion:

> "Is production broken, is data at risk, or is this a security exposure?"

- **Yes** — an emergency
- **No** — not an emergency. Then ask the in-scope question above: "Can this
  issue's acceptance criteria be met without fixing this?" **No** means a
  **deviation**. **Yes** means everything else.

Wait for each answer.

### Step 3b: Classify — Defect or cleanup (defer paths only)

Do this step only when the acceptance criteria can be met without the fix,
and the find is not an emergency. Ask with AskUserQuestion:

> "Can a user or an operator see a wrong result from this — a wrong value,
> lost data, a failed request, a missing email, a misleading message?"

- **Yes** — a **defect**
- **No** — **cleanup**: dead code, duplicated code, naming, comments, type
  annotations, lint noise, stale rows that have no runtime effect, or a
  consistency fix with no change in behavior

Wait for the answer.

For cleanup, ask yourself: what gets better when this is fixed? If you
cannot name one thing, drop it (see "Fix in current PR and Dropped"
below). Report `Dropped: <one-line reason>` and resume.

### Step 4: Apply the decision matrix and act

| Containment | Classification | Action |
| --- | --- | --- |
| In scope | Needed for the acceptance criteria | **Fix in current PR** |
| In scope | Not needed, defect | **Defer** — new issue, however small the fix looks |
| In scope | Not needed, cleanup | **Ledger** — one item on the cleanup ledger, no new issue |
| Out of scope | Production broken / data at risk / security exposure | **Hotfix track** — new issue, then `/flow:start-issue <N> --hotfix`; patch release from `main` outside the milestone |
| Out of scope | Not an emergency, needed for the acceptance criteria | **Deviation** — the `flow:workflow` skill, `references/build.md`, "Deviation" |
| Out of scope | Not an emergency, not needed, defect | **Defer** — new issue with `triage` label, no milestone |
| Out of scope | Not an emergency, not needed, cleanup | **Ledger** — one item on the cleanup ledger, no new issue |

Use only the acceptance criteria to decide, not the time the fix takes.

Never fold in an out-of-scope fix. A change to a file that the plan does
not list is a deviation. An out-of-scope emergency does not join the
current milestone. A cleanup find goes to the ledger, not a new issue.

#### Fix in current PR and Dropped

> "I'll fold this into the current PR. I'll note it in the plan and PR
> description under 'Found in passing'."

Make no new issue. Add one line under the **Found in passing** heading of
the plan file. Add the heading if the plan has none. Use the first form for
Fix in current PR and the second for Dropped:

```markdown
- Fixed in this PR: <one line> — `path/to/file`
- Considered, dropped: <one-line reason>
```

If the PR is already open, also add the line to a `## Found in passing`
section of the PR body. Save the body with `gh pr view <pr-number> --json
body --jq .body`, add the line, and write it back with `gh pr edit
<pr-number> --body-file <file>`.

#### Deviation

The fix is needed for the acceptance criteria, but it touches a file that
the plan does not list. Do not make the fix. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/found-branches.md`, "found Step 4: Deviation", and follow it.

#### Hotfix track

Only for production broken, data at risk, or a security exposure. Do **not**
add the issue to the open milestone. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/found-branches.md`, "found Step 4: Hotfix track", and follow it.

#### Defer

Defer receives only defects (Step 3b). Prefix `CONCISE_TITLE` with `bug:`.
Add the `bug` label. `/flow:start-issue` uses it to choose the `bug/`
branch prefix and to add the Bug Escape Analysis to the plan.

```bash
gh issue create \
  --repo <repo> \
  --title "bug: CONCISE_TITLE" \
  --label "bug,triage,signal:discovered" \
  --body-file - <<'EOF'
Pre-existing issue found while working on #CURRENT_ISSUE.

DESCRIPTION
EOF
```

> "Created issue #NNN with the `triage` label for later review."

#### Ledger

**On a hotfix plan (Step 1), do not edit the ledger.** Drop a cleanup find
on a hotfix: do "Fix in current PR and Dropped" with the Dropped line, then
go to Step 5. On a hotfix, only a defect becomes a new issue.

The cleanup ledger is the file that the `ledger` key names. If the key is
absent, add "ledger: no `ledger` key in .claude/project.md" to the skipped
list. Tell the user that the cleanup find is not recorded, and show the
one-line item. Then go to Step 5. Otherwise read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/found-branches.md`, "found Step 4: Ledger", and follow it.

### Step 5: Resume — or hand off, for the hotfix track

For Fix in current PR, Defer, Ledger and Dropped: state the action in one
sentence. Then return to the current task.

For a Deviation on an approved plan, do not resume. "Deviation" above
tells the user the next command. For a Deviation on a draft plan, resume.

For the **Hotfix track**, do not resume. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/found-branches.md`, "found Step 5: Hotfix hand-off", and follow it.

## Report

End with this list:

```markdown
Skipped steps:
- <step>: <reason>
```

Write "Skipped steps: none" when no step skipped. Then state the next
command from Step 5. The hand-off rule is in the `flow:workflow` skill,
`SKILL.md`, "Hand-offs between commands".
