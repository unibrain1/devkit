# `templates/settings.json`

A plugin cannot ship a permission allowlist. So each project copies
`templates/settings.json` to `.claude/settings.json` one time, when it
migrates. After that, the project owns its copy (design section 5).

## What the template holds

| Key | Value | Why |
| --- | --- | --- |
| `attribution` | empty commit and PR text, no session URL | Commits and PRs get no tool attribution lines. |
| `permissions.allow` | flow scripts that only read, `flow-run-key`, and `gh` commands that only read | Commands call these often. Each one changes nothing, except `flow-run-key` (see below). |
| `permissions.deny` | `Skill(commit-commands:commit-push-pr)` and its `:*` form | `/flow:commit-push-pr` replaces it. The deny stops Claude from picking the other one. From Registry. |

## Not in the allowlist

These scripts push, merge, write files, or start workflows. Claude asks
before each run:

- `flow-commit-push-pr`, `flow-release-milestone`, `flow-release-hotfix`
- `flow-claude-block` (writes CLAUDE.md)
- `flow-verify-ci-review` (can start the review workflow)
- `flow-labels --create`
- `flow-baseline --apply` (writes the baseline files). The template allows
  `flow-baseline --status`, which only reads.
- `flow-repo-settings --apply-security`, `--apply-checks`, and
  `--set-secret` (they write repo settings and the repo secret). The
  template allows `flow-repo-settings --status`, which only reads.

`tests/templates/test-settings-template.sh` fails if one of them goes into
the allowlist, or if the allowlist names a script that does not exist.

The template allows `flow-run-key`. It runs the command of the `test`,
`test_quick`, or `lint` key from the checked-in `.claude/project.md`. It
asks for no approval. This has the same trust as a project's own
`Bash(<test command>)` entry. It is allowed so that a command gets a short
summary and a log file, not the full output of the test run.

The template allows `flow-machine-check`. It only reads, and it takes no
argument.

The template allows `flow-plugins --status`, not all of `flow-plugins`.
`--status` is its only mode today. `/flow:setup` and `/flow:new-project`
start it with `--status`. The narrow rule makes Claude ask before a mode
that a later version adds.

## After you copy it

1. Add the project's own test and lint commands to `permissions.allow`, for
   example `Bash(composer test:quick *)`. They are the `test`, `test_quick`,
   and `lint` keys in `.claude/project.md`. `flow-run-key` is already in the
   template.
2. Keep the project's own `hooks` and other keys. Merge, do not replace.
3. Do not add a marketplace entry, a `ref`, or `enabledPlugins` for
   `flow` and `asd-ste100`. The machine sets them once at user level. The
   steps are in [install.md](install.md). `/flow:setup` checks them.
