# Every-repo baseline

The baseline is a set of files that every repo gets, for any stack. It
holds the checks that do not depend on the language or the framework. The
files are in `plugins/flow/templates/baseline/`. A path in that folder is
the path in the target repo.

A family template layers on the baseline. A target repo gets the
baseline files first, then the family files. A family file at a baseline
path replaces the baseline file and keeps its content. See
[families.md](families.md). `/flow:setup` adds the missing baseline files
to a repo that has no family template. Stack checks stay in the family
template or in the project.

## Files

| File | What it does |
| --- | --- |
| `.pre-commit-config.yaml` | The pre-commit framework hooks. File checks from `pre-commit/pre-commit-hooks`: trailing-whitespace, end-of-file-fixer, check-yaml, check-json, check-merge-conflict, check-added-large-files. markdownlint from `DavidAnson/markdownlint-cli2`. gitleaks from `gitleaks/gitleaks`, on the staged files. Each hook pins a release tag in `rev:`. A commented `test_quick` block. |
| `.github/workflows/claude-code-review.yml` | The caller of `claude-review.yml`, with its `permissions:` block. |
| `.github/workflows/claude.yml` | The caller of `claude.yml`, with its `permissions:` block. |
| `.github/workflows/secrets-scan.yml` | The caller of `secrets-scan.yml`, with its `permissions:` block (`contents: read`). The job ID is `secrets-scan`, so the check name is `secrets-scan / trufflehog`. |
| `.github/workflows/dependabot-automerge.yml` | The caller of `dependabot-automerge.yml`. The job ID is `dependabot-automerge`. It merges a Dependabot PR after each required check passes. It never merges an update of `unibrain1/devkit`, `anthropics/claude-code-action`, `trufflesecurity/trufflehog`, `dependabot/fetch-metadata`, or a `docker/*` action. |
| `.github/dependabot.yml` | Dependabot for the `github-actions` ecosystem, weekly, with the commit prefix `chore(deps):`. Each entry has `cooldown` with `default-days: 7`: Dependabot waits 7 days after a release before it opens a PR, so that a bad or compromised release can be found first. The cooldown has `exclude: ["unibrain1/*"]`, so Dependabot opens the devkit bump PR at the next weekly run after a devkit release. The `github-actions` entry has a `devkit` group, so that PR is not in the PR of the other action updates. A family override keeps the cooldown in each entry that it adds. |

The four callers are the examples in [ci-workflows.md](ci-workflows.md).
Each caller is pinned to the commit SHA of a devkit release tag, with the
tag in a comment. See the [devkit pin rule](ci-workflows.md#devkit-pin-rule).
`flow-baseline --status` shows a repo with another pin as `different`.

The hook revs stay pinned until a person changes them. No tool updates
them.

## Turn on the hooks

The pre-commit framework does not run until each clone installs it.
`/flow:setup` installs the hook after your approval. For a new clone and for
the steps by hand, see [install.md](install.md).

## The `test_quick` slot

`.pre-commit-config.yaml` has a commented `repo: local` block for the
project's fast tests. The block is off. To turn it on, a family template
or the user removes the first `#` mark from each line from
`- repo: local` to the `stages` line. Then they replace the `entry:`
placeholder with the command in the `test_quick` key of
`.claude/project.md`.

If `test_quick` takes more than about 20 seconds, the repo moves it to
pre-push. Remove the second `#` mark from the `stages: [pre-push]` line
too. Then run `pre-commit install --hook-type pre-push`. A slow hook on
each commit makes people skip the hooks.

## Secret scans

Every repo runs `secrets-scan.yml`. trufflehog keeps its default
`--only-verified`, so it reports only a secret that it can verify. The
caller sets no `extra_args`.

A public repo also turns on secret scanning and push protection in its
settings. GitHub gives both at no cost to a public repo. In a public repo,
trufflehog and push protection both run.

### False alarms

When a scanner fails a PR for a value that is not a secret, do these steps:

- **GitGuardian.** Open the incident from the link in the
  `gitguardian[bot]` comment on the PR. Select **Ignore** and give the
  reason, for example "False positive" or "Test credential". Then run the
  `GitGuardian Security Checks` check again, or push a new commit. The PR
  has no skip button, so the dashboard is the only path.
- **GitGuardian, a false alarm that comes back.** Add a rule in the
  workspace settings, under Secrets: **Filepath exclusions** (for example a
  folder of test fixtures) or **Pattern exclusions** (one known fake
  value). A rule applies to all repos in the workspace, so keep it narrow.
- **trufflehog.** Add the comment `trufflehog:ignore` on the line of the
  value, for example `api_key = "abc123"  # trufflehog:ignore`. With
  `--only-verified`, trufflehog fails only for a secret that is live now.
  So a trufflehog failure is almost always a real secret: revoke and
  rotate it. Do not ignore it.

## Needed checks

These checks must pass before a merge:

- `secrets-scan / trufflehog`
- `semgrep-cloud-platform/scan`
- `GitGuardian Security Checks`

The project adds its own stack checks to the list.

## Merge gate rule

The merge gate makes a merge stop when a needed check did not pass:

- **Private repo:** list the needed checks in the `required_checks` key of
  `.claude/project.md`. See [project-md.md](project-md.md). Branch
  protection is not available for a private repo on GitHub Free, so
  `ship-issue`, `finish-issue`, and `release-milestone` do the check.
- **Public repo:** use branch protection on `main`, with the needed
  checks as required status checks.

Write each name as `gh pr checks --json name` prints it.

## GitHub Apps

Each repo needs these GitHub Apps:

- **Semgrep.** It runs the `semgrep-cloud-platform/scan` check. The
  Semgrep Block policy makes this check fail when a PR adds a Critical or
  High finding with High confidence. The check stops a merge only when it
  is a needed check (see "Merge gate rule").
- **GitGuardian.** It scans each push and each PR for secrets, and runs
  the `GitGuardian Security Checks` check. It posts a comment on the PR
  with the type, file, commit, and line of each secret. The workspace
  setting (Settings → Integrations → GitHub → Check runs) must be
  "Blocking pull request (Failed on GitHub)", with the skip action buttons
  off. In the "Non-blocking" mode the check ends as `neutral`, and GitHub
  branch protection counts `neutral` as a pass.

An app does not add a new repo automatically. The owner adds each repo in each
app, in the app's settings.

The Claude callers also need these items:

- **The Claude GitHub App.** Install it on the repo.
- **The `CLAUDE_CODE_OAUTH_TOKEN` repo secret.** The callers need it. See
  [ci-workflows.md](ci-workflows.md).

Claude does not review the PR that adds `claude-code-review.yml`, because
the caller is not on `main` yet. See the
[main-match rule](design.html#main-match).

## Add the baseline to a repo

`/flow:setup` adds the missing baseline files:

1. It runs `flow-baseline --status`. The script prints one line for each
   baseline file: `missing <path>`, `same <path>`, or `different <path>`.
2. It shows the missing files and asks for approval.
3. After approval, it runs `flow-baseline --apply <path>...` to copy them.

`/flow:setup` adds only missing files. A different file is reported, never
changed. Compare it with the template and merge by hand if you want the
change.

For the machine tools, the GitHub Apps, the secret, and the repo settings, see
[install.md](install.md).
