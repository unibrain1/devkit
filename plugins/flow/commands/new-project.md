---
description: Make a new repo from a family template. Asks the setup questions, recommends a family, creates the GitHub repo, and makes the first commit.
argument-hint: "[name]"
---

# Make a new project from a family template

Run this command in an empty folder. It makes a new repo from one family
template in `${CLAUDE_PLUGIN_ROOT}/templates/`. The family rules are in
<https://github.com/unibrain1/devkit/blob/main/docs/families.md>. For a repo
that has files, use `/flow:setup`.

## Before you start

The plugins install at user level, so the empty folder needs no
`.claude/settings.json`. If flow is not installed on this machine, start
the session with the marketplace copy of flow:

```sh
claude --plugin-dir ~/.claude/plugins/marketplaces/devkit/plugins/flow
```

If `$CLAUDE_CONFIG_DIR` is set, use it in place of `~/.claude` in that
path. The full install steps are in
<https://github.com/unibrain1/devkit/blob/main/docs/install.md>.

## Hard constraints

1. Do not write a file before the user approves the exact command, edit, or
   content.
2. Do not create the GitHub repo before the user approves the exact
   command.
3. Do not create a label, install a plugin, commit, or push before the user
   approves the exact command or list.
4. Never use `--force` or `--no-verify`.
5. If a step fails and this text gives no other instruction, show the
   output and stop.
6. Ask each approval in this command with AskUserQuestion. The options
   are `Approve` and `Stop`. Do not ask in plain text.

## Step 1: Check the folder

1. Run `ls -A`. The folder must be empty, or hold only `.git`, a
   `.DS_Store` file, or the two.
2. If `.git` exists, run `git rev-parse --show-toplevel`. It must print
   this folder.
3. If `.git` exists, run `git rev-parse --verify -q HEAD`. It must fail.
4. If `.git` exists, run `git remote`. It must print nothing.
5. If `.git` does not exist, run `git rev-parse --show-toplevel`. It must
   fail.
6. Run `gh auth status`. It must exit 0.

If a check fails, tell the user which check failed. Tell the user to use
`/flow:setup` for a repo with files. Stop.

## Step 2: Ask the setup questions

Ask in rounds. See the `flow:workflow` skill, `references/review.md`,
"Decision rounds". Put one decision in each question, and at most 4
questions in one AskUserQuestion call.
Do no other work between the calls.
Act on the answers only after the last call. Put the recommended option
first, with `(Recommended)` in its label. Its description gives the
reason. The user can type an answer with `Other`. A note is part of the
answer.

1. Kind: `Static site`, `Web app`, `Container app`, `iOS app`. The user
   gives "other" with the `Other` option. A web app has a database or a
   release version.
2. Container image: `No`, `Yes`. Yes means that CI pushes an image to GHCR.
3. Deploy target: `Cloudflare Pages`, `A host with a webhook or PHP`,
   `A2 Hosting with a deploy remote`, `A container host that pulls from
   GHCR`.
4. Visibility: `Private`, `Public`.
5. Database: `No`, `Yes`.
6. Secrets (API keys or passwords in `.env` files): `No`, `Yes`.
7. Name: the GitHub repo name. Offer the folder name and the name in
   `$ARGUMENTS`.
8. Description: one sentence. Draft 2 candidates from the conversation.

Base each recommendation on the conversation. With no reason, recommend
`Private` and `No`.

The name must hold only letters, digits, `-`, `_`, and `.`. If it does
not, ask the name question again.

## Step 3: Recommend the family

Find the family with this rule. The first match wins:

1. An iOS app: `ios-app`.
2. A container image: `container-ghcr`.
3. A web app with a database or a version: `web-app`.
4. A static site on Cloudflare Pages: `static-site-cloudflare`.
5. A static site on a host with a webhook or PHP: `static-site-host`.
6. Other: `other`. The repo gets the baseline, the starter
   `.claude/settings.json`, a `.gitignore`, and `.claude/project.md`.

Ask the user to choose the family. See the `flow:workflow` skill,
`references/review.md`, "Decision rounds". Use one AskUserQuestion call
with one question (at most 4 questions in one call). Put the family from
the rule first, with `(Recommended)` in its label. Its description gives
the rule line that matched. Add up to 3 other families that are near the
answers. Act on the answer only after the call.

## Step 4: Ask the family questions

Do this step only for `web-app`, `container-ghcr`, and `ios-app`.

Ask in rounds, with the option rules of Step 2. See the `flow:workflow`
skill, `references/review.md`, "Decision rounds". Put one decision in each
question, and at most 4 questions in one AskUserQuestion call.
Do no other work between the calls.
Act on the answers only after the last call. Put the recommended option
first, with `(Recommended)` in its label.

Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/new-project-branches.md`, "new-project Step 4: Family questions", and ask the questions for the chosen family.

## Step 5: Ask the commands

Do this step only for `web-app`, `container-ghcr`, `ios-app`, and
`other`.

Ask in rounds, with the option rules of Step 2. See the `flow:workflow`
skill, `references/review.md`, "Decision rounds". Put one decision in each
question, and at most 4 questions in one AskUserQuestion call.
Do no other work between the calls.
Act on the answers only after the last call. Put the recommended option
first, with `(Recommended)` in its label.

For each question, draft 2 or 3 candidate values from the stack and the
other answers.

- `web-app`: `test` (all the tests), `test_quick` (only if fast tests is
  `Yes`), `typecheck` (only if type check is `Yes`), `lint` (the lint
  command with no type check), and `verify` (the full check before a
  release).
- `container-ghcr`: `test`, `test_quick` (only if fast tests is `Yes`),
  and `lint`.
- `ios-app`: the Xcode file name (for example `<App>.xcodeproj`) and the
  scheme. Offer names from the app name.
- `other`: `test` and `lint`.

Refuse each value below. Tell the user why. Ask that question again.

- A value that holds `${{`, `{{`, or a newline. It can inject code.
- A `test`, `test_quick`, `typecheck`, `lint`, `verify`,
  `milestone_setup`, or `release_checks` value that has a backtick.
  `.claude/project.md` holds the value in backticks.
- A `test`, `test_quick`, `typecheck`, `lint`, or `verify` value that has `*` at any position.
  The template makes the allow rule `Bash(<value>)` from the value.
  An allow rule with `*` lets Claude run other commands with no approval.
- An empty `test`, `test_quick`, `typecheck`, `lint`, or `verify` value.
  The rule `Bash()` could allow all commands.
- A `test`, `test_quick`, `typecheck`, `lint`, or `verify` value that starts or ends with a space or tab.
  The allow rule then does not match the command.

For `ios-app`, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/new-project-branches.md`, "new-project Step 5: iOS test value", and make the `test` value with it.

## Step 6: Create the GitHub repo

1. Make the two commands. Use `--private` or `--public` from the
   visibility answer. If `.git` does not exist, the commands are:

   ```text
   git init -b main
   gh repo create <name> <--private or --public> --source .
   ```

   If `.git` exists, the commands are:

   ```text
   git symbolic-ref HEAD refs/heads/main
   gh repo create <name> <--private or --public> --source .
   ```

   `git init -b main` does not change the branch of a repo that exists.
2. Show the two commands from item 1 to the user. Tell the user that
   `gh repo create` makes the repo and adds the `origin` remote. It does
   not push.
3. Ask for approval with AskUserQuestion. If the user does not approve,
   stop.
4. If the user approves, run the commands from item 1, in that order.
   Use the exact commands that item 2 showed.
5. If a command fails, show the output. Stop.

## Step 7: Copy the template files

1. Make the `flow-template --apply` command. Put each value in a
   `key=value` argument. Quote each argument as one shell word. In a
   single-quoted word, write each `'` as `'\''`.
   - `static-site-cloudflare` and `static-site-host`: `site_name` (the
     name), `site_description` (the description), and `package_name` (the
     name in lowercase, with no spaces).
   - `web-app`: `--host <host>`, `app_name`, `app_description`, `test`,
     `test_quick`, `typecheck`, `lint`, `verify`, `milestone_setup`,
     `release_checks`, and `deploy_on`. Give `deploy_on=merge` for the
     host `cloudflare-pages` and `deploy_on=push` for the host `a2-tag`.
     Do not give `test_quick` if fast tests is `No`.
     Do not give `typecheck` if type check is `No`. Step 8 removes those
     placeholders.
   - `container-ghcr`: `app_name`, `app_description`, `test`,
     `test_quick`, `lint`, and `stack_ecosystem`. Do not give `test_quick`
     if fast tests is `No`.
   - `ios-app`: `app_name`, `app_description`, and `test`.
   - `other`: no value. The family folder gives the starter
     `.claude/settings.json` and `.gitignore`.
2. For `web-app`, the version form gives `milestone_setup` and
   `release_checks`. Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/new-project-branches.md`, "new-project Step 7: Version form values", and use its values.
3. Show the full command:

   ```text
   flow-template --apply <family> [--host <host>] key=value ...
   ```

4. For `other`, also show the content of `.claude/project.md`. Read the
   template at `${CLAUDE_PLUGIN_ROOT}/templates/project.md`. Replace
   `{{test}}` and `{{lint}}` with the answers.
5. Ask for approval with AskUserQuestion. If the user does not approve,
   stop.
6. If the user approves, run the command.
   - Exit 0: done.
   - Exit 1: the script refused and wrote no file. Show its output. Stop.
   - Exit 2: a usage error. Show its output. Stop.
   - Exit 3: a partial write. Show its output. Read the `Wrote:` list in
     stderr. Tell the user which files exist. Exit 3 also means that
     temp files (`.flow-template.*`) stay in the repo. Tell the user to
     remove them. Stop.
   - Any other exit code is an error. Show the output. Stop.
7. For `other`, write `.claude/project.md` with the approved content.
   Then run `flow-project-check --no-plugin-gate`. If it fails, show the
   error and fix the file with the user. This command passes
   `--no-plugin-gate`, because Step 13 checks the plugins itself.

When this command stops after Step 6, tell the user that the GitHub repo
exists and has no commit.

## Step 8: Make the family edits

Do this step only for `web-app`, `container-ghcr`, and `ios-app`. Show
each edit as a diff. Ask for approval with AskUserQuestion. If the user
approves, make the edits with the Edit tool. In a YAML or JSON string, put
`\` before each `\` and `"`.

For `web-app`:

First, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/new-project-branches.md`, "new-project Step 8: web-app edits", and do its items 1 to 4. Then:

1. Add one allow rule `Bash(<command>)` to `permissions.allow` in
   `.claude/settings.json` for each stack command that exists: `test`,
   `test_quick`, `typecheck`, `lint`, and `verify`. Use the exact command.
   If a command joins commands with `&&`, add one rule for each part.
   Remove the spaces at the start and end of each part. Do not make a rule for a part that is empty or has `*`.
   Tell the user which parts got no rule.

For `container-ghcr`:

1. If fast tests is `No`: do item 3 of the `web-app` edits in that reference.
2. Add one allow rule `Bash(<command>)` to `permissions.allow` in
   `.claude/settings.json` for each stack command: `test`, `test_quick`,
   and `lint`. Use the rule form of the `web-app` allow-rule item. If a
   command joins commands with `&&`, add one rule for each part. Remove the spaces
   at the start and end of each part. Do not make a rule for a part that
   is empty or has `*`. Tell the user which parts got no rule.

For `ios-app`:

1. If Swift package is `No`: remove the `swift` entry from
   `.github/dependabot.yml`.

## Step 9: Apply the setup answers

Show each change for these answers. Ask for approval with AskUserQuestion.
If the user approves, make the change. If not, add it to the skipped list.

1. Private repo: add a `required_checks` line to the end of the list in
   `.claude/project.md`. Use the check names of the family:
   - `static-site-cloudflare` and `static-site-host`:
     `secrets-scan / trufflehog, semgrep-cloud-platform/scan, GitGuardian Security Checks, site / Build, site / Lint (Markdown)`
   - `web-app`: `secrets-scan / trufflehog, semgrep-cloud-platform/scan, GitGuardian Security Checks, App`
   - `container-ghcr`:
     `secrets-scan / trufflehog, semgrep-cloud-platform/scan, GitGuardian Security Checks, image / Lint (Dockerfile), image / Build, App`
   - `ios-app` and `other`:
     `secrets-scan / trufflehog, semgrep-cloud-platform/scan, GitGuardian Security Checks`

   The line has this form:

   ```markdown
   - required_checks: `secrets-scan / trufflehog, semgrep-cloud-platform/scan, GitGuardian Security Checks`
   ```

   Then run `flow-project-check --no-plugin-gate`. If it fails, show the error and fix the
   line with the user.
2. Devkit pin, for every repo: move the devkit callers to the latest
   devkit release. The template callers already have a pin (`@<sha> # <tag>`).
   `--pin` changes it to the latest release. Get the tag and its full commit SHA:

   ```sh
   gh release view -R unibrain1/devkit --json tagName --jq .tagName
   gh api repos/unibrain1/devkit/commits/<tag> --jq .sha
   ```

   If one of the two commands fails, show the output. Record the pin as
   failed. Go to item 3.

   Show the command `flow-template --pin <sha> <tag>`. After approval, run
   it. If it exits with a code that is not 0, show the output. Record the
   pin as failed. For exit 3, record the files of the `Wrote:` list as
   pinned. Tell the user to remove the temp files (`.flow-template.*`)
   before Step 15.

   If it exits 0 and prints `Changed no file.`, show the output. Record
   the pin as failed. A new repo always has a devkit caller line with a
   pin, so a run that pins no file is an error.
3. Secrets or a database, and the family is not `web-app`: show the
   command `flow-template --env-hook`. It adds the `.env` block hook.
   After approval, run it. If it exits with a code that is not 0, show the
   output. Record the hook as failed. For exit 3, tell the user to remove
   the temp files before Step 15.

## Step 10: Install the packages

Do this step only for `static-site-cloudflare` and `static-site-host`.

Read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/new-project-branches.md`, "new-project Step 10: Install the packages", and follow it.

## Step 11: Check for placeholders

1. Run `flow-template --leftover`. It must exit 0.
2. If it exits 1, show each line. Fix each placeholder with the user. Show
   each fix as a diff, and ask for approval with AskUserQuestion. Run
   `flow-template --leftover` again.
3. If it exits 1 after the fixes, or exits 2, show the output. Stop.

## Step 12: Add the flow block and the labels

1. Run `flow-claude-block --status`. If it prints `current`, go to item 3.
2. Run `flow-claude-block --diff`. Show the diff. Ask for approval with
   AskUserQuestion. If the user approves, run `flow-claude-block --apply`.
   If not, add the block to the skipped list.
3. Run `flow-labels --missing`.
   - Exit 0: no label is missing. Go to Step 13.
   - Exit 1: one or more labels are missing. Do item 4.
   - Exit 2, or any other exit code: show its stderr. Add the labels to
     the skipped list. Go to Step 13.
4. Show the missing labels (name, color, description). Ask for approval with
   AskUserQuestion. If the user approves, run `flow-labels --create`. If
   not, add the labels to the skipped list.
5. If `flow-labels --create` fails, show the output. Add the labels to the
   skipped list.

## Step 13: Check the plugins

1. Run `flow-plugins --status`. Keep the `missing`, `stale`, `conflict`,
   and `unknown` lines. This step runs `flow-plugins --status` with no
   `--running`, so no `stale-running` line shows here.
   - Exit 0: no plugin is missing, stale, or in conflict. Go to Step 14.
   - Exit 1: one or more `missing`, `stale`, or `conflict` lines.
   - Exit 2, or any other exit code: show its stderr. Record the plugins
     as failed. Go to Step 14.
2. Read `${CLAUDE_PLUGIN_ROOT}/commands/setup.md`, "Step 7: Install or
   update the plugins, and report conflicts". Do its items 1 to 5. That
   step asks for approval before it runs a command. The new repo has the
   template settings, which have no marketplace entry, so a `conflict`
   line is not expected.
3. Do not do item 6 of that step. The report gives `/reload-plugins`.

## Step 14: Install the pre-commit hooks

1. Run `command -v pre-commit`. If it fails, add `pre-commit install` to
   the skipped list. Go to Step 15.
2. Show the command `pre-commit install`. Ask for approval with
   AskUserQuestion.
3. If the user approves, run `pre-commit install`. If not, add it to the
   skipped list.
4. If `pre-commit install` fails, show the output. Add it to the skipped
   list.

## Step 15: Commit and push

1. Run `git status --short`. Show the full file list.
2. Do this item only if `.DS_Store` exists in the repo root and the family is
   not `ios-app`. Show the command
   `rm .DS_Store`. Ask for approval with AskUserQuestion. If the user approves,
   run `rm .DS_Store`. If not, tell the user that the commit holds the file.
3. Show the commands:

   ```text
   git add -A
   git commit -m "chore: start from the <family> template"
   git push -u origin main
   ```

4. Ask for approval with AskUserQuestion. If the user does not approve,
   tell the user to commit and push. Go to Step 16.
5. If the user approves, run the commands in this order. Run `git push`
   only if `git commit` succeeds:

   ```sh
   git add -A
   git commit -m "chore: start from the <family> template"
   git push -u origin main
   ```

6. If a pre-commit hook stops the commit, show the output. Fix the cause
   with the user. Do not skip the hook. Then run `git commit` again, then
   `git push`. If the user cannot fix the cause, record the result as
   "not committed". Go to Step 16.
7. If `git commit` fails for a cause that is not a pre-commit hook, show
   the output. Do not run `git push`. Record the result as "not
   committed". Go to Step 16.
8. If `git commit` succeeds and `git push` fails, show the push output.
   Record the result as "committed, not pushed". Go to Step 16.

## Step 16: Report

Print a short report:

- Family: the family name.
- GitHub repo: the name and the visibility.
- Files: the count of files in the first commit, or "not committed" (with
  the commit output). If the push failed, add "committed, not pushed" with
  the push output.
- Plugins: installed or updated (with the names), all current, failed, or
  skipped. List each `unknown` plugin.
- Labels: created (with the count), none missing, or skipped.
- Pin: pinned to `<tag>` (with the files), failed (with the output),
  skipped, or not asked.
- .env hook: added, in place already (`web-app`), failed (with the
  output), skipped, or not asked.
- Skipped steps as a list ("Skipped steps:", then `- <step>: <reason>`), or
  "Skipped steps: none".
- Manual steps. This command cannot do them:
  1. After you push `main`, run `/flow:setup`. It sets the secret and the
     repo settings. See
     <https://github.com/unibrain1/devkit/blob/main/docs/install.md>.
  2. If the repo has the `.env` block hook, install `jq` on each machine
     that runs Claude Code. A `web-app` repo has the hook. Another family
     has it if `flow-template --env-hook` ran.
  3. The steps of the family below.

For the chosen family, read `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/new-project-branches.md`, "new-project Step 16: Family manual steps", and add its steps to the list.

Then tell the user to type each command: `/reload-plugins` (the plugins load
after it), then `/flow:plan-milestone`. This command starts no command with
the Skill tool (the `flow:workflow` skill, "Hand-offs between commands").
