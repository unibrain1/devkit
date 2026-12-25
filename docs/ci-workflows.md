# Reusable CI workflows

devkit holds reusable GitHub Actions workflows. A project repo calls one
with its own small caller file.

Each caller job must grant the permissions that the shared jobs need, as in
the examples below. A new repo gives the workflow token read access only,
and a called job cannot get more than its caller. Without the block, the
run fails at startup with "This run likely failed because of a workflow
file issue". The `node-site.yml` and `secrets-scan.yml` callers need only
read access, but they set `contents: read` too. The block gives the token
least privilege, and CodeQL flags a caller job with no block.
`flow-devkit-pins --bump` also reports `manual` for a job with no block. See
[design section 6](design.html#ci) for the shared-CI design and
[section 8](design.html#main-match) for the main-match rule that every caller must follow.

Every repo gets the `claude-review.yml`, `claude.yml`,
`secrets-scan.yml`, and `dependabot-automerge.yml` callers from the baseline. See
[baseline.md](baseline.md).

## Devkit pin rule

Every repo pins each devkit caller to the full commit SHA of a release
tag, with the tag in a comment:

```yaml
uses: unibrain1/devkit/.github/workflows/claude.yml@e4b9310e97a0cc666f23dbc5f279efe99f9f6f45 # v1.11.0
```

No repo uses `@main`. A push to devkit `main` must not change CI code that
runs with the secrets of each repo. Each change arrives as a PR in that repo.
`devkit-sandbox` is the exception: it keeps `@main` to test changes.

Dependabot opens the bump PR at the next weekly run after a devkit release.
The `github-actions` cooldown in the template `dependabot.yml` has
`exclude: ["unibrain1/*"]`, so the 7-day wait does not apply to devkit. The
devkit `dependabot.yml` also reads the template workflow folders, so each
devkit tag opens one PR that moves the template pin. Step 8.5 of
`/flow:ship-milestone` opens a `devkit-pin` PR for the same pin. Close the
Dependabot PR when the `devkit-pin` PR is open.
The `github-actions` entry has a `devkit` group (`unibrain1/devkit*`) before
the `actions` group. The devkit pin PR is then not in the PR of the other
action updates, which a person can merge at any time.

The SHA pin stays. A `@stable` ref is rejected. A
move of `stable` would change CI code that runs with the secrets of each
repo, with no PR in that repo.

The template pin lags one release by design, because a release cannot hold
the SHA of its own tag. After Step 8 of `/flow:ship-milestone`,
Step 8.5 runs `flow-devkit-pins --templates <tag>`. It opens one devkit PR
that moves the template pins to the new tag.

The same step runs `flow-devkit-pins --bump <tag>`. It runs only when a
reusable workflow changed since the previous tag. It opens a PR in each
caller repo that has an old pin. The PR also adds each job permission that
the new workflow asks for and the caller job lacks. If a caller job has no
`permissions` block, or has a `devkit` line or another form that the script
cannot read, the script reports `manual` for it and changes nothing. A CRLF caller file that
has a pin to move is also `manual`. Dependabot still opens its weekly PR as a
fallback.

A bump PR changes only workflow files, so the review Gate passes it with a
warning and no model reads it. A green check on a `devkit-pin` PR is not a
review. Read each `WRITE:` line in the PR body before the merge.

Rules of the bump:

- The check looks only at reusable workflow files in `.github/workflows`. A
  change to a script or an action that they use does not trigger a bump.
- The previous tag is the newest milestone tag (patch 0) below the new tag.
  A hotfix that changed a reusable workflow still counts. A hotfix tag is
  never the previous tag: the bump to v1.10.0 compared with v1.9.0, not with
  v1.9.1.
- Origin must have the tag at the same commit. If not, the script exits 2.
- An `exists` line with no open PR, and a `manual` line, need hand work.
  Merge or delete the branch, or edit the caller by hand.
- After a failed write, the script deletes its partial branch. If it cannot,
  it says so, and you delete the branch by hand. A branch from an earlier run
  with no open PR gives `exists` and exit 1.
- The bump commits are not signed, because the script writes them through the
  GitHub API. A repo whose base branch requires signed commits blocks the PR.
  See [Sign a bump PR](#sign-a-bump-pr).

### Sign a bump PR

Use this for a repo that requires signed commits. The steps replace the
unsigned commits of the PR branch with one signed commit. Run them in a clone
of that repo, all in the same shell. Put the PR branch, the base branch, and
the PR title in place of `<pr-branch>`, `<base>`, and `<title>`.

First, make a temporary worktree and read what you are about to sign:

```bash
git fetch origin &&
  old="$(git rev-parse origin/<pr-branch>)" &&
  dir="$(mktemp -d)" &&
  git worktree add --detach "$dir" "$old" &&
  git log origin/<base>.."$old" &&
  git diff origin/<base>..."$old"
```

Stop if the log holds a commit that the script did not make, or if the diff
holds a change other than the pin lines and the permissions that the PR body
names. Your signature covers all of it.

Then sign and push. Each step runs only when the step before it passed, so
an unsigned commit is not pushed. The push fails if the branch moved after
you read it.

```bash
git -C "${dir:?}" reset --soft "$(git merge-base origin/<base> "$old")" &&
  git -C "$dir" commit -S -m "<title>" &&
  git -C "$dir" cat-file commit HEAD | grep -q '^gpgsig' &&
  git -C "$dir" push --force-with-lease=<pr-branch>:"$old" origin HEAD:<pr-branch>
```

The PR must then show the commit as Verified. If it does not, add your
signing key to your GitHub account. Last, remove the worktree:

```bash
git worktree remove --force "${dir:?}"
```

These PRs carry the label `devkit-pin`. `/flow:deps` lists them and merges
them at a milestone boundary, on the answer of the owner. The command does
not check the boundary. It finds only the PRs of the account of the user,
because the search uses `--author @me`. Dependabot can open a PR for the
same tag. Close that PR when the `devkit-pin` PR is open.

A person merges a PR that moves the devkit pin only at a milestone boundary.
That is after `/flow:ship-milestone` and before `/flow:start-milestone`.
A caller edit on `main` in the middle of a milestone makes the review gate
fail on each open milestone and issue PR (main-match rule). In a repo with no
milestone branches, merge it when no other PR is open. Or update the open
branches from `main` after the merge. See
[design section 7](design.html#updates).

Dependabot PRs get no Claude review, because Dependabot runs have no
`CLAUDE_CODE_OAUTH_TOKEN`. A PR that changes `claude-code-review.yml` also
gets no Claude review (main-match rule). Auto-merge never merges an update
of `unibrain1/devkit`: the `exclude` input of `dependabot-automerge.yml`
holds it.

`/flow:new-project` pins the latest release with `flow-template --pin`.
`flow-baseline --status` shows a repo with another pin as `different`. That
line is advice only. `/flow:setup` never overwrites the file.

`.github/scripts/check-action-pins.sh` accepts these devkit refs. The rule
for repos is the SHA pin. The script also accepts `@main` and a tag,
because `devkit-sandbox` points its caller at a devkit branch to test a
change:

- `unibrain1/devkit/.github/workflows/<file>.yml@main`
- `unibrain1/devkit/.github/workflows/<file>.yml@vX.Y.Z`, with all three
  numbers

A full commit SHA also passes. Another devkit path, a look-alike owner or
repo, another branch, and a short tag such as `@v1` or `@v1.4` fail. A
third-party action still needs a full 40-character commit SHA, with the
version in a comment.

## `claude-review.yml`

A Claude Code review on a pull request, and on demand from a comment.

### Jobs

| Job ID | Runs for |
| --- | --- |
| `pr-to-milestone-review` | Every push to a PR into a milestone branch, or an ad hoc PR straight to the default branch. Also `workflow_dispatch`. A `[skip-review]` or `[WIP]` title fails the job. A Dependabot PR is skipped. An unrelated label runs the job, and the job copies the last result or does the review (see the label row below). |
| `milestone-review` | A milestone PR into the default branch, on open, ready for review, or the `deep-review` label. A draft, a `[skip-review]` or `[WIP]` title, and a push fail the job. Each other label runs the job, and the job copies the last result or does the review (see the label row below). |
| `comment-deep-review` | A `@claude deep-review` comment from the repo owner (OWNER), an org member (MEMBER), or a collaborator (COLLABORATOR). |

### Skipped reviews and limits

GitHub counts a skipped job as a pass for a required check (issue #86). So
a case that must not pass does not skip in the job `if:`. The job runs, and
an early step, `Stop a skipped review`, fails it with a message that says
what to do:

| Case | Job | Result |
| --- | --- | --- |
| `[skip-review]` in the PR title | `pr-to-milestone-review`, `milestone-review` | The check fails. Remove the tag, then push. For a milestone PR, add the `deep-review` label. |
| `[WIP]` in the PR title | `pr-to-milestone-review`, `milestone-review` | The check fails. Remove the tag, then push. For a milestone PR, add the `deep-review` label instead of a push. |
| A draft PR | `milestone-review` | The check fails. Mark the PR ready for review. |
| A push to a milestone PR (`synchronize`) | `milestone-review` | The check fails for the new head. No deep review runs on a push, because it uses the milestone model each time. Add the `deep-review` label to review the head. If the label is on the PR, remove it and add it again. |
| A label event | `pr-to-milestone-review`, `milestone-review` | The `person-reviewed` label, and `deep-review` on a milestone PR, run the review. For another label (an unrelated label), `Check the last review` runs after the stop steps and `Check extra_allowed_tools` (issue #269). That step copies the result of the newest completed run of the job on the head, and ignores skipped and cancelled runs: the check passes only when that run passed, and no model review starts. With no such run, the label run does the full review itself (issue #331). A re-run of a label run also does the full review. A failed lookup fails the check. In `pr-to-milestone-review`, a label other than `person-reviewed` on a Dependabot PR is skipped. |
| A Dependabot PR | `pr-to-milestone-review` | The job is skipped. This is the stated way to pass. Dependabot runs have no `CLAUDE_CODE_OAUTH_TOKEN`, so no review can run. |

An unrelated label must not skip the job. Each label event makes a new check
run of each job on the head, and the check rollup shows only the newest run
of a name. A skipped run would hide a failed run, and GitHub counts the skip
as a pass. `Check the last review` reads the check runs, so the two jobs and
each caller job need `checks: read`. A caller that does not grant it fails at
startup. The bump PR of `flow-devkit-pins` adds it to the caller job when
the job has a `permissions` block. Otherwise the repo is reported `manual`. A
Dependabot bump to v1.10.0 or later needs it by hand.
A failed lookup run is a completed run too, so the next unrelated label
copies its result. To end a copied failure, re-run the last run that did a
review, or push a new commit. For a milestone PR, add the `deep-review`
label in place of a push.

**Accepted risk.** A cancelled review run does not count, so an older pass can
stay. This occurs when a head passed, a later `deep-review` run on that head is
cancelled, and then an unrelated label arrives. The label run copies the older
pass, and the requested review gave no result. A rule that fails on each
cancelled run can fail a label run when no review failed. To get the review,
re-run the cancelled run, or remove the `deep-review` label and add it again.

A label run does the review because the `opened` run and the `labeled` run
of a new PR share a concurrency group, and the label run can get the group
first. Then no earlier review exists, and the label run cannot wait for
one. A label run is green with no earlier review when it did the review. In
this race, an `opened` run that still waits then reviews the head again, and
the check shows the newest run.

The Gate can also pass with no model review, when the branch or its base
branch changed the review workflow. It does so for a PR that changes only
workflow files, on a label run and on the `opened` run. It also does so for
the `person-reviewed` label from a user who can write to the repo.

On a Dependabot PR, `pr-to-milestone-review` skips an unrelated label. A
person can push to a Dependabot PR and get a failed review. A later
unrelated label is skipped, so it can hide that failure. This risk is
accepted.

`comment-deep-review` runs only on `issue_comment`. Its check runs go to the
default branch, not to the PR head, so a label does not change its result.

`flow-verify-ci-review` exit 3 means the `[skip-review]` or `[WIP]` title. The check
fails for that PR, so `/flow:ship-issue` and `/flow:ship-milestone` stop.

Each review job has `timeout-minutes`: 30 for `pr-to-milestone-review`, and
45 for `milestone-review` and `comment-deep-review`. The `claude` job of
`claude.yml` has 30. Each review job has a `concurrency` group for the job
and the PR. In the two `pull_request` jobs, a push (`synchronize`) cancels
the running review of that PR. A label event, or a comment request in
`comment-deep-review`, waits and never cancels a running review. Only one
run can wait in a group, so a later waiting run replaces an earlier one.

### Files that the review did not read

Each review returns the field `unread_files`: each changed file that the
model did not read in full. A file counts as read when the model read its
whole diff or its whole content. The prompt says so. `Post review` rejects
output with no `unread_files` array. It adds one `important` finding for each
listed file ("Changed file not read"), so the verdict line has `important`
of 1 or more. A review that did not read a changed file never posts
`blocking=0 important=0`. The flow scripts treat `important` like
`blocking` only with `--include-important`. `/flow:ship-milestone` passes it. `/flow:ship-issue` does not, and it
reads the finding comment in its Step 5 instead. The `Gate` step still
fails only on `blocking`.

The list is the model's own report. The workflow does not check it against
the files that the model read.

### Inputs

| Input | Type | Default | Use |
| --- | --- | --- | --- |
| `pr_number` | string | none, not required | The PR to review, for a manual `workflow_dispatch` run. |
| `review_model` | string | `sonnet` | Model for `pr-to-milestone-review`. |
| `review_effort` | string | `medium` | Effort for `pr-to-milestone-review`. |
| `milestone_model` | string | `fable` | Model for `milestone-review` and `comment-deep-review`. |
| `extra_allowed_tools` | string | `""` | Comma-separated tools added to `--allowedTools` in each job. Each job fails at its "Check extra_allowed_tools" step when the list has a rule that reads PR comments, a git rule, or a bare `Read`, `Grep`, or `Glob`. The rejected forms are in "Comment trust". |
| `extra_instructions` | string | `""` | Text added to each prompt, under the heading "Project instructions". |

The model defaults are aliases. An alias resolves inside the Claude Code
version that the pinned `claude-code-action` installs. So a new model arrives
with an action pin bump. This applies to `claude.yml` too. To keep a fixed
model, set a full model ID in the input.

### Secret

| Secret | Required | Use |
| --- | --- | --- |
| `CLAUDE_CODE_OAUTH_TOKEN` | Yes | The Claude Code OAuth token for the review. |

### Caller example

```yaml
# .github/workflows/claude-code-review.yml
name: Claude Code Review
on:
  pull_request:
    types: [opened, synchronize, ready_for_review, labeled]
  issue_comment:
    types: [created]
  workflow_dispatch:
    inputs:
      pr_number:
        type: number
        required: false
jobs:
  claude-review:
    permissions:
      contents: read
      pull-requests: write
      issues: read
      checks: read
      id-token: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@e4b9310e97a0cc666f23dbc5f279efe99f9f6f45 # v1.11.0
    with:
      pr_number: ${{ inputs.pr_number }}
    secrets:
      CLAUDE_CODE_OAUTH_TOKEN: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
```

Name the caller file `.github/workflows/claude-code-review.yml` in every
project. The `flow` plugin scripts expect this name, and the self-
referential guard in `claude-review.yml` reads it from
`github.workflow_ref`.

`flow-review-workflow-files` prints the review workflow files of a project:
the caller on line 1, then each reusable workflow that the caller calls
from its own repo (`uses: ./`). claude-code-action compares each of these
files with the default branch. `flow-verify-ci-review` and
`/flow:ship-milestone` use this list to find a PR that cannot get a
review before it merges. `flow-verify-ci-review` compares the blob of each
file at the PR head with its blob on `main`. The "Check workflow match"
step compares with the default branch. A file that the PR does not change
can also be different, for example after an earlier PR changed it on the
milestone branch. For a mismatch, `flow-verify-ci-review` reads the blob at
the merge base of `main` and the head, as the CI step does. It then exits 4
with one of two texts:

- `requires a merge to main first` (edited): this branch or its base branch
  changed the file. No review can post before the change merges to `main`.
- `is an old copy` (stale): the head has the merge-base copy, and only
  `main` changed the file. The Gate fails. Update the PR branch after its
  base branch has the `main` copy.

`flow-verify-ci-review` also takes the recovery workflow name from line 1.

### Fork PRs

When a review job runs on a fork PR, it stops, and the job fails. A
person reviews a fork PR.

The jobs that resolve a PR number (`pr-to-milestone-review` and
`comment-deep-review`) stop in their `Resolve PR context` step. A
`workflow_dispatch` or `issue_comment` run has the secrets, also for a fork
PR. The fork could then run its own code with them, for example a hook in
its `.claude/settings.json`.

`milestone-review` stops in its first step, `Stop a fork PR` (issue #42). A
`pull_request` run from a fork gets no secrets, so the review cannot run.
Without the step, a fork PR with a `milestone/*` branch that edits the
caller file can get a green Gate. The self-referential guard can report
`edited`, and the Gate then passes only for a PR of workflow files
(see "When the caller file changes"). A check in the job `if:`
does not stop this, because GitHub counts a skipped job as a pass for a
required check. The step also stops when `gh` fails or gives a value that
is not `true` or `false`.

`pr-to-milestone-review` and `comment-deep-review` check out the head SHA
that they resolve at the start, not the moving PR ref.

### Bot actors

`claude-code-action` stops a run when the actor is a bot that its
`allowed_bots` input does not list. The three review jobs and `claude.yml`
list one bot: `github-actions[bot]`. There are two reasons:

- An upstream-sync PR needs a review from `pr-to-milestone-review`
  (issue #91).
- When the input has a value, the action writes no token to `.git/config`
  (issue #65). See "File reach of the review".

The rules are:

- `upstream-sync.yml` opens its PR with `GITHUB_TOKEN`, so
  `github-actions[bot]` is the actor. A person's **Approve and run
  workflows** click does not change the actor.
- Only workflows in the same repo act as `github-actions[bot]`. When a bot
  acts on a PR that a person opened, the action checks the write access of
  that person, so an outsider's fork PR gets no review.
- The value is never `*`. A test fails on `*`, on another bot, and on a
  missing value.
- The job `if:` still limits each job. `comment-deep-review` and `claude.yml`
  need text from an owner, a member, or a collaborator. `milestone-review`
  needs a `milestone/*` head branch, so an upstream-sync PR does not start it.
- Dependabot PRs stay skipped in the job `if:`. A Dependabot run gets only
  Dependabot secrets, so `CLAUDE_CODE_OAUTH_TOKEN` is empty there.

A caller repo gets the same value. In a caller, a `github-actions[bot]` PR
comes only from a workflow of that repo.

### Comment trust

Each review prompt reads the earlier PR comments before it reviews, so
that a settled finding does not come back. On a public repo, any GitHub
user can comment on a PR. A rebuttal from that user could make the reviewer
drop a valid finding (issue #30).

The model does not fetch the comments. In each review job, a
"Fetch PR context" step runs before the Claude step. It writes two files
to `$RUNNER_TEMP/pr-context/`:

- `pr.json` — the PR title, base branch, and head branch.
- `comments.jsonl` — the kept comments. Each comment line has a `role`
  field. A jq filter selects them.

The prompt tells the reviewer to read these files. The step gets the PR
number through `env`. It makes one `gh pr view` call and keeps the raw
JSON in a shell variable, not in a file, so the model cannot read the
untrusted comments. If the `gh` call fails, the step fails, and the review
does not run.

The jq filter is in the workflow-level `env:` key `TRUSTED_COMMENTS_JQ`, so
the three jobs use the same filter. The filter keeps some comments and
drops the rest. The code sets the `role` of each kept comment. A comment
author cannot set it.

```sh
printf '%s' "$RAW" | jq -c '
  def person: .authorAssociation == "OWNER"
    or .authorAssociation == "MEMBER"
    or .authorAssociation == "COLLABORATOR";
  def verdict: ((.body // "") | gsub("\r"; "")
    | (if endswith("\n") then .[:-1] else . end)
    | split("\n") | (last // ""))
    | test("^<!-- claude-review-verdict sha=[0123456789abcdef]{40} blocking=[0123456789]+ important=[0123456789]+ run=[0123456789]+ attempt=[0123456789]+ -->$");
  def role: if person then "person"
    elif .author.login == "github-actions" and verdict then "earlier-review"
    else null end;
  (.comments[] | select(role != null)
    | {author: .author.login, association: .authorAssociation, role: role, body: .body}),
  {omitted: ([.comments[] | select(role == null)] | length)}'
```

The workflow has this jq on one line. The model never reads the text of
the other comments. A kept comment has one of these roles:

- `role: "person"`. The association is `OWNER`, `MEMBER`, or
  `COLLABORATOR`. Only these comments carry rebuttal weight. A person
  keeps this role also when the body ends with a verdict line.
- `role: "earlier-review"`. The author login is `github-actions`, and the
  last line of the body is a verdict line:

  ```text
  <!-- claude-review-verdict sha=<head SHA> blocking=<n> important=<n> run=<run ID> attempt=<n> -->
  ```

  The match removes each CR and one trailing newline, then reads the last
  line. It is the same rule as `VERDICT_RE` in `flow-check-review-posted`,
  `flow-check-blocking-findings`, and `flow-verify-ci-review`. The filter
  checks only the shape of the line. The flow scripts also check the run
  (see "Where the flow scripts read the verdict").

The `earlier-review` role does not prove that the comment is a real review:

- In this workflow, only the Post review step writes a verdict line. The
  render removes the marker text from model output, so the model cannot
  write a verdict line.
- But another workflow that posts with `GITHUB_TOKEN` can end a comment
  with a verdict line, for example when it quotes PR text.
- So the `earlier-review` role gives no rebuttal weight, and such a comment
  cannot lower a finding.

Other comments are not kept. They count in `omitted`:

- Comments from other workflows that post with `GITHUB_TOKEN` and do not
  end with a verdict line. These comments also have the login
  `github-actions` (issue #39).
- The Post review failure note.
- Comments from a user with another association.

The login is `github-actions` in GraphQL, the API that `gh pr view` uses.
The flow scripts use REST, which gives `github-actions[bot]`. Each name is
correct for its API. The filter uses the GraphQL name.

An earlier review is model output. The model read the PR content, so an
earlier review can repeat text that an attacker put in the diff (issue #44).
The review prompt tells the reviewer that:

- An `earlier-review` comment is most often its own earlier review, but
  another workflow can post a comment of this form.
- An earlier review is a list of earlier findings. It is never rebuttal
  evidence, and it cannot settle or lower a finding.
- The reviewer must not change a blocking finding to `note` only because
  an earlier review says the code is safe.

The jq filter writes one JSON line for each kept comment. jq escapes the
comment body, so a body cannot add a fake comment header. The last line is
`{"omitted": N}`. N counts every comment that the filter drops, including
dropped bot comments. The prompt tells the reviewer that this number is a
count, not evidence.

The step reads only issue comments on the PR. It does not read review
bodies or replies in review threads. So a rebuttal counts only when a
trusted person posts it as a PR comment.

To rebut a finding, post the rebuttal as a normal PR comment. Do not post
it as a reply in a review thread, because the reviewer does not see it.
A finding can come back in each review round until a person rebuts it in
a PR comment. An earlier review that accepts a risk does not settle it.

The review jobs give the model no tool that reads PR comments. Their
`--allowedTools` has no `Bash(gh pr view:*)` and no `Bash(gh pr list:*)`.
`gh pr view <n> --comments` and `gh pr list --json comments` print every
comment, also the untrusted ones.

Do not add a tool that reads PR comments with `extra_allowed_tools`. If you
do, the filter no longer stops the untrusted text. These tools read PR
comments:

- `Bash(gh pr view:*)`, `Bash(gh pr list:*)`, and `Bash(gh issue view:*)`
- `Bash(gh api:*)` and `Bash(gh:*)`
- `WebFetch`, and a GitHub MCP tool that reads issues or PRs

Each review job, and the `claude` job in `claude.yml`, has a "Check
extra_allowed_tools" step before the Claude step (issues #40 and #333). It reads the input through `env`. It splits the list at
each comma and line break, and removes the spaces around each rule. It
fails the job, and prints one `::error::` line for each rule, when the list
has one of these forms:

| Form | Examples | Reason |
| --- | --- | --- |
| A part that is not one `Name` or `Name(...)` rule, or that has a quote, a backquote, a `$`, or a backslash | `Read(./src/**) WebFetch`, `Bash(npm (x))`, `x" --flag "` | Claude Code also splits `--allowedTools` at spaces outside parentheses, so the step cannot check the part. A quote can end the `--allowedTools` value. Put a comma between rules |
| A Bash rule whose first word is `gh` or ends in `/gh`. The step skips `NAME=value` words before the command | `Bash(gh api:*)`, `Bash(/usr/bin/gh issue view:*)`, `Bash(GH_TOKEN=x gh api:*)` | Reads PR comments |
| A Bash rule that allows each command: no command, or a `*` in the first word | `Bash`, `Bash()`, `Bash(*)`, `Bash(g*:*)` | Allows `gh` too |
| A Bash rule with a `?` or a `[` in the first word | `Bash(/usr/bin/g[h] api:*)`, `Bash(g? api:*)` | The shell can expand the glob to `gh` |
| A Bash rule whose first word is `git` or ends in `/git` | `Bash(git log:*)` | Writes files (see "No git read commands for Claude") |
| A Bash rule whose first word is a reserved word (`time`, `coproc`, `if`, `then`, `elif`, `else`, `while`, `until`, `do`, `case`, `for`, `select`, `function`), or has a character that is not a letter, a digit, `_`, `.`, `/`, `+`, `~`, or `-` | `Bash(gh</dev/null api:*)`, `Bash(2>/dev/null gh api:*)`, `Bash(! gh api:*)`, `Bash(coproc gh api:*)`, `Bash(A+=x gh api:*)` | Shell syntax can hide `gh` from the step |
| `WebFetch` | `WebFetch`, `WebFetch(domain:github.com)` | Reads PR pages |
| A GitHub MCP rule | `mcp__github`, `mcp__github__get_issue` | Reads issues and PRs |
| A bare `Read`, `Grep`, or `Glob` | `Read`, `Read(*)`, `Grep()`, `Read(***)` | Reaches each path on the runner (see "File reach of the review") |

Claude Code applies `Name()`, `Name(*)`, and `Name(**)` as the bare `Name`.
The step checks each `Name(...)` that has only `*` and `/` in it as the
bare `Name`, in each row of the table.

The check is a deny-list. It does not stop a rule for a command that runs
other commands, for example `Bash(env:*)`, `Bash(bash:*)`, `Bash(xargs:*)`,
`Bash(npx:*)`, `Bash(command:*)`, `Bash(exec:*)`, `Bash(timeout:*)`,
`Bash(sudo:*)`, `Bash(sh:*)`, `Bash(python:*)`, `Bash(node:*)`,
`Bash(perl:*)`, `Bash(awk:*)`, or `Bash(find:*)` (with `-exec`). Such a
rule can run `gh`. This list is not complete: each interpreter, and each
command that starts other commands, has the same risk. The check also does not stop a rule for
a command that calls the GitHub API, for example `Bash(curl:*)`, or a
GitHub MCP server with a different name. Do not add these rules.

`tests/workflows/test-review-extra-tools.sh` runs the step on each form.

`tests/workflows/test-review-comment-trust.sh` checks the env key, the
fetch step before each Claude step, the file reads and trust text in each
prompt, and the exact `--allowedTools` of each job. The fetch step and the
Claude step must have no `if:` and no `continue-on-error`, so the model
does not run after a failed fetch. The test runs the jq on fixture
comments. It also runs each fetch step with a fake `gh` and checks the
files that the step writes. The step must write nothing in the work
folder, its parent folder, or `HOME`. A run of the fetch step uses a
`PR_NUM` from the test, so a text check compares the `PR_NUM` lines. In
each job, the `PR_NUM` line of the fetch step must equal the `PR_NUM` line
of Post review. Then the model reads the comments of the PR that gets the
review.

### Where the flow scripts read the verdict

The CI Gate reads the counts from the Post review step outputs. It reads no
comment. The local flow scripts `flow-check-review-posted`,
`flow-check-blocking-findings`, and `flow-verify-ci-review` read the
verdict from the PR comment and from its run attempt, and check the comment time (issue #89):

1. The PR comment. The author must be `github-actions[bot]`. The last line
   of the body must be the verdict line for the PR head SHA:

   ```text
   <!-- claude-review-verdict sha=<head SHA> blocking=<n> important=<n> run=<run ID> attempt=<n> -->
   ```

2. The run attempt that the line names. Post review gets `github.run_id`
   and `github.run_attempt` through `env`. After Post review, each review
   job has this step, which runs only when the comment posted
   (`steps.post.outputs.verdict == 'ok'`):

   ```text
   Verdict sha=<sha> blocking=<n> important=<n>
   ```

   The script reads the run attempt
   (`gh api repos/<repo>/actions/runs/<run>/attempts/<n>`). Its `path` must
   be exactly `.github/workflows/claude-code-review.yml`, and its
   `head_repository.full_name` must be the repo itself, not a fork. Then the
   script reads the
   jobs of the run attempt. One step must have the conclusion `success` and
   the name `Verdict sha=<sha> blocking=<n> important=<n>`, with the same
   values as the comment.
3. The time. The comment must be created at or after `run_started_at` of the
   run attempt. For a run attempt that has finished (`status` is
   `completed`), the comment must also be created at or before its
   `updated_at`. A later copy of an old verdict line then does not
   count, also when the old run is real.

Why the comment alone is not proof: each workflow that posts with
`GITHUB_TOKEN` posts as `github-actions[bot]`. An example is `claude.yml`,
where the model reads PR content and writes the reply comment. The head SHA
is public, so anyone who controls such a comment can write a valid verdict
line. Only the review workflow sets the step names of its own runs. The
step name gets its values from the head step and the Post review outputs,
never from model text.

The rules of the scripts:

- A verdict line that its run attempt does not confirm does not count. The
  script prints one stderr line:
  `Skipped verdict comment <id>: run <run> attempt <n> does not confirm it.`
- A run that does not exist (HTTP 404), or a run number that GitHub rejects
  (HTTP 400 or 422), does not confirm. It is not an error, so a forged run
  number cannot stop a check. A 404 can also mean that the token cannot read
  Actions (it needs `actions: read` on a private repo). The scripts then find
  no review.
- Another failed `gh api` call means "could not verify". Each script then
  uses its own exit code for that case.
- `flow-check-blocking-findings` uses the newest confirmed verdict. A later
  forged line cannot replace a real verdict.
- A line with no `run=` and `attempt=` does not count. This is the line of
  a review workflow older than v1.8.1. A caller that pins an older devkit
  must bump its pin. Until then, the flow scripts find no review.

Two limits that stay (the second has issue #264):

- A comment posted while the real run attempt is still going passes the time
  check. Such a comment can only carry the counts of that run, so it does
  not hide a finding.
- When a head SHA has two real reviews, and the newer comment is not
  confirmed yet, the script reads the older confirmed verdict. This happens
  in the seconds between Post review and the Verdict step, or for good if
  the runner stops in between.

The trust boundary: a PR that edits the caller workflow (or, in devkit,
`claude-review.yml`) runs its own copy of the workflow. That copy can write
any step name. So a verdict from such a PR is not proof, and a person
reviews the PR (the self-review limit). The caller file must be named
`.github/workflows/claude-code-review.yml`. A repo with another name finds no
review.

`tests/workflows/test-review-verdict-step.sh` checks the workflow side.
`tests/bin/test-flow-check-review-posted.sh` and
`tests/bin/test-flow-check-blocking-findings.sh` check the scripts with
run fixtures.

### Roll out a change that couples the workflow and the scripts

The flow scripts ship in the `flow` plugin. Each repo gets them when
`/flow:ship-milestone` moves `stable`. The review workflow does not move
with the plugin, because each repo pins it to a release tag (see "Devkit pin
rule"). So a change that needs the new workflow and the new scripts together
(for example the verdict line of issue #89) has a gap. From the release
until a repo bumps its pin, that repo has the new scripts and the old
workflow. For the verdict line, the flow scripts then find no review.

Do these steps for each such release:

1. Write the gap and the repo list in the "Deployment instructions" of the
   release notes, before the release.
2. Right after the release, do not wait for the weekly Dependabot PR.
   `/flow:ship-milestone` Step 8.5 runs `flow-devkit-pins --bump <tag>`. It
   bumps the pin to the SHA of the new tag in each repo that calls a devkit
   workflow. Read each pin with `flow-devkit-pins --list`. To run the bump
   again by hand, use `flow-devkit-pins --bump <tag>`.

3. Merge each bump at a milestone boundary only (no milestone or issue
   branch open), or update the open branches from `main` after the merge.
   A caller that differs from `main` makes the review skip the PR.
4. While a repo has an old pin, a "No review comment with a verdict"
   message from a flow script is not a clean result. Do not merge on it.
   Check the CI review check, and review the PR yourself.
5. Check each repo: open a PR, wait for the review, and run
   `flow-check-review-posted <PR>`. It must print 1 or more.

`devkit-sandbox` pins `@main`, so it needs no bump.

### File reach of the review

In the Claude step of each review job, `--allowedTools` limits `Read`,
`Grep`, and `Glob` to two paths (issue #47):

- `Read(./**)`, `Grep(./**)`, and `Glob(./**)` reach the checkout.
- `Read(/${{ runner.temp }}/pr-context/**)` and the same rule for `Grep` and
  `Glob` reach the `pr-context` folder.

`--add-dir ${{ runner.temp }}/pr-context` adds the folder to the session.
The runner temp path starts with `/`, so the leading `/` in the rule gives
the `//abs/path` form of an absolute rule.

A bare `Read`, `Grep`, or `Glob` rule reaches each path on the runner. For
example, a bare `Grep` reaches `/proc/self/environ`, which holds
`CLAUDE_CODE_OAUTH_TOKEN` and `GITHUB_TOKEN`. The `Read` tool refuses that
file, because it refuses device and process files. But a bare `Read` still
reaches the file at `$GITHUB_EVENT_PATH` and the other files in
`$RUNNER_TEMP`. In issue #30, the PR comments moved to
`$RUNNER_TEMP/pr-context`, outside the workspace. The jobs kept the bare
rules until issue #47.

With the path rules, only `pr-context` is in reach in `$RUNNER_TEMP`. The
other files, for example `event.json` in `_github_workflow`, are out of
reach.

A sandbox run checked the path rules (`unibrain1/devkit-sandbox`,
claude-code-action v1.0.261). The run ID is in PR #70. The results
follow:

- `Read` opens `pr.json` and `comments.jsonl` in `pr-context`, and a file
  in the checkout. `Grep` and `Glob` work in `pr-context`. In the checkout,
  the probe ran `Grep` and `Glob` only on symlinks.
- With no allow entry, `Grep` and `Glob` are not available at all. So they
  stay in the list, with path rules. The probe is the evidence that a path
  rule limits `Grep` and `Glob`.
- Claude Code refuses a call outside the allowed paths, for example
  `event.json`, another file in `$RUNNER_TEMP`, and a `Grep` of
  `/proc/self/environ`.
- Claude Code resolves a symlink in the checkout and checks its target. So
  it refuses `leakdir/environ`, where `leakdir` links to `/proc/self`. The
  workflow has no symlink guard step.
- The `Read` tool also refuses device and process files, for example
  `/proc/self/environ`.

The probe did not run a `Grep` on `/proc/self/environ` with a bare rule. So
the exposure of a bare `Grep` comes from the rule form, not from a test.

The run had two probe jobs. The second job had the same `Read`, `Grep`, and
`Glob` rules as the three review jobs. The first job had only the `Read`
rules. A test checks that the three review jobs have the same rules. No test
checks the Claude Code behavior. Run the sandbox probe again when the
claude-code-action version changes.

The probe did not test a `.claude/settings.json` in the checkout. The
checkout holds the files of the PR, so the PR author controls that file. On a
PR event or a PR comment, the action source (v1.0.298) restores `.claude/` from
a trusted branch (the base or default branch) before Claude starts. On a `workflow_dispatch` run it does not.
If the action loads the file of the PR there, that PR can add allow rules to
`--allowedTools`, and the path limit does not hold. Nothing stops this for a PR
from the same repo. For a fork PR, each review job that runs stops with a fork
check (see "Fork PRs"). Issue #66 recorded this. It is closed as not planned.

The path limit is the main control. The second layer is the render filter
(`RENDER_FILTER`, function `redact`). Before the Post review step posts the
text, the filter replaces token-like strings in the summary and finding
fields with `[redacted]`. These strings are `gh[pousr]_...`,
`github_pat_...`, `sk-ant-...`, a bare prefix, and a JWT (three base64url
parts, the first of which starts with `eyJ`, with 10 or more characters in
each part after that start).

The filter has these limits. They are accepted risks:

- It does not cover inline comments. The model posts them with
  `mcp__github_inline_comment__create_inline_comment`, so no workflow step
  sees the text.
- It finds only plain-text tokens. A token that a space, a line break, or
  another character outside the token class splits loses only its prefix.
  A JWT has no prefix rule, so a split JWT can pass the filter.
  A Markdown escape, an HTML entity, a zero-width character, or a backtick
  can split a token prefix, and the token then passes the filter.
- The bare-prefix rule can also replace ordinary text, for example the
  `ghs_` in `highs_`.

One more accepted risk (issue #74): a permission denial on `pr-context` does
not fail the job. The Gate only prints a `Refused:` warning with the tool
name, and no path.

The checkout also holds `.git/config`. With no `allowed_bots` input, the
action writes its GitHub token into the `origin` URL in that file, in tag mode
and in agent mode. `Read(./**)` then reaches the token. There are two layers
(issue #65):

- **Main control:** each review job sets `allowed_bots`. The action then uses
  a git credential helper, and the file holds no token.
  `tests/workflows/test-review-allowed-bots.sh` holds the value.
- **Second layer:** the `settings:` input of each review job denies
  `Read(./.git/**)`. `tests/workflows/test-review-comment-trust.sh` fails when
  a review job has no `settings:` input or a different value. The rule does not
  stop a read-only command with a glob, such as `cat .g?t/HEAD`.

The same `settings:` input of each review job also denies `Read(//proc/**)`.
The rule is for the environment of the runner processes. No sandbox run
shows it in action.

Do not remove `allowed_bots`, also when no bot needs a review. The checkout of
each review job has `persist-credentials: false`, so it leaves no token in a git
config file. `tests/workflows/test-review-comment-trust.sh` holds that line too.

Sandbox runs checked both layers in agent mode
(`unibrain1/devkit-sandbox`, claude-code-action v1.0.298, issue #65):

- **Deny rule.** With no `settings:` input, `Read` opened `.git/config` (run
  51209258926). With the input, `Read` and `Grep` of `.git` were refused, and
  files in the checkout and in `pr-context` opened (run 51209272975).
- **`allowed_bots`.** The runs used the tool list and the `settings:` input of
  `milestone-review` with a probe prompt, and counted `x-access-token:` in `.git/config`. The count was 1 with no
  `allowed_bots` (run 51224231842) and 0 with it (run 51224243702).
  `gh pr diff` ran in both.

`claude.yml` has more controls (see "File reach of `@claude`").

Do not add a bare `Read`, `Grep`, or `Glob` with `extra_allowed_tools`. It
removes the path limit. The "Check extra_allowed_tools" step fails the job
on a bare rule (see "Comment trust"). It does not check the path of a
path-scoped rule.

### Tools in the review prompts

`--allowedTools` adds only `gh pr diff` (and the rules in
`extra_allowed_tools`) for Bash. Claude Code can also run some read-only
commands with no rule (see "File reach of `@claude`"). The model does not know this unless the prompt
says it. A prompt that only lists the tools can make the model run `cd`,
chained commands, pipes, and `cat`. The allowlist can refuse these
calls, and the review then runs with less input (issue #54).

So each review prompt has the same `## Tools` block:

- `Read` opens each file, with a full path. This includes `pr.json` and
  `comments.jsonl` in `$RUNNER_TEMP/pr-context`.
- `Grep` searches, and `Glob` lists files.
- Bash runs only the bare `gh pr diff <PR number>` command that the prompt shows,
  with no `cd`, `;`, `&&`, `|`, `>`, or second command.

`Read`, `Grep`, and `Glob` reach only the checkout and `pr-context` (see
"File reach of the review").

The milestone and deep-review prompts also read `merged-prs.txt`. Their
"Read the merged ... list" section gives its full workspace path. If
`gh pr list` fails in the step that writes this file, the `milestone-review`
or `comment-deep-review` job fails.

The `Gate` step prints a `Refused:` warning for each tool call that the
allowlist refused. The warning has the tool name and the first 3 words of
the command. A review with a `Refused:` warning may have run with less
input than the prompt expects.

`tests/workflows/test-review-gate-refused.sh` runs the jq filter of each
`Gate` step on a fake execution file. It checks one warning line for each
refused call. It also checks that the warning keeps only the first line
of the command, and only its first 3 words.

`tests/workflows/test-review-prompt-tools.sh` checks the `## Tools` block in
each prompt. It also checks that each prompt has a `gh pr diff` example, and
that each example is the bare command. It cannot check what the model does.

### When the caller file changes

`claude-code-action` skips the review when the caller file on the PR branch
is different from the default branch. The `Check workflow match` step in
each review job finds the cause. It compares the head copy with the copy
at the merge base of the head and the default branch:

- **The branch or its base branch changed the file** after the split from
  the default branch (`edited`). No model reads the PR. The `Gate` step
  reads the changed files of the PR (issue #199) and decides:
  - Each changed file is a workflow file (`.github/workflows/*.yml` or
    `*.yaml`): the Gate passes with a warning, so the PR that edits the
    caller is not stuck. A person reviews that PR.
  - The PR changes the caller or `claude-review.yml` and also another file,
    in `pr-to-milestone-review` or `comment-deep-review`: the Gate fails.
    Split the PR into one PR for the workflow change and one for the code.
  - The base branch changed the caller (a later PR of a milestone), or the
    PR is a milestone PR into the default branch, and a file is not a
    workflow file: the Gate fails until a person reviews the PR and a user
    who can write to the repo adds the `person-reviewed` label. The Gate
    passes only on that `labeled` event, when the sender has the permission
    `admin`, `maintain`, or `write`. A push needs a new label event: remove
    the label and add it again. `person-reviewed` is a label that
    `/flow:setup` creates. A `comment-deep-review` run is never a label
    event, so a comment cannot confirm a person review. The label event
    runs the review job of the PR. When the PR is not an `edited` case, that
    run is a normal review.
  - A lookup of the files, of the file count, or of the permission that
    fails fails the Gate. The Gate also fails when the list of files does
    not have as many lines as the PR reports (the files API lists at most
    3000 files). A renamed file counts with its old path too.

  `Post review` posts no note. The flow scripts still find no verdict line
  for the PR. `/flow:ship-milestone` then
  asks the user to confirm the person review. The label does not stop the
  repo owner: the owner can write to the repo and merge a PR with no review.
  It records a person decision.
- **Only the default branch changed the file.** The PR branch has an old
  copy, for example a branch cut from a release tag, or a branch cut
  before a change to the file merged. `Post review` posts a note, and the
  `Gate` step fails. To fix it: if the base branch also has the old copy,
  copy the file from the default branch onto the base branch. Then update
  the PR branch from its base branch and run the review again.

The step checks `claude-review.yml` in the same way. With no execution
file and no edited or stale result, the action did not run or stopped
before it started Claude. A failed lookup also gives this result. The
`Gate` step fails and points to the log of the Claude review step.
`Post review` posts a note with the run link when the Claude step ran and
stopped early. When an earlier step failed or the run was cancelled, the
Claude step was skipped or cancelled, and `Post review` posts no note.

After a caller change merges into the default branch, merge the default
branch into each open milestone branch. Until then, a PR into that
milestone branch has an old copy. Its `Gate` step fails as stale.

Edit a caller only at a milestone boundary (design section 8).

### devkit's own caller

devkit has its own `.github/workflows/claude-code-review.yml`. It calls
`./.github/workflows/claude-review.yml`, the copy in the same commit, not
a pinned SHA. Each devkit PR gets the review. Two kinds of PR skip it:

- A PR that changes the caller file, as in every repo.
- A PR that changes `claude-review.yml`. `claude-code-action` requires a
  reusable workflow in the same repo to match the default branch
  (devkit #27). So devkit cannot review a change to its own review. Test
  such a change in `unibrain1/devkit-sandbox`, and a person reviews it.
  In the sandbox run, the `Gate` must show no `Refused:` warning (see
  "Tools in the review prompts"). `flow-review-workflow-files` lists this
  file (devkit #76).

In both cases, the Gate passes with the self-referential guard warning
when the branch or its base branch changed the file. So later PRs into a
milestone branch that has the change also pass with the warning: their
copy is newer than the default branch, not older. The secret
`CLAUDE_CODE_OAUTH_TOKEN` is set in devkit. A fork PR gets no review (see
"Fork PRs").

The devkit caller has no `issue_comment` trigger, so devkit has no
`@claude deep-review` comment. devkit is public, and CodeQL flags a
comment run that checks out PR code as a critical alert.

## `claude.yml`

A Claude Code reply to an `@claude` mention, from the repo owner, a member,
or a collaborator.

### Jobs

| Job ID | Runs for |
| --- | --- |
| `claude` | An `@claude` mention in a PR comment, a PR review comment, a PR review, or an issue. Skips a comment that contains `@claude deep-review`; `claude-review.yml` handles that case. |

### Inputs

| Input | Type | Default | Use |
| --- | --- | --- | --- |
| `model` | string | `sonnet` | Model for the `claude` job. |
| `extra_allowed_tools` | string | `""` | Comma-separated tools added to `--allowedTools`. The job fails at its "Check extra_allowed_tools" step, before Claude starts, when the list has a rule that the review jobs refuse (see "Comment trust" in the `claude-review.yml` section). Such a rule is, for example, a `gh` rule, a git rule, or a bare `Read`, `Grep`, or `Glob`. |

`claude.yml` has no `extra_instructions` input. In `claude-code-action`
v1.0.261, tag mode takes no added text. Put project text for `@claude` in
CLAUDE.md or `.claude/rules/`. The action tells Claude to follow CLAUDE.md.

### Secret

| Secret | Required | Use |
| --- | --- | --- |
| `CLAUDE_CODE_OAUTH_TOKEN` | Yes | The Claude Code OAuth token for the reply. |

### Caller example

```yaml
# .github/workflows/claude.yml
name: Claude Code
on:
  issue_comment:
    types: [created]
  pull_request_review_comment:
    types: [created]
  issues:
    types: [opened, assigned]
  pull_request_review:
    types: [submitted]
jobs:
  claude:
    permissions:
      contents: read
      pull-requests: write
      issues: write
      id-token: write
      actions: read
    uses: unibrain1/devkit/.github/workflows/claude.yml@e4b9310e97a0cc666f23dbc5f279efe99f9f6f45 # v1.11.0
    secrets:
      CLAUDE_CODE_OAUTH_TOKEN: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}
```

### Fork PRs in `claude.yml`

`claude.yml` does not run on a fork PR. A step before the checkout checks the PR and
stops with a notice. A comment run has the secrets, also on a fork PR.
`claude-code-action` restores `.claude/`, `CLAUDE.md`, `.mcp.json`, and a
few other startup files from the base branch before Claude starts. It does
not restore `package.json` or other repo scripts. A tool in
`extra_allowed_tools` that runs repo code would then run the fork's code
with the secrets. An `@claude` mention on an issue is not affected.

`tests/workflows/test-claude-job-gate.sh` fails when the fork step goes, when
a later step loses its fork check, or when the job `if:` or the PR number
lines of the fork step change.

### Comment trust in `claude.yml`

Only an owner, a member, or a collaborator can start the job. But any GitHub
user can comment on a public repo. Without a filter, tag mode puts the comments of the
thread, from any user, in the prompt (issue #333).

The input `include_comments_by_actor` of the action step limits the comments,
the reviews, and the inline review comments. It takes login names, not roles.
`claude.yml` gives it two names:

- The author of the comment, review, or issue that started the job. The job
  `if:` checks the role of this same person.
- `claude[bot]`, so that `@claude` knows its own earlier replies. The devkit
  reviews post their inline comments under the same login, so `@claude` sees
  those too. This name also keeps the list from being empty. An empty list lets all comments pass.

So `@claude` does not see these comments:

- The comments of another person, also of a second owner, member, or
  collaborator.
- The comments of `github-actions[bot]`, so also the summary comments of the
  devkit reviews. Another workflow can quote text from an outsider under that
  login.

If `@claude` needs such a comment, quote it in your `@claude` comment.

**Accepted risk.** The action has no filter for the title and the body of the
issue or PR, or for the PR diff. An outsider can write the title and the body of an
issue. The text can then try to steer `@claude` when a trusted person
mentions it there. The author can also change the text after you read it.
Earlier `claude[bot]` comments, the inline review comments, and CI logs can
quote text from an outsider. This applies to the inline comments that the
filter keeps. The limits in "File reach of `@claude`" and the refused
file edits keep the effect small. Read an outsider's issue before you mention
`@claude` in it. Do not enable the caller in a public repo when
`extra_allowed_tools` has a rule that runs repo code or writes outside the
job.

A rule that the "Check extra_allowed_tools" step refuses fails the job before
`@claude` replies, so you see only a red run.

In sandbox runs, `@claude` saw the comment of the owner and not the comment of
`github-actions[bot]`, on an issue (run 51626723123) and on a PR (run
51626725265). `tests/workflows/test-claude-file-reach.sh` fails when the value of
the input changes.

### File reach of `@claude`

The `@claude` step runs in tag mode. Tag mode adds bare `Read`, `Grep`,
`Glob`, and `LS` rules, so a path rule in `--allowedTools` has no effect. The
`settings:` input of the step sets the limit (issue #65):

- `permissions.blockReadsOutsideWorkingDirectories` limits the file reads to
  the working folders of the session. It needs Claude Code 2.1.257 or later.
  No test checked whether a repo settings file can turn it off, or add a
  folder with `additionalDirectories`.
- The deny rule `Read(./.git/**)` is a second layer for `.git/`. It stops the
  file tools and a plain path in a command. It does not stop a glob.

The job has two git tokens. Claude Code runs some read-only commands with no
allow rule, such as `git config --get`, and a glob passes the deny rule. So
neither token may be in a git config file when Claude starts:

- **The token of the action.** The main control is `allowed_bots`. Without it,
  the action writes the token into the `origin` URL in `.git/config`. With it,
  the action uses a git credential helper, and the file holds no token. So do
  not remove `allowed_bots`. "Bot actors" gives its effect on bots.
- **The token of the checkout.** `actions/checkout` v7 writes it to a file in
  `$RUNNER_TEMP`, and `.git/config` includes that file with `includeIf`. The
  action removes the token from `.git/config` and from `include.path` files,
  but not from an `includeIf` file.
  So the step "Move the checkout token to .git/config" moves it, and the action
  then removes it. The step fails, and Claude does not run, when a copy stays in
  another file. `persist-credentials: false` is not an option, because the
  action needs the token for its own fetch in a private repo.

`@claude` cannot push. `--disallowedTools "Bash(git push:*)"` in `claude_args`
stops it, and the action also denies its `git-push.sh` wrapper for this rule.
Text injected into a thread then cannot change a branch with the default tool
list. A script or interpreter rule in `extra_allowed_tools` can get around
this. With the default tool list, `@claude` also cannot use the Edit or Write tool,
because `default` mode refuses them (see "Permission mode").

`--allowedTools` has only `Bash(gh pr diff:*)`. It has no other `gh` command:

- **View commands.** The `--jq` filter of `gh` can print the environment, and
  the environment holds the tokens. `gh pr view` and `gh issue view` are also
  in the deny list, so a repo settings file cannot allow them.
- **Comment commands.** `gh pr comment` and `gh issue comment` can post a file
  with `-F`. A glob path passes the deny rule (run 51215814021).

So `@claude` cannot view another issue, or the text or comments of another PR.
It can read the diff of another PR with `gh pr diff`. It cannot post a second
comment. For an answer it needs none of these commands. Tag mode puts the title, the body, and the kept comments
of the thread in the prompt (see "Comment trust in `claude.yml`"), and Claude replies with the comment tool of the
action. That tool takes no file. Do not add a `gh` command that has `--jq` or
can post a file to `extra_allowed_tools`.

The working folders are:

- The checkout.
- `${{ runner.temp }}/github-ci-logs`, for the CI logs.
- `/tmp/github-images`, for the images of the thread.

`--add-dir` adds the last two folders. The action makes `github-ci-logs` only
when Claude downloads a log. So a step makes both folders before the action. They hold data only, and no
step runs a file from them.

A sandbox run checked the tag mode job (`unibrain1/devkit-sandbox`,
claude-code-action v1.0.298):

- With no `settings:` input, `Read` opened a file in `$RUNNER_TEMP` and
  `.git/config` (run 51209635689). So the probe can fail.
- With the input (run 51209684603), Claude Code refused `event.json`, another
  file in `$RUNNER_TEMP`, `.git/config`, a `Grep` of `.git`, and
  `gh issue comment --body-file` with a file in `$RUNNER_TEMP`. The `Read`
  tool refused `/proc/self/environ`, as a process file.
- A file in the checkout, files in the two added folders, and a downloaded CI
  job log opened.
- The `git-add.sh` and `git-commit.sh` wrappers of tag mode ran. The push
  failed with a 403 error, also with no `settings:` input (run 51210049894).
  So the settings are not the cause. The cause was the checkout token, which has
  no write access to the code (see the last runs below).

A second sandbox run checked the commands, after the removal of the view
allow rules:

- `gh issue view` and `gh pr view` with `--jq` were refused, on an issue (run
  51213569844) and on a PR (run 51213616071). `@claude` still answered in both
  threads, and `gh pr diff` ran.
- The view rules in a `.claude/settings.json` file in the checkout had no
  effect (run 51213583015). A step wrote that file before the action.

A third set of runs gave the reason to remove the comment rules. Each run used
harmless files:

- `gh issue comment` was refused with a shell variable or a command
  substitution in `--body`, and with `-F` for a file outside the checkout or
  the plain path `.git/HEAD` (run 51213828557).
- The attached flag forms, a redirect, and a heredoc with a shell variable were
  also refused. But `-F .g?t/HEAD` ran and posted the file (run 51215814021).

A fourth set of runs used the final `--allowedTools` list and a committed `.claude/settings.json`
that allows the view commands (runs 51218684465 on an issue and 51218701983 on
a PR):

- The view and comment commands were refused. `gh pr diff` ran, and `@claude`
  answered in both threads.
- These read-only commands ran with no allow rule: `cat`, `head`, and
  `grep -c` of `.g?t/HEAD`, `git remote`, and `git config --get core.bare`.
- `cat .git/HEAD`, `echo "$RUNNER_OS"`, `jq -n env.RUNNER_OS`, and `ps` were
  refused.

Two runs counted `x-access-token:` in `.git/config`. The count was 1 with no
`allowed_bots` (run 51219136914) and 0 with it (run 51219152213). `git add` and
`git commit` ran in both. The push failed with the same 403 error in both. A
glob, a brace, and a relative path to a file outside the checkout were refused.

The last runs checked the checkout token and the push:

- With a dummy header in the credential file of the checkout,
  `git config --get` ran with no allow rule and printed the value (run
  51228774018). `--get-all` and `--list --name-only` were refused.
- With no header step, the action log said "No existing authentication headers
  to remove", and a push failed with 403 (run 51228279553). With the step, it
  said "Removed existing authentication headers", and `@claude` pushed a commit
  (run 51228493739). So the deny rule for push is needed with the step.
- Both runs refused `Glob` of `.git`, `gh pr list`, `gh run list`, and
  `gh pr checks` with `--jq env.RUNNER_OS`, and a `grep -c` of
  `/proc/self/environ` through a glob.
- A sandbox copy of `claude.yml` ran on a PR (run 51230031633) and on an issue
  (run 51230036731). `git config --get` of the checkout header gave 0 bytes. The
  `git-push.sh` wrapper was refused, the commit ran, and `@claude` answered.
  After these runs, the header step got its two error guards. A test holds
  them. No sandbox run checked them.
- With a dummy file outside the checkout, `git diff --no-index` was refused,
  with a plain path and with a glob. `git grep --no-index` was refused with a
  plain path. So was `git diff --no-index --stat` of `/pr?c/version`. `git hash-object` needed
  approval, so it did not run (run 51232569399).
- A committed `.claude/settings.json` allowed `gh pr list` and
  `gh issue list`, and the `settings:` input allowed `gh label list`. Each
  command had `--jq 'env|keys|length'`. The two commands of the repo file were
  refused, and `gh label list` ran (run 51235421467). So the allow rules of a
  repo file do not apply in this job. No run checked the review jobs (#66).

No test checks the Claude Code behavior. Run the sandbox probe again when the
claude-code-action version changes.

The block is not a sandbox. The "Check extra_allowed_tools" step refuses a
`gh` rule, a git rule, and a quote that ends the `--allowedTools` value. It
does not refuse a rule for a script or an interpreter. Such a rule can read
files that the block does not cover. Only the caller file sets this input, so
review each change to it.

The subprocess environment scrub of the action
(`CLAUDE_CODE_SUBPROCESS_ENV_SCRUB`) is off, for these reasons (issue #333):

- On `ubuntu-latest`, each Bash call failed, because the runner has no `socat`
  (runs 51626723123 and 51626725265).
- With `bubblewrap` and `socat` installed, `gh pr diff` and `git-add.sh` failed
  (run 51626963497).
- The scrub does not remove `GH_TOKEN` or `GITHUB_TOKEN`. With the scrub off, Bash already had no
  `CLAUDE_CODE_OAUTH_TOKEN`.

`tests/workflows/test-claude-file-reach.sh` checks the workflow text. It fails
on a change of the `settings:` value, of `allowed_bots`, of the two folders, of
the header step, of the push deny rule, or of the `--allowedTools` list. It also
runs the script of the header step on a scratch repo with a dummy header. It also fails on another `claude_args` line, on
another input of the action step, on an `env:` of the workflow, the job, or the
action step, and on a default for `extra_allowed_tools`.

## Permission mode

Each `claude-code-action` step sets `--permission-mode` in its
`claude_args`:

| Step | Mode |
| --- | --- |
| The 3 review jobs in `claude-review.yml` | `default` |
| The `@claude` step in `claude.yml` | `default` |

From v1.0.273, `claude-code-action` starts a session in auto mode when no
mode is set, with some exceptions. A set `allowed_bots` is one exception, so a
step that loses its mode line does not start in auto mode. In auto mode, a safety review decides each tool call that no
allow rule covers. A call that `--allowedTools` does not list can then run.
The tool limits on this page (no git rule, path-scoped `Read`, `Grep`, and
`Glob`) need a strict list.

In `default` mode, Claude Code refuses each call that needs an approval and has
no allow rule. This includes the Edit and Write tools, unless
`extra_allowed_tools` adds them. `@claude` ran in
`acceptEdits` mode before v1.12.0. Its edits ended with the job, because it cannot
push. In sandbox runs in `default` mode,
`@claude` read files and answered. It ran `gh pr diff` (run 51626725265) and
downloaded a CI log (run 51626963497). The Edit tool was refused (runs
51626723123 and 51626725265). A refused call does not fail the job. The log of
the action shows the count in `permission_denials_count`.
Runs 51626723123 and 51626725265 each had one job with the subprocess
environment scrub on and one with it off. The `gh pr diff` result is from the
job with it off.

`tests/workflows/test-claude-no-git-prefixes.sh` fails when a step has no
`--permission-mode default` or `--permission-mode acceptEdits` line.
`tests/workflows/test-review-comment-trust.sh` fails when a review job
does not have exactly one `--permission-mode default` line.
`tests/workflows/test-claude-file-reach.sh` does the same for `claude.yml`.

## No git read commands for Claude

The `--allowedTools` value in the `claude_args` of each `claude-code-action`
step in `claude-review.yml` and `claude.yml` has no git rule (issue #29). A
prefix rule such as `Bash(git log:*)` also allows `--output=<file>`, and git
then writes that file. Text injected into a PR could make Claude write
`$GITHUB_ENV`. The runner loads that file into each later step in the job.
In the review jobs, the `Check workflow match` and `Post review` steps
hold `GH_TOKEN`. The `Gate` step holds no token. In
both files, the later steps inside `claude-code-action` v1.0.261 (for
example `Post buffered inline comments`) hold a GitHub token.

A deny rule does not close this path. In the issue #29 probe, the permission
matcher read the command text before the shell removed the quotes. So
`git log --'output'=<file>` passed a `Bash(git * --out*)` rule. The
[probe result](https://github.com/unibrain1/devkit/issues/29#issuecomment-6504295158)
is in issue #29, with Claude Code 2.1.312 and git 2.56.0. The review
prompts use `gh pr diff` and read the files of the Fetch PR context step
(see "Comment trust"). Claude reads full files with `Read`, `Grep`, and
`Glob` (see "File reach of the review").

The `@claude` step in `claude.yml` runs in tag mode. By default, tag mode
in `claude-code-action` v1.0.298 adds rules for its own scripts: `git-add.sh`,
`git-commit.sh`, `git-rm.sh`, and `git-push.sh`. `claude.yml` denies the last
one (see "File reach of `@claude`"). None of these commands has an `--output`
flag. The three review jobs run in agent
mode, and the action adds no rule there.

Do not add a git rule in `extra_allowed_tools`. It brings the write path
back. The review jobs of `claude-review.yml` and the `claude` job of
`claude.yml` fail on a git rule (see "Comment trust").
`tests/workflows/test-claude-no-git-prefixes.sh` checks only the
`claude_args` text in the workflow files. It fails on a rule that starts
with `Bash(git` and then has a space, `-`, `:`, `*`, or `)`. It also fails
on `Bash( git` with spaces after the `(`. A rule that allows any command,
`Bash(*` or a bare `Bash` entry, also allows git, so it fails the test too. A
line with only `--disallowedTools` and its value does not count.

## `secrets-scan.yml`

A trufflehog scan of the commits in a pull request or a push. Every repo
runs it, from the [baseline](baseline.md). A public repo also turns on
GitHub secret scanning and push protection in its settings.

| Input | Type | Default | Use |
| --- | --- | --- | --- |
| `extra_args` | string | `--only-verified` | Extra trufflehog arguments. |

Job: `trufflehog`. No secret.

From the first release after v1.11.0, the workflow sets the trufflehog
`version` input to `3.100.1`, the version in
the comment of the action pin. The image tag has no `v`. Without the input,
the action runs the `latest` image, and the SHA pin does not fix the scanner
code. `tests/workflows/test-secrets-scan-caller.sh` fails when the two
versions differ. Thus a Dependabot bump of the action needs a person, who
moves `version` in the same PR.

```yaml
# .github/workflows/secrets-scan.yml
name: Secrets scan
on:
  pull_request:
  push:
    branches: [main]
jobs:
  secrets-scan:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@e4b9310e97a0cc666f23dbc5f279efe99f9f6f45 # v1.11.0
```

### devkit's own caller

The file is `.github/workflows/devkit-secrets-scan.yml`. It runs on a pull
request to `main` or `milestone/**`, and on a push to `main`. It calls
`./.github/workflows/secrets-scan.yml`, so the job runs the file of the same
commit.

Add `secrets-scan / trufflehog` to the required checks of `main` only after
the caller is on `main`. Before that, the check never reports on the PRs of
other branches, and each merge waits.

## `node-site.yml`

Builds, lints, and runs the unit tests of a Node static site on Cloudflare
Pages or another host. It does not deploy. Cloudflare Pages deploys `main` through its Git
integration. Another host deploys through a GitHub webhook.

| Job ID | Does |
| --- | --- |
| `build` | `npm ci`, then `npm run <build_script>`. The `Lint site` step then runs `npm run <lint_script>` when `lint_script` is not empty. The `Run unit tests` step then runs `npm run --if-present test`. A site with no `test` script passes this step, and a failed test fails the job. When `lint_script` is `test`, the job skips this step, so the tests run only once, in the `Lint site` step. |
| `lint` | markdownlint on `markdown_globs`. |
| `functions` | `npm ci` at the repo root, then compiles the Pages Functions in each folder of `functions_directories`. Runs only when `pages_functions` is true. The step pins Wrangler to an exact version. Dependabot does not update it, so a person updates it by hand. |

| Input | Type | Default | Use |
| --- | --- | --- | --- |
| `node_version_file` | string | `.nvmrc` | The file that holds the Node version. |
| `build_script` | string | `build` | The npm script that builds the site. |
| `lint_script` | string | `""` | The npm script that lints the site. Empty skips the `Lint site` step. The name must match `^[A-Za-z0-9_][A-Za-z0-9:_.-]*$`, or the step fails. A name that starts with `-` is an npm option, so the check stops it. |
| `markdown_globs` | string | `**/*.md`, `#node_modules`, `#_site` | markdownlint-cli2 globs, one on each line. |
| `pages_functions` | boolean | `false` | Also compile the Pages Functions. |
| `functions_directories` | string | `.` | The folders that each hold a `functions/` folder, one on each line, from the repo root. A name can use letters, digits, and `_ . / -`, with no `..` part and no leading `/` or `-`. |

No secret.

```yaml
# .github/workflows/ci.yml
name: CI
on:
  pull_request:
  push:
    branches: [main]
concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true
jobs:
  site:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/node-site.yml@e4b9310e97a0cc666f23dbc5f279efe99f9f6f45 # v1.11.0
    with:
      pages_functions: true
```

A repo with more than one Pages site names each site folder. One job
compiles all of them:

```yaml
    with:
      pages_functions: true
      functions_directories: |
        sites/one
        sites/two
```

A site on another host sets `lint_script` and no `pages_functions`:

```yaml
# .github/workflows/ci.yml
name: CI
on:
  pull_request:
  push:
    branches: [main]
concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: true
jobs:
  site:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/node-site.yml@e4b9310e97a0cc666f23dbc5f279efe99f9f6f45 # v1.11.0
    with:
      lint_script: lint
```

## `container-image.yml`

Lints the Dockerfile of a repo that builds a container image, then builds
the image for each platform. On a push to `main` or a published GitHub
release, the job pushes the image to GHCR. A pull request builds the image.
By default, the job does not push it. GHCR is the only registry.

| Job ID | Does |
| --- | --- |
| `hadolint` | hadolint on `dockerfile`. The check name is `<caller job> / Lint (Dockerfile)`. |
| `build` | Runs after `hadolint`. The `Tags` step finds the push flag, the tags, the labels, and the build args from the event and the ref. Buildx then builds `platforms`, with the GitHub Actions cache. A smoke test runs before the tags go on the image. The check name is `<caller job> / Build`. |

| Input | Type | Default | Use |
| --- | --- | --- | --- |
| `image` | string | `""` | The image name, with no tag. Empty gives `ghcr.io/<owner>/<repo>`. The job writes the name in lowercase. |
| `context` | string | `.` | The build context folder. |
| `dockerfile` | string | `Dockerfile` | The path to the Dockerfile, from the repo root. |
| `platforms` | string | `linux/amd64,linux/arm64` | The target platforms, with a comma between each two. |
| `build-args` | string | `""` | Extra build args, one `NAME=value` on each line. |
| `smoke-test` | string | `""` | The path to the smoke test script, from the repo root. Empty gives `scripts/smoke-test.sh`, when that file exists. |
| `push-pr-image` | boolean | `false` | `true` lets a pull request from this repo push the tag `sha-<head SHA>`. |

No secret. The job logs in to GHCR with `GITHUB_TOKEN`. The `build` job
asks for `packages: write`, so the caller job must grant `contents: read`
and `packages: write`. Without the block, the run does not start.

### Events and tags

The `Tags` step reads its values through `env` only:

| Event | Push | Tags |
| --- | --- | --- |
| `pull_request` | No | None |
| `pull_request` with `push-pr-image`, from this repo, not by Dependabot | Yes | `sha-<head SHA>` |
| `push` to `main` | Yes | `edge`, `sha-<40 hex>` |
| `release` `vX.Y.Z` published | Yes | `X.Y.Z`, `X.Y`, `latest` |
| `release` `vX.Y.Z-rc.N` published as a pre-release | Yes | `X.Y.Z-rc.N` |
| A tag push, or other event or ref | No | None. The job fails. |

A fork PR or a Dependabot PR never pushes. The job refuses
`pull_request_target`.

A release tag has three numbers and no leading zero. A pre-release tag is
a release tag, then `-rc.` and one more number with no leading zero. The
pre-release setting of the GitHub release must agree with the tag. The job
fails on a mismatch, and on each other tag, for example `v1.2.3-rc1`,
`v1.2`, or `v01.2.3`.

The commit of a release must be on `main`. If it is not, the job pushes
nothing. The job also fails when the version tag already exists in GHCR, so
a published version does not change.

`latest` moves only for the highest stable version. `X.Y` moves only for
the highest patch of its line. A pre-release moves neither. The job compares
the published stable releases of the repo. A draft does not count. A
published release whose build failed still counts. Thus an older version
does not take `latest` from it.

### Build args and labels

Each build gets the same three build args:

| Build arg | Value |
| --- | --- |
| `VERSION` | `X.Y.Z` or `X.Y.Z-rc.N` for a release, `edge` for `main`, `pr` for a pull request |
| `REVISION` | The full commit SHA. On a PR that pushes, it is the head SHA. On other PRs, it is the SHA of the merge commit. |
| `CREATED` | The build date and time, in UTC |

Declare `ARG CREATED` late in the Dockerfile. Its value changes at each
build, so each `RUN` step after it builds again.

The `build-args` of the caller come first and the three fixed args come
last, so the fixed values win. The image history shows each build arg. Do
not put a secret in `build-args`. Do not pass event text that a person
writes, for example a PR title or a branch name, as a build arg. A `RUN`
step that gives the value to `eval` or `sh -c` runs it as shell text.

The build also gets these OCI labels:

| Label | Value |
| --- | --- |
| `org.opencontainers.image.version` | `edge`, `X.Y.Z`, or `X.Y.Z-rc.N`. A pull request build does not get this label. |
| `org.opencontainers.image.revision` | The same SHA as `REVISION` |
| `org.opencontainers.image.source` | The repo URL |
| `org.opencontainers.image.created` | The same time as `CREATED` |

The repo URL is `https://github.com/<owner>/<repo>`, from the caller repo,
not from the `image` input. Repo Pulse uses it to match a running container
to its repo. The version label has no `v`, so it is the same text as the
image tag.

### Smoke test

The smoke test is a script in the caller repo. The job runs the script that
`smoke-test` names. With no input, it runs `scripts/smoke-test.sh` when that
file exists. With no script, the job writes a notice and continues. A
missing input path, or a script that is not executable, fails the job.

The script gets these variables:

| Variable | Value |
| --- | --- |
| `IMAGE` | The image to run. After a push, `<image>@<digest>`. With no push, a local tag. |
| `VERSION` | As the build arg |
| `REVISION` | As the build arg |

The test runs on a linux/amd64 runner. It also runs on a PR that does not
push, on a linux/amd64 copy. Keep `linux/amd64` in `platforms` when the repo
has a smoke test. The job adds the tags only if the script passes, to the
digest that it tested, with no second build. A failed test leaves an
untagged image in GHCR.

On a run that pushes, the script runs while the job is logged in to GHCR
with `packages: write`. The script, and each tool that it installs, can
write to the package. Run only code that you trust in it.

A run that pushes nothing, such as a PR run, also holds a job token with
`packages: write`.

### Caller

This caller needs devkit v1.11.0 or later. An older pin fails on a
`release` event. Change the pin in the example to your release.

```yaml
# .github/workflows/container-image.yml
name: Container image
on:
  pull_request:
  push:
    branches: [main]
  release:
    types: [published]
concurrency:
  group: ${{ github.workflow }}-${{ github.event_name == 'release' && 'release' || github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}
permissions:
  contents: read
jobs:
  image:
    permissions:
      contents: read
      packages: write
    uses: unibrain1/devkit/.github/workflows/container-image.yml@e4b9310e97a0cc666f23dbc5f279efe99f9f6f45 # v1.11.0
```

One run goes at a time in each `concurrency` group. Each branch and each PR
has its own group. All release runs share the group `release`, so two
releases cannot race for `latest`. The block cancels a run in progress only
on a PR.

GitHub keeps one pending run in a group. A newer pending run replaces it,
and the older version then has no image. To fix this, run the canceled
release run again. This is safe: `latest` and `X.Y` come from the list of
releases, not from the order of the runs. The caller does not use `queue`,
because `actionlint` rejects the key.

The same applies to runs on `main`: after quick merges, one commit can have
no `sha-<commit>` image, so run its canceled run again. A second run of an
older commit moves `edge` back. Then run the newest run again.

An existing caller must change its triggers in the same PR as the pin.
Remove the `tags:` filter from `push`, add `release:` with
`types: [published]`, and use the `concurrency` group above.
`flow-devkit-pins --bump` does not make this edit. With the old triggers, a
tag push fails the job, and a published release starts no run. Then pin an
exact `X.Y.Z` on the host (see "Host pull tag").

### Releases

A tag push publishes nothing. A draft release publishes nothing until you
publish it.

Do not create the release with `GITHUB_TOKEN`: such a release starts no run.
`flow-release-milestone` uses your own token.

A hotfix also gets a release. `flow-release-hotfix` creates it for the next
patch version (`vX.Y.(Z+1)`). The host gets the fix only after you pin that
version on it.

### Host pull tag

The host must pull an exact `X.Y.Z` tag only. It must never pull `latest`,
`X.Y`, `edge`, `sha-*`, or `:main`. `edge` and `sha-*` hold code that is not
released. `latest` and `X.Y` move, so the host cannot say which version it
runs.

Nothing pushes `:main` after the move to `container-image.yml`. Thus a host
that pulls `:main` stays on the old image, with no error. Do the move in
this order:

1. If the host pulls a tag that a release moves (`latest`), pin the current
   digest first.
2. Move the repo to `container-image.yml`.
3. Publish a release, and wait until `image / Build` passes.
4. Change the pull tag on the host to that exact `X.Y.Z`.

Example, after the first release:
Monitoring changes its host pull tag from `:main` to an exact `X.Y.Z`.

## `dependabot-automerge.yml`

Merges a Dependabot PR after each required check passes. Issue #205. Every
repo with Dependabot gets the caller from the [baseline](baseline.md).

The job runs only when `github.actor` and the PR author are
`dependabot[bot]`. A PR from `upstream-sync` has another author, so the job
skips and the PR stays manual. A person who pushes to a Dependabot branch
also stops the job.

| Input | Type | Default | Use |
| --- | --- | --- | --- |
| `exclude` | string | `unibrain1/devkit* anthropics/claude-code-action trufflesecurity/trufflehog dependabot/fetch-metadata docker/*` | Dependency-name glob patterns, with a space or a comma between each two. A PR that updates a match stays manual. The match ignores case. |
| `timeout_minutes` | number | `30` | How long the job waits for the required checks, in minutes. Use at most 55: the job limit is 60. |

Job: `automerge`. No secret. The caller grants `contents: write`,
`pull-requests: write`, `checks: read`, `statuses: read`, and
`actions: read`. `gh pr checks` reads the workflow run of each check, and it
fails with "Resource not accessible by integration" without `actions: read`.

The `dependabot/fetch-metadata` step gives the ecosystem, the update type,
and the dependency names. A grouped PR reports the highest update type of
the group. The job then decides:

| Case | Result |
| --- | --- |
| A dependency matches `exclude` | Manual. |
| Ecosystem `github_actions`, any update type | Merge after the checks. |
| Other ecosystem, patch or minor | Merge after the checks. |
| Other ecosystem, major, or an empty update type | Manual. |

In another ecosystem, an empty update type is a tag that has no version
number, for example `latest` or `version-v26.12`. It stays manual. A
`github-actions` update merges with any update type, also an empty one.

The workflow token cannot read Dependabot alerts, so the job cannot find a
security-fix PR. Put each dependency that needs a person in `exclude`. The
default list has the devkit pin and these actions: `claude-code-action` and
`trufflehog` hold the review and scan secrets, `docker/*` handles the
registry login and the image push, and `fetch-metadata` runs in the job that
has the write token. A caller that sets its own `exclude` replaces the
default, so it must list these patterns too. The list stops a merge. It
does not stop the job from running the code of the action.

`actions/checkout` and `actions/upload-artifact` are not in the default
`exclude` list, on purpose (issue #310):

- GitHub owns these actions.
- Each pin is a full commit SHA.
- Dependabot waits 7 days after a release before a version update (the
  cooldown).
- The required checks must pass before the merge.
- A grouped PR stays manual when one member matches, so each PR with a
  `checkout` update would wait for a person.

A repo that wants a person to merge these updates sets the `exclude` input.
The input replaces the default, so it must list the default patterns too.

Before you add the caller to a repo, read each release job of that repo. Find
each action that the default `exclude` list does not name and that gets a
secret, for example a registry token. Remove that step, or add the action to
the `exclude` input.

The job takes the required check names from the `required_checks` key of
`.claude/project.md` on the base branch. A PR cannot change its own gate.
With no key, the names come from the branch protection (`gh pr checks
--required`). With no name from either source, nothing merges. A name from
the branch protection can hold a comma, for example
`Build, Java lint & API tests`. A name in the `required_checks` key cannot,
because the key is a list separated by commas (see
[project-md.md](project-md.md)). The job polls `gh pr checks` every 30
seconds:

- All names pass: `gh pr merge --squash --match-head-commit <head SHA>`. A
  push after the wait stops the merge.
- A name has `fail`, `cancel`, or `skipping`: no merge, and the job ends
  green. The red check shows the cause. A run that was cancelled and
  started again does not restart the job. A person merges that PR.
- A name is missing or pending at the time limit: the job fails.

From the first release after v1.11.0, a failed `gh` call fails the job with
the `gh` message. The job does not
report it as a missing check name or as a time limit. It does not try the
call again, so a person runs the job again.

| Call | Not a failure | Result of any other error |
| --- | --- | --- |
| `gh api` for `.claude/project.md` | `HTTP 404`: the job takes the names from the branch protection. | The job fails. |
| `gh pr checks`, with and without `--required` | Exit 0 or 8. With `--json`, `gh` also gives exit 0 for pending or failed checks. Also the messages `no checks reported on the '<branch>' branch` and `no required checks reported on the '<branch>' branch`: the list is empty. | The job fails at once. |

`gh` exits 1 for the two "no checks" messages. A repo with no branch
protection depends on this rule.

A Dependabot rebase starts a new run and cancels the old one. A private repo
on GitHub Free has no branch protection, so the job does the wait itself
and does not use GitHub native auto-merge.

A merge with `GITHUB_TOKEN` starts no other workflow. The `push` workflows
on `main` (the secrets scan and the container image build) run at the next
push by a person. The PR checks ran on the same tree before the merge. A
repo that must build the image at once builds it by hand after the merge.

The job never merges an update of `unibrain1/devkit` while the caller keeps
the default `exclude`. A person merges that PR at a milestone boundary (see
the [devkit pin rule](#devkit-pin-rule)).

devkit has its own caller, `.github/workflows/dependabot-merge.yml`. It calls
`./.github/workflows/dependabot-automerge.yml` and keeps the default
`exclude`. The job runs the file of the PR merge commit. On a PR that bumps
`fetch-metadata`, the new action code therefore runs with the write token
before a person reads the PR. The exclude list stops only the merge. The
risk is small: one bump PR in devkit, the 7-day cooldown, and a person
reviews that PR. Other repos pin a release commit, so they are not
affected. A test checks the default list.

```yaml
# .github/workflows/dependabot-automerge.yml
name: Dependabot auto-merge
on:
  pull_request:
jobs:
  dependabot-automerge:
    permissions:
      contents: write
      pull-requests: write
      checks: read
      statuses: read
      actions: read
    uses: unibrain1/devkit/.github/workflows/dependabot-automerge.yml@e4b9310e97a0cc666f23dbc5f279efe99f9f6f45 # v1.11.0
```

### Triage across repos

A PR that stays manual waits for a person. `/flow:deps` lists the open
Dependabot PRs and alerts of all repos of one or more owners in one table:
auto-merged, needs decision, and blocked. The default owners come from the
environment variable `FLOW_DEPS_OWNERS`. It analyzes each unique bump once
and merges or closes the PRs that the user accepts in one question.
`flow-deps-triage` collects the facts and changes nothing.

## Required check names

Before the merge, `flow-release-milestone` waits until each required
check of `main` passes. It reads the required names from the branch
protection and the rulesets (the `context` of each check). It finds each
name in the `name` field of `gh pr checks`. A job in a reusable workflow
gets a name of the form `<caller job> / <called job>`, for example
`claude-review / pr-to-milestone-review`. Each required name must be
equal to the name that `gh pr checks <pr>` shows. If a required name does
not match, the script counts that check as pending. At the time limit, it
stops with exit 2 and gives the name, and nothing merges.

## `upstream-sync.yml` (devkit only)

Each Monday, compares each upstream plugin pin in
`.claude-plugin/marketplace.json` with upstream HEAD. The logic is in
`.github/scripts/upstream-sync.sh`. If upstream moved, the job opens a PR
that changes the SHA in the marketplace and in `docs/sources.md`, with a
link to each upstream diff.

The repo setting "Allow GitHub Actions to create and approve pull
requests" must be on. Run the workflow by hand with `gh workflow run upstream-sync.yml`.

The job opens the PR with `GITHUB_TOKEN`, so `github-actions[bot]` is the
author. GitHub starts the PR's `pull_request` workflows, but holds each run
until a person approves it. The required checks `lint` and
`test (ubuntu-24.04)` come from those runs. To merge an upstream-sync PR:

1. Read each upstream diff. The checks do not read it.
2. On the PR, click **Approve and run workflows**. The Claude review runs
   too, and accepts `github-actions[bot]` (see [Bot actors](#bot-actors)).
3. Merge when the required checks pass.

A GitHub App token would start the runs with no approval. Issue #127
declined it: one click for each weekly PR costs less than the App setup.
