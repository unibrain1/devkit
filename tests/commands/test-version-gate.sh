#!/bin/bash
#
# Tests that every command uses the same version gate. flow-project-check
# holds the gate, so Step 0 of each command runs it with no flag, and the
# command stops on a failure. /flow:setup and /flow:new-project fix the
# plugins themselves, so each call there passes --no-plugin-gate.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands.
#
# Usage: bash tests/commands/test-version-gate.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"

TMPROOT="$(mktemp -d)" || exit 1

STEP0='Run `flow-project-check`. If it fails, show its output and stop.'
STEP0_RE='^[0-9]+\. Run `flow-project-check`\. If it fails, show its output and stop\.'
GATE_FREE="setup.md new-project.md"

# check_commands <dir>
# Prints one reason for each problem. Prints nothing when the folder is right.
check_commands() {
    local dir="$1" f name n total=0
    for f in "$dir"/*.md; do
        name="$(basename "$f")"
        total=$((total + 1))
        # The frontmatter allowed-tools line names the script. It is not a call.
        case " $GATE_FREE " in
            *" $name "*)
                n="$(grep -v '^allowed-tools:' "$f" | grep -F 'flow-project-check' | grep -vcF 'flow-project-check --no-plugin-gate')"
                [ "$n" -eq 0 ] || echo "$name: $n call of flow-project-check with no --no-plugin-gate"
                grep -qF 'flow-project-check --no-plugin-gate' "$f" || echo "$name: no call with --no-plugin-gate"
                ;;
            *)
                grep -qE "$STEP0_RE" "$f" || echo "$name: no Step 0 line: ${STEP0}"
                if grep -qF 'flow-project-check --no-plugin-gate' "$f"; then
                    echo "$name: calls flow-project-check --no-plugin-gate"
                fi
                ;;
        esac
        if grep -qF 'Tell the user to fix .claude/project.md or run /flow:setup' "$f"; then
            echo "$name: old Step 0 text: Tell the user to fix .claude/project.md or run /flow:setup"
        fi
    done
    [ "$total" -gt 0 ] || echo "no command files in $dir"
}

WHY="$(check_commands "$COMMANDS_DIR")"
if [ -z "$WHY" ]; then
    pass "each command runs the gate the same way (setup and new-project: --no-plugin-gate)"
else
    fail "each command runs the gate the same way" "$WHY"
fi

# The two exempt files must exist, or the exemption hides a rename.
for name in $GATE_FREE; do
    if [ -f "$COMMANDS_DIR/$name" ]; then
        pass "$name exists"
    else
        fail "$name exists" "no $COMMANDS_DIR/$name"
    fi
done

# Count: the 14 other commands each have the Step 0 line.
N0="$(grep -lE "$STEP0_RE" "$COMMANDS_DIR"/*.md | wc -l | tr -d ' ')"
TOTAL="$(find "$COMMANDS_DIR" -name '*.md' | wc -l | tr -d ' ')"
if [ "$N0" -eq $((TOTAL - 2)) ]; then
    pass "all commands except setup and new-project have the Step 0 line (${N0} of ${TOTAL})"
else
    fail "all commands except setup and new-project have the Step 0 line" "found ${N0} of $((TOTAL - 2))"
fi

# Controls: the check must fail on a changed copy.
make_copy() {
    rm -rf "$TMPROOT/copy"
    mkdir -p "$TMPROOT/copy"
    cp "$COMMANDS_DIR"/*.md "$TMPROOT/copy/"
}

make_copy
sed -i.bak 's/If it fails, show its output and stop\./If it fails, show the error./' "$TMPROOT/copy/start-issue.md"
if check_commands "$TMPROOT/copy" | grep -q '^start-issue.md: no Step 0 line'; then
    pass "control: a changed Step 0 line fails the check"
else
    fail "control: a changed Step 0 line fails the check"
fi

make_copy
sed -i.bak 's/Run `flow-project-check`\. If it fails, show its output and stop\./Run `flow-project-check --no-plugin-gate`. If it fails, show its output and stop./' "$TMPROOT/copy/review-pr.md"
if check_commands "$TMPROOT/copy" | grep -q '^review-pr.md:'; then
    pass "control: --no-plugin-gate in an ordinary command fails the check"
else
    fail "control: --no-plugin-gate in an ordinary command fails the check"
fi

make_copy
printf '\nRun `flow-project-check`. Stop.\n' >> "$TMPROOT/copy/new-project.md"
if check_commands "$TMPROOT/copy" | grep -q '^new-project.md: 1 call'; then
    pass "control: a plain call in new-project fails the check"
else
    fail "control: a plain call in new-project fails the check"
fi

make_copy
printf '\nTell the user to fix .claude/project.md or run /flow:setup.\n' >> "$TMPROOT/copy/found.md"
if check_commands "$TMPROOT/copy" | grep -q '^found.md: old Step 0 text'; then
    pass "control: the old Step 0 text fails the check"
else
    fail "control: the old Step 0 text fails the check"
fi

harness_report
