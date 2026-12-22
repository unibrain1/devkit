# Plan

## 2. Plan

`/flow:plan-milestone <version>` runs one planning session per milestone. It ends with a sealed milestone.

`/flow:plan-milestone` and `/flow:start-milestone` check the version form (`vX.Y.Z` or `vX.Y.Z.N`) and that the version is newer than the last tag, before any change.

`/flow:plan-milestone` plans only the next milestone:

- With no version, it asks for the version with AskUserQuestion. It offers the open milestones above the last tag and the next minor version.
- `flow-unreleased-milestones <version>` lists each open milestone with a lower version and no release tag. While it lists one, the command stops. Release that milestone first, or close it on GitHub.

### Pick the theme

- Read the signals since the last planning: user contacts, analytics anomalies, error logs, new backlog issues.
- Find the theme in the signals. Do not invent it.
- Read the newest retrospective file in the `plans` folder under `releases/` (`<version>-retro.md`). Show its answers before the user picks the theme.
- The first retro answer raises the bar. A candidate of the same kind needs a stronger signal.

A theme is one sentence. It names an audience and an outcome.

- Good: "A customer can export their invoices without emailing support."
- Bad: "Invoice improvements."

A sentence that cannot take this form is a category. Pick again.

A candidate is an open issue with no milestone. An issue in a milestone is not a candidate.

If no open milestone has the version, offer to create it. The title must start with the version.

### Open questions

After the theme draft, `/flow:plan-milestone` Step 2a asks the open lines of the project from `Inbox/Open questions.md` in the Baalda vault.
It asks with AskUserQuestion, 4 lines in each round, and it stops after each round.
The order is: lines that name an issue, a version, or the milestone, then lines about the draft theme or a candidate, then the other lines. In each group, the oldest line is first.
The command reads the vault and never writes it. `/brain:wrap` moves an answered or dropped line.
With no Baalda tools or no hub for the repo, the command skips the step and lists it under "Skipped steps".

### One screen, one question

The command drafts the theme from the signals, runs the gate, and proposes the pick. Then it shows one screen:

1. The retrospective answers.
2. The candidates that survive the gate, and the candidates that are cut.
3. The proposed theme.
4. The proposed pick, and the issues to split.
5. The combine groups.
6. The cut candidates to close, and the ones that stay open.

It asks one question: `Accept` or `Change`. On `Change`, it applies the change, shows the screen again, and asks again. It changes GitHub only after `Accept`.

### Gate each candidate

Each candidate must pass all three questions:

1. Who noticed? Name the signal. If the answer is "nobody, I thought of it", the issue is out.
2. What do they do today instead? If the workaround is acceptable, the issue is not a release item.
3. What breaks if this never ships? If nothing breaks, close the issue and say so in it.

A user-visible `signal:defect` skips questions 1 to 3 and the edge-case test. It counts toward the theme issues.

A `signal:defect` that no user can see passes the gate like any other candidate.

### Edge-case test

Apply this test to each candidate. Apply it again to each branch in its plan.

> How many real users take this path in a year? If we do not handle it, does it fail gracefully or badly?

| Users | Failure | Action |
| --- | --- | --- |
| Many | Badly | Build it. |
| Few | Badly | Build the guard, not the feature. A clear error beats a code path for three people. |
| Few | Gracefully | Do not build it. Record the decision in the plan. |

### Seal the milestone

A milestone contains:

- 3 to 6 theme issues. A user-visible `signal:defect` counts here.
- At most 1 housekeeping issue. It has `signal:forced` and fits no theme.
- Every open `gate-critical` issue. These do not count against the housekeeping slot.
- Nothing else.

`/flow:plan-milestone` then does this:

1. Writes the theme sentence into the milestone description. It does not write an issue list.
2. Writes acceptance criteria into each selected issue. The criteria go in an `## Acceptance criteria` section of `- [ ]` lines. An issue without this section does not get `status:ready`.
3. Changes the title prefix from `bug:` to the type of work that ships (`fix:`, `feat:`, and so on).
4. Assigns the milestone, adds `status:ready`, and removes `triage`.
5. For an issue the edge-case test scoped down, posts a comment that states the reduced scope. The criteria cover the guard only.
6. For issues that must land as one PR, posts `Combine into one PR with #A, #B (planned in <version>).` on each issue of the group. The user accepts the groups on the one screen.
7. Closes a cut candidate that failed all three questions. Any other cut candidate stays in the backlog with one comment that gives the reason.

### Add an issue to a sealed milestone

`/flow:plan-milestone <version> --add <N>` is the one path to add an issue to a sealed milestone. It runs no new gate. It writes the acceptance criteria, gives the title its scoped type, assigns the milestone, adds `status:ready`, and removes `triage`. When the `milestone/<version>` branch exists, it tells the user to add a `WIP:` line for the issue to the release notes. The version check and the unreleased check run first.

### Planning agents

For milestone planning, run `senior-product-manager`, `senior-architect`, and `security-reviewer` in parallel. Each analyzes the work.

### Unsealed milestone

`/flow:start-milestone` runs a lighter gate on a milestone that `/flow:plan-milestone` did not seal. For each issue that stays, it writes the acceptance criteria, gives the title its scoped type, adds `status:ready`, and removes `triage`. `/flow:start-issue` needs these marks.

### Issue order and blockers

`/flow:start-milestone` recommends an issue order. The user approves it. Then the command writes the order into the `release_notes` file. The `WIP:` entries under "Issues Resolved" follow the approved order.

The command also writes these facts on GitHub:

- A combine group: the comment `Combine into one PR with #A, #B`. `/flow:start-issue` reads it.
- An order conflict: the `status:blocked` label, and the comment `Blocked by #X (planned in <version>).` on the issue that must wait.

`/flow:ship-issue` picks the next issue. It picks the first `WIP:` entry whose issue is open and not `status:blocked`. If no entry matches, it picks the lowest-numbered open issue without that label.

To change the order, move the entries in the release notes and commit.

`/flow:ship-issue` reminds the user to remove `status:blocked` when a blocker closes. It never removes the label itself. The issue can have other blockers.

### Milestone limit

Count milestones in progress before a new milestone starts.

- A milestone is in progress when its `milestone/*` branch exists on origin. Open GitHub milestones are plans. They do not count.
- Run `flow-milestone-count --check`.
- Limit: 1 for a private repo, 2 for a public repo. At the limit, `/flow:start-milestone` stops.
- `/flow:ship-milestone` removes the `milestone/*` branch after the merge. A branch that stays keeps the count up.
- An open version milestone with no branch does not count, but `flow-unstarted-milestones` finds it. `/flow:start-milestone` asks before it makes a branch while a lower one has no branch.
