---
description: Execute an approved plan file from /flow:start-issue — implementation, tests, and reviews
model: opus
argument-hint: "[issue-number | plan-file]"
---

# Execute Plan

## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output and stop. The
   output names the fix: a `.claude/project.md` key, or the one-line update
   for an old flow plugin.
2. Read each fact with `flow-project-fact <key>`. This command needs these keys:
   - `plans` — the plan folder. If the key is absent, tell the user to add
     `plans` to `.claude/project.md`. Stop.
   - `test`, `test_quick`, `lint` — the test and lint commands. During this
     command, run `flow-run-key test_quick`. If it exits 10, run
     `flow-run-key test`. Open the log only when the summary is not enough.
   - `issue_checks`, `release_notes`, `ledger` — optional. If a key is
     absent, add "`<name>`: no `<key>` key in .claude/project.md" to the
     skipped list. The name is "issue checks", "release notes" or
     "ledger checks".
   - `standards` — optional. The coding standards files for the reviewers.
3. Run `flow-repo`. Keep the result as `<repo>` in the `gh` commands below.

In this file, `<plans>` is the value of the `plans` key.

Write terse status lines.

## Hard Constraints (non-negotiable)

> **1. THE PLAN FILE MUST BE APPROVED before this command implements anything.**
> If the plan file's status line is not `Approved`, stop and tell the user to
> run `/flow:start-issue` to finish planning and approval first. Step 2 gives
> the one exception: a plan that a previous run marked `Implemented`.
>
> **2. NEVER commit, push, or create PRs.**
> After implementation, stop. The user types `/commit`, then
> `/flow:review-pr` (Step 9). Do not run `git add`, `git commit`, or
> `git push`.

---

This command implements an approved plan file from `/flow:start-issue`. It
checks the plan's checklist against the repo before any work. So it is safe
on a fresh branch, on a partly done plan, and in a second session after an
interruption. It takes ground truth from the files, not from assumptions.

**Find issues at the earliest, least expensive stage.** A bug found here
costs one fix. The same bug found at `/flow:review-pr` costs a fix and a
re-verify round-trip. Step 6 names two risk classes (new database queries,
structured-input validation). For them, run the code before you check the
item off.

## Arguments

- `$ARGUMENTS` — (optional) an issue number or a path to a plan file. If
  omitted, infer it from the branch name, as `/flow:finish-issue` does (for
  example `issue/423-car-data-export` →
  `<plans>/issues/issue-423-car-data-export.md`).

## Step 0b: Initialize TaskList

Create one task for each step: locate and validate the plan file,
re-verify the checklist, execute the remaining items, run the test,
issue-check and ledger steps, update release notes, run the review round and
record the fingerprint, confirm the checklist, hand off. Add a task for the
simplify pass only when the user asked for it. Set each task `in_progress`,
then `completed`.

## Workflow

### Step 1: Locate the Plan File

If `$ARGUMENTS` is a path ending in `.md`, use it and read its
`**Status:**` line yourself (go to Step 2). Otherwise run:

```bash
flow-check-plan-state $ARGUMENTS   # $ARGUMENTS may be empty
```

The script derives the issue number from the branch name when `$ARGUMENTS` is
empty. It finds `<plans>/issues/issue-<NUMBER>-*.md` (or the older
`<plans>/issue-<NUMBER>-*.md`). It reports path, approval state, and progress.

- **Exit 0** — plan found and approved. Proceed to Step 3 (Step 2 is already
  satisfied).
- **Exit 1** — no plan file found. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/execute-plan-branches.md`, "execute-plan Step 1: No plan file", and follow it.
- **Exit 2** — plan file found but not approved. Proceed to Step 2, which
  resumes an `Implemented` plan and stops on any other status.
- **Exit 3** — no issue number (no `$ARGUMENTS`, and the branch name does
  not match `issue/`, `bug/`, or `feature/`). Ask the user, as plain text,
  for the issue number or plan file path.
- **Exit 10** — no `plans` key. Step 0 stops on this case already.

If the `path:` line lists more than one file (comma-separated), ask the user
which to use with AskUserQuestion. Put each file in an option. Use at most 4
options. The user types another one in `Other`.

### Step 2: Validate Approval Status

Do this step on exit 2 from Step 1, and when `$ARGUMENTS` is a plan file
path. Read the plan file's `**Status:**` line:

- **`Approved — ready for /execute-plan`** (a path argument only): go to
  Step 3.
- **Any other status** (`Draft — pending approval`, `Implemented — pending
  commit/PR`, or an unknown value): Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/execute-plan-branches.md`, "execute-plan Step 2: Status is not Approved", and follow it.

### Step 3: Re-Verify Checklist Against Repo State

Do not assume that the `[ ]`/`[x]` marks match reality. Check each one
against the repo.

For each checklist item:

- **N/A items** (the line ends with `— N/A: <reason>`, Step 8): count the
  item as done. Do not do it, and do not tick it. Step 4 does not schedule
  it.
- **File-creation/modification items** ("Add X to file"): check whether
  the described change is actually present in the file (grep for the
  function/method/class name, or read the relevant section).
- **Test items** ("Add a unit test for X"): check whether the test file and
  the specific test method exist.
- **Review items** ("Run the security-reviewer lane", "Run senior-architect
  review"): file inspection cannot check these. Treat the item as done only
  if the checklist shows `[x]` and no later step of this run changed the
  reviewed files. If unsure, run the review again.

Produce a status report with three groups: items that are done (the
checkbox and the repo agree), items marked done but absent from the repo (a
previous edit was reverted or lost: flag them), and items not started.

**If any item is marked `[x]` but the repo contradicts it**, ask the user
with AskUserQuestion before you continue. Do not redo the item and do not
trust the checkbox with no question. Ask about all such items in one
batched question, as the `flow:workflow` skill, `references/review.md`,
"Decision rounds", says:

- Collect every contradicted item before you ask.
- Each line of the list: "`<item>` — marked done, not in `<file>`".
- The recommended action is `Redo it`. The other actions are
  `It is done — update the checkbox` and `Let me look myself first`.
- The options are `Accept all recommended (Recommended)` and
  `Accept, except`.

Act on the answers only after the call. If an answer is
`Let me look myself first`, act on the other answers. Then stop and report
that item to the user. Do not continue to Step 4.

Update the plan file's checkboxes to match verified reality before continuing.

### Step 4: Determine Fan-Out from Plan Annotations

Group the remaining (`[ ]`) items by their annotations. Leave out the N/A
items (Step 3).

- Items marked `(parallel-safe)` with no unresolved `(depends on: ...)` can
  run concurrently — launch one `flow:software-developer` agent per
  independent file or group of related files.
- Items marked `(depends on: <other item>)` wait until that item is verified
  complete (Step 3) or completed earlier in this same run.
- An item with no annotation is **not** parallel-safe. Run it sequentially.

### Step 5: Implement

Launch `flow:software-developer` agents per Step 4's grouping. Give each agent:

- The specific checklist item(s) it owns, verbatim from the plan file
- The plan's Architecture & Design section for context
- Any Database & Security Considerations relevant to its files
- This instruction: "Do not run the `test` or `test_quick` command. You may
  run `lint` with `flow-run-key lint`, or a scan of your own files. Step 6
  runs the test command once."
- This instruction: "If the item needs a change the plan does not list (a
  file outside the plan, a different approach, a dropped requirement), do
  not make it. Stop and report it." Then apply the deviation rule below.
- For an item that writes user-facing text about a rule (which mail an
  owner gets, who sees what, what a flag stops): the rule itself, as a
  table from the code or the plan, and this instruction: "Check each
  sentence against the table. Write only what the table makes true for
  every user who sees the sentence."

**One writer per file.** Two agents that run at the same time must not edit
the same file. Before you launch an agent, list the files it may edit. If
another running agent may edit one, wait for that agent or give both items to
one agent.

**Model override by tier.** Take the tier from the plan's scope (items and
files touched, the same Small/Medium/Large bands as `/flow:start-issue`).
Pass `model: "opus"` only for a Large-tier plan that changes code logic.
For all other plans, omit `model`. The agent default is Sonnet. This
includes a text-only or mechanical plan (docs, command text, comments,
renames) of any tier.

When an agent completes, mark its checklist items `[x]` in the plan file at
once. Do not batch the updates. A later session then trusts the file.

**Ledger items.** When you fix an item from the plan's `## Ledger items`
section, in the same branch:

1. Delete the item's line from the `ledger` file. If its `###` heading has
   no items left, delete the heading too.
2. Tick the item's line in the plan's `## Ledger items` section (`- [x]`).

**Deviation rule.** If the work needs a change that the plan did not
approve (a file outside the plan, a different approach, a dropped
requirement, a new dependency), stop all implementation. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/execute-plan-branches.md`, "execute-plan Step 5: Deviation rule", and follow it.

### Step 6: Test, Security, Documentation

Launch in parallel only the agents that the change needs (per the plan's
Test Plan and Documentation Plan):

- **`flow:senior-test-engineer`**: write and run tests from the plan's Test
  Plan. Use separate instances for each test tool if more than one applies.
- **`flow:technical-documentation-writer`**: update docs per the plan's
  Documentation Plan.

Run quality checks: `flow-run-key test_quick` (if it exits 10, run
`flow-run-key test`) and `flow-run-key lint`. Run each with the Bash tool
`timeout: 600000`. Open the log only when the summary is not enough.

**Execute, do not only read, for two risk classes.** A code-review pass
misses them, because nothing ran the risky path. For the details,
read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/execute-plan-branches.md`, "execute-plan Step 6: Risk classes".

- **New or changed database queries**: run the query against a real local
  database before you mark the item done. Include the exact command and
  output as evidence.
- **Any new public method that accepts structured input** (an array, a DB
  row, JSON-decoded data): tell the `flow:senior-test-engineer` to add a
  test for each structured parameter that passes a malformed or wrong-typed
  value.
- **Every new test**: the `flow:senior-test-engineer` applies "Prove each
  test can fail" in its agent file. Do not mark a test item `[x]` until the
  plan file records the agent's report lines. A `not checked` line keeps its
  item `[ ]`. For a bug-fix plan, also write the agent's red-first result
  as `**Red first:** <failure line>` or `**Red first:** not checked —
  <cause>` under `## Bug Escape Analysis`.

Mark the corresponding checklist items `[x]` as each completes.

### Step 6.4: Resolve the Base Ref

Steps 6.5, 6.6, 6.7 and 7 use one base ref. Resolve it here. First check for
a hotfix plan:

```bash
grep -F '**PR base:** `main`' <plans>/issues/issue-<NUMBER>-<slug>.md
```

- **The line is there** — this is a hotfix plan. The base ref is
  `origin/main`. Do not read the `**Milestone:**` field. A hotfix plan has
  `none (hotfix)` there.
- **The line is not there** — get the milestone branch from the plan's
  `**Milestone:**` field:

  ```bash
  sed -n 's/^\*\*Milestone:\*\* `\([^`]*\)`.*/\1/p' <plans>/issues/issue-<NUMBER>-<slug>.md
  ```

  The base ref is `origin/<milestone-branch>`. If the field is missing, run
  `git branch --list 'milestone/*'`. If exactly one branch exists, use it.
  If zero or more than one exist, stop and ask the user which milestone
  branch this issue belongs to, with AskUserQuestion. Put each
  `milestone/*` branch in an option. Use at most 4 options. The user types
  another one in `Other`.

The steps below write this value as `<base-ref>`.

### Step 6.5: Issue Checks

If the `issue_checks` key is absent, skip this step. The skipped list has
it already (Step 0). Go to Step 6.6.

Run the `issue_checks` command from the repo root, with the Bash tool
`timeout: 600000`. Give it the changed file names on stdin, one name on each
line. The changes are in the working tree, because this command does not
commit.

```bash
{ git diff --name-only HEAD; git ls-files --others --exclude-standard; } \
  | sort -u | <issue_checks command>
```

Replace `<issue_checks command>` with the value of the `issue_checks` key.

- **Exit 0** — clean. Proceed to Step 6.6.
- **Any other exit code** — stop. Show the output to the user. Fix what the
  check reports if the fix is in the plan's files. If the fix needs a file
  outside the plan, apply the deviation rule (Step 5). Run the check again.
  Do not go on while it exits non-zero.

### Step 6.6: Cleanup Ledger Check

If the `ledger` key is absent, skip this step. The skipped list has it
already (Step 0). Go to Step 6.7.

**Hotfix plans skip this step** (the plan has the line
``**PR base:** `main` ``). A hotfix fixes only the emergency, so it takes no
cleanup items. Go to Step 6.7.

`/flow:start-issue` ("Pull ledger items") pulls the ledger items known at
approval time into the plan. This step catches an item added to the ledger
after approval, and a file that the plan did not foresee. The file list is
the tracked changes since the merge base, plus untracked files.

```bash
set -o pipefail
MERGE_BASE=$(git merge-base HEAD <base-ref>)
[ -n "$MERGE_BASE" ] || { echo "no merge base with <base-ref>" >&2; exit 3; }
{ git diff --name-only "$MERGE_BASE" && git ls-files --others --exclude-standard; } \
  | flow-ledger-items-for-files
```

Items that Step 5 fixed are already gone from the `ledger` file.

- **Exit 0, no output** — clean. Proceed to Step 6.7.
- **Exit 0, every line is in the plan's Ledger items section** — the plan
  approved these items and they are not fixed yet. Fix each one now, as in
  Step 5 ("Ledger items"), or mark it N/A in Step 8. Proceed to Step 6.7.
- **Exit 0, a line not in the plan** — offer it. Do not fix it with no
  question, and do not skip it with no record. Ask about all new items in
  one batched question with AskUserQuestion, as the `flow:workflow` skill,
  `references/review.md`, "Decision rounds", says:
  - Collect every new item before you ask.
  - Each line of the list gives the file, the item text, and the
    recommended action.
  - The actions are `Fix now`, `Add to plan and fix now` and
    `Leave for its own PR`. Recommend `Fix now` only when the fix is small
    and stays in the plan's files. Recommend `Add to plan and fix now` when
    the fix is larger.
  - The options are `Accept all recommended (Recommended)` and
    `Accept, except`.

  Act on the answers only after the call, in item order:
  - `Fix now` — fix it. Delete its line from the ledger file as in Step 5.
    Add the item to the plan's `## Ledger items` section as
    ``- [x] <item text> — `<path>` ``, word for word.
  - `Add to plan and fix now` — add the item to the Implementation
    Checklist in the checklist item form, with its file and its
    parallel-safety annotation. Then do the same steps as for `Fix now`.
    Then tick the new checklist line (`- [x]`).
  - `Leave for its own PR` — no action. The item stays in the ledger for a
    later branch.
- **Exit 1, 2, 3, 10 or any other exit code** — Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/execute-plan-branches.md`, "execute-plan Step 6.6: Ledger check exit codes", and follow it.

### Step 6.7: Update Draft Release Notes

If the `release_notes` key is absent, skip this step. The skipped list has
it already (Step 0). Go to Step 6.8.

Do this before Step 7, so the reviewers and the Step 7 fingerprint include
the release notes.

**Hotfix plans skip this step.** A hotfix ships as a patch release from
`main`. Do not touch any milestone release notes. Go to Step 6.8.

Otherwise, use the milestone branch from Step 6.4. The version is the branch
name without `milestone/` (`milestone/v2.17.0` → `v2.17.0`). Update the file
that the `release_notes` key names, with `{version}` replaced by the version.
If the file does not exist yet, ask the user for the release notes template
as plain text. Then create the file from it. Add this issue's changes to the
right section and keep it cumulative. Keep the entry brief: at most one entry
for this issue in the sections for user-visible or admin-visible changes, one
sentence of at most 20 words. A change with no visible effect gets none.

### Step 6.8: Simplify Pass (on request only)

Run this step only when the user asked for the simplify pass for this issue in
this conversation. Otherwise go to Step 7. Do not list this step as skipped.

Invoke the `simplify` skill through the Skill tool. It edits the changed
code for reuse, simplification, and efficiency. Run it before Step 7, so the
reviewers see the simplified code and the Step 7 fingerprint matches at
hand-off.

After the skill returns, run `flow-run-key test_quick` again (if it exits 10,
run `flow-run-key test`), with the Bash tool `timeout: 600000`. If a test fails, fix
the simplification or revert it. If the skill edited a file that the plan
does not list, revert that edit (Step 5, "Deviation rule").

### Step 7: The single review round — in parallel, before the push

**Launch every reviewer of the round at once, against the same code.** Do not
run them in sequence, and do not spread them across the push.

**Size the round.** Run `flow-review-fingerprint --size <base-ref>` (the base
ref from Step 6.4). Read the `review:` and `security:` lines. If the script
exits non-zero, treat the diff as `full`, with `security: yes`, and tell the
user why. The script
holds the size limit and counts the lines. The rule is in the `flow:workflow`
skill, `references/review.md`, "One review round".

**The security rule, at both sizes.** Run `flow:security-reviewer` when one of
these is true:

- `security: yes`.
- The plan's Database & Security Considerations section names a real concern.
- You see a change to forms, database queries, or auth.

`security: no` never stops the reviewer.

**`review: small`** — run at most 3 lanes, only lanes that apply, in this
order. A lane applies by the "When to run" column of `/flow:review-pr`, Step 3:

1. `flow:code-reviewer`. Give it the acceptance criteria of every issue in the
   plan. Tell it to report each criterion that is missing or partly done.
2. `flow:security-reviewer`, by the security rule.
3. Fill the other places with `flow:silent-failure-hunter`,
   `flow:pr-test-analyzer`, and `flow:comment-analyzer`, in this order.

**`review: full`** — run all lanes below that apply:

- **`flow:senior-architect`** — the complete diff: architecture fit, code
  quality, standards adherence, documentation completeness. Pass
  `model: "opus"` for Large-tier plans only.
- **`flow:security-reviewer`** — by the security rule.
- **`flow:code-reviewer`** — conformance with CLAUDE.md, the `standards`
  files, and the project's `.claude/rules/`.
- **`flow:pr-test-analyzer`** — coverage of the plan's acceptance criteria.
- **`flow:silent-failure-hunter`** — if the diff adds or changes any catch
  block, fallback, or error path, **or** adds a new public method with
  structured-input parameters (array, DB row, JSON) or new or changed
  database queries. Skip it when neither condition applies.
- **`flow:type-design-analyzer`** — if the diff introduces a new class,
  value object, or DTO. Skip it for changes inside existing method bodies.
- **`flow:senior-ux-designer`** — if the diff adds a new screen or page
  section, restructures a shared UI partial, or changes button hierarchy,
  placement, or visibility rules. Skip it for copy-only or styling-only
  changes.
- **`flow:comment-analyzer`** — if the diff adds or changes doc blocks,
  inline comments, or docstrings. Run the independent fact-check of
  `/flow:review-pr` ("Step 4.5" there) with it, so the lane matches the
  `/flow:review-pr` `comments` lane.

They run **here**, before the push. Five of them are also `/flow:review-pr`
lanes: `flow:code-reviewer`, `flow:security-reviewer`,
`flow:silent-failure-hunter`, `flow:comment-analyzer` and
`flow:pr-test-analyzer`.

**Do not give reviewers the plan file's rationale as established fact.** The
plan, commit messages, and comments from this session encode this session's
belief that the code is correct. Give each reviewer the diff, the full file
contents, and the acceptance criteria and checklist items as *claims to
check*. Write the prompt so that the reviewer checks a query's correctness,
a security control, or a documented failure mode against the running code,
DB, or framework.

**Triage every finding once, into three buckets:**

| Bucket | Test | Action |
| --- | --- | --- |
| **Blocking** | Verified, reproducible, and in this diff | Fix now, this PR |
| **Advisory** | Real, but not this issue's job | New issue via `/flow:found` |
| **Note** | Wording, style, docs nuance | Fix only if already on that line |

**Record each finding that you do not fix.** Write one line for it under a
`## Review decisions` heading at the end of the plan file. Create the
heading if it is not there. Use the line forms of `/flow:review-pr`
("Record each decision" there):

```text
- `<file:line>` — <issue> — False positive: <reason>
- `<file:line>` — <suggestion> — Skipped: <reason>
- `<file:line>` — <suggestion> — Deferred: ledger | issue #<n>
```

- **Advisory** — `/flow:found` sends it to a new issue or to the cleanup
  ledger. Write `Deferred: issue #<n>` or `Deferred: ledger`. A hotfix plan
  (Step 6.4) takes no ledger edits. For a hotfix plan: a defect (a user
  or an operator sees a wrong result) becomes a new issue through the
  "Defer" steps of `/flow:found`; cleanup is skipped. Write
  `Deferred: issue #<n>` or `Skipped: <reason>`. If the `ledger` key is
  absent, treat a cleanup finding the same way: write `Skipped: <reason>`.
- **Note** that you do not fix — write `Skipped: <reason>`.
- A finding that is not real (the code, a query, or a test result
  contradicts it) — write `False positive: <reason>`.

`/flow:commit-push-pr` copies this section into the PR body.

Fix all Blocking findings in **one** batch of edits. Then check **only the
diff of that batch**, with only the reviewers whose findings it addressed.
That is round two. It catches a regression that the batch caused. One
addition: `flow:security-reviewer` also runs, on the full branch diff, when the
stamp rule below needs it, even when it had no finding. That run is part of
round two.

Round two runs only to check a Blocking fix batch. If round one has no
Blocking finding, there is no round two. A fresh agent, not this session,
triages round two's findings. If a third round is needed, stop. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/execute-plan-branches.md`, "execute-plan Step 7: Round two and the two-round ceiling", and follow it.

Mark the corresponding checklist items `[x]` once the round is clean.

**Record the review fingerprint.** When the round is clean, run
`flow-review-fingerprint --size <base-ref>` again, because a fix can change
the hashes. Add two lines to the plan file, below the Implementation
Checklist. Use the `fingerprint:` hash and the `code-fingerprint:` hash. The
fingerprint excludes the git-ignored plan file, so it still matches at
hand-off:

```text
Review fingerprint: <fingerprint hash> — clean lanes: code-reviewer, security-reviewer
Code fingerprint: <code-fingerprint hash>
```

If the script exits non-zero, do not record a fingerprint. Tell the user why. `/flow:review-pr` then runs all of its
lanes.

Name each lane that qualifies, in this order:

| Lane name | Ran in | `/flow:review-pr` aspect |
| --- | --- | --- |
| `code-reviewer` | Step 7 | `code` |
| `security-reviewer` | Step 7 | `security` |
| `silent-failure-hunter` | Step 7 | `errors` |
| `comment-analyzer` | Step 7, with the `/flow:review-pr` comment fact-check | `comments` |
| `pr-test-analyzer` | Step 7 | `tests` |

Name a lane only when its last review saw the diff at this fingerprint and
reported no Blocking finding. A lane that ran only in round one does not
qualify when round two changed files. Do not name a lane that did not run.
If a fix made a small diff `full`, run the `full` lanes that did not run, as
part of round two, before you record the fingerprint. If the security rule
applies after a fix, and `flow:security-reviewer` did not see the final diff,
run it before you record the fingerprint. Name no other agent. Only
`/flow:review-pr` stamps `spec`. `/flow:review-pr` skips the named lanes when
the branch still has the same fingerprint.

### Step 8: Confirm Plan Completeness

Scan the plan file. Each checklist item must be `[x]` or carry the N/A marker
below. If any other item is `[ ]`, ask the user with AskUserQuestion. Do not
decide yourself, even when the item looks unnecessary. Ask about all such
items in one batched question, as the `flow:workflow` skill,
`references/review.md`, "Decision rounds", says:

- Collect every unchecked item before you ask.
- Each line of the list gives the item and the recommended action.
- The actions are `Mark N/A with a reason`, `Do the work now` and
  `Let me look myself first`. Recommend `Do the work now`. Never recommend
  `Mark N/A with a reason`: one click on `Accept all recommended` must not
  drop planned work. Offer `Mark N/A with a reason` only when you can state
  why the item is unnecessary.
- The options are `Accept all recommended (Recommended)` and
  `Accept, except`.

Act on the answers only after the call. If an answer is
`Let me look myself first`, act on the other answers. Then stop and report
that item to the user. Do not set the status line.

**The N/A marker.** On `Mark N/A with a reason`, leave the item `[ ]` and
add a space, `— N/A: <reason>` at the end of its line. The line then has
this exact form:

```text
- [ ] <item> — N/A: <reason>
```

`/flow:review-pr` and `/flow:commit-push-pr` find N/A items by this form.
Use no other form.

Also check the plan's `## Ledger items` section. Each `- [x]` line must be
fixed in this branch, and its line must be gone from the `ledger` file. If
the line is still in the ledger file, delete it now (Step 5, "Ledger
items"). Mark a ledger item N/A with the same marker, leave it `[ ]`, and
leave its line in the ledger file.

**Red first.** If the plan has a `## Bug Escape Analysis` section and no
`**Red first:**` line, Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/execute-plan-branches.md`, "execute-plan Step 8: Red first", and follow it.

**Stale fingerprint.** If this step changed any tracked file (the work from
`Do the work now`, a test that the red-first check fixed, or a ledger line
deleted), run `flow-review-fingerprint --size <base-ref>` again. If the
script exits non-zero, or if `code-fingerprint:` differs from the plan file's
`Code fingerprint:` line, delete that line and the `Review fingerprint:` line.
The Step 7 lanes did not see that change. After a text-only change, keep both
lines, because the code fingerprint still matches. A change to the plan file
alone does not count, because the plan file is git-ignored.

Set the plan file's status line to `**Status:** Implemented — pending
commit/PR`. This is the last edit before hand-off (Step 2 resumes from it).

### Step 9: Hand Off

**Do NOT commit, push, or create PRs.** State that implementation is
complete and that the plan file at `<plans>/issues/issue-<NUMBER>-<slug>.md`
shows every item verified complete.

Then tell the user, as plain text: "Type `/commit`, then
`/flow:review-pr`." Do not recommend `/clear`, because the next commands
work on the same issue. Do not offer a menu. Do not start `/commit` through
the Skill tool: `/commit` is the plugin skill `commit-commands:commit`,
which declares no `model:` (the `flow:workflow` skill, `SKILL.md`,
"Hand-offs between commands"). The plugin `/commit` names no next step,
so this text must name `/flow:review-pr`.

`/flow:review-pr` reviews only committed history. On an issue branch, it
commits uncommitted changes with the `/commit` skill before it reviews. It runs
no lane again on the same diff. After a text-only edit, it runs
`flow:code-reviewer` and skips the other clean lanes. It stamps the
fingerprint again when its own run is clean. `/flow:review-pr` then hands off
to `/flow:commit-push-pr` as plain text.

**For bug-fix plans** (the plan file has a Bug Escape Analysis section),
remind the user to include the escape analysis in the PR description.

**Delete the plan file** after the user confirms that the PR is merged and
the issue is closed (during or after `/flow:finish-issue`). The `plans`
folder is git-ignored, so the deletion is a plain `rm`. Do not delete it in
this command.

## Available Agents

| Agent | `subagent_type` | Model | Use When |
| --- | --- | --- | --- |
| Software Developer | `flow:software-developer` | agent default (`sonnet`); `opus` for a Large plan that changes code logic | **Primary coding agent** |
| Senior Architect | `flow:senior-architect` | agent default (`sonnet`); `opus` for Large | Post-implementation review |
| Senior Test Engineer | `flow:senior-test-engineer` | `sonnet` | Writing/running tests from the plan |
| Technical Documentation Writer | `flow:technical-documentation-writer` | `haiku` | Docs updates from the plan |
| Step 7 reviewers | the lanes in Step 7 | (per agent default) | Step 7 |

## Critical Rules

- **NEVER implement against an unapproved plan** (Step 2).
- **NEVER commit, push, or create PRs.** Hand off at Step 9.
- **Check the checklist before you trust it.** Step 3 runs every time.
- **Update the plan file as each agent completes**, not in one batch.
- **Never assume. Verify via code or ask.** Check objective facts directly.
  Judgment calls go to AskUserQuestion, in one batched question per list.
  The hand-off (Step 9) is plain text, never a menu.
- **Follow project conventions** from CLAUDE.md, the `standards` files, and
  the project's `.claude/rules/`.
- **Never absorb a deviation** (Step 5, "Deviation rule").

## Report

End with this list:

```markdown
Skipped steps:
- <step>: <reason>, for example "release notes: no key in .claude/project.md"
```

Write "Skipped steps: none" when no step skipped. Then state the next
command (`/commit`, then `/flow:review-pr`) and the hand-off rule from the
`flow:workflow` skill, `SKILL.md`, "Hand-offs between commands".
