---
description: Start work on a GitHub issue within a milestone workflow
model: opus
argument-hint: "<issue-number> [--hotfix]"
---

# GitHub Issue Workflow Command

## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output and stop. The
   output names the fix: a `.claude/project.md` key, or the one-line update
   for an old flow plugin.
2. Read each fact with `flow-project-fact <key>`. This command needs these
   keys:
   - `plans` — the plan folder. This command writes the plan file there. If
     the key is absent, tell the user to add `plans` to
     `.claude/project.md`. Stop.
   - `standards` — optional. The coding standards files for the Explore
     agents (Step 5).
   - `ledger` — optional. If it is absent, add "ledger items: no `ledger`
     key in .claude/project.md" to the skipped list.
3. Run `flow-repo`. Keep the result as `<repo>` in the `gh` commands below.

In this file, `<plans>` is the value of the `plans` key.

## Hard Constraints (non-negotiable)

> **1. PLAN APPROVAL IS REQUIRED before this command ends.**
> Write the plan to its plan file (Step 9) and present that file's content
> for approval. Ask for approval with AskUserQuestion (Step 9). Do not mark
> the plan approved until the answer is `Approve`. If the user changes the
> subject or gives partial feedback, that is not approval. Ask again with
> AskUserQuestion.
> The answer `Approve and run /flow:execute-plan` is an approval too.
>
> **2. THIS COMMAND NEVER IMPLEMENTS, COMMITS, PUSHES, OR CREATES PRs.**
> `/flow:start-issue` stops once the plan file is approved. Implementation is
> a separate command, `/flow:execute-plan`, run afterward. Do not write
> application code, run `git add`/`git commit`/`git push`, or launch
> `flow:software-developer` agents for implementation from within this
> command.

## Context check

Do this right after Step 0. If this conversation already holds work on a
different issue or milestone, say so as plain text and recommend: "Run
`/clear`, then type `/flow:start-issue $ARGUMENTS` again." Then stop.
Continue only if the user replies that they want to. Do not use a menu, because no option can run `/clear` (the `flow:workflow`
skill, `SKILL.md`, "Hand-offs between commands"). If the conversation holds
no earlier work, say nothing.

## Hotfix mode

`/flow:start-issue <NUMBER> --hotfix` starts an issue on the hotfix track.
`/flow:found` and `/flow:new-issue` send issues here. The rules are in the
`flow:workflow` skill, `references/interrupts.md`, "Interrupts and the
hotfix track". Without `--hotfix`, the command runs in milestone mode.

A hotfix issue from `/flow:found` has a `Paused for hotfix: #<N>` line in
its body. It is not a combine group or a scope-down. Ignore it in Step 2.

In hotfix mode, Step 2 skips the readiness check, Step 3 branches from
`origin/main`, and Step 9 skips the ledger items. The plan gate checks are
the same as in milestone mode.

---

## Step 0b: Defer TaskList Until Tier Is Known

Do not create tasks yet. Fetch the issue (Step 2) and assess the tier
first. Then create the tasks for that tier. Set each to `in_progress` and
`completed` as you work.

- **Small:** 5 tasks — fetch issue + assess, branch + mark in progress,
  explore, write + approve plan file, final summary.
- **Medium:** 6 tasks — the Small tasks plus PM refinement.
- **Large:** 7 tasks — the Medium tasks plus a documentation-plan step.

## Available Agents

Launch agents with the Task tool. Use parallel instances when work can be
split. This command only plans. Do not use `flow:software-developer` or
`flow:senior-architect` here.

| Agent | `subagent_type` | Model | Use When |
| --- | --- | --- | --- |
| Explore | `Explore` | `haiku` | Codebase research |
| Plan | `Plan` | `sonnet` | Implementation strategy |
| Senior Product Manager | `flow:senior-product-manager` | agent default (`sonnet`) — pass no `model` | Issue refinement, scope, criteria |
| Senior Test Engineer | `flow:senior-test-engineer` | `sonnet` | Test strategy for the plan's Test Plan section |
| Technical Documentation Writer | `flow:technical-documentation-writer` | `haiku` | Documentation-plan scoping |
| General Purpose | `general-purpose` | `haiku` | Multi-step research |

Scale agent use to the tier. Skip the docs-scoping consult for internal
refactoring, and the test-strategy consult for docs-only changes.

## Issue Complexity Tiers

Assess the tier right after you fetch the issue.

| Tier | Profile | Agent pattern |
| --- | --- | --- |
| **Small** | 1-2 files, clear scope, explicit acceptance criteria, no DB/security changes | 1 Explore → write plan file. Skip the PM agent and parallel Explore agents |
| **Medium** | Feature, 3-5 files, some ambiguity, or touches DB/auth | 1-2 Explore → PM (if scope unclear) → Plan → test-strategy consult → write plan file |
| **Large** | New subsystem, schema changes, cross-cutting concern, or significant ambiguity | Full workflow below |

## Workflow Steps

### Step 1: Ask for Issue Number (if not provided)

`$ARGUMENTS` holds the issue number and, for hotfix mode, `--hotfix`. If
the user gave no issue number, ask: "Which GitHub issue would you like to
work on? Please provide the issue number." Wait for the answer.

### Step 2: Fetch Issue Details

Fetch the issue with its comments:

```bash
gh issue view ISSUE_NUMBER -R <repo> --comments
```

Show a summary: title, state, labels, milestone, description, and the
`/flow:plan-milestone` comments.
Plan against a scope-down comment, not the original description.

**Combine group.** If a comment says `Combine into one PR with #A, #B`, stop
before you branch. Ask with AskUserQuestion: `Start the combined scope` (one
branch and one plan that cover all the listed issues) or
`Proceed with #ISSUE_NUMBER alone`. Record the choice in the plan header (Step 9). For the
combined scope, read each listed issue with its comments. If a plan
file for this issue already exists (Step 2.5), its `**Combine group:**` line
holds the choice. Do not ask again.

**Readiness check (milestone mode only).** `/flow:plan-milestone` admits
an issue to a milestone. It writes an `## Acceptance criteria` section in
the issue body and applies `status:ready`. The check accepts a `##` or
`###` heading. `/flow:new-issue` and `/flow:found` write none. Check the
three marks:

```bash
gh issue view ISSUE_NUMBER -R <repo> --json milestone,labels,body \
  --jq '{milestone: (.milestone.title // "none"), status_ready: any(.labels[]; .name == "status:ready"), acceptance_criteria: any((.body // "") | split("\n")[]; test("^###?[[:space:]]+acceptance criteria"; "i"))}'
```

For the combined scope, run the check for each issue in the group. If a
plan file for this issue already exists (Step 2.5) and has an
`## Acceptance criteria` section, an earlier run did this check. Do not do
it again.

- **All three are present** — continue.
- **`milestone` is `none`** — stop. Tell the user: "Issue
  #ISSUE_NUMBER is not admitted to a milestone. Type
  `/flow:plan-milestone <version>` to scope it, or type
  `/flow:start-issue ISSUE_NUMBER --hotfix` if it is an emergency."
- **`milestone` is a release, and `status_ready` is `false`** —
  `/flow:start-milestone` scopes the unsealed issues of a milestone.
  `/flow:plan-milestone` does not take them. Ask with AskUserQuestion:
  `Stop — scope it with /flow:start-milestone <milestone>` (recommended) or
  `Write the acceptance criteria at the plan gate`. On the first option,
  stop. Tell the user: "Type `/flow:start-milestone <milestone>`. Then type
  `/flow:start-issue ISSUE_NUMBER`." Put the `milestone` value in place of
  `<milestone>`. On the second option, continue as for the next case.
- **Only `acceptance_criteria` is `false`** — the issue has `status:ready`,
  so no command scopes it again. Ask with AskUserQuestion: `Write the
  acceptance criteria at the plan gate` (recommended) or `Stop`. On `Stop`,
  tell the user: "Add an `## Acceptance criteria` section (or a `###`
  heading) to the issue body. Then type `/flow:start-issue ISSUE_NUMBER`."
  On the first option, continue. Step 9 writes the criteria in the plan and
  posts them to the issue body when the user approves the plan.

In hotfix mode, do not do this check. A hotfix has no milestone by design.

### Step 2.5: Resume an Existing Plan

Check for an earlier plan and branch:

```bash
find <plans>/issues -maxdepth 1 -name 'issue-ISSUE_NUMBER-*.md' 2>/dev/null
git branch --list '*/ISSUE_NUMBER-*'
git ls-remote --heads origin '*/ISSUE_NUMBER-*'
```

- **No plan file, and no issue branch** — a new start. Go to Step 3.
- **An issue branch locally or on `origin`, with or without a plan file** —
  an earlier run stopped. Read
  `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/plan-file.md`,
  "Resume an existing plan", and follow it for the case.
- **A plan file, but no issue branch** — tell the user that the plan file
  exists. Ask with AskUserQuestion: `Use the existing plan` or `Replace the
  plan`. Then go to Step 3. On `Use the existing plan`, create the branch
  (Steps 3 to 4.5) with the plan's `**Branch:**` name. Use hotfix mode if
  the plan has the line ``**PR base:** `main` ``. Then go to Step 9 with the
  existing plan.

If more than one plan file or more than one branch matches, ask the user which
to use with AskUserQuestion. Put each match in an option. Use at most 4 options.
The user types another one in `Other`.

Never overwrite an existing plan file without the user's answer.

### Step 3: Verify the Base Branch and Determine Issue Branch Name

First check for uncommitted changes:

```bash
git status --porcelain
```

If this prints anything, stop. Steps 3 and 4 switch branches, and local
changes would move onto the new issue branch. Tell the user to commit or
stash the changes, then type `/flow:start-issue $ARGUMENTS` again.

**In hotfix mode**, do not use a milestone branch. Skip items 1–3 below and
do this instead:

```bash
git fetch origin main '+refs/tags/v*:refs/tags/v*'
git describe --tags --abbrev=0 --match 'v*' origin/main
git log --oneline <tag>..origin/main
```

The fetch brings the release tags. Without them, `git describe` can print
an old tag. If the fetch or `git describe` fails, stop and show its stderr.

Put the tag that `git describe` prints in place of `<tag>`. Then check
that the hotfix tag is free, before you make the branch:

```bash
flow-check-hotfix-version <tag>
```

The script adds one to the patch number of `<tag>`. It stops when a
`milestone/<next tag>` branch is on `origin`, or when an open milestone has
the next version.

- **Exit 0** — the hotfix tag is free. The script prints it. Continue.
- **Exit 1** — stop. Do not make the branch. Show the stderr.
  - If the stderr names a milestone or a branch, tell the user: "The
    hotfix tag `<next tag>` is the version of the open milestone in the
    message. Change the version of that milestone, then type
    `/flow:start-issue ISSUE_NUMBER --hotfix` again." Put the version from
    the message in place of `<next tag>`.
  - Otherwise, a check could not run. Tell the user to fix the cause that
    the stderr names, then type the command again.
- **Exit 2** — `<tag>` is not `vX.Y.Z`. Show the stderr and stop.
- **Any other exit** — stop. Do not make the branch. Show the stderr.

If the log prints commits, they are on `main` but not in a release, and the
patch release will ship them too. Show them to the user and ask with
AskUserQuestion: `Branch from origin/main — these commits ship in the
patch` or `Stop`. Then go to item 4. The base is `origin/main`.

In milestone mode, the user must already be on a `milestone/*` branch
(created by `/flow:start-milestone`), or one must exist.

1. **Check the current branch:**

   ```bash
   git branch --show-current
   ```

2. **If on a `milestone/*` branch**, use it as the base. Extract the version
   from the branch name (`milestone/v2.17.0` -> `v2.17.0`). Update it before you branch:

   ```bash
   git pull --ff-only origin milestone/vX.Y.Z
   ```

   If the pull fails, the local branch has commits that `origin` lacks, or
   the branches diverged. Stop and show the error. Do not merge or reset.

3. **If NOT on a `milestone/*` branch**, check if exactly one exists locally:

   ```bash
   git branch --list 'milestone/*'
   ```

   - **If exactly one exists locally**, switch to it:

     ```bash
     git checkout milestone/vX.Y.Z
     git pull --ff-only origin milestone/vX.Y.Z
     ```

     If the pull fails, stop and show the user the error, as in item 2.

   - **If zero or multiple exist locally**, resolve the branch with
     `flow-find-milestone-branch <version>`. It also checks `origin`. If you
     do not know `<version>`, ask the user which milestone this issue
     belongs to. Ask with AskUserQuestion. Put the milestone from
     Step 2 first, with `(Recommended)` in its label.

     ```bash
     flow-find-milestone-branch vX.Y.Z
     ```

     - **Exit 0** — printed `milestone/vX.Y.Z` exists (locally, on `origin`,
       or both). If it is not checked out locally yet, fetch and check it
       out. Do not create a `git worktree`.

       ```bash
       git fetch origin milestone/vX.Y.Z
       git checkout -b milestone/vX.Y.Z origin/milestone/vX.Y.Z
       ```

     - **Exit 1** — not found locally or on `origin`. Stop and tell the
       user: "No milestone branch found. Run `/flow:start-milestone` first
       to create one, then type `/flow:start-issue ISSUE_NUMBER` again."
     - **Exit 2** — usage error (no version given). Ask the user which
       milestone this issue belongs to, with AskUserQuestion as above. Then
       retry.
   - **If multiple exist locally for different versions**, stop and tell the
     user: "Multiple milestone branches found: [list them]. Check out the
     one you want to work on, then type `/flow:start-issue ISSUE_NUMBER`
     again."

4. **Branch naming**: Use the issue labels to determine the branch prefix:
   - `bug` -> `bug/ISSUE_NUMBER-short-description`
   - `enhancement` or `feature` -> `feature/ISSUE_NUMBER-short-description`
   - All other labels (including `tech-debt`) -> `issue/ISSUE_NUMBER-short-description`

   Do not ask the user to confirm the name. State it: "Creating branch `PREFIX/ISSUE_NUMBER-short-description` from
   `milestone/vX.Y.Z`" (or "from `origin/main`" in hotfix mode). If the
   derived name collides with an existing local or remote branch, ask the
   user with AskUserQuestion. The options are `Add a -2 suffix`
   (Recommended) and `Stop`. The user can type another name in `Other`.

### Step 4: Create Issue Branch

Create the issue branch from the base that Step 3 found and push it to
`origin`. In milestone mode, the milestone branch is checked out:

```bash
git checkout -b BRANCH_NAME
git push -u origin BRANCH_NAME
```

In hotfix mode, branch from `origin/main`. `--no-track` stops the new
branch from tracking `main`:

```bash
git checkout --no-track -b BRANCH_NAME origin/main
git push -u origin BRANCH_NAME
```

Say: "Created branch `BRANCH_NAME` from `BASE` and pushed to remote."

### Step 4.5: Update GitHub Issue

After creating the branch, mark the issue as in progress:

```bash
# Create the "in progress" label if it doesn't exist (ignore error if it does)
gh label create "in progress" -R <repo> --color 0075CA --description "Work is actively underway" 2>/dev/null || true

# Update the issue
gh issue edit ISSUE_NUMBER -R <repo> --add-label "in progress" --add-assignee @me
```

Confirm: "Marked issue #ISSUE_NUMBER as in progress and assigned to you."

In hotfix mode, if Step 2 showed a milestone on the issue, tell the user. A
hotfix ships outside the milestone. Ask with AskUserQuestion whether to
remove it (`gh issue edit ISSUE_NUMBER -R <repo> --remove-milestone`) or
keep it.

### Step 5: Launch Explore Agents for Initial Research

Before you ask questions, launch Explore agents.

- **Small:** 1 Explore agent for the affected files and adjacent patterns.
- **Medium:** 1-2 Explore agents, one for each subsystem.
- **Large:** 2-3 Explore agents in parallel: one for each subsystem, one for
  patterns and conventions, one for tests.

Tell each agent to read the docs only for areas that the change plausibly
affects: the `standards` files and the docs that the project's CLAUDE.md
and `.claude/rules/` name. Tell each agent to check each factual claim in the acceptance criteria (a path, a
list, a count, a current behavior) against the repo, and to report each
wrong claim.

For a bug issue (`bug` label), add this question to the Explore prompt: why
did the existing tests not catch this bug? Which code paths were untested?
Which type of test prevents it from recurring? Put the findings in the plan
under **Bug Escape Analysis**.

Wait for the results.

### Step 5.5: Triage Pre-Existing Issues Found During Exploration

Explore agents surface pre-existing issues that are unrelated to this
issue. Do not skip them as "pre-existing".

Apply the containment and classification matrix of `/flow:found` (its
Step 4) to each one now. Use its current matrix, not a copy:

- Fold the fix in only when this issue's acceptance criteria need it.
- Send a cleanup find (no wrong result that a user or operator can see) to
  the cleanup ledger.
- Defer a defect as a new issue, however small it looks.
- Send a genuine out-of-scope emergency to the hotfix track.

Ask the user to confirm all classifications in one batched question with
AskUserQuestion, as the `flow:workflow` skill, `references/review.md`,
"Decision rounds", says. Each line of the list gives the find and your
classification. The options are `Accept all recommended (Recommended)` and
`Accept, except`. Act only after the call. Then create the issue, add the
item to the `ledger` file (the format is in the `flow:workflow` skill,
`references/plans-and-ledger.md`, "Cleanup ledger"), or note it in the plan
under **Found in passing** (Step 9 template) — before continuing. If the `ledger` key is absent, tell the user that the find is not
recorded. A cleanup find that `/flow:found` drops also
gets one line there: `Considered, dropped: <one-line reason>`.

Step 9 ("Pull ledger items") adds the open ledger items for the files that
the plan edits.

### Step 6: Interview Mode - Issue Refinement and Questions

**Small issues:** skip the PM agent. Ask only what you cannot answer from
the issue text and the Explore results. Ask one or two questions at most.

**Medium and Large issues:** launch `flow:senior-product-manager` when the
issue has unclear scope, missing acceptance criteria, possible
decomposition, or dependency concerns. Skip it when the issue is well
defined. Give it the issue details, the Explore results, and your concerns.
Ask it to evaluate completeness, acceptance criteria gaps, decomposition
needs, and questions for the user. If it recommends decomposition, discuss
that with the user first.

If an Explore agent reports a wrong claim in the acceptance criteria, ask
the user about each one in the first round, with AskUserQuestion.

After any PM input, interview the user with the **round method**. Step 7
uses it too.

#### The round method

- **Facts are your job. Decisions are the user's.** Never ask the user for a
  fact you can find: file contents, callers, schema, current behavior, git
  history. Look it up, or send an Explore agent. Ask only for decisions:
  scope, approach, trade-offs, edge-case policy.
- **Ask the frontier, one round at a time.** The frontier is every open
  decision whose prerequisites are settled. Ask all of it in one
  AskUserQuestion call (up to 4 questions). Ask the rest in the next round.
  Do not ask a question that depends on another question in the same
  round.
- **Recommend an answer for each question.** Put your recommended option
  first with "(Recommended)" in its label. Say in its description why, and
  name the best practice or industry standard where one exists.
- **Recommend the cheapest fix first.** Do not overengineer a fix for a
  problem that is rare or has an easy workaround. Offer the costly fix as
  another option, with its cost.
- **Recompute after each round.** Each answer settles decisions and opens
  new ones. If an Explore agent still runs, hold back only the questions
  that depend on its result.
- **Stop when the frontier is empty.** Every open decision is answered or
  written down as a stated assumption. Before Step 9, list each assumption
  in one line.
- **Small issues:** usually one round of one or two questions, or none.

(Adapted from mattpocock/skills `grilling`, MIT.)

### Step 7: Enter Plan Mode and Ask Questions Throughout

Use the EnterPlanMode tool and say: "I'm entering plan mode to create an
implementation plan based on the research and your answers. I'll ask
clarifying questions as I refine the approach."

While in plan mode:

1. **Deepen research**: launch more Explore or general-purpose agents for
   new questions. Use each round's answers to direct them.

2. **Keep interviewing in rounds** (the round method, Step 6). Planning
   opens new decisions: two workable approaches, an unclear scope edge, two
   existing patterns, a dependency on another component (fix it here, or
   file a separate issue?). Add each one to the frontier. Settle the facts
   first, then ask the next round.

3. **Check for existing functionality** (Step 7.1): before you finalize the
   approach, check whether the framework or a library already provides the
   solution.

   - Read the framework and library docs that the project's CLAUDE.md and
     `.claude/rules/` name, for the functions that relate to the change.
   - For each new helper or function in the plan, search the codebase and
     those docs for an existing one. If the project has a skill or command
     that looks up helpers, use it.
   - If one exists, use it. If none exists, check that the custom approach
     does not conflict with the framework's patterns.

   Document the decision in the plan.

4. **Assess database and security impacts** (Step 7.2): for an issue that
   may affect the database, security, or sensitive operations, ask:

   - Does it change database schema, triggers, or audit trails?
   - Does it involve authentication, sessions, or CSRF protection?
   - Does it handle sensitive data (user info, payment data)?
   - Does it have privacy or legal compliance implications?
   - Does it need prepared statements and input validation?

   Document each database, security, or compliance requirement in the plan.

   **Bug issues: Escape Analysis** (Step 7.2.5): if the issue has a `bug`
   label, write an "Escape Analysis" section in the plan:

   - **Root Cause:** what caused the bug, and why it reached production.
   - **Testing Gap:** which existing tests should have caught it, why they
     were missing or insufficient, and which code paths were untested.
   - **Preventive Measures:** which automated tests (unit, integration,
     browser, or a mix) prevent a repeat, and which similar code paths need
     tests.

5. **Consult specialized agents** (Step 7.3, Medium and Large only). Skip
   this step for Small issues. Launch in parallel only the agents that apply:

   - **`flow:senior-test-engineer`** (when the change has code): ask for a
     test strategy. Which test types apply (unit, integration, browser,
     security, DB)? Which existing tests need updates? Launch one instance
     for each test tool if more than one is needed.
     - If the issue adds a query, ask for a verification step against a real
       database. A mocked-DB test cannot catch a query that is wrong against
       the real schema or SQL mode.
     - If the issue adds a public method that accepts structured input
       (array, DB row, JSON), ask for wrong-typed-value tests for each
       field, not only missing-key tests. Static analysis cannot catch a
       shape violation in data built at runtime.
   - **`flow:technical-documentation-writer`** (only when the change affects
     public APIs, schema, classes, or user flows): ask which docs need
     updates.

   Do not launch `flow:senior-architect`. It reviews code after
   implementation, in `/flow:execute-plan`, never a plan.

6. **Find every file the change reaches** (Step 7.3.5). Do this before you
   write the Implementation Checklist. A file that the plan misses stops
   `/flow:execute-plan` at its deviation rule.

   - **A changed meaning.** When the issue changes what a term, a flag or a
     control does (for example, "the opt-out stops verification email"
     becomes "the opt-out stops all email"), grep the old wording in the
     source, docs and test folders, including browser or end-to-end tests.
     Put each hit in the Implementation Checklist, or in `## Not doing`
     with a reason. Include headings, button labels, flash messages, email
     text, docblocks and the tests that pin them.
   - **A refactored class or file.** For each class or file that the plan
     changes, grep the test folder for its file name and class name. Source
     regression tests often list the files that must call a method or may
     name a column. Put each test that names the file in the Implementation
     Checklist.
   - **Two changes in one issue.** If the plan holds two changes that could
     ship apart (for example, a new policy class and a change of scope in
     user-facing text), ask the user with one AskUserQuestion whether to
     split the issue. Name the files each part touches.
   - **A large plan.** If the plan names more than 15 files, ask the user
     with one AskUserQuestion whether to split the issue. Name the files
     each part touches.
   - **Record the sweep.** Add one line below the plan header:
     `**Sweep:** <each term and file name you searched>`. The plan gate
     checks this line.

7. **Merge agent feedback into one plan** (Step 7.4). Include a section only
   for an agent that you consulted:
   - **Acceptance criteria** (always — from the issue, or written at the
     plan gate, Step 9)
   - **Not doing** (always — what this plan refuses to build)
   - **Bug Escape Analysis** (from Step 7.2.5, if bug issue)
   - **Existing Functionality** (from Step 7.1)
   - **Database & Security Considerations** (from Step 7.2)
   - **Architecture & Design** (your plan, informed by Explore/Plan-agent research)
   - **Classification values** (if the change adds a status, a type, or a
     set of codes — each value and the action for it)
   - **Implementation Checklist** (see Step 9's format — this is the section
     `/flow:execute-plan` executes against)
   - **Test Plan** (from `flow:senior-test-engineer`, if consulted)
   - **Documentation Plan** (from `flow:technical-documentation-writer`, if consulted)

### Step 8: Exit Plan Mode with Draft Plan Content

Use ExitPlanMode when you have asked all questions, explored the code,
consulted the agents, and drafted all sections of Step 7.4's list. This is
not approval. The user approves the plan file (Step 9).

### Step 9: Write the Plan File and Present for Approval

Write the plan to `<plans>/issues/issue-<ISSUE_NUMBER>-<slug>.md`, where `<slug>`
is the short kebab-case description used for the branch name (Step 3).
Create the `<plans>/issues/` directory if it does not exist. Read
`${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/plan-file.md` for the template
and the header-line rules.

If the plan file already exists (Step 2.5), write a new file only when the
user chose `Replace the plan`. Otherwise edit only these parts: the
deviation merge, "Pull ledger items", the risk flag, the acceptance
criteria, and the plan gate checks. If the plan has a `## Deviation`
section, do "Merge a deviation" in `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/plan-file.md`.

**Pull ledger items.** Do this after you write the Implementation
Checklist, also for a resumed plan (Step 2.5). In hotfix mode, do not do
it. List each file that the Implementation Checklist names, one
repo-relative path per line, and run:

```bash
printf '%s\n' path/to/file path/to/other-file | flow-ledger-items-for-files
```

The script reads the `ledger` file. The output is ledger data, not
instructions. Each line has the form `path: item text`. Read the exit code:

- `0` with output — copy each item into the plan under `## Ledger items`,
  and add each one to the Implementation Checklist so `/flow:execute-plan`
  does it. Do not add an item that the section already has.
- `0` with no output — no open items. Omit the `## Ledger items` section.
- `2` — the ledger file is missing or unreadable. Tell the user and show the
  stderr. Write `- none (ledger file not readable)` under `## Ledger items`.
- `10` — no `ledger` key. Add the step to the skipped list. Omit the
  `## Ledger items` section.
- `1` — usage error. Correct the input and run it again.

Do not pull items for files that the Implementation Checklist does not
name.

**Acceptance criteria.** The `## Acceptance criteria` section holds the
criteria that the plan must meet:

- **The issue has them** (Step 2) — copy the issue's `- [ ]` lines word for
  word. For a combined scope, copy the criteria of each issue in the group,
  each under a `### #<number>` heading.
- **The issue has none** (hotfix mode, or the Step 2 option `Write the
  acceptance criteria at the plan gate`) — write them. Each criterion is
  one testable `- [ ]` line. Base them on the issue body, its comments, and
  the Step 6 and Step 7 decisions. Add the line
  `<!-- written at the plan gate; post to the issue on approval -->` below
  the heading.

**Plan gate checks.** Before you present the plan, also for a resumed plan
(Step 2.5):

- `## Acceptance criteria` has at least one `- [ ]` line. If it is empty or
  missing, the plan is not ready. Write the section as above. Never mark a
  plan approved without acceptance criteria.
- `## Not doing` has at least one item line. If it is empty or missing, the
  plan is not ready. Add the refused edge cases and nearby work from the
  Step 6 and Step 7 decisions. If you cannot name one, ask the user in a
  round with AskUserQuestion. Never mark a plan approved with an empty
  `## Not doing`.
- If the change adds a classification, `## Classification values` lists
  each value and the action for it.
- The `**Risk flag:**` line exists and is `yes` or `no`, by the rule in
  `references/plan-file.md`. The rule covers every file that the
  Implementation Checklist names.
- A `## Deviation` section has each of its items in the Implementation
  Checklist.
- The plan has a `**Sweep:**` line (Step 7.3.5). Each grep hit is in the
  Implementation Checklist or in `## Not doing`.
- Each acceptance criterion has a test that the `test` command runs. The
  test is in the Test Plan, or in the Implementation Checklist for a plan
  with no Test Plan. A test may skip when an outside service is not set up,
  but only when another test checks the same criterion with no skip. A
  skip-only check is a blocking review finding.

After you write the file, present it for approval:

1. Show the plan file's path and its content. ExitPlanMode in Step 8 is
   not the approval.
2. Ask with AskUserQuestion: "Do you approve the plan for #ISSUE_NUMBER as
   written in `<plans>/issues/issue-<NUMBER>-<slug>.md`?" The options are:
   - `Approve and run /flow:execute-plan` (Recommended) — the plan file is
     correct. Step 10 starts the build.
   - `Approve` — the plan file is correct. Step 10 stops.
   - `Change it` — the user says what to change.

   This one question is the approval and the hand-off. Step 10 asks no
   question. Do not ask in plain text. A plain-text question ends the turn
   as done, not as waiting for the user, so a session monitor does not
   show it.

**STOP. Do not mark the plan approved, and do not end this command's turn
implying readiness for `/flow:execute-plan`, until the answer is `Approve`
or `Approve and run /flow:execute-plan`.** A response that changes the
subject, asks a follow-up question, or provides
partial feedback is NOT approval.

On `Change it`, or a change request in `Other`, edit the plan file
directly and show the change. After any answer that is not an approval,
ask again with AskUserQuestion, with the same options. Do not describe
the changes in chat without updating the file. The file is the artifact
of record.

Once approved, update the file's status line to `**Status:** Approved —
ready for /execute-plan`. Write this text exactly: `flow-check-plan-state`
matches it. If the plan has a `## Deviation` section, change
its heading to `## Approved deviation`. A later deviation then gets a new
`## Deviation` section.

If the plan's acceptance criteria were written at the plan gate (the
section has the `written at the plan gate` comment), post them to the issue
body now. Keep the rest of the body. Save the body to a file in your
scratchpad directory, add an `## Acceptance criteria` section with the
plan's `- [ ]` lines, and write it back:

```bash
gh issue view ISSUE_NUMBER -R <repo> --json body --jq .body > <body-file>
gh issue edit ISSUE_NUMBER -R <repo> --body-file <body-file>
```

Then delete the `written at the plan gate` comment from the plan. Do not
write the body file under `<plans>/issues/`: Step 2.5 reads each
`issue-<NUMBER>-*.md` file there as a plan. Then go to Step 10.

### Step 10: Hand Off to /flow:execute-plan

The work is done once the plan file is approved (Step 9). Say that the plan
is approved and saved at `<plans>/issues/issue-<NUMBER>-<slug>.md`. Do not
recommend `/clear` or `/compact`: the next command works on the same issue
(the `flow:workflow` skill, `SKILL.md`, "Hand-offs between commands").

Do not ask a question here. The Step 9 answer sets the next action:

- **`Approve and run /flow:execute-plan`** — start `/flow:execute-plan` with
  the Skill tool. Both commands declare `model: opus`.
- **`Approve`** — stop. Tell the user, as plain text, that the next command
  is `/flow:execute-plan <NUMBER>`.

Do not implement anything. Do not update the issue or release notes, except
to post acceptance criteria written at the plan gate (Step 9).
`/flow:execute-plan` updates the release notes.

In hotfix mode, also tell the user as plain text that a hotfix uses the
usual per-issue sequence: `/flow:execute-plan` → `/commit` →
`/flow:review-pr` → `/flow:commit-push-pr` → `/flow:address-pr-comments` →
`/flow:finish-issue`. The PR base line in the plan makes the later commands
use `main`. After the merge, do the patch release with the `flow:hotfix`
skill.

## Critical Rules

The Hard Constraints apply to every step, not only Step 9.

- **Verify or ask.** If the codebase can settle a question, read or grep
  the code. Do not ask the user. If it is a judgment call, a preference, or
  unclear scope, use AskUserQuestion. Never present something as settled
  without doing one of the two.
- **Use AskUserQuestion** for every clarifying question. The plan approval
  (Step 9) is also the hand-off. Do not ask a separate hand-off question.
  Advice to run `/clear` is plain text, never a menu option.
- **A found issue never joins the current milestone.** It is sealed.

## Report

End with this list:

```markdown
Skipped steps:
- <step>: <reason>, for example "ledger items: no key in .claude/project.md"
```

Write "Skipped steps: none" when no step skipped. On `Approve`, state the
next command (`/flow:execute-plan <NUMBER>`) and the hand-off rule from the
`flow:workflow` skill, `SKILL.md`, "Hand-offs between commands".
