# `templates/settings.json`

A plugin cannot ship a permission allowlist. So each project copies
`templates/settings.json` to `.claude/settings.json` one time, when it
migrates. After that, the project owns its copy (design section 5).
`/flow:setup` later adds each missing allow entry to that copy.

## What the template holds

| Key | Value | Why |
| --- | --- | --- |
| `attribution` | empty commit and PR text, no session URL | Commits and PRs get no tool attribution lines. |
| `permissions.allow` | flow scripts that only read, `flow-run-key`, and `gh` commands that only read | Commands call these often. Each one changes nothing, except `flow-run-key` (see below). |
| `permissions.deny` | `Skill(commit-commands:commit-push-pr)` and its `:*` form | `/flow:ship-issue` replaces it. The deny stops Claude from picking the other one. From Registry. |

## Not in the allowlist

These scripts push, merge, write files, or start workflows. Claude asks
before each run:

- `flow-commit-push-pr`, `flow-release-milestone`, `flow-release-hotfix`
- `flow-claude-block` (writes CLAUDE.md)
- `flow-verify-ci-review` (can start the review workflow)
- `flow-labels --create`
- `flow-baseline --apply` (writes the baseline files). The template allows
  `flow-baseline --status`, which only reads.
- `flow-settings --apply` (writes `.claude/settings.json`). The template
  allows `flow-settings --status`, which only reads.
- `flow-repo-settings --apply-security`, `--apply-checks`, and
  `--set-secret` (they write repo settings and the repo secret). The
  template allows `flow-repo-settings --status`, which only reads.

`tests/templates/test-settings-template.sh` fails if one of them goes into
the allowlist, or if the allowlist names a script that does not exist.

The template has no `flow-*` wildcard. A wildcard would also allow each
write script with no prompt.

The template allows `flow-run-key`. It runs the command of the `test`,
`test_quick`, or `lint` key from `.claude/project.md` with no prompt. It is
allowed so that a command gets a short summary and a log file, not the full
output of the test run.

The script limits this trust. It refuses with exit 2 when the key differs
from the default branch (`origin/HEAD`, else `origin/main`, else
`origin/master`), or when there is no such ref, file, or key there. Then show
the user both values, and ask before you run the command with the Bash tool. In
auto mode, the automated check reviews that call first, and a prompt may
not show.

The check guards the key value only, not the files that the command calls. A
session can also move the local remote-tracking refs. For all the limits, see
[project-md.md](project-md.md#refusal-of-a-changed-command).

The template allows `flow-machine-check`. It only reads, and it takes no
argument.

The template allows `flow-plugins --status`, not all of `flow-plugins`.
`--status` is its only mode today. `/flow:setup` and `/flow:new-project`
start it with `--status`. The narrow rule makes Claude ask before a mode
that a later version adds.

## Update an existing file

A new version of the template can have more allow entries. The script reads
the `other` family copy, `plugins/flow/templates/other/.claude/settings.json`.
A test keeps it the same as `templates/settings.json`. `/flow:setup` runs
`flow-settings --status`. It prints one `missing` line for each allow
entry of the template that the project file does not hold. After the user
approves, `/flow:setup` runs `flow-settings --apply`. The script adds the
missing entries to the end of `permissions.allow`. It keeps all other keys
and the order of the entries.

An entry in `permissions.ask` or `permissions.deny` counts as present. A
rule counts as present only when the text is the same. A broader rule of the
project, such as `Bash(flow-*)`, does not count, so the script still adds the
narrow entry. This does no harm.

An old project file has no `Bash(flow-settings --status:*)` entry yet. So
Claude asks once before the first `flow-settings --status`. After
`--apply`, the entry is present.

The script does not:

- add or change `permissions.deny` entries
- change a key other than `permissions.allow`
- remove an entry that the template no longer has
- add the extra entries of a family template
- keep a custom indent, because it writes the file with a 2-space indent

## After you copy it

1. Add the project's own test and lint commands to `permissions.allow`, for
   example `Bash(composer test:quick *)`. They are the `test`, `test_quick`,
   and `lint` keys in `.claude/project.md`. `flow-run-key` is already in the
   template.
2. Keep the project's own `hooks` and other keys. Merge, do not replace.
3. Do not add a marketplace entry, a `ref`, or `enabledPlugins` for
   `flow` and `asd-ste100`. The machine sets them once at user level. The
   steps are in [install.md](install.md). `/flow:setup` checks them.
