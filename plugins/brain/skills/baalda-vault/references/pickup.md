# Pick up: start a session from UniBrain

Use these steps when the user says "pick up <activity>" or "resume <activity>",
or types `/brain:pickup` in Claude Code. A step marked **Claude Code** applies only
when you can run shell commands. Skip it in the desktop and phone apps.

## Rules

1. The repo is the source of truth for code facts. If the vault and the
   repo do not agree, believe the repo and tell the user.
2. The resume prompt holds the approvals and the stop rules for the work.
   Obey them.

## Steps

1. Read the root `AGENTS.md` and `Projects/In progress.md`. Make a list of
   the **due** rows: the rows whose `Not before` date is today or earlier
   (local date, America/Los_Angeles). A row with a later date is
   **scheduled**. A row with an empty cell has no date.
2. Find the activity row:
   1. If the user named an activity, find the row whose Activity or Project
      matches it. If exactly one row matches, use it. Go to step 3.
   2. **Claude Code.** If no row or more than one row matches, find the
      rows for the current repo. Run `git remote get-url origin`. A row is
      for the current repo if the `repo:` key of its hub names the same
      GitHub repo.
   3. Ask the user to select a row. Show at most 4 rows with State `active` or
      `waiting`: the due rows first, then the current-repo rows (Claude
      Code only), then `active`, then `waiting`. Mark a due row with
      "due since <date>" and a scheduled row with "scheduled for <date>".
      Mark one row as recommended. Name the other rows in the question
      text.
   4. If no row matches, search the vault for the hub. Tell the user that no
      resume prompt exists. Stop.
3. Read the note in the Prompt note column. If the Resume prompt cell names
   a section, read that section. If the prompt has `## State <date>`
   blocks, the newest block is the current state. Keep the docId of the
   prompt for the wrap.
4. Read the hub: the status lines and the last 10 log lines.
5. Find the newest daily line for the hub: a line that starts with
   `- [[<Hub>]] <activity>:`. Older daily notes have a section
   `## [[<Hub>]] <activity>` in place of a line. Read the daily notes from
   the row's Updated date to today, newest first, or search for
   `[[<Hub>]]`. Read the newest line or section for the activity.
6. Read `Inbox/Open questions.md`. Read the whole `## <Hub>` section. The
   section name is the hub name. Find the 2 oldest open lines, by the
   `(asked <date>)` text.
7. If the row's Updated date is more than 7 days old, tell the user. Offer to
   set the State to `waiting`. If the user says yes, get the vault lock
   (`references/lock.md`, command `pickup`), edit the row, update the
   note header (`references/header.md`, "Change a note"), then release
   the lock.
8. **Claude Code.** Check the repo:
   1. If the current directory is not the project's repo, tell the user the
      repo path. Ask whether to continue here.
   2. Run `git status -sb`, `git log --oneline -5`, and
      `gh pr list --author @me`.
   3. Compare the result with the Stage and Next step of the row. Tell the user
      each difference.
9. Give the user a brief of seven lines or fewer: the activity, the stage, the
   next step, each difference from step 8, the number of open lines in the
   hub section from step 6, the first question of the resume prompt, and
   one line that names each other due row from step 1.
   After the brief, ask about the 2 oldest open lines from step 6 in one
   question: answer, keep, or drop. In Claude Code, ask with
   AskUserQuestion. In the apps, ask in one message. Ask no more about open
   lines. The rest
   of the section waits for the weekly tidy. Wrap step 7.2 moves an
   answered or dropped line (`references/wrap.md`).
10. If the row is scheduled, say "scheduled for <date>". Ask the user
    whether to start before that date, and wait for the answer. If the
    user says no, stop.
11. Follow the resume prompt. If it says to ask the user first, ask and wait.
    Outside Claude Code, if the work needs code changes, tell the user to start
    it in Claude Code in the project's repo.
12. When the session ends, do the wrap steps (`references/wrap.md`).
