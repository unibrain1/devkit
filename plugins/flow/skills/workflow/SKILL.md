---
name: workflow
description: "Milestone and issue workflow for /flow: commands. Load when a command cites it, or the user asks about next steps, reviews, the ledger, or backlog hygiene."
---

# Workflow

This skill holds the method for the `/flow:` commands. The command file wins for its own steps.

## Project facts

Read `.claude/project.md` before any step. Read one value with `flow-project-fact <key>`.

- If the file is missing, stop. Tell the user to run `/flow:setup`.
- If an optional key is missing, skip its step. Report the skip at the end.
- Never guess a project fact. Ask.

| Key | Use |
| --- | --- |
| `test`, `lint` | Required. Run before each commit and review. |
| `test_quick` | Optional. Faster tests during an issue. If missing, use `test`. |
| `verify` | Full verification. Run before a milestone review and release. |
| `deploy` | Deploy procedure. If missing, ask. |
| `plans` | Plan folder. Git-ignored. Holds `issues/` and `releases/`. |
| `release_notes` | Release notes path pattern. `{version}` is the milestone version. |
| `release` | `publish` or `draft`. If missing, publish. `draft` makes a draft that the deploy procedure publishes. |
| `ledger` | Cleanup ledger file. |
| `private_paths` | Paths that never enter a commit. |
| `issue_checks`, `milestone_checks`, `release_checks`, `milestone_setup` | Project commands at fixed steps. A non-zero exit stops the command. In `milestone_checks` and `release_checks`, `{version}` is the milestone version. |
| `required_checks` | CI check names, separated by commas. Each must pass before `ship-issue` and `release-milestone` merge. |

## Principles

1. Capture is free. Commitment is expensive.
2. A theme, not a list. Each milestone states one outcome for one audience.
3. Silence is a vote against. An idea that nobody asks about ages out.
4. The plan is the gate, not the diff. Approve the approach before the first line of code.
5. Test the path a user takes, and the failure that is silent. Test nothing else without a named reason.
6. Ship when the theme is true, not when the list is empty.

## Branch model

```text
main ← milestone/vX.Y.Z ← issue/NNN-slug
```

- One PR per issue. The PR targets the milestone branch.
- A hotfix branch starts from `main`. Its PR targets `main`.
- A milestone is in progress when its `milestone/*` branch exists on origin.
- Milestone limit: see `references/plan.md`, "Milestone limit".
- `/flow:release-milestone` removes the milestone branch after the merge.

## Command order

```text
setup (per repo)     /flow:setup, or /flow:new-project for a new repo (before the first milestone)
capture (any time)   /flow:new-issue          /flow:found (finds during an issue)
plan (per milestone) /flow:plan-milestone → /flow:start-milestone
build (per issue)    /flow:start-issue → /flow:execute-plan → /flow:review-pr
                     → /flow:ship-issue
ship (per milestone) /flow:finish-milestone → /flow:review-milestone → /flow:release-milestone
hotfix               see references/interrupts.md and the `hotfix` skill
```

- `/flow:review-pr` commits uncommitted files on an issue branch before it reviews. It uses the `commit-commands:commit` skill.
- `/flow:ship-issue <N>` pushes, opens the draft PR, fixes Blocking findings, asks for the merge approval, merges, and closes the issue. A rerun continues from the state of the PR.
- A PR with no issue starts with `/flow:new-issue`. If the commits exist already, rename their branch to `issue/<N>-<slug>` after the issue exists.
- `/flow:groom-backlog` runs on demand during planning.
- `/flow:deps` runs on demand. It triages the Dependabot PRs and alerts of all repos in one table.
- `/flow:finish-milestone` reviews the milestone diff. Do not run `/flow:review-pr` at the milestone boundary.
- The `/simplify` pass runs only when the user asks for it. `/flow:review-pr simplify` runs it.

## Hand-offs between commands

A command's `model:` frontmatter applies only when the user types the command. A command started with the Skill tool runs on the starting command's model.

- Start the next command with the Skill tool only when both commands declare the same `model:`. Example: `/flow:start-issue` to `/flow:execute-plan`.
- Otherwise, tell the user to type the next command.
- At an issue or milestone boundary, recommend `/clear` first. Earlier work raises the cost of every turn.
- Between commands of one issue, do not recommend `/clear`. Each `/clear` repeats Step 0, the project facts, and the skill loads.

## Questions

- Ask each decision with AskUserQuestion.
- When the question text has more than one item (a summary, facts, or a list of choices), write it as a numbered list. Put a blank line between items. Do not write a wall of text.

## The plan gate

- `/flow:start-issue <N>` writes the plan. The user approves it or sends it back.
- The plan needs three parts: `## Acceptance criteria`, a non-empty `## Not doing`, and `**Risk flag:**` set to `yes` or `no`.
- Work outside the approved plan stops `/flow:execute-plan`. The plan returns to `Draft` for new approval.
- The user reviews the diff only when the risk flag is `yes`.

Details: `references/build.md`.

## Section → file

Each file holds the sections that its headings name.

| File | Holds |
| --- | --- |
| This file | Project facts, Principles, Branch model, Command order, Hand-offs between commands, Questions, The plan gate |
| `references/capture.md` | `1. Capture`: signal labels, what an issue records, the occasional contributor |
| `references/plan.md` | `2. Plan`: theme, candidate gate, edge-case test, seal, planning agents, issue order, milestone limit |
| `references/build.md` | `3. Build`: plan rules, execute, deviation, merge, discoveries, test tiers, definition of done |
| `references/review.md` | Review and CI: review round, two-round ceiling, severity contract, decision rounds |
| `references/ship.md` | Ship: release, finish, review, rerun, retrospective |
| `references/plan-file.md` | Plan file: header lines, template, merge a deviation, resume an existing plan |
| `references/interrupts.md` | Interrupts and the hotfix track: entry points, hotfix rules, after the hotfix merges |
| `references/backlog.md` | Backlog hygiene: age-out, gate-critical issues, the sweep, tracking |
| `references/github.md` | `gh` gotchas, labels, milestones, close reasons, comment markers, settings |
| `references/plans-and-ledger.md` | Plan files, cleanup ledger, release notes |
| `references/ci-main-match.md` | The main-match rule, workflow parity, caller edits and interface |
| `references/next-step.md` | `Where am I? What do I run next?` |
| `references/<command>-branches.md`, `references/milestone-branches.md` | Rare branches of a command (error exits, recovery, rare modes). The command names the file and the heading at the branch point. Read it only then |
