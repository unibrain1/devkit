---
description: Session-end update of the Baalda vault UniBrain in 8 vault calls or fewer. Records one daily line and, when the state changed, the resume prompt, the In progress row and one hub log line.
argument-hint: "[force] [activity name or note about the session]"
---

# /brain:wrap: UniBrain procedure

The steps are not in this file. They are in the `baalda-vault` skill of
this plugin. The desktop and phone apps use the same files.

## Steps

1. Load the Baalda tools with ToolSearch:
   `select:mcp__baalda__read_note,mcp__baalda__search_notes,mcp__baalda__edit_note,mcp__baalda__append_note,mcp__baalda__create_note,mcp__baalda__move_note`.
   If no Baalda tools load, tell the user to restart the session. Stop.
2. Read these files with the Read tool:
   - `${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/wrap.md`
   - `${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/lock.md`
   - `${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/header.md`
   - `${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/ids.md`

   If `wrap.md`, `ids.md` or `header.md` cannot be read, tell the user.
   Stop. If `lock.md` cannot be read, tell the user, and continue. Step 1
   of `wrap.md` reads `Vault lock.md` itself.
3. Follow `wrap.md` step by step. Do the steps marked **Claude Code**.
4. Arguments: `$ARGUMENTS`. If they start with `force`, do not do the skip
   of step 0. Use the rest as the activity name or as more facts about the
   session.

## Rules

1. Do not read, search, or write `Areas/Health/` or `Areas/Personal/`
   unless the user asks for them in this session.
2. Write to the vault only through the `mcp__baalda__*` tools. Do not write
   to the local mirror `~/Documents/Baalda Vaults/UniBrain`. It can be days
   old.
3. To change these steps, change the files in the `baalda-vault` skill, not
   this command.
