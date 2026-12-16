# Session overhead

`scripts/session-overhead.py` measures how much of each Claude Code session
goes to workflow steps and not to the work. The owner runs it before a
milestone release and uses the numbers to decide what to change next.

Run it from the repo root. The date is the first session date to include:

```bash
python3 -I scripts/session-overhead.py 2026-12-11
```

The script reads the transcripts in `~/.claude/projects` and changes
nothing. The output has dates, counts, and shares only. It has no message
text, tool input, path, or project name. Record the numbers on the issue or
the milestone, because Claude Code deletes old transcripts.

## Output

| Part | Content |
| --- | --- |
| Type table | One line for each session type, with medians for each session |
| `narrow%` | Share of calls that are not work, work agents, or `flow-*` scripts. Review agents are in this share |
| `wide%` | `narrow%` plus the `flow-*` script calls |
| Share of all tool calls | The calls of all sessions, by category |
| Typed vault commands | How many times the user typed `wrap`, `pickup`, or `tidy` |
| Sessions with a typed wrap | The vault calls of the whole session |
| Each wrap | The vault calls of the wrap only. `/brain:wrap` has a limit of 8 |
| By month | The number of sessions and the total `narrow%` |

## Session rules

- A session counts when it has 10 tool calls or more, starts on or after the
  date, and its file changed on or after the date.
- Subagent transcripts and `scratch-workspaces` projects do not count.
- The first rule that matches gives the type: `milestone` (a milestone
  command), `issue` (an issue command), `dependabot` (the first message names
  Dependabot or a bump), `vault` (a vault command, or more than 60% vault
  calls), `other`.
- A wrap starts at the command. It ends at the next typed message, the next
  command, or the end of the session. A task notice, an interrupt line, the
  output of a local command, or a compaction summary does not end it.

## Differences from the 2026-12-11 baseline

The session rules are the same, except for the command names in item 1. The
first script was a local file.

1. The names `brain:wrap`, `brain:pickup`, and `brain:tidy` count the same as
   the old names. The old script did not know them, so it gave many of these
   sessions the wrong type.
2. The counts of typed vault commands are new.
3. The vault calls of each wrap are new. The old script gave only the vault
   calls of the whole session.
4. Wraps that Claude started through the Skill tool are new, on their own
   line. A Skill tool wrap does not set the session type by itself, and it is
   not in the typed count.
5. The line `sessions that ran /wrap` is now `sessions with a typed wrap`.
6. The script skips a file or a line that it cannot read, and prints the
   number of them to stderr. It also warns when it finds no transcript to
   read for the date.
7. The file with one row for each session is gone, and so is the default
   date.

## Known limits

- The typed column also counts lines that the user did not type, such as task
  notices and interrupt lines. The baseline counts them too.
- A wrap in a session with fewer than 10 tool calls does not count.
- A wrap that ran through the `baalda-vault` skill does not count as a wrap.
  That skill also does other vault work.

## The 2026-12-11 baseline

949 sessions, from 2026-11-10 to 2026-12-11. The table has the number of
sessions, and medians for each session.

| Type | Sessions | Calls | Typed | `narrow%` | `wide%` | Ask | Review agents | Vault |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| issue | 584 | 40 | 6 | 21.4 | 37.4 | 2 | 1 | 0 |
| milestone | 140 | 50 | 5 | 54.8 | 63.0 | 2 | 0 | 0 |
| dependabot | 22 | 30.5 | 4.5 | 66.7 | 66.7 | 0 | 0 | 17 |
| vault | 167 | 56 | 8 | 56.4 | 57.9 | 0 | 0 | 25 |
| other | 36 | 26.5 | 6 | 10.3 | 15.5 | 0 | 0 | 0 |

Share of all tool calls: work 54.9%, vault 17.8%, `flow-*` scripts 7.5%,
tasks 5.5%, questions 3.9%, review agents 3.6%, work agents 2.6%, skills
2.5%, tool search 1.7%. 302 sessions had a typed wrap, with a median of 24
vault calls in the session.
