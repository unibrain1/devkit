# Wrap: record the session in UniBrain

Use these steps when the user says "wrap", "wrap up", or "end the session", or
types `/brain:wrap` in Claude Code. A step marked **Claude Code** applies only
when you can run shell commands. Skip it in the desktop and phone apps.

A wrap writes only what changed, in few vault calls. The detail stays in
the repo, the resume prompt, and the hub log.

## Rules

1. Write only through the Baalda tools.
2. Never call `list_notes`. Find each note by `references/ids.md`, "Find a
   note". Do not read an `AGENTS.md` file in steps 0 to 7. Steps 8 to 10 may
   read the one that they update.
3. Use `edit_note` or `append_note`. Do not rewrite a whole note.
4. Give each `append_note` an `idempotencyKey`. When you retry an append,
   use the same key.
5. Do not invent a number, date, name, PR number, or commit hash. If a fact
   is not known, write `unknown`.
6. Do not commit, push, or merge in a repo. Wrap writes to the vault only.
7. Wrap reads the vault lock, but never takes it (`references/lock.md`).
8. Write the header of each note that you create or move by
   `references/header.md`. An append keeps `generated` ("Append to a
   note" there). Never write `verified`.
9. Do not read a note again to check a write. A write that returns a
   `revision` is done.
   One exception: a `create_note` result with `adopted: true` is not done.
   Follow step 5.4.
   If Baalda refuses a write, read the note, and do the write one more time.
   If it fails again, tell the user which write failed.

## Call budget

A wrap of work that continues makes 8 vault calls or fewer:

| # | Call | When |
|---|---|---|
| 1 | `read_note` `Vault lock.md` | Always |
| 2 | `read_note` `Projects/In progress.md` | Always |
| 3 | `search_notes` for today's date | Only when the session has no docId for today's daily note |
| 4 | `append_note` daily line, or `create_note` for a new daily note | When there is a delta |
| 5 | `append_note` resume prompt state block | Only when the state changed |
| 6 | `edit_note` In progress row | Only when the state changed |
| 7 | `append_note` hub log line | Only when the state changed |
| 8 | `edit_note` `Inbox/Open questions.md` | Only when the session has a new `unknown` |

These calls are outside the budget. Do them only when they apply: a
`read_note` of `Note IDs.md`, a `search_notes` for a prompt or a hub with no
known docId, the row that you add to `Note IDs.md` then, one retry after a
refused write, the append after an adopted create (step 5.4), the end of an
activity (step 8), the calls for an answered or dropped open question (step
7.2: the Archive search, create, index edit, and write, and the Inbox delete), a lesson
(step 9), and an Inbox note (step 10).

## Steps

0. **Skip.** Write nothing, and tell the user why, when one of these is
   true:
   - The session did no work worth a record.
   - The session only merged or closed Dependabot PRs.
   - The session changed only metadata: labels, milestones, issue or PR
     text, or board fields. It changed no code, config, or doc.

   If the user says "wrap anyway", or gives the argument `force`, do not
   skip.
1. **Lock.** Read `Vault lock.md` (call 1). If the lock line is
   `held by ... for tidy ...` and the lock is not stale, tell the user the
   name and the time from the lock line. Ask the user: wait and try again,
   or stop. Do not write to the vault while tidy holds the lock. Another
   lock line does not stop a wrap.
2. **Row.** Read `Projects/In progress.md` (call 2). Keep its `revision`.
   In a second wrap of the same session, read the note again. A `revision`
   from an earlier wrap is out of date.
   Find the row of the activity.
3. **Claude Code.** For each repo that the session changed, collect the
   facts:
   1. Run `git log --oneline --since=midnight`.
   2. Run `gh pr list --state merged --search "merged:>=<today>"` and
      `gh pr list --author @me`.
   3. Record what merged, what is open, and what is deployed. If the deploy
      state is not known, write `unknown`.
4. **Delta.** Compare the facts of the session with the row and with each
   earlier wrap of this session. Keep only the new facts. If there are no
   new facts, tell the user. Write nothing. The state changed when one of
   these changed: State, Stage, Next step, Not before, Waiting on, or a
   decision of the user.
5. **Daily line.** Use today's real date (America/Los_Angeles).
   1. Write one line:
      `- [[<Hub>]] <activity>: <outcome>. Next: <step>.`
      The outcome names what merged or deployed, with PR numbers and short
      commit hashes. Keep the line at 300 characters or fewer.
   2. Make the key `wrap-<YYYY-MM-DD>-<activity-slug>-<id>`. `<id>` is 4
      random hex characters, made once for each wrap. After a `/clear`, a
      new wrap has a new id and can repeat a line. If the session lost its
      earlier wrap, read the daily note before you append.
   3. If the session has no docId for `Daily/<YYYY-MM-DD>`, call
      `search_notes` with the date (call 3).
   4. If the daily note exists, append the line with the key (call 4). If
      not, create `Daily/<YYYY-MM-DD>.md` (the folder `Daily/` is in
      `references/ids.md`) with the header of a new note
      (`references/header.md`, `type: daily`, description
      `Log of <YYYY-MM-DD>.`) and the line as its body (call 4).
      If the result of `create_note` has `adopted: true`, another session
      made the note first. Do not treat the line as written. Append the line
      to that note with `append_note` and the key of step 5.2. Do not change
      the header of that note.
   5. Do not write the daily index `Daily/AGENTS.md`. Tidy adds its rows.
6. **State.** Do this step only when the state changed.
   1. Resume prompt (call 5). Append one block:
      `## State <YYYY-MM-DD>`, then the current state, the new approvals,
      and the next steps. Write only what changed. Pickup reads the newest
      block as the current state. Use the key
      `wrap-<YYYY-MM-DD>-<activity-slug>-<id>-prompt`.
   2. If the work started in this session, create the prompt in the hub's
      folder in place of the append. Include what to read first, the
      current state, the approvals, the next steps, and the rules. A new
      prompt gets `state: active`.
   3. Row (call 6). Edit the row with `edit_note` and the `revision` from
      step 2: State, Stage, Next step, Not before, Waiting on, Resume prompt,
      Prompt note, Updated. In the same call, set the `generated` line of
      the header. If the work started in this session, insert a new row.
   4. **Not before.** If the next step can start only on or after a date,
      write that date in `Not before`: one `YYYY-MM-DD`, with no time. Put
      a time of day in Next step. If the activity has more than one date,
      write the earliest open date, and list the others in the resume
      prompt.
      When the dated step is done, clear the cell, or write the next open date.
      Do not invent a date. If the user gave none, ask.
   5. Hub (call 7). Append one dated log line for the change:
      `- <YYYY-MM-DD>: <decision or change>.` Use the key
      `wrap-<YYYY-MM-DD>-<activity-slug>-<id>-hub`. Do not edit the status
      lines of the hub.
   6. The dashboard reads `Projects/In progress.md` live. Do not copy rows
      into `Dashboards/Home.html`.
7. **Open questions.** `Inbox/Open questions.md` has one `## <Hub>`
   section for each project. The section name is the hub name. A question
   that is not about a project goes under `## Life`.
   1. Add one line for each fact that you wrote as `unknown` and that
      only the user knows, in one `edit_note` call (call 8). Use the format
      `- [ ] <question> (asked <date>) → [[<Note>]]`. For each line, use an
      `insert_after` edit. The anchor is the `## <Hub>` heading line and
      the blank line after it (`"## <Hub>\n\n"`). The newline stops
      `## Elan Registry` from matching `## Elan Registry Monitoring`.
      If Baalda refuses the call because a section is absent, read the
      note. Append `## <Hub>` and its lines with `append_note` and the key
      `wrap-<YYYY-MM-DD>-<activity-slug>-<id>-questions`. Put all new lines
      of the absent section in that append. Then do again each edit for a
      section that exists. This is the one retry of rule 9.
   2. If the session answered an open line that it read before (for
      example in a pickup or in `/flow:plan-milestone`), or the user
      dropped it, move the line. An answered or dropped line is a delta
      (step 4):
      1. If the line was answered, write the answer in the note that owns
         the fact.
      2. Find `Archive/Open questions answered <YYYY>.md` with
         `search_notes`. `<YYYY>` is the year of the answer. If the note
         does not exist, create it with the header of a new note
         (`references/header.md`), the `## <Hub>` heading and the line as
         its body, and add it to `Archive/AGENTS.md`. Then go to step 7.2.4.
      3. Write the line to the Archive note, checked, with
         `Answered <date>: <answer>` or `Dropped <date>` at the end. Put it
         under the `## <Hub>` heading, with `insert_after` as in step 7.1.
         If the heading is absent, append the heading and the line with
         `append_note` and the key
         `wrap-<YYYY-MM-DD>-<activity-slug>-<id>-answered`.
      4. Then delete the line from the Inbox note with `edit_note`
         (`delete`, the line as the find text). Write the Archive note
         first, so a failed delete cannot lose the line. If the delete
         fails, retry only the delete.
   3. Never check a line without an answer or a drop. Do not keep a checked
      line in the Inbox note.
8. **End of work.** If the user says that the work ended, delete its row in
   place of the row edit. Do not decide this yourself: ask the user if it is
   not clear. Set the prompt's `state: done` and `status: deprecated`. Move the prompt
   to `Archive/Resume prompts/`.
   Update the index of the old folder and of
   `Archive/Resume prompts/AGENTS.md`. Append the hub log line once (step 6.5,
   call 7). Do not append a state block (step 6.1) for an ended activity.
9. **Lessons.** Do this step only if the session made a rule that applies
   to more than one project. Search `Resources/AI & Claude/`. Update a note
   that fits, or create one. Update its `AGENTS.md`.
10. **Inbox.** Do this step only if the session had an idea with no home.
    Put it in `Inbox/` and update `Inbox/AGENTS.md`.
11. Tell the user each note that you created or changed, with its path, and
    the number of vault calls. Give the next step in one line.
