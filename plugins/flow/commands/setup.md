---
description: Set up this repo for the flow commands. Creates .claude/project.md, adds or updates the flow block in CLAUDE.md, creates the missing labels, adds the missing baseline files, installs the pre-commit hook, adds or updates .claude/settings.json, installs or updates the enabled plugins, and sets the repo secret and the repo settings.
argument-hint: "[--check]"
---

# Set up flow in this repo

A plugin has no install step, so this command does the job. Run it one
time in each repo, and again when the SessionStart check says "Run
/flow:setup".

With `--check`, do Step 1 and Step 2 only. Report the state. Change nothing.

## Hard constraints

1. Do not write a file, create a label, install the pre-commit hook,
   install or update a plugin, set a repo secret, or change a repo setting
   before the user approves the exact content, diff, list, or command.
2. Do not change text in CLAUDE.md outside the flow markers.
3. Do not commit, push, or make a branch. The user decides how to commit.
4. Ask each approval in this command with AskUserQuestion. The options
   are `Approve` and `Stop`. For a list that the user can approve in part
   (Steps 6, 7, and 7b), the options are `Approve all`, `Approve some` (the
   user names them), and `Stop`. Do not ask in plain text.

## Step 1: Check the repo

1. Run `git rev-parse --show-toplevel`. If it fails, tell the user that
   flow needs a git repo. Stop.
2. Run `git status --short`. If `CLAUDE.md` or `.claude/project.md` has
   changes, tell the user. Ask with AskUserQuestion if you can continue:
   `Continue` or `Stop`.

## Step 2: Read the current state

1. Run `flow-project-fact --file`. Then check if that file exists.
2. If it exists, run `flow-project-check --no-plugin-gate`. Keep its output for the report.
   This command passes `--no-plugin-gate` at each call, because Step 7
   fixes the plugins.
3. Run `flow-claude-block --status`. Keep the output.
4. Run `flow-labels --missing`. Keep the list of missing labels.
5. Run `flow-baseline --status`. Keep the `missing` and `different` lines.
   - Exit 0: no file is missing.
   - Exit 1: one or more files are missing. This is a normal result. If
     the output has no `missing` line, treat the exit as an error.
   - Exit 2, or any other exit code: an error. Show its stderr. Record the
     baseline as failed. Skip Step 6.
6. Run `flow-plugins --status --running "${CLAUDE_PLUGIN_ROOT}"`. Keep the
   `ok`, `missing`, `stale`, `stale-running`, `conflict`, and `unknown`
   lines. An `ok` line is `ok <plugin@mkt> <sha12> [<release>]`. The
   fourth field is the release version, and it is there only when the
   script knows it.
   The plugins install once, at user level, from the `devkit` marketplace
   on the `stable` ref. The list is fixed: `flow@devkit` and
   `asd-ste100@devkit`.
   - Exit 0: no plugin is missing, stale, or in conflict.
   - Exit 1: one or more `missing`, `stale`, `stale-running`, or `conflict`
     lines. This is a normal result.
   - Exit 2, or any other exit code: an error. Show its stderr. Record the
     plugins as failed. Skip Step 7.
   - An `unknown` line is not a failure. Report it. If stderr has a line
     for it, show that line. If stderr says that no install fix is given,
     the machine's `devkit` marketplace is not `unibrain1/devkit` on
     `stable`, or this repo sets its own entry. Tell the user to fix that
     first, as `docs/install.md` says. Step 7 runs no install for it.
   - A `stale-running` line means that this session runs an old copy of
     the plugin. Report it with the fix in the line. If the fix is
     `restart the session`, Step 7 runs no command for it.
   - A `conflict` line means that this repo sets the plugin install, a
     marketplace entry, or a `ref` pin in `.claude/settings.json` or
     `.claude/settings.local.json`, or has a project-level install. A
     `conflict source` line means that the machine's `devkit` entry is
     missing or is not `unibrain1/devkit` on `stable`. Report it as a
     conflict. Step 7 shows the fix.
7. Run `flow-machine-check`. Keep its lines. Do not stop for a line. A
   step that needs the missing tool is skipped, with the reason.
   - Exit 0: no needed tool is missing. An `optional` line is not a
     failure. If `op` is missing, Step 7b skips the secret.
   - Exit 1: one or more `missing` or `not-logged-in` lines. This is a
     normal result. Show each line with its fix.
   - Exit 2, or any other exit code: an error. Show its stderr. Record
     the machine check as failed.
8. Check if `.claude/settings.json` exists. Keep the result. If it
   exists, run `flow-settings --status`. Keep each `missing` line.
   - Exit 0: no allow entry is missing.
   - Exit 1: one or more `missing` lines. This is a normal result.
   - Exit 2, or any other exit code: an error. Show its stderr. Record
     the settings file as failed.
   With `--check`, the report shows each `missing` line (see below).
9. Run `git rev-parse --git-path hooks/pre-commit`. Check if that file
   exists and holds the word `pre-commit`. If it does, the hook is
   installed. Keep the result.
10. Run `flow-repo-settings --status "secrets-scan / trufflehog"
    "semgrep-cloud-platform/scan" "GitGuardian Security Checks"`. These
    are the needed checks of the baseline. Keep each line.
    - Exit 0: no setting is missing.
    - Exit 1: one or more settings are missing. This is a normal result.
      A `secret missing` line, a line with `off`, `none`, or `missing`,
      is a missing setting. For a private repo, the script prints the
      `secret` line and the line `private` only.
    - Exit 2, or any other exit code: an error. Show its stderr. Record
      the repo settings as failed. Skip Step 7b.
11. If item 10 printed the line `private`, run
    `flow-project-fact required_checks`. Exit 1 means that the key is
    absent. If the key is absent, or it lacks one of the three checks of
    item 10, record `required_checks` as a missing setting.

If `$ARGUMENTS` has `--check`, report the results of items 1 to 11 and
stop. A `missing` or `stale` line marks the plugins result as `failed`.
In the Plugins row, show each `ok` line as `<plugin@mkt> <release>
(<sha12>)`, for example `flow@devkit v1.9.1 (2fa74c445026)`. If the line has
no release, show `<plugin@mkt> (<sha12>)`.
Show each `flow-settings` `missing` line under the settings file result.

## Step 3: Create `.claude/project.md`

Do this step only if the file does not exist.

1. Find the likely `test` and `lint` commands. Read only the files that
   exist: `package.json` (scripts), `composer.json` (scripts), `Makefile`,
   `pyproject.toml`, `justfile`, `Taskfile.yml`, and the project's CLAUDE.md.
2. Show your proposal for each of the two keys, with the file that it came
   from. Ask with AskUserQuestion: `Use these` or `Change them`. For
   `Change them`, ask for the new values as plain text.
3. Read the template at `${CLAUDE_PLUGIN_ROOT}/templates/project.md`.
   Replace `{{test}}` and `{{lint}}` with the chosen values.
4. Tell the user about the optional keys. Give the link
   <https://github.com/unibrain1/devkit/blob/main/docs/project-md.md>.
   Recommend `plans` and `release_notes`: the issue and milestone commands
   stop without them. Propose `plans` as a git-ignored folder, and check
   that `.gitignore` covers it. Ask with AskUserQuestion: `Add keys` or
   `Skip`. For `Add keys`, ask for the key values as plain text. Add only
   keys that the user gives.
5. Show the full file content. Write it only after the user approves.
6. Run `flow-project-check --no-plugin-gate`. If it fails, show the error and fix the file
   with the user.

## Step 4: Add or update the CLAUDE.md block

Do this step only if Step 2 did not report `current`.

1. Run `flow-claude-block --diff`. Show the full diff to the user.
2. Tell the user that the block gives every session the branch model, the
   command order, and the hand-off rule.
3. If CLAUDE.md has its own section with the same topic (for example a
   "Developer Workflow" section), name it. Recommend that the user deletes
   it after the block is in place. Do not delete it yourself.
4. Ask for approval with AskUserQuestion: `Approve` or `Stop`. If the user
   approves, run `flow-claude-block --apply`. If not, skip this step.

## Step 5: Create the missing labels

Do this step only if Step 2 found missing labels.

1. Show the missing labels as a table: name, color, description.
2. Tell the user that this step never changes a label that exists.
3. Ask for approval with AskUserQuestion: `Approve` or `Stop`. If the user
   approves, run `flow-labels --create`. If not, skip this step.

## Step 6: Add the missing baseline files

The baseline is the set of files that every repo gets. Do this step only
if Step 2 found a `missing` or a `different` line.

1. If Step 2 found no `missing` line, go to item 7.
2. Show each `missing` file as a list.
3. Tell the user that this step never changes a file that exists.
4. Ask for approval with AskUserQuestion: `Approve all`, `Approve some`, or
   `Stop`. For `Approve some`, the user names the files in `Other`.
5. If the user approves one or more files, run
   `flow-baseline --apply <path>...` with only the approved paths.
   If not, skip the copy.
6. Do not run `flow-baseline --apply` again after a failure.
   - Exit 1, 2, or any other code: show its output. Record the baseline as
     failed.
   - Exit 3: show its output. Read the `Wrote:` list in stderr. If the
     list is `none`, record the baseline as failed. Otherwise, record a
     partial write with the files in the list.
7. Show each `different` file as a list. Tell the user to compare each
   one with the baseline file. Do not change a `different` file.

## Step 6b: Install the pre-commit hook

Do this step only if Step 2 found that the hook is not installed.

1. If the repo root has no `.pre-commit-config.yaml` after Step 6,
   add `pre-commit install` to the skipped list, with the reason "no
   `.pre-commit-config.yaml`". Go to Step 6c. With no config file, the
   hook stops each commit.
2. If `flow-machine-check` showed `missing pre-commit`, add
   `pre-commit install` to the skipped list. Go to Step 6c.
3. Show the command `pre-commit install`. Ask for approval with
   AskUserQuestion: `Approve` or `Stop`.
4. If the user approves, run `pre-commit install`. If not, add it to the
   skipped list.
5. If `pre-commit install` fails, show the output. Add it to the skipped
   list.

## Step 6c: Add `.claude/settings.json`

The file holds the commands that flow runs with no prompt. It has no marketplace
entry and no `enabledPlugins`: the plugins install at user level (Step 7).

If Step 2 recorded the settings file as failed, skip this step. Report it
as failed, with the stderr.

If Step 2 found no `.claude/settings.json`:

1. Read `${CLAUDE_PLUGIN_ROOT}/templates/other/.claude/settings.json`.
   Show its full content.
2. Tell the user that the file lists the commands that flow runs with no
   prompt. The user can change it after the copy.
3. Ask for approval with AskUserQuestion: `Approve` or `Stop`. If the
   user approves, copy the file to `.claude/settings.json`. Make the
   `.claude` folder first if it does not exist. If not, skip this step.

If Step 2 found the file and one or more `missing` lines:

1. Show each `missing` line. Tell the user that `flow-settings --apply`
   adds these allow entries to the end of `permissions.allow`. It keeps
   all other keys and the order of the entries.
2. Ask for approval with AskUserQuestion: `Approve` or `Stop`. If the
   user approves, run `flow-settings --apply`. If not, skip this step.
3. If `flow-settings --apply` exits with any code other than 0, show its
   stderr. Report the settings file as failed. If it exits with 0, report
   the count from its stdout.

If Step 2 found the file and no `missing` line, skip this step.

## Step 7: Install or update the plugins, and report conflicts

Do this step only if Step 2 found a `missing` line, a `stale` line, a
`stale-running` line with a `claude plugin` fix, or a `conflict` line.

1. Show the one-line update. It refreshes the `devkit` marketplace
   checkout, then runs the `fix:` command of each `missing` and `stale`
   line, and of each `stale-running` line with a `claude plugin` fix, in the
   order of the lines. A `stale` plugin is removed and installed again,
   because `claude plugin update` misses a new SHA when the version label
   stays the same. For a `stale-running` line with the fix
   `restart the session`, tell the user to restart the session.
2. Ask for approval for the one-line update. Use AskUserQuestion with the
   options `Approve` and `Stop`. If a `conflict` line is the only line, skip
   items 1 to 4 and go to item 5.
3. Run the approved command. If a run is blocked, give the user the
   command to run with the `!` prefix. If the command fails, show its
   output. Record the plugins as failed. Do not run it again.
4. Run `flow-plugins --status` again. Report the plugins from this result,
   not from the exit code of the command. An install that failed shows as
   `missing` or `stale` again. If this run exits 2, or with an exit code
   that is not 0 or 1, show its stderr. Record the plugins as failed.
5. For each `conflict` line other than `conflict source`, tell the user:
   "This repo sets the plugin install in a repo settings file (or has a
   project-level install). The plugins install at user level on `stable`, so
   a project entry or pin makes the machine use the last ref that a project
   set." For `conflict source`, tell the user that the machine's `devkit`
   entry must be `unibrain1/devkit` on `stable`, as `docs/install.md` says.
   Show the `fix:` text of the line. Do not run it. The user runs it, or
   types `Other` to ask for help. Add each conflict to the report.
6. Tell the user to run `/reload-plugins`. The plugins load after it.

## Step 7b: Set the repo secret and the repo settings

Do this step only if Step 2 item 10 or 11 found a missing setting. Skip
it if Step 2 recorded the repo settings as failed.

1. Tell the user to add this repo in the Semgrep, GitGuardian, and Claude
   GitHub Apps first. This is a manual step. Each branch protection check
   waits for its app. Give the link
   <https://github.com/unibrain1/devkit/blob/main/docs/install.md#github-apps>.
   Ask with AskUserQuestion: `Done` or `Skip`. For `Skip`, record the apps
   as not done. Go on.
2. If Step 2 found `secret missing`:
   1. If `flow-machine-check` showed `optional op`, add the secret to the
      skipped list. Go to item 3.
   2. Ask the user for the `op://` path as plain text. Tell the user that
      the path is the 1Password item that holds the output of
      `claude setup-token`. This is a Claude OAuth token, not a GitHub
      token. If the user gives no path, add the secret to the skipped list.
      Go to item 3.
   3. Show the command `flow-repo-settings --set-secret <path>` with the
      path. Ask for approval with AskUserQuestion: `Approve` or `Stop`.
   4. If the user approves, run it. If it fails, show its output. Add the
      secret to the skipped list. Do not run it again. If the user does
      not approve, add the secret to the skipped list.
3. Run `flow-repo --visibility`. For a `PUBLIC` repo, do items 4 and 5. For
   any other value (`PRIVATE` or `INTERNAL`), do item 6. If the command
   fails, show its output, record the repo settings as failed, and go to
   item 7.
4. If Step 2 found `secret-scanning off` or `push-protection off`: show the
   command `flow-repo-settings --apply-security`. Ask for approval with
   AskUserQuestion: `Approve` or `Stop`. If the user approves, run it. If
   it fails, show its output. Add the security settings to the skipped
   list. Do not run it again. If the user does not approve, add them to
   the skipped list.
5. If Step 2 found `protection none` or a `check missing` line:
   1. Show the check list. It has the three checks of the baseline, from
      Step 2 item 10. The user can add the checks of the stack.
   2. Ask for approval of the list with AskUserQuestion: `Approve all`,
      `Approve some`, or `Stop`. For `Approve some`, the user names the
      checks in `Other`. The user adds a stack check in `Other` too.
   3. Tell the user that this step adds only the missing checks. It
      changes no other rule. If the branch has no protection, it adds
      protection with only these checks. If item 1 recorded the apps as
      not done, also tell the user that each check waits for its app,
      and that each merge waits until the app reports.
   4. If the user approves one or more checks, run
      `flow-repo-settings --apply-checks <check>...` with only the
      approved checks. If it fails, show its output. Add the checks to
      the skipped list. Do not run it again. If the user approves no
      check, add the checks to the skipped list.
6. For a repo that is not `PUBLIC`, GitHub Free has no branch protection.
   The `required_checks` key in `.claude/project.md` does the gate.
   1. Read the key with `flow-project-fact required_checks`. Exit 1 means
      that the key is absent.
   2. If the key is absent, or it lacks one of the three baseline checks,
      show the new line for `.claude/project.md`. The line has this form:

      ```markdown
      - required_checks: `secrets-scan / trufflehog, semgrep-cloud-platform/scan, GitGuardian Security Checks`
      ```

      Ask for approval with AskUserQuestion: `Approve` or `Stop`. If the
      user approves, edit `.claude/project.md`. Keep each check that the
      key already has. Then run `flow-project-check --no-plugin-gate`. If it fails, show
      the error and fix the line with the user.
7. Run `flow-repo-settings --status` again with the same three checks.
   Report the repo settings from this result.

## Step 8: Report

Print a short report:

- `.claude/project.md`: created, already present, or skipped.
- `flow-project-check --no-plugin-gate`: passed, or the errors.
- CLAUDE.md block: added, updated from rev N, already current, or skipped.
- Labels: created (with the count), none missing, or skipped.
- Baseline files: added (with the paths), partial write (with the paths
  written), none missing, failed (with the error), or skipped. List each
  `different` file.
- Plugins: installed or updated (with the names), all current (with each
  `ok` line in the form of Step 2), failed (with the error or the names),
  or skipped. List each `unknown` plugin,
  each `stale-running` line with its fix, and each `conflict` line with
  its fix.
- Machine check: no problem, or each line with its fix.
- `.claude/settings.json`: added, entries added (with the count), already
  current, failed (with the error), or skipped.
- Pre-commit hook: installed, already installed, or skipped (with the
  reason).
- Repo secret: set, already present, or skipped (with the reason).
- Repo settings: for a public repo, secret scanning, push protection, and
  each required check, as set, already set, or skipped. For a private
  repo, the `required_checks` key as added, already set, or skipped.
- Manual steps. Name only the steps that are not done. Give each step
  with its link:
  - Trust the project prompt:
    <https://github.com/unibrain1/devkit/blob/main/docs/install.md#trust-the-project>
  - Run `/reload-plugins`:
    <https://github.com/unibrain1/devkit/blob/main/docs/install.md#reload-the-plugins>
  - Add the repo in the Semgrep, GitGuardian, and Claude GitHub Apps. Name
    each app that is not done:
    <https://github.com/unibrain1/devkit/blob/main/docs/install.md#github-apps>

  Tell the user that Claude does not review the PR that adds the Claude
  review caller, because the caller is not on `main` yet. See the
  main-match rule in
  <https://github.com/unibrain1/devkit/blob/main/docs/design.html#main-match>.
- Skipped steps: each step that you skipped, with the reason.
- Next: tell the user to review the changes with `git diff` and to commit
  them.
