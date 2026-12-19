#!/bin/bash
#
# Tests that the docs of the release wait name the `required_checks` key.
# The wait of flow-release-milestone covers the required checks of main and
# the `required_checks` key. The docs must say so, because a repo with no
# branch protection gets its checks only from the key.
#
# The test checks:
#   - the "Required checks" paragraph of the flow-release-milestone header
#     names the `required_checks` key.
#   - Step 8 of ship-milestone.md says that the wait includes the
#     `required_checks` key.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands.
#
# Usage: bash tests/commands/test-release-required-checks-wait.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
RELEASE="$COMMANDS_DIR/ship-milestone.md"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-release-milestone"

for f in "$RELEASE" "$SCRIPT"; do
    if [ ! -f "$f" ]; then
        fail "file exists" "missing: $f"
        harness_report
    fi
done

# The header paragraph starts at "# Required checks:" and ends at the next
# "#" line with no text. Lines are joined, so a wrapped phrase still matches.
HEADER="$(awk '/^# Required checks:/ { on = 1 } on && /^#$/ { exit } on' "$SCRIPT" \
    | sed 's/^# *//' | tr '\n' ' ')"
if grep -qF '`required_checks` key' <<< "$HEADER" \
    && grep -qF 'union' <<< "$HEADER"; then
    pass "script header: the wait uses the required_checks key with the checks of main"
else
    fail "script header: the wait uses the required_checks key with the checks of main" \
        "paragraph: [$HEADER]"
fi

STEP8="$(awk 'index($0, "### Step 8") == 1 { on = 1; print; next } on && /^### / { exit } on' "$RELEASE" \
    | tr '\n' ' ')"
if grep -qF 'the checks in the `required_checks` key on the PR head' <<< "$STEP8"; then
    pass "ship-milestone.md Step 8: the wait includes the required_checks key"
else
    fail "ship-milestone.md Step 8: the wait includes the required_checks key" \
        "section: [$STEP8]"
fi

harness_report
