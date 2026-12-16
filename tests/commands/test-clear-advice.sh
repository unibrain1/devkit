#!/bin/bash
#
# Tests the /clear advice of the flow commands (issue #203).
# Each /clear repeats Step 0, the project facts, and the skill loads. So the
# text recommends /clear only at an issue or milestone boundary, never
# between commands of one issue.
#
# The test checks that:
#   - SKILL.md and claude-block.md state the in-issue rule, and the block is
#     at rev 3 or later. The family templates and the devkit CLAUDE.md copy
#     the block. The test-family-*.sh and test-flow-claude-block.sh tests
#     compare them with claude-block.md, so this test does not.
#   - These places hold no /clear or /compact advice: start-issue Step 10,
#     execute-plan Step 9, the review-pr report, and the two deviation
#     re-approval texts. The review-pr report names ship-issue next.
#   - The in-issue rows of next-step.md say No in the /clear column.
#   - The boundary advice stays: SKILL.md, claude-block.md, the start-issue
#     context check, ship-issue Step 9, and two next-step.md rows. A fixture
#     proves that the ship-issue Step 9 check can fail.
#
# ROOT points the test at a copy of the repo.
#
# Usage: bash tests/commands/test-clear-advice.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The patterns quote Markdown code spans, so the backticks are literal text.
# shellcheck disable=SC2016

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
FLOW="$ROOT/plugins/flow"
CMD="$FLOW/commands"
REF="$FLOW/skills/workflow/references"
SKILL="$FLOW/skills/workflow/SKILL.md"
BLOCK="$FLOW/templates/claude-block.md"
NEXT="$REF/next-step.md"

# has <label> <fixed-text> <file>
has() {
    if grep -qF -- "$2" "$3" 2>/dev/null; then
        pass "$1"
    else
        fail "$1" "not found in ${3#"$ROOT"/}: $2"
    fi
}

# section <file> <heading-line>: print the section from the heading to the
# next heading of the same or a higher level.
section() {
    awk -v h="$2" '
        $0 == h { on = 1; split($0, a, " "); lvl = length(a[1]); print; next }
        on && /^#+ / { split($0, b, " "); if (length(b[1]) <= lvl) exit }
        on { print }
    ' "$1"
}

# no_clear_in_section <label> <file> <heading-line>: the section has no
# /clear or /compact advice. The ban sentence names /clear. The sentence may
# wrap across lines, so join the section into one line and delete only the
# exact ban text first. Any other mention then fails the check.
no_clear_in_section() {
    local text
    text="$(section "$2" "$3")"
    if [ -z "$text" ]; then
        fail "$1" "heading not found in ${2#"$ROOT"/}: $3"
    elif printf '%s\n' "$text" | tr '\n' ' ' | tr -s ' ' \
        | sed -e 's/Do not recommend `\/clear` or `\/compact`//g' \
              -e 's/Do not recommend `\/clear`//g' \
        | grep -qE '/clear|/compact'; then
        fail "$1" "/clear found in ${2#"$ROOT"/}, $3"
    else
        pass "$1"
    fi
}

# The rule is in SKILL.md and in the flow block template.
has "SKILL.md forbids /clear inside one issue" \
    'Between commands of one issue, do not recommend `/clear`.' "$SKILL"
has "the template forbids /clear inside one issue" \
    'commands of one issue, do not recommend `/clear`.' "$BLOCK"
REV="$(sed -nE '1s/^<!-- flow:begin rev ([0-9]+) -->$/\1/p' "$BLOCK")"
if [ -n "$REV" ] && [ "$REV" -ge 3 ]; then
    pass "the template is at rev 3 or later"
else
    fail "the template is at rev 3 or later" "rev: [$REV]"
fi

# The in-issue hand-offs hold no /clear.
no_clear_in_section "start-issue Step 10 has no /clear" \
    "$CMD/start-issue.md" '### Step 10: Hand Off to /flow:execute-plan'
no_clear_in_section "execute-plan Step 9 has no /clear" \
    "$CMD/execute-plan.md" '### Step 9: Hand Off'
no_clear_in_section "found deviation text has no /clear" \
    "$REF/found-branches.md" '## found Step 4: Deviation'
no_clear_in_section "execute-plan deviation text has no /clear" \
    "$REF/execute-plan-branches.md" '## execute-plan Step 5: Deviation rule'
no_clear_in_section "review-pr report has no /clear" \
    "$CMD/review-pr.md" '## Last step: Report'
has "review-pr names ship-issue next" \
    'Next command: `/flow:ship-issue' "$CMD/review-pr.md"

# The in-issue rows of next-step.md say No.
for row in \
    '| Plan `Approved` | `/flow:execute-plan <N>` | No |' \
    '| Plan `Implemented`, work uncommitted | `/flow:review-pr` (it commits first) | No |' \
    '| Work committed, not reviewed | `/flow:review-pr` | No |' \
    '| Review clean | `/flow:ship-issue <N>` | No |'; do
    has "next-step row says No: ${row%% |*} |" "$row" "$NEXT"
done

# The boundary advice stays.
has "SKILL.md keeps /clear at a boundary" \
    'At an issue or milestone boundary, recommend `/clear` first.' "$SKILL"
has "the template keeps /clear at a boundary" \
    'At an issue or milestone boundary, recommend `/clear` first.' "$BLOCK"
has "start-issue context check keeps /clear" \
    '`/clear`, then type `/flow:start-issue $ARGUMENTS` again."' "$CMD/start-issue.md"
# ship_keeps_clear <file>: true when Step 9 of <file> recommends /clear. The
# sentence wraps, so the section is joined first.
ship_keeps_clear() {
    section "$1" '## Step 9: Report' | tr '\n' ' ' | tr -s ' ' \
        | grep -qF 'run `/clear` first and then type the command:'
}
if ship_keeps_clear "$CMD/ship-issue.md"; then
    pass "ship-issue Step 9 keeps /clear"
else
    fail "ship-issue Step 9 keeps /clear"
fi
# harness.sh removes $TMPROOT on exit.
TMPROOT="$(mktemp -d)"
sed 's/^`\/clear` first and then type the command:$/type the command:/' "$CMD/ship-issue.md" > "$TMPROOT/no-clear.md"
if cmp -s "$CMD/ship-issue.md" "$TMPROOT/no-clear.md"; then
    fail "fixture: ship-issue Step 9 with no /clear fails" "the sed script changed nothing"
elif ship_keeps_clear "$TMPROOT/no-clear.md"; then
    fail "fixture: ship-issue Step 9 with no /clear fails" "the check passed"
else
    pass "fixture: ship-issue Step 9 with no /clear fails"
fi
has "next-step keeps /clear at the next issue" \
    '| Issue merged, open issues remain | `/flow:start-issue <next>` | Yes |' "$NEXT"
has "next-step keeps /clear at a new release" \
    '| New release to plan | `/flow:plan-milestone <version>` | Yes |' "$NEXT"

harness_report
