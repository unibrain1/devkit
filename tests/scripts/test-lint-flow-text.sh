#!/bin/bash
#
# Tests for .github/scripts/lint-flow-text.sh. Each scenario writes a fixture
# root under $TMPROOT and runs the real script on it. Each case checks the
# exit code and the full stderr text.
#
# Usage: bash tests/scripts/test-lint-flow-text.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # fixture text holds literal backticks and ${...}

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/.github/scripts/lint-flow-text.sh"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1
N=0
ROOT=""
CMD=plugins/flow/commands/c.md

# new_root: makes a fixture root in ROOT with one flow command (real), one
# script (flow-real), one template and one reference.
new_root() {
    N=$((N + 1))
    ROOT="$TMPROOT/case$N"
    mkdir -p "$ROOT/plugins/flow/commands" "$ROOT/plugins/flow/agents" \
        "$ROOT/plugins/flow/skills/workflow/references" \
        "$ROOT/plugins/flow/bin" "$ROOT/plugins/flow/templates"
    : > "$ROOT/plugins/flow/commands/real.md"
    : > "$ROOT/plugins/flow/commands/execute-plan.md"
    : > "$ROOT/plugins/flow/bin/flow-real"
    : > "$ROOT/plugins/flow/templates/x"
    : > "$ROOT/plugins/flow/skills/workflow/references/real.md"
}

# run_check <label> <want-rc> <want-stderr>
# Runs the script on ROOT and compares the exit code and the whole stderr.
run_check() {
    local label="$1" want="$2" wanterr="$3" err rc
    err="$("$SCRIPT" "$ROOT" 2>&1 >/dev/null)"; rc=$?
    if [ "$rc" -ne "$want" ] || [ "$err" != "$wanterr" ]; then
        fail "$label" "exit: $rc, want $want" "stderr: [$err]" "want:   [$wanterr]"
        return
    fi
    pass "$label"
}

# text_case <label> <want-rc> <want-stderr> <text> [file]
# Writes <text> (printf %b) to <file> (default: a command file) and checks.
text_case() {
    local file="${5:-$CMD}"
    new_root
    mkdir -p "$(dirname "$ROOT/$file")"
    printf '%b' "$4" > "$ROOT/$file"
    run_check "$1" "$2" "$3"
}

# words <total> <emphasis-count>: <total> words, the first ones MUST.
words() {
    local total="$1" k="$2" i
    for ((i = 0; i < total; i++)); do
        if [ "$i" -lt "$k" ]; then echo MUST; else echo word; fi
    done
}

# density_case <label> <want-rc> <total> <emphasis-count>
density_case() {
    local want="" msg
    if [ "$2" -eq 1 ]; then
        want="$CMD:1: emphasis-density: $4 of MUST, NEVER, ALWAYS, IMPORTANT, CRITICAL in $3 words. The limit is 5 per 1000 words."
    fi
    new_root
    words "$3" "$4" > "$ROOT/$CMD"
    msg="$1"
    run_check "$msg" "$2" "$want"
}

# 1. retired-command
text_case "retired: /flow:real with its file" 0 "" 'Run /flow:real now.\n'
text_case "retired: /flow:ghost" 1 \
    "$CMD:1: retired-command: '/flow:ghost' has no plugins/flow/commands/ghost.md." \
    'Run /flow:ghost now.\n'
text_case "retired: bare /real" 1 \
    "$CMD:1: retired-command: '/real' is a flow command. Write '/flow:real'." \
    'Run /real now.\n'
text_case "retired: ready for /execute-plan is allowed" 0 "" \
    'Status: Approved — ready for /execute-plan\n'
text_case "retired: /execute-plan elsewhere fails" 1 \
    "$CMD:2: retired-command: '/execute-plan' is a flow command. Write '/flow:execute-plan'." \
    'Status: Approved — ready for /execute-plan\nThen run /execute-plan now.\n'
text_case "retired: bare /notacmd" 0 "" 'Run /notacmd now.\n'
text_case "retired: path and URL text" 0 "" 'See docs/real/x and https://x/real here.\n'
text_case "retired: after backtick and paren" 1 \
    "$CMD:1: retired-command: '/real' is a flow command. Write '/flow:real'.
$CMD:1: retired-command: '/real' is a flow command. Write '/flow:real'." \
    'Run `/real` or (/real) now.\n'
text_case "retired: quote, bold and bar before the slash" 1 \
    "$CMD:1: retired-command: '/flow:ghost' has no plugins/flow/commands/ghost.md.
$CMD:2: retired-command: '/flow:phantom' has no plugins/flow/commands/phantom.md.
$CMD:3: retired-command: '/flow:spook' has no plugins/flow/commands/spook.md." \
    '"/flow:ghost"\n**/flow:phantom**\n| /flow:spook |\n'
text_case "retired: two hits on one line" 1 \
    "$CMD:1: retired-command: '/flow:ghost' has no plugins/flow/commands/ghost.md.
$CMD:1: retired-command: '/flow:phantom' has no plugins/flow/commands/phantom.md." \
    'Run /flow:ghost and /flow:phantom.\n'

# 2. old-path
new_root
for d in commands agents skills/s; do
    mkdir -p "$ROOT/plugins/flow/$d"
    printf 'Open ~/Documents/Developer/x\n' > "$ROOT/plugins/flow/$d/f.md"
done
msg="'Documents/Developer' is an old path. Use '~/Developer'."
run_check "old-path: one finding in each of three folders" 1 \
    "plugins/flow/agents/f.md:1: old-path: $msg
plugins/flow/commands/f.md:1: old-path: $msg
plugins/flow/skills/s/f.md:1: old-path: $msg"
text_case "old-path: ~/Developer" 0 "" 'Open ~/Developer/x\n'

# 3. emphasis-density. The limit is more than 5 per 1000 words, and more
# than 2 in the file.
density_case "density: 5 per 1000 words" 0 1000 5
density_case "density: 6 per 1000 words" 1 1000 6
density_case "density: 2 in a 50-word file" 0 50 2
density_case "density: 3 in a 50-word file" 1 50 3
text_case "density: lower case must is not counted" 0 "" \
    'must must must must must must must must\n'
text_case "density: MUSTARD is not counted" 0 "" \
    'MUSTARD MUSTARD MUSTARD MUSTARD MUSTARD MUSTARD\n'
text_case "density: other words count" 1 \
    "$CMD:1: emphasis-density: 5 of MUST, NEVER, ALWAYS, IMPORTANT, CRITICAL in 5 words. The limit is 5 per 1000 words." \
    'MUST NEVER ALWAYS IMPORTANT CRITICAL\n'
new_root
: > "$ROOT/$CMD"
run_check "density: empty file" 0 ""
new_root
words 100 0 > "$ROOT/plugins/flow/commands/clean.md"
words 100 6 > "$ROOT/plugins/flow/commands/loud.md"
run_check "density: a clean file beside a loud file" 1 \
    "plugins/flow/commands/loud.md:1: emphasis-density: 6 of MUST, NEVER, ALWAYS, IMPORTANT, CRITICAL in 100 words. The limit is 5 per 1000 words."

# 4. missing-script
text_case "script: flow-real is in bin" 0 "" 'Run flow-real now.\n'
text_case "script: flow-ghost" 1 \
    "$CMD:1: missing-script: 'flow-ghost' is not in plugins/flow/bin." \
    'Run flow-ghost now.\n'
text_case "script: flow-real.sh" 0 "" 'Run flow-real.sh now.\n'
text_case "script: flow-ghost after a slash" 1 \
    "$CMD:1: missing-script: 'flow-ghost' is not in plugins/flow/bin." \
    'Run bin/flow-ghost, then stop.\n'

# 5. missing-path
text_case "path: CLAUDE_PLUGIN_ROOT file that exists" 0 "" \
    'Read ${CLAUDE_PLUGIN_ROOT}/templates/x now.\n'
text_case "path: CLAUDE_PLUGIN_ROOT file that is absent" 1 \
    "$CMD:1: missing-path: '\${CLAUDE_PLUGIN_ROOT}/templates/ghost' is not in plugins/flow." \
    'Read ${CLAUDE_PLUGIN_ROOT}/templates/ghost.\n'
text_case "path: quoted and unbraced CLAUDE_PLUGIN_ROOT" 1 \
    "$CMD:1: missing-path: '\${CLAUDE_PLUGIN_ROOT}/templates/ghost' is not in plugins/flow.
$CMD:2: missing-path: '\${CLAUDE_PLUGIN_ROOT}/templates/phantom' is not in plugins/flow." \
    'Read "${CLAUDE_PLUGIN_ROOT}"/templates/ghost.\nRead $CLAUDE_PLUGIN_ROOT/templates/phantom.\n'
text_case "path: CLAUDE_PLUGIN_ROOT script that is absent" 1 \
    "$CMD:1: missing-script: 'flow-ghost' is not in plugins/flow/bin.
$CMD:1: missing-path: '\${CLAUDE_PLUGIN_ROOT}/bin/flow-ghost' is not in plugins/flow." \
    'Run ${CLAUDE_PLUGIN_ROOT}/bin/flow-ghost now.\n'
text_case "path: references/real.md" 0 "" 'Read references/real.md now.\n'
text_case "path: references/ghost.md" 1 \
    "$CMD:1: missing-path: 'references/ghost.md' is not in plugins/flow/skills/workflow." \
    'Read references/ghost.md now.\n'

# 6. Whole script
text_case "whole: a non-md file is not scanned" 0 "" \
    'Run /flow:ghost and flow-ghost in Documents/Developer\n' plugins/flow/commands/notes.txt
text_case "whole: CRLF line ends are scanned" 1 \
    "$CMD:2: retired-command: '/flow:ghost' has no plugins/flow/commands/ghost.md." \
    'ok\r\nRun /flow:ghost\r\n'
text_case "whole: a file name with a space is scanned" 1 \
    "plugins/flow/agents/my file.md:1: retired-command: '/flow:ghost' has no plugins/flow/commands/ghost.md." \
    'Run /flow:ghost now.\n' "plugins/flow/agents/my file.md"

err="$("$SCRIPT" "$TMPROOT/no-such-root" 2>&1 >/dev/null)"; rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$err" | grep -qF "$TMPROOT/no-such-root"; then
    pass "whole: missing root exits 2 and names the path"
else
    fail "whole: missing root" "exit: $rc" "stderr: [$err]"
fi

new_root
rm -r "$ROOT/plugins/flow/commands"
err="$("$SCRIPT" "$ROOT" 2>&1 >/dev/null)"; rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$err" | grep -qF "$ROOT"; then
    pass "whole: root with no commands folder exits 2"
else
    fail "whole: root with no commands folder" "exit: $rc" "stderr: [$err]"
fi

# A root user can read the file, so the case cannot run as root.
if [ "$(id -u)" -eq 0 ]; then
    pass "whole: unreadable file skipped as root"
else
    new_root
    printf 'ok\n' > "$ROOT/$CMD"
    chmod 000 "$ROOT/$CMD"
    err="$("$SCRIPT" "$ROOT" 2>&1 >/dev/null)"; rc=$?
    chmod 644 "$ROOT/$CMD"
    if [ "$rc" -eq 2 ] && [ "$err" = "lint-flow-text: cannot read '$CMD'." ]; then
        pass "whole: unreadable file exits 2"
    else
        fail "whole: unreadable file" "exit: $rc" "stderr: [$err]"
    fi
fi

new_root
printf 'Run /flow:ghost\n' > "$ROOT/$CMD"
err="$(cd "$ROOT" && "$SCRIPT" 2>&1 >/dev/null)"; rc=$?
if [ "$rc" -eq 1 ] && [ "$err" = "$CMD:1: retired-command: '/flow:ghost' has no plugins/flow/commands/ghost.md." ]; then
    pass "whole: no argument scans the current folder"
else
    fail "whole: no argument" "exit: $rc" "stderr: [$err]"
fi

err="$("$SCRIPT" "$REAL_REPO" 2>&1 >/dev/null)"; rc=$?
if [ "$rc" -eq 0 ] && [ -z "$err" ]; then
    pass "whole: real repo exits 0 with empty stderr"
else
    fail "whole: real repo" "exit: $rc" "stderr: [$err]"
fi

# 7. A symlinked .md file and a file with a NUL byte
new_root
printf 'Run /flow:ghost now.\n' > "$TMPROOT/target$N.md"
ln -s "$TMPROOT/target$N.md" "$ROOT/plugins/flow/agents/link.md"
run_check "symlinked .md file is scanned" 1 \
    "plugins/flow/agents/link.md:1: retired-command: '/flow:ghost' has no plugins/flow/commands/ghost.md."
new_root
printf 'Run /flow:ghost now.\n\0\n' > "$ROOT/$CMD"
run_check "file with a NUL byte is still scanned" 1 \
    "$CMD:1: retired-command: '/flow:ghost' has no plugins/flow/commands/ghost.md."

# 8. A missing scan folder is an error, not a pass
for d in agents skills; do
    new_root
    mkdir -p "$ROOT/plugins/flow/$d"
    rm -rf "$ROOT/plugins/flow/$d"
    run_check "root with no $d folder" 2 "lint-flow-text: '${ROOT}' has no plugins/flow/${d} folder."
done

harness_report
