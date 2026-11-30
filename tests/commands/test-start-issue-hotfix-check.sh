#!/bin/bash
#
# Tests that the hotfix version check runs before the hotfix branch exists,
# and that /flow:start-issue --hotfix and flow-release-hotfix use one check.
#
# - start-issue.md runs `flow-check-hotfix-version <tag>` in its Step 3
#   hotfix block, after `git describe` and before
#   `git checkout --no-track` (Step 4).
# - flow-release-hotfix calls flow-check-hotfix-version, and has no
#   milestones call or milestone branch check of its own. A second copy of
#   the check can become different from the first.
#
# START_ISSUE and RELEASE_HOTFIX point the test at copies of the files.
#
# Usage: bash tests/commands/test-start-issue-hotfix-check.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
START_ISSUE="${START_ISSUE:-$REAL_REPO/plugins/flow/commands/start-issue.md}"
RELEASE_HOTFIX="${RELEASE_HOTFIX:-$REAL_REPO/plugins/flow/bin/flow-release-hotfix}"

# first_line <file> <fixed-text>: the number of the first line that holds
# the text, or nothing.
first_line() {
    grep -nF -- "$2" "$1" | head -n 1 | cut -d: -f1
}

DESCRIBE="$(first_line "$START_ISSUE" "git describe --tags --abbrev=0 --match 'v*' origin/main")"
CHECK="$(first_line "$START_ISSUE" 'flow-check-hotfix-version <tag>')"
BRANCH="$(first_line "$START_ISSUE" 'git checkout --no-track -b BRANCH_NAME origin/main')"

if [ -n "$DESCRIBE" ] && [ -n "$CHECK" ] && [ -n "$BRANCH" ] \
    && [ "$DESCRIBE" -lt "$CHECK" ] && [ "$CHECK" -lt "$BRANCH" ]; then
    pass "start-issue.md: the check runs after git describe and before the hotfix branch"
else
    fail "start-issue.md: the check runs after git describe and before the hotfix branch" \
        "git describe line: [$DESCRIBE]" "check line: [$CHECK]" "branch line: [$BRANCH]"
fi

# The check must stop the command on exit 1, before the branch.
if awk -v c="$CHECK" -v b="$BRANCH" 'NR > c && NR < b' "$START_ISSUE" \
    | grep -qF -- '**Exit 1** — stop. Do not make the branch.'; then
    pass "start-issue.md: exit 1 stops before the branch"
else
    fail "start-issue.md: exit 1 stops before the branch" "no exit 1 stop text between lines $CHECK and $BRANCH"
fi

# The text is the literal call in the script, so it must not expand.
# shellcheck disable=SC2016
if grep -qF -- '"${SCRIPT_DIR}/flow-check-hotfix-version" "$LAST"' "$RELEASE_HOTFIX"; then
    pass "flow-release-hotfix: calls flow-check-hotfix-version"
else
    fail "flow-release-hotfix: calls flow-check-hotfix-version" "no call in $RELEASE_HOTFIX"
fi

# Only code lines count. The header comment describes the check.
OWN="$(grep -v '^[[:space:]]*#' "$RELEASE_HOTFIX" | grep -nE 'milestones\?state=|refs/heads/milestone/')"
if [ -z "$OWN" ]; then
    pass "flow-release-hotfix: no milestone check of its own"
else
    fail "flow-release-hotfix: no milestone check of its own" "lines: [$OWN]"
fi

harness_report
