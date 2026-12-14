#!/bin/bash
#
# Tests the /clear advice of the flow commands (issue #203).
# Each /clear repeats Step 0, the project facts, and the skill loads. So the
# text recommends /clear only at an issue or milestone boundary, never
# between commands of one issue.
#
# The test checks that:
#   - SKILL.md and the CLAUDE.md flow block template state the in-issue
#     rule, and the template is at rev 3 or later.
#   - The in-issue hand-offs and the deviation re-approval text hold no
#     /clear.
#   - The in-issue rows of next-step.md say No in the /clear column.
#   - The boundary advice stays.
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
# /clear advice. The ban ("do not recommend `/clear`") may name /clear, so a
# line with "recommend `/clear`" does not count.
no_clear_in_section() {
    local text
    text="$(section "$2" "$3")"
    if [ -z "$text" ]; then
        fail "$1" "heading not found in ${2#"$ROOT"/}: $3"
    elif printf '%s\n' "$text" | grep -vF 'recommend `/clear`' | grep -qF '/clear'; then
        fail "$1" "/clear found in ${2#"$ROOT"/}, $3"
    else
        pass "$1"
    fi
}

# lacks <label> <fixed-text> <file>
lacks() {
    if grep -qF -- "$2" "$3" 2>/dev/null; then
        fail "$1" "found in ${3#"$ROOT"/}: $2"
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
has "review-pr names commit-push-pr next" \
    'Next command: `/flow:commit-push-pr`.' "$CMD/review-pr.md"
lacks "review-pr has no /clear before commit-push-pr" \
    'Next command: `/clear`' "$CMD/review-pr.md"
has "commit-push-pr names address-pr-comments after CI" \
    'to post, then type `/flow:address-pr-comments`.' "$CMD/commit-push-pr.md"
lacks "commit-push-pr has no /clear before address-pr-comments" \
    'to post, run `/clear`' "$CMD/commit-push-pr.md"

# The in-issue rows of next-step.md say No.
for row in \
    '| Plan `Approved` | `/flow:execute-plan <N>` | No |' \
    '| Plan `Implemented`, work uncommitted | `/commit` | No |' \
    '| Work committed, not reviewed | `/flow:review-pr` | No |' \
    '| Review clean | `/flow:commit-push-pr` | No |' \
    '| PR open, CI and automated review running | `/flow:address-pr-comments` after they post | No |' \
    '| PR clean | `/flow:finish-issue <N>` (the issue number, not the PR number) | No |'; do
    has "next-step row says No: ${row%% |*} |" "$row" "$NEXT"
done

# The boundary advice stays.
has "SKILL.md keeps /clear at a boundary" \
    'At an issue or milestone boundary, recommend `/clear` first.' "$SKILL"
has "the template keeps /clear at a boundary" \
    'At an issue or milestone boundary, recommend `/clear` first.' "$BLOCK"
has "start-issue context check keeps /clear" \
    '`/clear`, then type `/flow:start-issue $ARGUMENTS` again."' "$CMD/start-issue.md"
has "finish-issue Step 9 keeps /clear" \
    'run `/clear` first and then type the command:' "$CMD/finish-issue.md"
has "next-step keeps /clear at the next issue" \
    '| Issue merged, open issues remain | `/flow:start-issue <next>` | Yes |' "$NEXT"
has "next-step keeps /clear at a new release" \
    '| New release to plan | `/flow:plan-milestone <version>` | Yes |' "$NEXT"

harness_report
