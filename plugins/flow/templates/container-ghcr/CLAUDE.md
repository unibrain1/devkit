# CLAUDE.md — {{app_name}}

## Project Overview

{{app_description}}

The repo builds a container image and pushes it to GHCR (`ghcr.io`). The
repo uses the devkit `container-ghcr` template.

| Command | What it does |
| --- | --- |
| `{{test}}` | Runs all the tests. |
| `{{test_quick}}` | Runs the fast tests. The pre-commit hook runs it at each commit. |
| `{{lint}}` | Runs the linter. |

## Deployment

`.github/workflows/container-image.yml` lints the Dockerfile with
hadolint and builds the image. The tags come from the event:

| Event | Image tags |
| --- | --- |
| A PR | None by default. With `push-pr-image`, `sha-<40 hex>`. |
| A push to `main` | `edge` and `sha-<40 hex>`. |
| A published release `vX.Y.Z` | `X.Y.Z`, `X.Y`, and `latest`. |
| A published pre-release `vX.Y.Z-rc.N` | `X.Y.Z-rc.N` only. |
| A tag push | None. |

`latest` moves only for the highest stable version. `X.Y` moves only for
the highest version of its line. The release tag must point to a commit on
`main`.

The host pins an exact `X.Y.Z`. It never pulls `latest`, `edge`, a `sha-`
tag, or `main`. Thus only a change of the pin changes what the host runs.

Each build gets the build args `VERSION`, `REVISION`, and `CREATED`.
The job runs the smoke test `scripts/smoke-test.sh` when the file exists.

A hotfix publishes a patch release, for example `v1.2.4`. The release
publishes the image. Then change the pin on the host to `1.2.4`.

GitHub CI (`.github/workflows/ci.yml`) runs the lint and the tests of the
app.

## Key Conventions

- Keep secrets in `.env` files. Git ignores them, and `.dockerignore`
  keeps them out of the image. Commit only `.env.example`.
- Write plan files in `docs/plans/`. Git ignores that folder.
- Run `pre-commit install` one time in each clone. The hadolint hook needs
  Docker.

## Never Do

- Do not read, change, or commit an `.env` file.
- Do not put a secret in the image or in a build argument.
- Do not point the host at `latest`, `edge`, a `sha-` tag, or `main`.
- Do not push to `main` directly. Use a PR.

<!-- flow:begin rev 5 -->
## Developer workflow (flow)

Branches: `main` ← `milestone/vX.Y.Z` ← `issue/NNN-slug`. One PR for each
issue, to the milestone branch. A hotfix branches from `main` (the
`flow:hotfix` skill).

```text
/flow:plan-milestone → /flow:start-milestone
  per issue: /flow:start-issue → /flow:execute-plan → /flow:review-pr → /flow:ship-issue
/flow:finish-milestone → /flow:ship-milestone
```

Hand-offs: start the next command through the Skill tool only when both
commands declare the same `model:`. Otherwise, tell the user to type it.
At an issue or milestone boundary, recommend `/clear` first. Between
commands of one issue, do not recommend `/clear`.

Commit messages: the first line is a short summary, in the imperative, of
exactly what changed. Then a blank line, then why it changed and the
context. Add one line that names anything you could not verify. Never write
"fix bug" or "update code".

Project facts for these commands are in `.claude/project.md`. The full
method is in the `flow:workflow` skill.
<!-- flow:end -->
