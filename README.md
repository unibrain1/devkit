# devkit

Shared Claude Code workflow and CI for the unibrain1 projects.

This repo will hold:

- `plugins/flow/` — the `flow` Claude Code plugin: milestone and issue
  commands, generic agents, workflow scripts in `bin/`, and guard hooks.
- `.github/workflows/` — reusable CI workflows that project repos call. See
  [docs/ci-workflows.md](docs/ci-workflows.md).
- `plugins/brain/` — the `brain` plugin for Claude Code (see
  [Brain plugin](#brain-plugin)), and in `skills/` the skills for the
  Claude desktop and phone apps. Upload each skill as a `.skill` file at
  claude.ai → Settings → Plugins → Add. Accept the overwrite of the skill
  that has the same name. claude.ai sets its own version number.

## Brain plugin

The `brain` plugin gives Claude Code the commands `/brain:wrap`,
`/brain:pickup`, and `/brain:tidy`, and the `baalda-vault` skill. The
commands read the skill files from the plugin folder, so a wrap makes no
`gh api` call. Install it at user scope only. Projects do not turn it on.

1. Type `/plugin install brain@devkit`, and choose user scope.
2. If the old wrappers exist, delete them:
   `rm -rf ~/.claude/skills/wrap ~/.claude/skills/pickup ~/.claude/skills/tidy`.
3. Type `/reload-plugins`. Then check that `/brain:wrap` shows in the `/`
   menu.
4. For the desktop and phone apps, upload the new `baalda-vault.skill`
   (see [Brain skill files](#brain-skill-files)).

## Brain skill files

Each push to `main` that changes `plugins/brain/skills/` runs
`release-skills.yml`. It replaces the release `skills-latest` with one
`.skill` file for each skill. A `.skill` file is a zip file. The claude.ai
upload refuses the `.zip` extension. Get the files:

```sh
gh release download skills-latest -R unibrain1/devkit -p '*.skill' --clobber
```

To build them locally, run `.github/scripts/package-skills.sh`. It writes
`dist/<skill>.skill`, and git ignores `dist/`. The script first checks the
claude.ai upload rules, for example no `<` or `>` in the description.

The design is in [docs/design.html](docs/design.html). The repo is in
rollout phase 1 (build). Do not use it in a project before tag `v0.1.0`.

## Install

Do not run `/plugin marketplace add unibrain1/devkit`. It writes a
`devkit` entry with no `ref` in `~/.claude/settings.json`. That entry
follows `main`, not `stable`.

The machine has one `devkit` entry on the `stable` branch, and `flow`
installs at user level. A repo has no entry. The install steps for a new
machine and a new repo are in
[docs/install.md](docs/install.md).

## Work on devkit with flow

devkit does not install `flow` from the marketplace. Start each devkit
session with the working copy:

```sh
claude --plugin-dir plugins/flow
```

Then the session runs the flow code on your branch. The local copy wins
over the installed one. devkit has no marketplace entry in its own
`.claude/settings.json`.

The facts for the flow commands are in
[.claude/project.md](.claude/project.md).

## Tests and lint

```sh
bash tests/run.sh
```

The runner runs test files in parallel. `TESTS_JOBS=N` sets the job count
(default: CPU count, at most 8). Use `TESTS_JOBS=1` to run the files one at a
time when you debug a failure.

CI (`.github/workflows/self-test.yml`) also runs shellcheck, actionlint,
yamllint, markdownlint, a JSON check, a check that each action is pinned to
a full commit SHA, `claude plugin validate`, and
`.github/scripts/lint-flow-text.sh`. That script checks the flow command,
agent and skill text for drift. The rules are in
[docs/command-conventions.md](docs/command-conventions.md#text-lint).
CI uses shellcheck 0.12.0.
Install the same version locally, so local lint and CI lint give the same
findings. Check it with `shellcheck --version`.

Branch protection on `main` requires the jobs `lint` and
`test (ubuntu-24.04)`. CI has no macOS job. The scripts need bash 5. On the
Mac, install bash with Homebrew and put it first in `PATH`, because
`/bin/bash` is bash 3.2.

## Contributing

After the first commit, every change goes to `main` through a pull request.

## License

MIT. See [LICENSE](LICENSE). Third-party plugins in the marketplace keep
their own licenses. See [docs/sources.md](docs/sources.md).
