# Install flow

This guide takes you from a new machine to a working `/flow:` command. It
is the one place for the install steps. The other docs link here.

Do not run `/plugin marketplace add unibrain1/devkit`. It writes a
`devkit` entry with no `ref` in `~/.claude/settings.json`. That entry
follows `main`, not `stable`.

## The procedure

1. [Prepare the machine](#prepare-the-machine).
2. [Choose the plugins](#choose-the-plugins).
3. Save the Claude token in 1Password. See
   [Set the repo secret](#set-the-repo-secret), items 1 and 2.
4. For a new repo, [start a new repo](#start-a-new-repo). It ends when you
   push `main`.
5. Add the repo in the [GitHub Apps](#github-apps).
6. [Set up the repo](#set-up-an-existing-repo). This includes
   [Trust the project](#trust-the-project),
   `/flow:setup`, and [Reload the plugins](#reload-the-plugins).
7. [Check the install](#check-the-install).

If the plugin install fails, see [Install by hand](#install-by-hand).

## Prepare the machine

Install these tools:

```sh
brew install git gh jq pre-commit
brew install --cask 1password-cli
```

`op` (1Password CLI) is optional. Only the [secret step](#set-the-repo-secret)
uses it. Install Claude Code from the Claude Code docs. Then log in to
GitHub:

```sh
gh auth login
```

`flow-machine-check` finds each missing tool and prints the fix.
`/flow:setup` runs it for you.

## Choose the plugins

Do this step one time for each machine. A flow repo needs two plugins,
both at user scope:

- `flow@devkit`, the shared workflow.
- `asd-ste100@devkit`, the writing skill.

The machine has one `devkit` marketplace entry. It follows `stable`, a
branch that moves forward only when a release ships. A repo has no
marketplace entry, no `ref`, and no `enabledPlugins` for these plugins.

1. Add the entry to `~/.claude/settings.json`. Merge it with the keys
   that the file has:

   ```json
   {
     "extraKnownMarketplaces": {
       "devkit": {
         "source": { "source": "github", "repo": "unibrain1/devkit", "ref": "stable" },
         "autoUpdate": true
       }
     }
   }
   ```

2. Install both plugins:

   ```sh
   claude plugin install flow@devkit --scope user
   claude plugin install asd-ste100@devkit --scope user
   ```

`flow` needs no MCP server. Install other plugins and MCP servers at
project scope or local scope, and only in the repos that use them. A
user-scope install loads a plugin in every repo (see
[design section 5](design.html#project)).

## Start a new repo

The empty folder has no `.claude/settings.json`. Start the session with
the marketplace copy of `flow`:

```sh
claude --plugin-dir ~/.claude/plugins/marketplaces/devkit/plugins/flow
```

If `$CLAUDE_CONFIG_DIR` is set, use
`$CLAUDE_CONFIG_DIR/plugins/marketplaces/devkit/plugins/flow` in place of
the `~/.claude` path.

On a new machine, that folder can be missing. If the folder is not
there, clone devkit and use the clone:

```sh
git clone --depth 1 https://github.com/unibrain1/devkit.git /tmp/devkit
claude --plugin-dir /tmp/devkit/plugins/flow
```

1. Run `/flow:new-project`. It makes the repo from a family template. See
   [families.md](families.md).
2. Push `main`.
3. Add the repo in the [GitHub Apps](#github-apps). Then
   [set up the repo](#set-up-an-existing-repo).

## Set up an existing repo

1. Start Claude Code in the repo. If the repo has no
   `.claude/settings.json`, use the `--plugin-dir` line from
   [Start a new repo](#start-a-new-repo).
2. [Trust the project](#trust-the-project).
3. Run `/flow:setup`. It shows each step and asks for approval before it
   writes. It:
   - checks the machine tools with `flow-machine-check`;
   - creates `.claude/project.md` (see [project-md.md](project-md.md)), the
     flow block in CLAUDE.md, and the missing labels;
   - adds the missing [baseline](baseline.md) files and installs the
     pre-commit hook when the repo has `.pre-commit-config.yaml`;
   - copies `.claude/settings.json` from the template when the repo has
     none (see [settings-template.md](settings-template.md));
   - checks the user-level plugins, shows the update line when a plugin
     is missing or stale, and reports a project-level conflict (see
     [Install by hand](#install-by-hand));
   - sets the repo secret and the repo settings. See
     [GitHub Apps](#github-apps) and
     [Set the repo secret](#set-the-repo-secret).
4. [Reload the plugins](#reload-the-plugins).

## Trust the project

The first session in a repo shows a trust prompt for the project. Accept
it. Claude Code does not load the project plugins, hooks, and
`.claude/settings.json` until you accept. Claude cannot accept it for you.

## Reload the plugins

When `/flow:setup` ends, the new plugins are not loaded yet. Type
`/reload-plugins`. The plugins load after it. A command cannot do this for
you.

## GitHub Apps

Add the repo in each of these GitHub Apps, in the app's settings. An app
does not add a new repo by itself, and devkit has no script for this step.

- Semgrep. It runs the `semgrep-cloud-platform/scan` check.
- GitGuardian. It runs the `GitGuardian Security Checks` check.
- Claude. The Claude review and `@claude` workflows need it.

Add the repo in the apps before you run `/flow:setup`. `/flow:setup`
asks if it is done before it sets branch protection. A required check
waits for its app, and each merge waits until the app reports. See
[baseline.md](baseline.md#github-apps).

## Set the repo secret

The Claude workflows need the repo secret `CLAUDE_CODE_OAUTH_TOKEN`.

1. Run `claude setup-token`. It prints a Claude OAuth token. This is not
   a GitHub token.
2. Save the token in a 1Password item. Do items 1 and 2 before you run
   `/flow:setup`.
3. `/flow:setup` asks for the `op://` path of that item, for
   example `op://Vault/Item/field`. Give the path of the item that holds
   the `claude setup-token` output. After you approve, it sets the repo
   secret. The token does not show on the screen or go into a file.

See [ci-workflows.md](ci-workflows.md) for what the secret does.

## Check the install

1. Run `/flow:setup --check`. It shows each result and changes nothing.
   No step must stay open.
2. Run one `/flow:` command, for example `/flow:new-issue`. If the
   command runs, the install works.

### Local config drift

In a repo with `.claude/project.md`, the SessionStart hook also runs
`flow-local-drift`. The script only reads files. It finds:

- A settings file with more than 100 `permissions.allow` rules. It reads
  `.claude/settings.json`, `.claude/settings.local.json`, and the user
  `settings.json`.
- An MCP server that runs `npx` with a package that has no version. A
  tag such as `@latest` or `@next` is not a version. It reads `.mcp.json`
  and `.claude.json`.
- A `projects` entry in `.claude.json` for a folder that does not exist.
  It skips paths under `/Volumes/`, because an unmounted disk is not
  drift.

`.claude.json` is in `$CLAUDE_CONFIG_DIR` when that variable is set, else
in your home folder. The hook adds one part with the counts to its one
`flow:` line. Run `flow-local-drift` to see each finding. The output never
holds an `env` value or a header. Remove the old rules, pin the package
version, or remove the old entry, then start a new session.

## Install by hand

Use these steps only when you cannot run `/flow:setup`.

Install the pre-commit hook in each clone. The framework does not run
until you do. In the repo root, which must have a
`.pre-commit-config.yaml`, run:

```sh
pre-commit install
```

Install both plugins at user scope. See
[Choose the plugins](#choose-the-plugins). A missing or stale plugin
loads an old version or no version. `/flow:setup` checks this. It runs
`flow-plugins --status`, shows the update line, and runs it after your
approval. The SessionStart hook and the version gate of each command
also report a missing or stale plugin.

The update line is one command chain:

```sh
claude plugin marketplace update devkit && claude plugin uninstall flow@devkit --scope user && claude plugin install flow@devkit --scope user
```

When `asd-ste100@devkit` is also stale, the chain adds its uninstall and
install in the same way. The line reinstalls a stale plugin, because
`claude plugin update` misses a new SHA when the version label stays the
same. If only the running copy is old and the
install is current, the fix is `restart the session`.

A repo must not set the marketplace entry, a `ref`, or these plugins. If
it does, `flow-plugins` prints a `conflict` line with the exact fix.
`/flow:setup` reports the conflict and does not edit the file. Remove
these keys from the repo's `.claude/settings.json`, or run the `fix:`
command that the line prints:

- `extraKnownMarketplaces.devkit`
- `enabledPlugins` keys `flow@devkit` and `asd-ste100@devkit`

A project-level or local-level install of these plugins is also a
conflict. Uninstall it with the scope that the line names.

## Move to the user-level model

This is a one-time move for the repos that used flow before v1.7.0
(December 2026). Delete this section when each repo has moved. A repo
that has the old project-level keys moves after
`/flow:release-milestone v1.7.0` moves `stable` to v1.7.0. Do the
one-time machine step in
[Choose the plugins](#choose-the-plugins) first. Then move the repos in
this order:

1. `devkit-sandbox`
2. `devkit`
3. One low-risk repo
4. The rest

For each repo:

1. Make a branch in a separate worktree. Do not switch the checkout,
   because another session can run there. Start Claude Code in the
   worktree. Do steps 2 to 7 there.
2. Remove the project-level keys. Use the `fix:` command that
   `flow-plugins --status` or `/flow:setup --check` prints, or edit
   `.claude/settings.json` by hand. A repo that pins a tag (Registry, in
   December 2026) removes its entry in the same step.
3. Run `/flow:setup`. It updates the flow block in `CLAUDE.md` and adds
   the missing baseline files.
   It never changes a baseline file that exists.
4. Pin each devkit caller that uses `@main` to the commit SHA of the
   latest devkit release, with the tag in a comment. This is the pin of
   the template callers on devkit `main`. `/flow:setup` does not do this.
   Check these baseline callers:
   `claude-code-review.yml`, `claude.yml`, and `secrets-scan.yml`.
   Then check the other workflow files, for example `ci.yml`. Get the tag
   and its SHA:

   ```sh
   gh release view -R unibrain1/devkit --json tagName --jq .tagName
   gh api repos/unibrain1/devkit/commits/<tag> --jq .sha
   ```

   `flow-template --pin <sha> <tag>` sets the pin in all the files.
   Do not copy the pin from the installed plugin. Its templates can pin the
   release before the latest one.
   `devkit-sandbox` is the exception: it keeps `@main` to test changes.
   See the [devkit pin rule](ci-workflows.md#devkit-pin-rule).
5. Read each release job. Find each action that the default `exclude`
   list of `dependabot-automerge.yml` does not name. Such an action can
   get a secret, for example a registry token. Remove the step, or set
   the `exclude:` input in the caller. The input replaces the default
   list, so keep the default names in it.
6. Commit the change on the branch.
7. Run `/flow:setup --check`. No `conflict` or `flow:` line must stay.
   A baseline file that is `different` for a good reason can stay, for
   example a caller with an `exclude:` input.
8. Merge the PR at a milestone boundary of the repo. Then update the
   checkout from `main`.
9. Remove the project-scope plugin records. Run these commands in the
   checkout, not in the worktree. The record holds the path of the
   checkout, so the command fails in a worktree:

   ```sh
   claude plugin uninstall flow@devkit --scope project
   claude plugin uninstall asd-ste100@devkit --scope project
   ```

   If a command says that the plugin is not installed in project scope,
   there is no record to remove.
10. Open a new session in the checkout. Check that no `flow:` line prints.

The first step, in `devkit-sandbox`, also checks two facts:

- A user-level `extraKnownMarketplaces` entry with `ref: stable` works
  from `~/.claude/settings.json`.
- The update line picks up the new SHA.

If one check fails, stop the rollout and open an issue.

devkit keeps no marketplace entry in its own `.claude/settings.json`. A
session in devkit still starts with `claude --plugin-dir plugins/flow`.
The local copy wins over the installed one.

## Work on devkit

To change devkit itself, see
[Work on devkit with flow](../README.md#work-on-devkit-with-flow) in the
README. A contributor does not install `flow` from the marketplace.
