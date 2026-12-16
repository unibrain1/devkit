#!/usr/bin/env bash
# shellcheck disable=SC2016 # the backticks are literal Markdown text
#
# Tests that /flow:execute-plan keeps the `WIP:` prefix of its issue in the
# release notes, and that only /flow:ship-issue removes it (issue #255). A
# session that removes the prefix before the merge lets the WIP gate of
# /flow:review-milestone pass for an issue that did not merge.
#
# The test reads the command text sentence by sentence. A sentence is a
# removal instruction when it has a remove verb and names the prefix. The
# phrases "Do not remove" and "/flow:ship-issue removes" do not count. Only
# the phrase is exempt, so another verb in the same sentence still counts.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands/.
#
# Usage: bash tests/commands/test-execute-plan-wip.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
TMPROOT="$(mktemp -d)"

# step_67 <execute-plan.md> — the text of Step 6.7, one sentence per line.
step_67() {
    awk '/^### Step 6\.7:/ {on = 1; next} on && /^### / {exit} on' "$1" \
        | tr '\n' ' ' | awk '{gsub(/\. /, ".\n"); print}'
}

# sentences <file> — the whole file, one sentence per line.
sentences() {
    tr '\n' ' ' < "$1" | awk '{gsub(/\. /, ".\n"); print}'
}

# removal_lines <subject-regex> — reads sentences on stdin, prints each one
# that tells a session to remove the prefix.
removal_lines() {
    sed -e 's/Do not remove//g' -e 's|/flow:ship-issue` removes||g' \
        | grep -Ei '(remove|strip|delete|drop)' \
        | grep -Ei "$1" || true
}

# check_execute_plan <label-prefix> <file> <expect: pass|fail>
check_execute_plan() {
    local label="$1" file="$2" expect="$3" text bad ok=1
    text="$(step_67 "$file")"
    if [ -z "$text" ]; then
        ok=0
    elif ! printf '%s\n' "$text" | grep -qE 'Keep the `WIP:` prefix'; then
        ok=0
    elif ! printf '%s\n' "$text" | grep -qE '/flow:ship-issue` removes the prefix after the merge'; then
        ok=0
    else
        bad="$(printf '%s\n' "$text" | removal_lines 'WIP|prefix')"
        [ -z "$bad" ] || ok=0
    fi
    if { [ "$expect" = pass ] && [ "$ok" = 1 ]; } || { [ "$expect" = fail ] && [ "$ok" = 0 ]; }; then
        pass "$label"
    else
        fail "$label" "expected $expect, Step 6.7 text: [${text:0:400}]"
    fi
}

# --- execute-plan.md Step 6.7 keeps the prefix -------------------------------
check_execute_plan "execute-plan Step 6.7 keeps the WIP: prefix, no removal" \
    "$COMMANDS_DIR/execute-plan.md" pass

# --- Negative fixtures: the check can fail -----------------------------------
FIX="$TMPROOT/execute-plan-remove.md"
sed -e 's/^right section and keep it cumulative\. /right section and keep it cumulative. Remove the `WIP:` prefix of this issue. /' \
    "$COMMANDS_DIR/execute-plan.md" > "$FIX"
if cmp -s "$FIX" "$COMMANDS_DIR/execute-plan.md"; then
    fail "negative fixture: remove line was added" "sed changed nothing"
else
    check_execute_plan "negative fixture: a remove instruction in Step 6.7 fails" "$FIX" fail
fi

FIX2="$TMPROOT/execute-plan-nokeep.md"
printf '%s\n' '### Step 6.7: Fixture' \
    '`/flow:ship-issue` removes the prefix after the merge.' > "$FIX2"
check_execute_plan "negative fixture: Step 6.7 with no keep rule fails" "$FIX2" fail

# An exempt phrase must not hide a removal in the same sentence.
for sentence in \
    'Remove the `WIP:` prefix now, as /flow:ship-issue does.' \
    'Do not wait for the merge; remove the `WIP:` prefix.'; do
    printf '%s\n' '### Step 6.7: Fixture' \
        'Keep the `WIP:` prefix.' \
        '`/flow:ship-issue` removes the prefix after the merge.' \
        "$sentence" > "$TMPROOT/execute-plan-hidden.md"
    check_execute_plan "negative fixture fails: $sentence" \
        "$TMPROOT/execute-plan-hidden.md" fail
done

# --- ship-issue.md removes the prefix after the merge ------------------------
SHIP="$(sentences "$COMMANDS_DIR/ship-issue.md")"
if printf '%s\n' "$SHIP" | grep -qF 'If the entry has a `WIP:`' \
    && printf '%s\n' "$SHIP" | grep -qF 'prefix, remove the prefix.'; then
    pass "ship-issue removes the WIP: prefix"
else
    fail "ship-issue removes the WIP: prefix" "removal text not found in ship-issue.md"
fi

# --- No other command removes the prefix -------------------------------------
# finish-milestone deletes the whole entry of a dropped issue. That names the
# entry, not the prefix, so the subject regex is "prefix" only.
OTHERS=""
for f in "$COMMANDS_DIR"/*.md; do
    [ "$(basename "$f")" = ship-issue.md ] && continue
    hits="$(sentences "$f" | removal_lines 'prefix' | grep -F 'WIP' || true)"
    [ -z "$hits" ] || OTHERS="${OTHERS}$(basename "$f"): ${hits}"$'\n'
done
if [ -z "$OTHERS" ]; then
    pass "no command other than ship-issue removes the WIP: prefix"
else
    fail "no command other than ship-issue removes the WIP: prefix" "$OTHERS"
fi

harness_report
