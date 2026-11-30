# Install flow

This guide takes you from a new machine to a working `/flow:` command. It
is the one place for the install steps. The other docs link here.

Do not run `/plugin marketplace add unibrain1/devkit`. It writes a
`devkit` entry with no `ref` in `~/.claude/settings.json`, and then
`/plugin` fails in each project that sets a `ref`.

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

A flow repo needs two plugins, both at project scope:

- `flow@devkit`, the shared workflow.
- `asd-ste100@devkit`, the writing skill.

Do not add an MCP server. Install other plugins and MCP servers at
project scope or local scope, and only in the repos that use them. A
user-scope install loads a plugin in every repo (see
[design section 5](design.html#project)). If `/plugin` shows `flow` at
user scope, uninstall it there.

The `/flow:setup` command installs both plugins after your approval.

## Start a new repo

The empty folder has no `.claude/settings.json`. Start the session with
the marketplace copy of `flow`:

```sh
claude --plugin-dir ~/.claude/plugins/marketplaces/devkit/plugins/flow
```

If `$CLAUDE_CONFIG_DIR` is set, use
`$CLAUDE_CONFIG_DIR/plugins/marketplaces/devkit/plugins/flow` in place of
the `~/.claude` path.

On a new machine, that folder does not exist yet. Claude Code makes it
only when it opens a trusted repo whose `.claude/settings.json` lists the
`devkit` marketplace. If the folder is not there, clone devkit and use the
clone:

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
     pre-commit hook;
   - copies `.claude/settings.json` from the template when the repo has
     none (see [settings-template.md](settings-template.md));
   - installs or updates the enabled plugins at project scope;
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
does not add a new repo by itself, and no API does it for a person.

- Semgrep. It runs the `semgrep-cloud-platform/scan` check.
- GitGuardian. It runs the `GitGuardian Security Checks` check.
- Claude. The Claude review and `@claude` workflows need it.

Do this step before you run `/flow:setup`. `/flow:setup` asks if it is
done before it sets branch protection. A required check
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

## Install by hand

Use these steps only when you cannot run `/flow:setup`.

Install both plugins in `enabledPlugins` at project scope. An enabled
plugin that is not installed does not load, and a stale plugin loads an
old version. `/flow:setup` checks this. It runs `flow-plugins --status`,
shows the fix command for each missing or stale plugin, and runs it
after your approval. The SessionStart hook also reports a missing or
stale plugin. If you cannot run `/flow:setup`, install the plugins with
these commands:

```sh
claude plugin install flow@devkit --scope project
claude plugin install asd-ste100@devkit --scope project
```

The update command keeps the scope of the install that
`flow-plugins` finds: `--scope project`, `--scope local`, or
`--scope user`. If only the running copy is old and the install is
current, the fix is `restart the session`.

Claude Code keeps one checkout for each marketplace. The last project
that opens sets its `ref`. If this repo's `ref` is not the `ref` of that
checkout (for example, Registry pins a tag and another repo uses
`main`), `flow-plugins` prints `unknown` for the plugin and the reason
on stderr. It cannot know the expected version then.

If `/plugin` shows
`flow` at user scope, uninstall it there. A user-scope install loads
`flow` in every repo, and a `ref` change in another project can leave it
with no cache (design section 5). For a stale `flow` at user scope,
`/flow:setup` does not show the update command. It shows
`claude plugin uninstall flow@devkit --scope user` and
`claude plugin install flow@devkit --scope project` in its place.

Check `.claude/settings.json` after the installs. `/flow:setup` runs
this compare after its installs. The install writes the file again in
its own key order, also when `enabledPlugins` already has the plugin.
If only the key order changed, discard the change. First run
`git cat-file -e HEAD:.claude/settings.json`. If it does not exit 0,
`HEAD` has no copy of the file, and there is nothing to compare.
Then run this compare:

```sh
if tmp="$(mktemp -d)" &&
  git show HEAD:.claude/settings.json > "$tmp/head.raw" &&
  jq -S . "$tmp/head.raw" > "$tmp/head.json" &&
  jq -S . .claude/settings.json > "$tmp/work.json"; then
  if cmp -s "$tmp/head.json" "$tmp/work.json"; then
    git checkout -- .claude/settings.json
  else
    diff "$tmp/head.json" "$tmp/work.json"
  fi
else
  echo "compare failed: .claude/settings.json not changed" >&2
fi
rm -rf "$tmp"
```

Each `jq -S` writes the content with sorted keys to a temp file. The
`git checkout` runs only when both `jq` commands exit 0 and the two
files are equal. Do not use `diff <(...)` for this compare. A process
substitution hides a failed `jq`. Then both sides are empty, `diff`
exits 0, and `git checkout` discards a real change.

## Work on devkit

To change devkit itself, see
[Work on devkit with flow](../README.md#work-on-devkit-with-flow) in the
README. A contributor does not install `flow` from the marketplace.
