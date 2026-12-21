# Tidy: weekly clean-up of UniBrain

Use these steps when the user says "tidy" or "clean up the vault", or types
`/brain:tidy` in Claude Code. Do a tidy once a week. Wrap adds to the vault, and
tidy keeps the notes small enough to read.

## Rules

1. Move, do not delete. Old text goes to `Archive/`. Ask the user before you
   delete a note.
2. Read a note before you write it. Pass its `revision` as
   `expectedRevision`.
3. Copy text word for word when you move it. Do not summarize text in
   `Archive/`. The only summary is the hub line of step 5.
4. Do not change a State in `Projects/In progress.md` without the user's word.
5. Hold the vault lock for all writes. Follow `references/lock.md`.
6. Write the header of each note that you create, change, or move by
   `references/header.md`. Never write `verified`.

## Steps

0. **Lock.** Get the vault lock (`references/lock.md`, "Get the lock").
   Use the command `tidy`.
1. Read the root `AGENTS.md` and `Archive/AGENTS.md`.
2. **Open questions.** In `Inbox/Open questions.md`:
   1. Move each checked line at once to
      `Archive/Open questions answered <YYYY>.md`, under the heading of its
      project. A wrap moves its own lines, so this step moves the lines that
      you checked by hand. `<YYYY>` is the year of the answer. A line with
      no project heading goes under `## Life`. Create the note if it does
      not exist, and add it to `Archive/AGENTS.md`.
   2. Make a list of the open lines that are more than 30 days old. Ask
      the user for each line: keep, answer, or drop. Move a dropped line to the
      archive note, checked, with `Dropped <date>`, under the heading of its
      project.
3. **Work in progress.** In `Projects/In progress.md`:
   1. Make a list of the rows whose Updated date is more than 7 days old.
      Ask the user which to set to `waiting` or `paused`, and which ended.
   2. Make a list of the missed reminders: the rows whose `Not before` date
      is more than 7 days before today, and whose Updated date is not later
      than that date. Ask the user for each row: do the step now, set a new
      date, or clear the cell. Change the cell only with the user's word.
4. **Finished prompts.** Find each resume prompt outside `Archive/` with
   `state: done` or `state: closed`. Also find the older form, with the
   same value in `status`. For the older form, first rename `status` to
   `state` (`references/header.md`, "Change a note", step 3). Set
   `status: deprecated` (`references/header.md`, "Move a note to
   Archive"). Move it to `Archive/Resume prompts/`. Update the index of
   the old folder and of `Archive/Resume prompts/AGENTS.md`.
5. **Hub logs.** The age limit is 30 days. The size limit is 20 KB of
   note text (20,000 characters). A summary line of an earlier tidy is
   not a log line. For each hub note:
   1. Select the log lines that are more than 30 days old.
   2. If the hub is larger than 20 KB after you remove the selected
      lines, also select the oldest remaining log lines, one at a time,
      until the hub is smaller than 20 KB. Count the summary lines of
      sub-step 5 in the size.
   3. Copy the selected lines word for word to
      `Archive/<Hub> log <YYYY>.md`, where `<YYYY>` is the year of the
      lines. Put each block under a heading that names its date range:
      `## <first date> to <last date>`. Append the blocks in date order.
      Lines of two years make two blocks, one in each year's note. Create
      the note if it does not exist, and add it to `Archive/AGENTS.md`.
   4. Write the Archive note first. Read the Archive note again. Check
      that each selected line is in the Archive note word for word. If a
      line is missing, copy it again. Do not change the hub until all the
      selected lines are in the Archive note.
   5. Then, in the hub, replace each block with one summary line where
      the lines were:
      `Older log lines, <first date> to <last date> (<count> lines): <main outcomes, 200 characters or fewer>. [[<Hub> log <YYYY>#<first date> to <last date>]]`
   6. Keep the status lines and the open questions in the hub. If the hub
      is still larger than 20 KB when no log lines remain to move, tell the
      user. Do not move other text.
   7. Read the hub again. Check that it is smaller than 20 KB.
6. **Daily index.** In `Daily/AGENTS.md`:
   1. Add a row for each daily note that has no row. Wrap does not write
      this index. Make the summary from the daily lines of the note: the
      hubs as links, then the main outcome, in 200 characters or fewer.
   2. Shorten each summary of more than 200 characters. Keep the hub links
      and the main outcome from the daily note.
   3. If the table has more than 60 rows, move the rows of earlier months
      to `Archive/Daily index <YYYY-MM>.md`.
7. **Indexes.** For each folder `AGENTS.md`, compare the table with the
   notes in the folder (`list_notes` with the folder path). Add a row for
   each note with no row. Remove each row whose note does not exist. Tell
   the user each change.
8. **Inbox.** List the notes in `Inbox/` that are more than 7 days old,
   except `Open questions.md` and `AGENTS.md`. Ask the user where each one
   goes.
9. **Headers.** Fix each note whose header is out of date. Do not read or
   write a note in `Areas/Health/` or `Areas/Personal/`. Do not fix
   `Vault lock.md`. It has no header (`references/lock.md`).
   1. List the notes with `list_notes`, with `limit` 200, and each
      `nextCursor`. Keep each note's `updatedAt`.
   2. Read each note. Fix its header by `references/header.md`:
      1. If the note has no frontmatter, add `type`, `title`,
         `description` and `generated`.
      2. If `status` has a value that is not `draft`, `stable` or
         `deprecated`, rename the key `status` to `state`. Keep the value.
         If the note already has `state`, delete `status` and keep `state`.
      3. If `title`, `description` or `generated` is missing, add it.
      4. If the note is in `Archive/` and has no `status`, add
         `status: deprecated`.
   3. For a `generated` that you add, `by` is the actor of this session.
      `at` is the note's `updatedAt` from step 9.1, in the form
      `2026-12-01T18:40:00Z`. It records the last change to the text, not
      the header fix. Do not change a `generated` that exists.
   4. Do not change the body of a note in this step.
   5. A header fix can take a long time. Replace the time in the lock line
      every 10 minutes (`references/lock.md`).
10. Append one section to today's daily note: `## Vault tidy`. Write the
    counts: lines moved, prompts archived, logs trimmed, index rows fixed,
    headers fixed.
11. **Lock.** Release the vault lock (`references/lock.md`, "Release the
    lock").
12. Tell the user each note that you created, changed, or moved, with its path.
