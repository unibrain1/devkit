#!/bin/bash
#
# Tests the documentation drift table in plugins/flow/commands/finish-issue.md,
# Step 4.6. The table must have a row for a decision that a doc
# records (an ADR). The row asks whether the change contradicts or replaces
# the decision. A row outside Step 4.6 does not count.
#
# Two fixture copies prove that the check can fail: one copy has no row, and
# one copy has the row in Step 4.7.
#
# FINISH_ISSUE points the test at a copy of finish-issue.md.
#
# Usage: bash tests/commands/test-finish-issue-doc-drift.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
FINISH_ISSUE="${FINISH_ISSUE:-$REAL_REPO/plugins/flow/commands/finish-issue.md}"

TMPROOT="$(mktemp -d)"

# has_decision_row <file>
# Exit 0 when Step 4.6 of <file> has a table row with both phrases
# "decision that a doc records" and "contradict or replace". A reword of the
# row in finish-issue.md fails this test.
has_decision_row() {
    awk '/^### Step 4\.6:/ { in_step = 1; next }
         /^### / { in_step = 0 }
         in_step && /^\|/' "$1" \
        | grep -F 'decision that a doc records' \
        | grep -F -q 'contradict or replace'
}

if [ ! -f "$FINISH_ISSUE" ]; then
    fail "read finish-issue.md" "no file at $FINISH_ISSUE"
    harness_report
fi

if has_decision_row "$FINISH_ISSUE"; then
    pass "Step 4.6 table has the decision-record row"
else
    fail "Step 4.6 table has the decision-record row" \
        "no table row with 'decision that a doc records' and 'contradict or replace' in Step 4.6"
fi

# Fixture: the row is removed.
grep -v -F 'decision that a doc records' "$FINISH_ISSUE" > "$TMPROOT/no-row.md"
if has_decision_row "$TMPROOT/no-row.md"; then
    fail "fixture without the row fails the check" "the check passed"
else
    pass "fixture without the row fails the check"
fi

# Fixture: the row is moved from Step 4.6 to Step 4.7.
row="$(grep -F 'decision that a doc records' "$FINISH_ISSUE" | head -n 1)"
awk -v row="$row" '
    index($0, "decision that a doc records") { next }
    { print }
    /^### Step 4\.7:/ { print ""; print row }
' "$FINISH_ISSUE" > "$TMPROOT/moved-row.md"
if has_decision_row "$TMPROOT/moved-row.md"; then
    fail "fixture with the row in Step 4.7 fails the check" "the check passed"
elif ! grep -q -F 'decision that a doc records' "$TMPROOT/moved-row.md"; then
    fail "fixture with the row in Step 4.7 fails the check" "the fixture has no row"
else
    pass "fixture with the row in Step 4.7 fails the check"
fi

harness_report
