#!/bin/bash
#
# Tests that /flow:start-milestone checks for an open milestone with no
# branch:
#
# - start-milestone.md runs `flow-unstarted-milestones $ARGUMENTS` in the
#   no-branch path of Step 3. It runs before `flow-milestone-count --check`
#   and before the `git checkout -b milestone/` and `git push -u origin
#   milestone/` lines, and it lets the user stop.
#
# /flow:groom-backlog no longer runs the script: it never proposes a new
# milestone, so it has no use for the check. tests/commands/test-groom-backlog.sh
# checks that.
#
# Mutated copies prove that the main checks can fail.
#
# Usage: bash tests/commands/test-unstarted-milestone-check.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the $ARGUMENTS and backticks are command text
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS="$REAL_REPO/plugins/flow/commands"
TMPROOT="$(mktemp -d)" || exit 1

# first_line <file> <fixed-text>: the number of the first line that holds
# the text, or nothing.
first_line() {
    grep -nF -- "$1" "$2" | head -n 1 | cut -d: -f1
}

# before <a> <b>: true when both line numbers exist and a < b.
before() {
    [ -n "$1" ] && [ -n "$2" ] && [ "$1" -lt "$2" ]
}

# check_start <file>: print each problem in start-milestone.md.
check_start() {
    local f="$1" check checkout push step limit
    check="$(first_line 'flow-unstarted-milestones $ARGUMENTS' "$f")"
    checkout="$(first_line 'git checkout -b milestone/$ARGUMENTS' "$f")"
    push="$(first_line 'git push -u origin milestone/$ARGUMENTS' "$f")"
    step="$(first_line '- **Exit 1** — no branch exists.' "$f")"
    limit="$(first_line 'flow-milestone-count --check' "$f")"
    before "$step" "$check" || echo "the check is not in the no-branch path of Step 3"
    before "$check" "$limit" || echo "check [$check] not before the limit check [$limit]"
    before "$check" "$checkout" || echo "check [$check] not before checkout [$checkout]"
    before "$check" "$push" || echo "check [$check] not before push [$push]"
    awk -v s="$step" -v c="$checkout" 'NR > s && NR < c' "$f" > "$TMPROOT/step"
    grep -qF 'AskUserQuestion' "$TMPROOT/step" || echo "no AskUserQuestion in the no-branch path"
    grep -qF '`Stop — start <lowest version> first` (Recommended)' "$TMPROOT/step" \
        || echo "no recommended Stop option in the no-branch path"
    grep -qF '`Continue with $ARGUMENTS`' "$TMPROOT/step" || echo "no Continue option in the no-branch path"
    grep -qF 'On `Stop`, stop.' "$TMPROOT/step" || echo "Stop does not stop in the no-branch path"
    grep -qF '**Exit 1** — a read failed. Stop.' "$TMPROOT/step" || echo "exit 1 does not stop in the no-branch path"
    grep -qF '**Any other exit code** — stop.' "$TMPROOT/step" || echo "another exit code does not stop in the no-branch path"
}

# expect <label> <check-fn> <file> <want: ok|bad>
expect() {
    local out
    out="$("$2" "$3")"
    if { [ "$4" = ok ] && [ -z "$out" ]; } || { [ "$4" = bad ] && [ -n "$out" ]; }; then
        pass "$1"
    else
        fail "$1" "problems: [$out]"
    fi
}

# mutate <name> <file> <sed-script>: a copy of the command file, edited by
# the sed script.
mutate() {
    local out="$TMPROOT/$1.md"
    sed "$3" "$COMMANDS/$2" > "$out"
    if cmp -s "$out" "$COMMANDS/$2"; then
        echo "control $1: the sed script changed nothing" >&2
    fi
    printf '%s' "$out"
}

expect "start-milestone.md: the check runs before the branch and can stop" \
    check_start "$COMMANDS/start-milestone.md" ok

# Controls.
expect "control: start-milestone.md with no check fails" check_start \
    "$(mutate start-nocheck start-milestone.md 's/^  flow-unstarted-milestones \$ARGUMENTS$/true/')" bad
expect "control: start-milestone.md with the check after the push fails" check_start \
    "$(mutate start-late start-milestone.md '/^  flow-unstarted-milestones \$ARGUMENTS$/d; s|^    git push -u origin milestone/\$ARGUMENTS$|&\
flow-unstarted-milestones $ARGUMENTS|')" bad
expect "control: start-milestone.md with no Stop option fails" check_start \
    "$(mutate start-nostop start-milestone.md 's/`Stop — start <lowest version> first` (Recommended)/`Stop`/')" bad
expect "control: start-milestone.md that continues on a read error fails" check_start \
    "$(mutate start-failopen start-milestone.md 's/a read failed. Stop./a read failed. Go to Step 3./')" bad

rm -rf "$TMPROOT"
harness_report
