#!/bin/bash
#
# Tests that /flow:start-milestone and /flow:groom-backlog check for an open
# milestone with no branch:
#
# - start-milestone.md runs `flow-unstarted-milestones $ARGUMENTS` in the
#   no-branch path of Step 3. It runs before `flow-milestone-count --check`
#   and before the `git checkout -b milestone/` and `git push -u origin
#   milestone/` lines, and it lets the user stop.
# - groom-backlog.md runs `flow-unstarted-milestones` before Step 5 creates
#   a milestone, shows the sealed ones in Step 4, and names
#   /flow:start-milestone for them in Step 6.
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

# check_groom <file>: print each problem in groom-backlog.md.
check_groom() {
    local f="$1" check step4 table step5 create step6 next
    check="$(grep -nE '^flow-unstarted-milestones$' "$f" | head -n 1 | cut -d: -f1)"
    step4="$(first_line '## Step 4: Present and confirm once' "$f")"
    table="$(first_line '## Planned milestones with no branch' "$f")"
    step5="$(first_line '## Step 5: Execute' "$f")"
    create="$(first_line 'gh api repos/$REPO/milestones -f title=' "$f")"
    step6="$(first_line '## Step 6: Output summary' "$f")"
    next="$(first_line 'type `/flow:start-milestone <version>` for the planned' "$f")"
    before "$check" "$step4" || echo "check [$check] not before Step 4 [$step4]"
    before "$step4" "$table" && before "$table" "$step5" || echo "no planned-milestone table in Step 4"
    before "$check" "$create" || echo "check [$check] not before the create call [$create]"
    before "$step6" "$next" || echo "Step 6 does not name /flow:start-milestone"
    grep -qF 'Keep the `sealed` lines.' "$f" || echo "Step 3 does not keep the sealed lines"
    grep -qF 'exits non-zero, stop before Step 4' "$f" || echo "a failed check does not stop before Step 4"
    grep -qF '`Approve all, except the new milestone (Recommended)`' "$f" \
        || echo "the recommended answer creates the new milestone"
    grep -qF 'skip the new-milestone call below' "$f" || echo "Step 5 does not skip the new milestone"
    grep -qF 'Without a planned-milestone row,' "$f" || echo "the default options apply with a planned-milestone row"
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
expect "groom-backlog.md: the check runs before Step 5 and names the planned milestone" \
    check_groom "$COMMANDS/groom-backlog.md" ok

# Controls.
expect "control: start-milestone.md with no check fails" check_start \
    "$(mutate start-nocheck start-milestone.md 's/^  flow-unstarted-milestones \$ARGUMENTS$/true/')" bad
expect "control: start-milestone.md with the check after the push fails" check_start \
    "$(mutate start-late start-milestone.md '/^  flow-unstarted-milestones \$ARGUMENTS$/d; s|^    git push -u origin milestone/\$ARGUMENTS$|&\
flow-unstarted-milestones $ARGUMENTS|')" bad
expect "control: start-milestone.md with no Stop option fails" check_start \
    "$(mutate start-nostop start-milestone.md 's/`Stop — start <lowest version> first` (Recommended)/`Stop`/')" bad
expect "control: groom-backlog.md with no check fails" check_groom \
    "$(mutate groom-nocheck groom-backlog.md 's/^flow-unstarted-milestones$/true/')" bad
expect "control: groom-backlog.md with no planned-milestone table fails" check_groom \
    "$(mutate groom-notable groom-backlog.md 's/^## Planned milestones with no branch$/## Other/')" bad
expect "control: groom-backlog.md with no Step 6 line fails" check_groom \
    "$(mutate groom-nonext groom-backlog.md 's/for the planned$/for it/')" bad
expect "control: start-milestone.md that continues on a read error fails" check_start \
    "$(mutate start-failopen start-milestone.md 's/a read failed. Stop./a read failed. Go to Step 3./')" bad
expect "control: groom-backlog.md that keeps the unsealed lines fails" check_groom \
    "$(mutate groom-unsealed groom-backlog.md 's/Keep the `sealed` lines/Keep the `unsealed` lines/')" bad
expect "control: groom-backlog.md that continues on a read error fails" check_groom \
    "$(mutate groom-failopen groom-backlog.md 's/exits non-zero, stop before Step 4/exits non-zero, go to Step 4/')" bad
expect "control: groom-backlog.md that recommends the new milestone fails" check_groom \
    "$(mutate groom-approve groom-backlog.md 's/except the new milestone (Recommended)/except nothing/')" bad
expect "control: groom-backlog.md whose Step 5 always creates the milestone fails" check_groom \
    "$(mutate groom-step5 groom-backlog.md 's/skip the new-milestone call below/go on/')" bad
expect "control: groom-backlog.md with unconditional default options fails" check_groom \
    "$(mutate groom-default groom-backlog.md 's/Without a planned-milestone row,/Always,/')" bad

rm -rf "$TMPROOT"
harness_report
