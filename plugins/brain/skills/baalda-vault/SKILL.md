---
name: baalda-vault
description: Rules for the user's Baalda vault "UniBrain" (second brain). Use it with the Baalda connector or tools, and when the user says "my second brain", "my vault", "my brain", "my inbox", "add to my notes", "remember this in Baalda", "daily note", "wrap", "wrap up", "end the session", "pick up" and an activity name, "tidy", or "clean up the vault", or asks for the status of a project.
---

# Baalda vault: UniBrain

UniBrain is the user's second brain. It is a Baalda vault of Markdown notes. People and AI assistants read and edit it together.

## Before you write

1. Read the vault root `AGENTS.md`. It has the routing table and the vault rules.
2. Read the `AGENTS.md` of the folder that you will write to.
3. Search before you create a note. If a note fits, update it. Do not create a duplicate.

A wrap is the one exception to steps 1 and 2. It follows `references/wrap.md`, which gives the paths and the docIds.

## Where notes go

| What it is | Folder |
|---|---|
| A quick idea or a capture with no home | `Inbox/` |
| A log for one day | `Daily/YYYY-MM-DD` (today's real date) |
| Work with an end point | `Projects/<Project>/`. The hub note has the same name as the folder. |
| An ongoing responsibility | `Areas/` |
| Reusable reference knowledge | `Resources/` |
| A person or organization | `People/` |
| A weekly or milestone review | `Reviews/` |
| Finished work | `Archive/`. A finished resume prompt goes in `Archive/Resume prompts/`. |

## Note header

Each note starts with a frontmatter header that follows the Open Knowledge Format (OKF) spec v0.2. The full rules are in `references/header.md`. Read it before you create, change, or move a note.

| Key | Meaning |
|---|---|
| `status` | The OKF lifecycle of the note: `draft`, `stable`, or `deprecated`. An absent `status` means `stable`. A note that moves to `Archive/` gets `deprecated`. |
| `state` | The work state: `active` or `done`. Older notes can keep other values, for example `closed`. Never put a work state in `status`. |
| `generated` | `{ by, at }`: the actor and the UTC time (with `Z`) of the last real change. Actors: `human:jim`, `claude-code/<model>`, `claude-ai/<model>`, `process:<id>`. |
| `sources` | `{ id, resource, title }` for each source of the facts in the note. Write it only when the user asks. |
| `verified` | `{ by, at }`: who checked the note against its sources. Only the vault owner adds it. Never write `verified`. |
| `stale_after` | The UTC time after which the note is out of date. Write it only when the user asks. |

Each new note also gets `type`, `title`, and `description`.

## Sensitive folders

Do not read or search `Areas/Health/` or `Areas/Personal/` unless the user asks for it in this chat. Do not copy their content into other notes.

## How to edit

1. Change only the part of a note that you mean to change. Do not rewrite a whole note to fix one line.
2. To add to a log or a list, append. Do not replace earlier entries.
3. When you add, rename, move, or delete a note, update the folder's `AGENTS.md` table in the same change.
4. Do not invent a number, date, name, or quote. If a fact is not known, write `unknown`.
5. A project's GitHub repo is the source of truth for code facts. Do not copy a README into the vault.

## Session commands

Each command has one procedure file in this skill. Read the file, then follow it step by step. Claude Code runs the same files through the `brain` plugin commands `/brain:wrap`, `/brain:pickup`, and `/brain:tidy`.

| The user says | Read and follow |
|---|---|
| "wrap", "wrap up", "end the session" | `references/wrap.md` |
| "pick up <activity>", "resume <activity>" | `references/pickup.md` |
| "tidy", "clean up the vault" | `references/tidy.md` |

Tidy holds the vault lock while it writes, so that only one session tidies at a time. Pickup holds it for its one write. Wrap only reads the lock. The steps are in `references/lock.md`. All three commands write note headers by `references/header.md`.

The docIds of the fixed notes are in `references/ids.md`. The docIds of the hubs and of other notes are in the vault note `Note IDs.md`. Wrap finds notes there and does not read the `AGENTS.md` files in steps 0 to 7.

## Work in progress

1. `Projects/In progress.md` has one row for each activity that runs over more than one session.
2. Each activity has one resume prompt note, named `<activity> resume prompt`, in the folder of the hub that owns the work. The hub can be a project hub in `Projects/` or an Area hub, for example `[[Home Assistant]]` in `Areas/Home & HomeLab/`.
3. When the work ends, the prompt gets `state: done` and `status: deprecated`, and moves to `Archive/Resume prompts/`.
4. The `Not before` column holds the first day that the next step can start. The cell is empty or one date `YYYY-MM-DD`, with no time (local date, America/Los_Angeles). An empty cell means no date. A row with a date of today or earlier is **due**, in each State. A row with a later date is **scheduled**. If the activity has more than one date, the cell holds the earliest open date, and the resume prompt lists the others.
5. Do not rename a column. The GitHub Dashboard and the Herdr mod find the columns by their header names: Activity, Project, State, Stage, Next step, Not before, Waiting on, Resume prompt, Prompt note, Updated.

## When you finish

Tell the user which notes you created or changed, with their paths.
