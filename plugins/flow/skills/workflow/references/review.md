# Review

## Review and CI

Review runs once, on a finished artifact, before the push. The review fingerprint stops a pass from running twice on the same code.

## One review round

- `/flow:execute-plan` runs the `/simplify` pass first.
- It then runs every applicable reviewer in parallel, against the same commit, before the push.
- Reviewers include: code review, test analysis, silent-failure, comment, type-design, UX, architecture, and security.
- Collect every finding into one list. Triage it once. Fix it in one commit. Then push.
- Give reviewers the plan's claims as claims to check. Do not give them as facts.

When the round is clean, `flow-review-fingerprint` records a fingerprint of the branch in the plan file. The fingerprint names the lanes that reported no Blocking finding: `code-reviewer`, `silent-failure-hunter`, `comment-analyzer`, and `pr-test-analyzer`.

`/flow:review-pr` runs the same agents on the full branch diff.

- It refuses uncommitted changes. Run `/commit` first.
- It skips each lane that the fingerprint names, when the branch has the same fingerprint.
- The `spec` lane, the `simplify` aspect, and the verification suite always run.
- When the review is clean and no fix changed a file, it writes a new fingerprint.

## Two-round ceiling

- After a fix commit, check only the fix. Use its own diff and only the reviewers whose findings it addressed. That is round two.
- A fresh agent, not the author's session, triages round two.
- A third round means the plan was wrong. Stop patching.
- Return to the plan gate and re-scope. `/flow:execute-plan` asks the user to choose one:
  - Re-scope the plan.
  - Split the rest into a follow-up issue.
  - Keep fixing, with a stated reason.

## Severity contract

Every reviewer, local or CI, sorts each finding into one bucket.

| Bucket | Test | Action |
| --- | --- | --- |
| Blocking | Verified, reproducible, and in this diff | Fix now, in this PR. |
| Advisory | Real, but not this PR's job | New issue (defect, `signal:discovered`) or cleanup ledger (no behavior change). |
| Note | Wording, style, docs nuance | Fix only if the change already touches that line. |

Record each declined finding under `## Review decisions` in the plan. Use one of these forms:

```text
- `<file:line>` — <issue> — False positive: <reason>
- `<file:line>` — <suggestion> — Skipped: <reason>
- `<file:line>` — <suggestion> — Deferred: ledger | issue #<n>
```

- `/flow:review-pr` asks all Recommendation decisions in one batched question (see "Decision rounds"). It writes a line for each deferred or skipped item. It also writes a line for each Blocking item the user rules a false positive.
- When a PR exists, `/flow:review-pr` also writes the line to the PR body.
- `/flow:commit-push-pr` writes a count line and each `Deferred:` line into a new PR body. The plan file keeps the full section.
- `/flow:address-pr-comments` writes the same lines to the PR body for each Blocking false positive, and for each Advisory item the user defers or skips.

## Decision rounds

These steps ask all the items of a list in one batched question:

- `/flow:review-pr` Step 6: the Blocking false positives and the Recommendation items.
- `/flow:address-pr-comments` Step 5 (Blocking false positives), Step 5.5 (local review items) and Step 7 (Advisory items).
- `/flow:execute-plan` Step 3 (contradicted items), Step 6.6 (new cleanup-ledger items) and Step 8 (unchecked items).
- `/flow:groom-backlog` Step 4: the sections of the table.
- `/flow:deps` Step 4: the needs-decision PRs.
- `/flow:start-issue` Step 5.5: the classifications of the finds.
- `/flow:finish-milestone` Step 2 (open issues) and Step 3.6 (leftover plan files).
- `milestone-branches.md`, "release-milestone Step 2: Scope check exit 1": the release-note mismatches.

These steps ask real choices, one decision in each question:

- `/flow:finish-milestone` Step 6.5: the retrospective questions.
- `/flow:new-project` Steps 2, 3, 4, and 5: the setup questions, the family, the family questions, and the commands.

Each of these steps cites this section. A step that you change to this rule cites this section and goes in one of the two lists.

### The batched question

1. Collect every item of the list before you ask.
2. Give each item a recommended action. Recommend the cheapest fix that solves the problem. Do not overengineer a fix for a problem that is rare or has an easy workaround. When one action removes, deletes, or drops work, and another action keeps it, recommend the action that keeps it, unless the step states a safe condition for the dropping action (for example, a closed issue with a merged PR). One click on `Accept all recommended` must never lose work.
3. Ask one batched question with AskUserQuestion for the list: "Accept all recommended, except …?"
4. Write the question text as a numbered list. Put one item on each line, with a blank line between items. Each line gives the number, a short label for the item, and the recommended action. Do not write a wall of text. After the list, write one line that names the other actions of the step.
5. The options are `Accept all recommended (Recommended)` and `Accept, except`. With `Accept, except`, the user types the exceptions in the note or in `Other`, for example "all except #1: Skip entirely". If the answer has no exception text, ask for the exceptions as plain text.
6. A step with two lists asks one batched question for each list, in the same AskUserQuestion call. Ask at most 4 questions in one call (the tool limit).
7. Act on the answers only after the call. Act in item order.

### Real choices

An item is a real choice when no option is better, or when the answer needs free text. An exception that the user types in `Accept, except` (for example the change text of `Adjust` in `/flow:groom-backlog`) is part of the batched question, not a real choice. A real choice gets its own question. If a list has a real choice, ask it in the same call as the batched question.

1. Collect every decision before you ask.
2. Ask with AskUserQuestion. Put one decision in each question, and at most 4 questions in one call (the tool limit).
3. If there are more than 4 decisions, send the next call directly after the answers come back. Do no other work between the calls.
4. When one option is better, put it first, with `(Recommended)` in its label. Its description gives the reason. Recommend the cheapest fix first, as in the batched question.
5. Act on the answers only after the last call. Act in item order.

Do not ask a follow-up question for a decision. Give each question all the options it needs. Do not show an option that does not apply to the item. A note that the user adds to an answer is part of the answer.

## The local gate is the CI gate

A change that passes locally and fails in CI means the two gates differ. Treat that as a defect in the gates. Close the gap. Do not retry CI.

- `flow-run-key lint` and `flow-run-key test` run locally before a review.
- Run the project's full `verify` command before a milestone review or release.

## CI review is a backstop

- The CI review on an issue PR is a second opinion.
- The CI review on a milestone PR to `main` is the deep review. It blocks.
- A CI Blocking finding follows the same test as any other finding.

## The test suite is production code

- A spec that fails for a non-product reason is a defect in the suite. It is not a flake.
- Fix it in the same PR when it blocks the PR. File it as `signal:defect` when it does not.
- Assert the expected count of collected tests. A suite that collects nothing must fail.
- Suite fixes bypass the theme test. See `backlog.md`, "Gate-critical issues bypass the theme test".
