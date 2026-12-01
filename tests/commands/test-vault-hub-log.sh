#!/bin/bash
#
# Tests the hub log rules of tidy step 5 (issue #168). The vault tool cannot
# return a large note in one read, so the step must keep each hub smaller
# than the size limit, and must not lose a log line when it moves lines.
#
# The test checks that tidy.md:
#   - states the age limit (30 days) and a size limit (20 KB) that is smaller
#     than the old 40 KB limit, and has no 40 KB text left.
#   - moves the lines older than the age limit, and the oldest remaining
#     lines until the hub is smaller than the size limit.
#   - copies the lines word for word under a date-range heading, writes the
#     Archive note before the hub, and leaves one summary line that links to
#     the Archive section.
#   - checks the Archive note before it changes the hub, so no line is lost,
#     and checks that the hub is smaller than the size limit at the end.
#   - counts the summary lines in the size, does not treat a summary line as
#     a log line, adds a new Archive note to Archive/AGENTS.md, keeps the
#     status lines and the open questions, moves no other text, and tells the
#     user when the hub stays too large.
#   - lets rule 3 allow only the step 5 summary, and has no text of the old
#     rule 3 or of the old link line.
#
# ROOT points the test at a copy of the repo.
#
# Usage: bash tests/commands/test-vault-hub-log.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The patterns quote Markdown code spans, so the backticks are literal text.
# shellcheck disable=SC2016

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
TIDY="$ROOT/plugins/brain/skills/baalda-vault/references/tidy.md"

# has <label> <fixed-text>
has() {
    if grep -qF -- "$2" "$TIDY" 2>/dev/null; then
        pass "$1"
    else
        fail "$1" "not found in tidy.md: $2"
    fi
}

# The limits.
has "step 5 states the age limit" 'The age limit is 30 days.'
has "step 5 states the size limit" 'The size limit is 20 KB of'
if grep -qF '40 KB' "$TIDY" 2>/dev/null; then
    fail "tidy.md has no 40 KB limit" "found 40 KB in tidy.md"
else
    pass "tidy.md has no 40 KB limit"
fi

# Age or size selects the lines.
has "step 5 selects lines older than the age limit" \
    'Select the log lines that are more than 30 days old.'
has "step 5 selects the oldest lines for the size limit" \
    'select the oldest remaining log lines, one at a time,'
has "step 5 counts the summary lines in the size" \
    'Count the summary lines of item 5 in the size.'

# Archive copy and hub summary.
has "step 5 copies the lines word for word" 'Copy the selected lines word for word to'
has "step 5 names the date range in the heading" '`## <first date> to <last date>`'
has "step 5 writes the Archive note first" 'Write the Archive note first.'
has "step 5 leaves one summary line with range and count" \
    '`Older log lines, <first date> to <last date> (<count> lines):'
has "the summary line links to the Archive section" \
    '[[<Hub> log <YYYY>#<first date> to <last date>]]`'
has "rule 3 allows only the step 5 summary" 'The only summary is the hub line of step 5.'
has "step 5 does not select a summary line" \
    'A summary line of an earlier tidy is'
has "step 5 adds a new Archive note to the index" \
    'and add it to `Archive/AGENTS.md`.'
for old in 'Do not summarize text that' 'Older log lines: [['; do
    if grep -qF -- "$old" "$TIDY" 2>/dev/null; then
        fail "tidy.md has no old text: $old" "found in tidy.md"
    else
        pass "tidy.md has no old text: $old"
    fi
done

# No line lost, and the hub ends under the limit.
has "step 5 checks each line in the Archive note" \
    'that each selected line is in the Archive note word for word.'
has "step 5 copies a missing line again" 'line is missing, copy it again.'
has "step 5 changes the hub only after the check" \
    'Do not change the hub until all the'
has "step 5 checks the hub size at the end" \
    'Read the hub again. Check that it is smaller than 20 KB.'
has "step 5 moves no other text" 'user. Do not move other text.'
has "step 5 keeps status lines and open questions" \
    'Keep the status lines and the open questions in the hub.'
has "step 5 tells the user when the hub stays too large" \
    'is still larger than 20 KB when no log lines remain to move, tell the'

harness_report
