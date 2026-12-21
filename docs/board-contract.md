# Board contract

The Repo Pulse board (the `unibrain1/GitHubDashboard` repo) shows the work
of all repos as one kanban board. The board only reads. It gets each card
and each column from GitHub, and the ideas from the Baalda vault. The flow
commands make the GitHub state that the board reads.

This document is the contract between the two. A change here changes the
flow commands and the board together. Make the two changes in the same
milestone.

## Rows

| Row | Repos | A card is |
| --- | --- | --- |
| Code | The product repos | A milestone, or one issue for a hotfix or a major dependency update |
| Ops | `HomeLab` | A milestone (a feature group, not a version), or one issue for a one-off task or a major dependency update |
| Ideas | None. Ideas are in the vault | One row of `Ideas.md` |

In the To decide column, a Code or Ops card is one repo. In the other
columns, a card is a milestone or one issue, as the table says.

Each row has its own work in progress (WIP) limit. The limit counts the
cards in Doing. In the Ideas row, the limit counts the ideas in Shaping. A
card that has a start date in the future does not count.

## Columns and their GitHub state

| Column | Code and Ops card is in this column when |
| --- | --- |
| To decide | One card for each repo that has open `triage` issues with no milestone. The card shows the number of these issues, the number that are 14 days old or less, and the age of the oldest issue. It links to the GitHub issues page for these issues. The card also shows the count of open issues with no milestone. This count includes issues with and without the `triage` label |
| Next | An open milestone has no `issue/` branch and no closed issue. At most one Next milestone for each repo |
| Doing | An open milestone has an `issue/` branch or a closed issue. Also an open hotfix or task issue with a branch |
| Ready, not live | See [Deploy models](#deploy-models). `merge` repos skip this column |
| Live | See [Deploy models](#deploy-models). The board shows Live cards for 7 days |

The paired board change for the To decide row is
unibrain1/GitHubDashboard#184. Make it in the dashboard milestone that pairs
with the devkit release of this contract change.

A milestone card shows the number of closed issues, and a badge for each PR
that waits for the owner's merge. No column holds PRs.

## Deploy models

The `deploy_on` key in `.claude/project.md` gives the model. See
[project-md.md](project-md.md).

| `deploy_on` | Ready, not live | Live |
| --- | --- | --- |
| `merge` | Not used | The deploy workflow run on `main` for the release commit succeeded |
| `image` | The newest image in the registry is not the image that the host runs | The host runs the newest image. The board reads the running containers through the socket proxy, read only |
| `push` | The release is a draft (`release: draft`). The draft means: on the test remote | The release is published and Latest. The deploy procedure publishes it after the push to the prod remote |

A failed deploy run shows on the card as a warning. The card does not move
to Live.

## Dates

An issue or a milestone can have a start date. Put one line in its
description:

```text
not-before: YYYY-MM-DD
```

- Before the date, the card is in a "waiting on a date" fold at the end of
  its cell. It does not count against the WIP limit.
- On the date and after it, the card is at the top of its cell with a "Due"
  mark.
- For an idea, the date is in the `Not before` cell of its row in the vault.

## Ideas

Ideas are rows in the vault note `Ideas.md`. A row has these columns:
Idea, Stage (`Captured` or `Shaping`), Notes, Not before, Updated. An idea
leaves the note by one decision: an issue in a repo, a milestone in a repo,
a project, or a drop. A dropped idea moves to the `Dropped` table of the
note.

## Rules for the flow commands

- `plan-milestone` makes one milestone, the next one. It does not make
  later milestones.
- `groom-backlog` removes an issue from To decide: it sets a milestone, or
  removes `triage` to make a one-off task, or closes the issue.
- The issue branch name starts with `issue/`. The board finds Doing by it.
  `start-issue` names every issue branch `issue/NNN-slug`, whatever the
  labels. A legacy `bug/` or `feature/` branch does not show as Doing.
- `ship-milestone` closes the milestone. With `release: draft` it makes
  a draft release. A `push` repo needs this setting. See the `release` row
  in [project-md.md](project-md.md).
