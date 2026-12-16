#!/bin/bash
#
# Tests for scripts/session-overhead.py. Each scenario writes made-up
# transcripts to a temp folder and runs the script on that folder with --root.
#
# Usage: bash tests/scripts/test-session-overhead.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/scripts/session-overhead.py"
DOC="$REAL_REPO/docs/session-overhead.md"
MARKER="ZQPRIVATEZQ"
TMPROOT="$(mktemp -d)" || exit 1

# Each helper below prints transcript lines. The date is the session start.
DAY="2026-06-15"
user() { jq -nc --arg t "$1" --arg d "${DAY}T10:00:00Z" '{type: "user", timestamp: $d, message: {content: $t}}'; }
cmd() { user "<command-message>$1</command-message><command-name>/$1</command-name><command-args>$MARKER</command-args>"; }
# tool <count> <tool-name> [input-json]
tool() {
    local i
    for ((i = 0; i < $1; i++)); do
        jq -nc --arg n "$2" --argjson in "${3:-{\}}" --arg d "${DAY}T10:01:00Z" \
            '{type: "assistant", timestamp: $d, message: {content: [{type: "tool_use", name: $n, input: $in}]}}'
    done
}
work() { tool "$1" Read "{\"file_path\": \"/$MARKER\"}"; }
vault() { tool "$1" mcp__baalda__edit_note "{\"text\": \"$MARKER\"}"; }

# session <root> <project/name>: stdin becomes one transcript.
session() {
    mkdir -p "$(dirname "$1/$2")"
    cat > "$1/$2.jsonl"
}

run() { python3 -I "$SCRIPT" 2026-06-01 --root "$1" 2>&1; }

# has <label> <output> <extended-regex>
has() {
    if printf '%s\n' "$2" | grep -qE -- "$3"; then
        pass "$1"
    else
        fail "$1" "want: $3" "output: [$2]"
    fi
}

# 1. The documented command names the script. A missing or bad argument
# gives exit 2.
if grep -qF 'python3 -I scripts/session-overhead.py 20' "$DOC" 2>/dev/null; then
    pass "the doc has the command"
else
    fail "the doc has the command"
fi
mkdir -p "$TMPROOT/empty"
out="$(run "$TMPROOT/empty")"; rc=$?
if [ "$rc" -eq 0 ]; then pass "no transcripts: exit 0"; else fail "no transcripts: exit 0" "exit: $rc" "output: [$out]"; fi
has "no transcripts: a warning" "$out" '^session-overhead: found no transcript to read'
for args in "" "June" "2026-06-01 --root $TMPROOT/absent"; do
    # shellcheck disable=SC2086 # the words are separate arguments
    python3 -I "$SCRIPT" $args >/dev/null 2>&1; rc=$?
    if [ "$rc" -eq 2 ]; then pass "bad arguments [${args%% *}]: exit 2"; else fail "bad arguments [$args]" "exit: $rc (want 2)"; fi
done

# 2. Private text is not in the output: messages, commands, tool names and
# inputs, project folder names, and a broken line.
r="$TMPROOT/private"
{ user "$MARKER"; cmd brain:wrap; cmd "$(echo "$MARKER" | tr '[:upper:]' '[:lower:]')"; work 10; vault 2
  tool 1 "mcp__$MARKER" "{\"a\": \"$MARKER\"}"
  tool 1 Bash "{\"command\": \"flow-x $MARKER\"}"
  tool 1 Agent "{\"subagent_type\": \"$MARKER\"}"
  tool 1 Skill "{\"skill\": \"$MARKER\"}"
  echo "{\"type\": \"user\", $MARKER"
  echo "\"$MARKER\""; } | session "$r" "-Users-$MARKER/$MARKER"
out="$(run "$r")"; rc=$?
if [ "$rc" -eq 0 ] && ! printf '%s' "$out" | grep -qi "$MARKER"; then
    pass "private text is not in the output"
else
    fail "private text is not in the output" "exit: $rc" "output: [$out]"
fi
has "the private session is counted" "$out" '^sessions with >=10 tool calls since 2026-06-01: 1$'

# 3. Old and new names count, and the sessions get the type vault.
r="$TMPROOT/names"
for name in wrap pickup tidy brain:wrap brain:pickup brain:tidy; do
    { cmd "$name"; work 10; } | session "$r" "p/${name/:/-}"
done
out="$(run "$r")"
has "old and brain: names count" "$out" '^typed vault commands: wrap 2, pickup 2, tidy 2$'
has "each of the six sessions has the type vault" "$out" '^vault +6 '
{ user "/brain:wrap"; work 10; } | session "$TMPROOT/plain" p/a
has "a command as plain text counts" "$(run "$TMPROOT/plain")" '^typed vault commands: wrap 1,'

# A wrong-typed field or a free-text timestamp is skipped, with no crash.
r="$TMPROOT/malformed"
{ jq -nc --arg m "$MARKER" '{type: "user", timestamp: $m, message: {content: [{type: "text", text: 5}]}}'
  jq -nc '{type: "user", timestamp: 5, message: {content: "a"}}'
  tool 1 Agent '{"subagent_type": ["a"]}'; tool 1 Bash '{"command": 5}'
  jq -nc '{type: "assistant", message: {content: [{type: "tool_use", name: 5}]}}'
  work 10; } | session "$r" p/a
out="$(run "$r")"
has "malformed fields: the session counts" "$out" '^other +1 +10 '
has "malformed fields: the skipped lines are reported" "$out" '^session-overhead: could not read 4 lines\.$'
has "malformed fields: the month comes from a real date" "$out" '^  2026-06 +1 sessions'
{ jq -nc --arg m "$MARKER" '{type: "user", timestamp: $m, message: {content: "a"}}'
  work 10 | jq -c 'del(.timestamp)'; } | session "$TMPROOT/no-date" p/a
has "a free-text timestamp is not printed" "$(run "$TMPROOT/no-date")" '^  no date +1 sessions'

# 4. Type rules: another plugin's prefix stays, the issue type comes before
# the vault type, and only the first message can give the type dependabot.
r="$TMPROOT/types"
{ cmd commit-commands:commit-push-pr; work 10; } | session "$r" p/other
{ cmd flow:start-issue; work 10; cmd brain:wrap; vault 2; } | session "$r" p/issue
{ cmd flow:ship-issue; work 10; } | session "$r" p/ship
{ cmd flow:plan-milestone; cmd flow:start-issue; work 10; } | session "$r" p/milestone
{ user "Review the dependabot PR"; work 10; } | session "$r" p/dependabot
{ user "bump the pins"; work 10; } | session "$r" p/bump
{ user "hello"; user "see the dependabot PR"; work 10; } | session "$r" p/later-message
{ user "hello"; work 39; vault 61; } | session "$r" p/vault
{ user "hello"; work 4; vault 6; } | session "$r" p/vault-60-percent
out="$(run "$r")"
for want in "issue 2" "milestone 1" "dependabot 2" "vault 1" "other 3"; do
    has "type and sessions: $want" "$out" "^${want/ / +} "
done

# 5. Vault calls of each wrap. Calls before the wrap, after the next typed
# message, and after the next command do not count. A notice does not end it.
r="$TMPROOT/wraps"
{ cmd brain:pickup; vault 5; work 10
  cmd brain:wrap; vault 2; user "<task-notification>x</task-notification>"; vault 1
  user "one more thing"; vault 6
  cmd wrap; vault 9; cmd brain:tidy; vault 7; } | session "$r" p/a
out="$(run "$r")"
has "two wraps in one session have 3 and 9 calls" "$out" \
    '^  typed +2 wraps; vault calls: median 6(\.0)?, p75 3, max 9; over 8 calls: 1$'
has "the session line has all vault calls" "$out" \
    '^sessions with a typed wrap: 1; median vault calls in the session: 30;'

# Lines that the user did not type do not end a wrap.
meta() { user "$1" | jq -c '.isMeta = true'; }
result() { jq -nc '{type: "user", message: {content: [{type: "tool_result"}, {type: "text", text: "x"}]}}'; }
r="$TMPROOT/notices"
{ cmd wrap; work 10
  meta x; vault 1
  user x | jq -c '.isSidechain = true'; vault 1
  result; vault 1
  user "[Request interrupted by user]"; vault 1
  user "This session is being continued from another one"; vault 1
  user "<local-command-stdout>x</local-command-stdout>"; vault 1; } | session "$r" p/a
has "a notice, a meta or subagent line, or a tool result does not end a wrap" "$(run "$r")" \
    '^  typed +1 wraps; vault calls: median 6, '
r="$TMPROOT/p75"
{ work 10; for n in 1 2 3 4 5; do cmd wrap; vault "$n"; done; } | session "$r" p/a
has "p75 of 1 to 5 is 4" "$(run "$r")" '^  typed +5 wraps; vault calls: median 3, p75 4, max 5;'

{ work 10; cmd wrap; vault 8; } | session "$TMPROOT/limit" p/a
has "a wrap with 8 vault calls is not over the limit" "$(run "$TMPROOT/limit")" 'max 8; over 8 calls: 0$'

# The shares of 20 calls: 7 work, 4 agent, 3 flow script, 2 review agent, and
# 1 each of question, task, tool search and plan mode. Task is the old name of
# the Agent tool.
r="$TMPROOT/shares"
{ user a; work 7; tool 4 Agent '{"subagent_type": "Explore"}'; tool 3 Bash '{"command": "flow-repo"}'
  for name in Agent Task; do tool 1 "$name" '{"subagent_type": "flow:code-reviewer"}'; done
  for name in AskUserQuestion TaskCreate ToolSearch EnterPlanMode; do tool 1 "$name"; done; } | session "$r" p/a
out="$(run "$r")"
has "narrow% is 30 and wide% is 45" "$out" '^other +1 +20(\.0)? +1(\.0)? +30\.0 +45\.0 +30\.0 '
has "the month line has the narrow share" "$out" '^  2026-06 +1 sessions  30\.0%$'

# 6. Skill tool wraps have their own line and do not change the type.
r="$TMPROOT/skill"
{ user "please wrap"; work 10; tool 1 Skill '{"skill": "brain:wrap"}'; vault 4; } | session "$r" p/a
out="$(run "$r")"
has "a Skill wrap has its own line" "$out" '^  Skill tool +1 wraps; vault calls: median 4, '
has "a Skill wrap is not a typed wrap" "$out" '^typed vault commands: wrap 0,'
has "a Skill wrap does not change the type" "$out" '^other +1 '
{ user "please wrap"; work 10; tool 1 Skill '{"skill": "wrap"}'; vault 4; } | session "$TMPROOT/skill-old" p/a
has "the old Skill name counts" "$(run "$TMPROOT/skill-old")" '^  Skill tool +1 wraps;'
r="$TMPROOT/skill-open"
{ cmd brain:wrap; work 10; tool 1 Skill '{"skill": "brain:wrap"}'; vault 4; } | session "$r" p/a
out="$(run "$r")"
has "a Skill call in an open wrap: the typed wrap gets the calls" "$out" '^  typed +1 wraps; vault calls: median 4, '
has "a Skill call in an open wrap is not a second wrap" "$out" '^  Skill tool +0 wraps;'

# 7. The baseline session rules.
r="$TMPROOT/rules"
{ user a; work 10; } | session "$r" p/counted
{ user a; work 9; } | session "$r" p/short
{ user a; work 10; } | session "$r" p/x/subagents/agent
{ user a; work 10; } | session "$r" tmp-scratch-workspaces-1/a
(DAY="2026-05-31"; { user a; work 10; } | session "$r" p/started-early)
{ user a; work 10; } | session "$r" p/old-file
touch -t 202605010000 "$r/p/old-file.jsonl"
has "only the session that meets each rule counts" "$(run "$r")" '^sessions with >=10 tool calls since 2026-06-01: 1$'

# 8. No transcript is in the repo.
found="$(cd "$REAL_REPO" && git ls-files --cached --others --exclude-standard -- '*.jsonl')"; rc=$?
if [ "$rc" -eq 0 ] && [ -z "$found" ]; then
    pass "no .jsonl file in the repo"
else
    fail "no .jsonl file in the repo" "exit: $rc" "$found"
fi

harness_report
