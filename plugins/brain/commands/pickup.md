---
description: Session-start counterpart of /brain:wrap. Reads the activity row in Projects/In progress.md, its resume prompt, the hub, and the open questions in the Baalda vault UniBrain, checks the repo state, and starts the next step.
argument-hint: "[activity or project name]"
---

# /brain:pickup: UniBrain procedure

The steps are not in this file. They are in the `baalda-vault` skill of
this plugin. The desktop and phone apps use the same files.

## Steps

1. Load the Baalda tools with ToolSearch:
   `select:mcp__baalda__read_note,mcp__baalda__search_notes,mcp__baalda__list_notes,mcp__baalda__edit_note,mcp__baalda__append_note,mcp__baalda__create_note,mcp__baalda__move_note`.
   If no Baalda tools load, tell the user to restart the session. Stop.
2. Read these files with the Read tool:
   - `${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/pickup.md`
   - `${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/lock.md`
   - `${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/header.md`
   - `${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/ids.md`

   If `pickup.md` cannot be read, tell the user. Stop. If another file
   cannot be read, tell the user which file is absent, and continue.
3. Follow `pickup.md` step by step. Do the steps marked **Claude Code**.
4. Arguments: `$ARGUMENTS`. Use them as the activity name.

## Rules

1. Do not read, search, or write `Areas/Health/` or `Areas/Personal/`
   unless the user asks for them in this session.
2. Write to the vault only through the `mcp__baalda__*` tools. Do not write
   to the local mirror `~/Documents/Baalda Vaults/UniBrain`. It can be days
   old.
3. To change these steps, change the files in the `baalda-vault` skill, not
   this command.
