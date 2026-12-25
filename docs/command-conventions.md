# Command conventions

Rules for the command files in `plugins/flow/commands/`. Each command must
work in every repo that uses `flow`. A project fact comes from
`.claude/project.md`, never from the command text.

## Frontmatter

- Keep `description`, `model`, `argument-hint`, and `allowed-tools` from the
  source. In `allowed-tools`, use the `flow-*` script names.
- Do not change `model:`. The hand-off rule depends on it.
- Write `model:` as an alias (`opus`, `sonnet`, `haiku`, or `fable`), not a
  full model ID.

## First step: project facts

Each command starts with this step, before any other step:

```markdown
## Step 0: Project facts

1. Run `flow-project-check`. If it fails, show its output and stop. The
   output names the fix: a `.claude/project.md` key, or the one-line update
   for an old flow plugin.
2. Read each fact that this command needs with `flow-project-fact <key>`.
```

`flow-project-check` also holds the one plugin version gate (exit 3).
`/flow:setup` and `/flow:new-project` are the exceptions: each creates the
file and fixes the plugins itself, so each runs
`flow-project-check --no-plugin-gate`.

## Version check: Step 0b

A command that takes a version and changes GitHub or git checks the
version before it changes anything. `/flow:plan-milestone` and
`/flow:start-milestone` do this in Step 0b with
`flow-check-version-newer`. A bad form or a version that is not newer stops
the command. `tests/commands/test-version-check-at-start.sh` checks that
Step 0b comes before each write command.

## Unreleased check: Step 0c

`/flow:plan-milestone` also runs Step 0c. It runs after Step 0b and before
any write command. The script `flow-unreleased-milestones` stops the
command while an open milestone with a lower version has no release tag.
`tests/commands/test-plan-milestone-next.sh` checks the order.

## Project facts

- Read a fact with `flow-project-fact <key>`. The keys are in
  [project-md.md](project-md.md).
- Never write a project command, path, or name in a command. Examples of what
  is not allowed: `composer`, `npm test`, `docker compose`, `docs/plans`,
  `CLEANUP_LEDGER.md`, `elan-registry/registry`, `usersc/`, `UserSpice`.
- Get the repo with `flow-repo` and the visibility with
  `flow-repo --visibility`.
- During an issue, run `flow-run-key test_quick`. If it exits 10, run
  `flow-run-key test`. Before a PR opens, run `flow-run-key test`. Open the
  log only when the summary is not enough.
- `flow-run-key <key>` runs the `test`, `test_quick`, or `lint` command and
  prints a short summary. See [project-md.md](project-md.md).
- `flow-run-key` refuses with exit 2 when the key differs from the default
  branch. This is not a test result. Show the user both values, and ask before
  you run the command with the Bash tool. See
  [the refusal and its limits](project-md.md#refusal-of-a-changed-command).

## Scripts

- Call a flow script by name, for example `flow-check-plan-state`. The
  plugin's `bin/` is on the command path. Never write `scripts/<name>.sh`.
- A Registry script that is not in `flow/bin/` becomes a key:

  | Registry script | Use instead |
  | --- | --- |
  | `check-baseline-hygiene.sh` | `issue_checks` |
  | `check-known-broken-tests.sh`, `check-deploy-sheet-fresh.sh` | `milestone_checks`, `release_checks` |
  | `run-verification-suite.sh` | `verify` |
  | `refresh-local-db.sh`, `list-fix-scripts.sh` | `milestone_setup` |
  | `render-deploy-sheet.sh`, `build.js`, `server-hooks/` | the `deploy` key, in words only |
  | `sprint-status.sh` | nothing (dropped) |

- Run a check key as a shell command. A non-zero exit stops the command.
- Exit 10 from a flow script means "step skipped, optional key absent". Add
  the step to the skipped list and go on.

## Agents and skills

- Name a flow agent with its plugin prefix: `flow:code-reviewer`,
  `flow:senior-architect`, and so on. Built-in agents keep their names, for
  example `general-purpose` and `Explore`.
- The method is in the `flow:workflow` skill. Cite it as
  "the `flow:workflow` skill, `<file>`, `<heading>`". Do not cite
  `ISSUE_WORKFLOW.md` or a CLAUDE.md section of a project.
- A rare branch of a command can move to
  `skills/workflow/references/<command>-branches.md`. A rare branch is one
  that most runs skip: an error exit, a recovery path, or a rare mode. The
  command keeps the condition, each decision gate on the normal path, and
  each phrase that a test checks. At the branch point, the command says:
  "Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/<file>`,
  "`<heading>`", and follow it." The full path lets a session in a project
  folder find the file. `tests/commands/test-models-and-drops.sh` checks
  that each such pointer names a file and a `##` heading that exist.
- Coding standards come from the `standards` key and the project's
  `.claude/rules/`. Do not cite `CODING_STANDARDS.md`.
- The hotfix procedure is the `flow:hotfix` skill.
- Other commands: write `/flow:<name>`. `/commit` stays `/commit`.
- A list of decisions for the user: the `flow:workflow` skill,
  `references/review.md`, "Decision rounds", has two lists. A list of
  items with a recommended action asks one batched question: "Accept all
  recommended, except …?". A real choice (no option is better, or the
  answer needs free text) gets its own question. A new step with a list of
  decisions uses one of the two rules. It cites the section, goes in its
  list, and gets a `bad_batched` or `bad_step` line in
  `tests/commands/test-decision-rounds.sh`.

## Last step: report

Each command ends with a report that has this list:

```markdown
Skipped steps:
- <step>: <reason>, for example "release_checks: no key in .claude/project.md"
```

Write "Skipped steps: none" when no step skipped. Then state the next
command and the hand-off rule from the `flow:workflow` skill, "Hand-offs
between commands".

## Questions

A decision gate asks with AskUserQuestion. A decision gate is a question
with a fixed set of answers: approve or stop, pick one item from a list,
or a classification.

- When one option is better, put it first, with `(Recommended)` in its
  label.
- When the question text has more than one item (a summary, facts, or a
  list of choices), write it as a numbered list. Put a blank line between
  items. Do not write a wall of text. The `flow:workflow` skill, `SKILL.md`,
  "Questions", gives the same rule at run time.
- For a pick-one-from-a-list gate, put each match in an option.
  AskUserQuestion holds at most 4 options. The user types another one in
  `Other`.
- Do not ask a decision in plain text. A plain-text question ends the
  turn as done, not as waiting for the user. A session monitor shows only
  a turn that waits for the user.

Plain text is correct only for three cases:

1. Free-text input that has no options, for example the issue number, a
   title, or the deploy procedure. The paragraph of that ask says
   `as plain text`.
2. A pick or a ranking from a list of more than 4 items, for example
   "which six theme issues take priority". The paragraph of that ask says
   `as plain text`.
3. Next-step advice, for example "run `/clear`, then type …". It is not a
   question. An instruction that is not a question says "tell the user",
   not "ask".

`tests/commands/test-ask-gates.sh` scans each paragraph of each command,
and of each `references/*-branches.md` file, for the ask phrases in `ASK_WORDS`, and checks each section in its `GATES`
list. Each match must name AskUserQuestion or say `as plain text`.

## Style

The commands are instructions for an agent. Use ASD-STE100 Strict: active
voice, one instruction for each sentence, short sentences, no semicolons,
and one word for one thing. Keep code identifiers, commands, and key names
as they are.

## Text lint

`.github/scripts/lint-flow-text.sh` checks each `.md` file under
`plugins/flow/commands`, `plugins/flow/agents` and `plugins/flow/skills`.
The `lint` job of `self-test.yml` and the `lint` key run it. It finds
drift before a session reads the text:

| Rule | Finds |
| --- | --- |
| `retired-command` | `/flow:<name>` with no `commands/<name>.md`. A bare `/<name>` for a flow command, for example `/ship-issue`. The one exception is the status text `ready for /execute-plan`, which `flow-check-plan-state` matches. |
| `old-path` | `Documents/Developer`. The folder moved to `~/Developer`. |
| `emphasis-density` | More than 5 of `MUST`, `NEVER`, `ALWAYS`, `IMPORTANT` and `CRITICAL` for each 1000 words (`wc -w`), and more than 2 in the file. Current models over-apply text in capital letters. Write a plain instruction. |
| `missing-script` | A `flow-<name>` script with no file in `plugins/flow/bin`. |
| `missing-path` | A `${CLAUDE_PLUGIN_ROOT}/<path>` with no file under `plugins/flow`. A `references/<name>.md` with no file in `plugins/flow/skills/workflow/references`. |

Each finding is one stderr line, `file:line: rule: text`. A new rule
needs a case in `tests/scripts/test-lint-flow-text.sh`.
