# `.claude/project.md`

Each repo that uses the `flow` plugin has a file `.claude/project.md`. It
tells the shared commands and scripts the facts that change from project to
project: how to test, how to lint, and where the project keeps its plans and
release notes.

Claude Code does not load this file in a normal session. Each shared command
reads it in its first step. Do not import it into CLAUDE.md with `@`.

To create it, run `/flow:setup`. The command also adds the flow block to
CLAUDE.md. A SessionStart hook tells you when the file or the block is
missing or old.

## Format

One fact on each line, in this form:

```markdown
- key: `value`
```

- The value is the text between the first pair of backticks.
- A line with no backticks gives the text after the colon. Example:
  `- deploy: see docs/DEPLOY.md`.
- If a key occurs two times, the first line wins.
- Other lines (headings, comments) have no effect.

Scripts read a value with `flow-project-fact <key>`.

If `.gitignore` ignores `.claude/*`, add `!.claude/project.md` next to the
other exceptions. Else git does not see the file.

## Keys

| Key | Need | Value | If absent | Use |
| --- | --- | --- | --- | --- |
| `family` | Optional | One of `static-site-cloudflare`, `static-site-host`, `web-app`, `container-ghcr`, `ios-app`, or `other` | No effect | The repo family of the repo. See [families.md](families.md). It lets a person or a report compare the repos of one family. |
| `test` | Necessary | A command | Stop | The command that runs the tests. |
| `test_quick` | Optional | A command | Use `test` | A faster test set for work in progress. Commands use it during an issue. |
| `lint` | Necessary | A command | Stop | The command that runs the linter or static analysis. |
| `verify` | Optional | A command | Skip the step. `review-pr` runs `test` and `lint` instead | The full verification command before a review or release. |
| `deploy` | Optional | Free text | The command asks the user | A pointer to the deploy document or command. A person or an agent reads it. No script reads it. |
| `deploy_on` | Optional | One of `merge`, `image`, or `push` | The Repo Pulse board treats the repo as `merge` and logs a warning | How a merge reaches production. `merge`: CI deploys when `main` changes. `image`: CI builds a container image, and the host runs it after a pull. `push`: a person pushes to a test remote, then to a prod remote, and the GitHub release state shows each step. `flow-project-check` refuses any other value. See [board-contract.md](board-contract.md). The family templates set `merge` for `static-site-cloudflare` and `static-site-host`, `image` for `container-ghcr`, and `push` for `ios-app`. For `web-app`, the host sets it: `merge` for `cloudflare-pages`, `push` for `a2-tag`. See [families.md](families.md). |
| `standards` | Optional | A list of paths, separated by spaces | Skip the step | Coding standards files that the agents read. |
| `plans` | Optional | A path | `start-issue`, `execute-plan`, `finish-milestone` and `ship-milestone` stop. Other commands skip the plan step | The folder for plan files. It must be git-ignored. It holds `issues/` (issue plans) and `releases/` (retrospectives, review markers). |
| `release_notes` | Optional | A path pattern with `{version}` | `ship-milestone` stops, without it. Other commands skip the step | The path pattern for release notes. `{version}` is the milestone version. `ship-milestone` needs it, because it releases from the notes. `flow-release-milestone` creates the GitHub release from this file in the merge commit. The file stays in the repo. |
| `release` | Optional | One of `publish` or `draft` | Publish | How `ship-milestone` and `flow-release-hotfix` create the GitHub release. `publish` makes a published release and marks it Latest. `draft` makes a draft release, and the deploy procedure publishes it. Any other value stops the script with exit 2 before the merge or the tag. |
| `ledger` | Optional | A path | Skip the step | The list of deferred cleanup items. |
| `private_paths` | Optional | A list of paths, separated by spaces | Skip the check | Paths that must never go into a commit. The five family templates set `docs/plans`. |
| `milestone_setup` | Optional | A command | Skip the step | A command that `start-milestone` runs after it makes the branch. |
| `issue_checks` | Optional | A command | Skip the step | A command that `execute-plan` runs after the code changes, and `review-pr` and `ship-issue` run before the merge. It gets the changed file names on stdin, one name on each line. |
| `milestone_checks` | Optional | A command. It can contain `{version}` | Skip the step | A command that `finish-milestone` runs before the milestone PR, and `ship-milestone` runs again. `{version}` is the milestone version. |
| `release_checks` | Optional | A command. It can contain `{version}` | Skip the step | A command that `ship-milestone` runs before the merge. `{version}` is the milestone version. |
| `required_checks` | Optional | A list of check names, separated by commas | Skip the step | The CI checks that must pass before `ship-issue` and `ship-milestone` merge a PR. Write each name as `gh pr checks --json name` prints it, for example `Test & Coverage, secrets-scan / trufflehog`. Spaces around a name have no effect. A name can contain spaces, `&`, and `/`, but not a comma. A check that is missing, skipped, pending, failed, or cancelled stops the merge. Use this key when GitHub does not require the checks, for example in a private repo on GitHub Free. `flow-check-required-checks` reads it. `flow-release-milestone` also waits for these checks on the PR head. In that wait, a skipped check counts as passed. In the check before the merge, a skipped check counts as not passed. |

## `flow-run-key`

`flow-run-key <key>` runs the command of the `test`, `test_quick`, or
`lint` key. Commands and agents use it in place of the raw command.

- A pass prints one line: `PASS <key> (<N>s): <last output line> - log:
  <path>`.
- A pass with no output prints `(no output)` in place of the last line.
- A fail prints `FAIL <key> (exit <code>, <N>s) - log: <path>`. Then it
  prints up to 40 log lines that match `fail`, `error`, `not ok`, `✗`, or
  `✘` (any case). If more match, the line `... N more lines in the log`
  follows. Then it prints `--- last 5 lines of the log ---` and the last 5
  log lines. If no line matches, it prints the last 40 lines of the log.
- The log file holds the full output. Open it only when the summary is not
  enough.
- Exit code 0 or the exit code of the command: the script passes it
  through. A command that exits 10 gives 1, so it is not read as an absent
  `test_quick`. The FAIL line shows the real exit code.
- Exit code 2: a usage error, not in a git repo, no `project.md`, an
  absent key that is needed (`test`, `lint`), an empty value, or a log
  folder that cannot be made. A refusal also gives 2 (see below). If the
  command itself exits 2, the script also
  gives 2. Read the message or the FAIL line to tell the two apart.
- Exit code 10: `test_quick` is absent. Run `flow-run-key test` instead.

### Refusal of a changed command

The settings template lets `flow-run-key` run with no prompt. So the script
runs a command only when the key has the same value on the default branch.
Without this check, a branch that edits `.claude/project.md` could run any
command.

The script compares the value in the working tree with the value on the first
of these refs that exists: `origin/HEAD`, `origin/main`, `origin/master`. It
reads that value with `flow-project-fact --ref <ref> <key>`.

The script refuses, runs nothing, and exits 2 in these cases:

- The value differs, committed or not.
- No such ref exists.
- The ref has no `.claude/project.md`, or the file there has no such key.

A refusal is not a test result. Show the user the value on the branch and on
the base ref. Ask before you run the command directly with the Bash tool. If
the branch is behind, merge the default branch first.

Limits:

- The check guards the key value only. It does not guard the files that the
  command calls, for example `tests/run.sh` or `.pre-commit-config.yaml`.
- The refs are local remote-tracking refs, and a session can move them.
- On a case-insensitive disk (macOS), a remote branch that differs only in
  case from `HEAD`, `main`, or `master`, for example `head`, can pass as an
  absent base ref. Such a branch needs push access to `origin`.
- After a real change of `test`, `test_quick`, or `lint`, the script refuses
  until the change is on the default branch.
- In auto mode, the automated check reviews the direct Bash call first, and a
  prompt may not show.
- The script trusts the repo that git finds from the current folder. A
  branch can hold a folder that looks like a git directory. Do not start the
  script from such a folder.
- A submodule has its own `origin`, so it supplies its own base ref. Do not
  start the script from a submodule.
- A direct call that matches an allow entry of the project runs with no
  prompt.

## Missing keys

- If the file is missing, a shared command stops and tells you to create it.
- If an optional key is missing, the command does what the **If absent** column
  says. Most keys skip the step with no error.
  The scripts in `flow/bin/` follow one rule:

  | The key gates | Absent key |
  | --- | --- |
  | The whole script | The script prints `Step skipped.` and exits 10. No script uses 10 for another meaning. |
  | One check in the script | The script prints `<check> skipped.` and goes on. Example: `private_paths` in `flow-commit-push-pr`. |
  | Work that cannot run without it | The script stops with exit 2 and names the key. Example: `release_notes` in `flow-release-milestone`. |

- The `release` key is different. If it is absent, `flow-release-milestone`
  and `flow-release-hotfix` do not skip a step. It sets a behavior: they
  publish the release. A value that is not `publish` or `draft` exits 2,
  before the merge or the tag.
- A check command (`*_checks`, `milestone_setup`) that exits non-zero stops
  the shared command.

## No silent skips

A typo in a key name must not turn off a check.

- Each shared command runs `flow-project-check` in its first step. An
  unknown key stops the command, and the error names the nearest known key.
  A missing `test` or `lint` key also stops the command.
- `flow-project-check` also stops the command with exit 3 when the flow
  plugin is old or missing, and prints the one-line update. A
  `--plugin-dir` session is not checked. `/flow:setup` and
  `/flow:new-project` pass `--no-plugin-gate`.
- At the end, each shared command prints a "Skipped steps" list with the
  reason for each step.

To add a key, add it to this table and to `KNOWN_KEYS` in
`plugins/flow/bin/flow-project-check`.

## Example (Registry)

```markdown
# Project facts for devkit commands

- test: `docker compose exec -u www-data app composer test:full`
- test_quick: `composer test:quick`
- lint: `composer check`
- verify: `scripts/run-verification-suite.sh`
- deploy: see `docs/development/DEPLOYMENT.md`
- standards: `docs/development/CODING_STANDARDS.md`
- plans: `docs/plans`
- release_notes: `docs/releases/RELEASE_NOTES_{version}.md`
- ledger: `docs/development/CLEANUP_LEDGER.md`
- private_paths: `docs/plans _noupload`
- issue_checks: `scripts/check-baseline-hygiene.sh`
- milestone_checks: `scripts/check-deploy-sheet-fresh.sh {version}`
- release_checks: `scripts/check-deploy-sheet-fresh.sh {version}`
```
