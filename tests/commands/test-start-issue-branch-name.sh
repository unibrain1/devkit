#!/bin/bash
#
# Tests the **Branch naming** rule in Step 3 of
# plugins/flow/commands/start-issue.md. The board finds Doing by the `issue/`
# prefix (docs/board-contract.md), so every issue branch must be
# `issue/ISSUE_NUMBER-short-description`, whatever the labels. A label must
# not change the prefix, because the board does not find a `bug/` or
# `feature/` branch.
#
# The test takes the rule block from the command text. The block must name
# `issue/ISSUE_NUMBER-short-description`, and must not name the labels `bug`,
# `enhancement`, `feature` or `tech-debt`. A rule that names no label gives
# the same prefix to a `bug` issue and an `enhancement` issue.
#
# START_ISSUE, BOARD_CONTRACT and INTERRUPTS name the files to test. They
# default to the files of this repo. A caller can set them to other files, for
# example a copy that has the old text.
#
# Usage: bash tests/commands/test-start-issue-branch-name.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The backticks in the patterns are Markdown text, not command substitution.
# shellcheck disable=SC2016
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
START_ISSUE="${START_ISSUE:-$REAL_REPO/plugins/flow/commands/start-issue.md}"
BOARD_CONTRACT="${BOARD_CONTRACT:-$REAL_REPO/docs/board-contract.md}"
INTERRUPTS="${INTERRUPTS:-$REAL_REPO/plugins/flow/skills/workflow/references/interrupts.md}"

# The rule block runs from the "Branch naming" item to the Step 4 heading.
RULE="$(awk '/\*\*Branch naming\*\*/ {on = 1} /^### Step 4:/ {on = 0} on' "$START_ISSUE")"

if [ -z "$RULE" ]; then
    fail "extract the branch naming rule from start-issue.md" "no **Branch naming** item before ### Step 4"
    harness_report
fi

# check_label <label>: the rule does not branch on this label, so an issue
# with it gets the one issue/ name. The block is checked without the
# sentence that forbids `bug/` and `feature/`, which holds those two words.
check_label() {
    local label="$1" bad
    bad="$(printf '%s\n' "$RULE" | sed -e 's/`bug\/`//g' -e 's/`feature\/`//g' \
        | grep -iwF -- "$label" || true)"
    if [ -z "$bad" ] && printf '%s\n' "$RULE" | grep -qF -- '`issue/ISSUE_NUMBER-short-description`'; then
        pass "a \`$label\` issue gets issue/ISSUE_NUMBER-short-description"
    else
        fail "a \`$label\` issue gets issue/ISSUE_NUMBER-short-description" \
            "the rule names the label: [${bad}]"
    fi
}

check_label bug
check_label enhancement
check_label feature
check_label tech-debt

# The rule gives no bug/ or feature/ branch name template.
if printf '%s\n' "$RULE" | grep -qE -- '(bug|feature)/(ISSUE_NUMBER|NNN|<)'; then
    fail "the rule gives no bug/ or feature/ branch name template" \
        "$(printf '%s\n' "$RULE" | grep -E -- '(bug|feature)/(ISSUE_NUMBER|NNN|<)')"
else
    pass "the rule gives no bug/ or feature/ branch name template"
fi

# The rule says that the labels do not change the prefix, also in hotfix mode.
if printf '%s\n' "$RULE" | grep -qF -- 'whatever the labels'; then
    pass "the rule applies whatever the labels"
else
    fail "the rule applies whatever the labels" "no 'whatever the labels' text in the rule"
fi

if printf '%s\n' "$RULE" | grep -qF -- 'applies in hotfix mode'; then
    pass "the rule applies in hotfix mode"
else
    fail "the rule applies in hotfix mode" "no 'applies in hotfix mode' text in the rule"
fi

# The board contract states the same rule.
if grep -qF -- '- The issue branch name starts with `issue/`.' "$BOARD_CONTRACT" \
    && grep -qF -- '`start-issue` names every issue branch `issue/NNN-slug`' "$BOARD_CONTRACT" \
    && grep -qF -- 'A legacy `bug/` or `feature/` branch does not show as Doing.' "$BOARD_CONTRACT"; then
    pass "board-contract.md states the issue/ rule for start-issue"
else
    fail "board-contract.md states the issue/ rule for start-issue" "rule text not found in $BOARD_CONTRACT"
fi

# The hotfix rule uses the same name. The old wording said "milestone-mode
# prefixes". It must not return.
if grep -qF -- 'The branch name is `issue/NNN-slug`, as in milestone mode.' "$INTERRUPTS" \
    && ! grep -qF -- 'milestone-mode prefixes' "$INTERRUPTS"; then
    pass "interrupts.md: a hotfix branch is issue/NNN-slug"
else
    fail "interrupts.md: a hotfix branch is issue/NNN-slug" "hotfix rule text not found in $INTERRUPTS"
fi

harness_report
