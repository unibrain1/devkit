# Header: the frontmatter of a UniBrain note

Each note starts with a YAML frontmatter block, the header. The header
follows the Open Knowledge Format (OKF) spec v0.2:
https://raw.githubusercontent.com/GoogleCloudPlatform/open-knowledge-format/main/SPEC.md
(sections 4, 5 and 7).

`wrap.md`, `pickup.md` and `tidy.md` use these rules for each note that
they create, change or move.

## The keys

| Key | Value | Who writes it |
|---|---|---|
| `type` | The kind of note, for example `daily`, `project-hub`, `resume-prompt`, `index`, `resource`, `lesson` | The step that creates the note |
| `title` | The display name. Usually the file name without `.md` | The step that creates the note |
| `description` | One sentence that tells what the note holds | The step that creates the note |
| `status` | The OKF lifecycle of the note: `draft`, `stable` or `deprecated`. No other value. An absent `status` means `stable` | Only the archive rule below writes it |
| `state` | The work state: `active` or `done`. Older notes can have other values, for example `closed` or `sold`. Keep them | The steps, when work starts or ends |
| `generated` | `{ by: <actor>, at: <time> }`: who made the last real change, and when | Each step that creates or changes the note |
| `sources` | A list of `{ id, resource, title }`: the sources of the facts in the note | Only the user, or a session that the user asks |
| `verified` | `{ by: <actor>, at: <time> }`: who checked the note against its sources | Only the vault owner. A step never writes it |
| `stale_after` | A time after which the note is out of date | Only the user, or a session that the user asks |

Keep each other key, for example `tags`, `updated`, `repo` or `date`. Do
not remove a key that this table does not name.

## Actors and times

- An actor is one of:
  - `human:jim` — the vault owner.
  - `claude-code/<model>` — a Claude Code session, for example
    `claude-code/claude-opus-5-5`.
  - `claude-ai/<model>` — a session in the Claude desktop or phone app.
  - `process:<id>` — an automated process, for example
    `process:nightly-backup`.
- A time is ISO 8601 in UTC with `Z`, for example `2026-12-01T18:40:00Z`.
- Use the real current time. Do not invent a time. If the time is not
  known, use the date with `T00:00:00Z` and tell the user.

## Create a note

Write `type`, `title`, `description` and `generated`. For a resume prompt,
also write `state: active`. Do not write `status`. Exception: a note that
you create in `Archive/` gets `status: deprecated`.

```yaml
---
type: resume-prompt
title: Vault header resume prompt
description: Resume prompt for the activity "Vault header".
state: active
generated: { by: claude-code/claude-opus-5-5, at: 2026-12-01T18:40:00Z }
---
```

## Change a note

1. Set `generated` to the actor and the time of this session.
2. If `title` or `description` is missing, add it. Keep an existing
   `title` and `description`.
3. If the note has `status` with a value that is not `draft`, `stable` or
   `deprecated`, rename the key to `state`. Keep the value. If the note
   already has `state`, delete `status` and keep `state`.
4. Do not change other keys.

A header-only fix (the tidy Headers step) is not a change to the text.
It keeps an existing `generated`.

## Append to a note

An `append_note` call cannot change the header. A wrap that only appends
a line or a block keeps the existing `generated`. The appended line or
block has its own date. The tidy Headers step does not change this.

## Move a note to Archive

1. Set `status: deprecated`.
2. When the work of the note ended and `state` is `active` or absent, set
   `state: done`. Keep any other value, for example `closed`.
3. Set `generated` as for a changed note.

## Never

- Never write `verified`.
- Never write `status` with a work value such as `active` or `done`. Use
  `state`.
