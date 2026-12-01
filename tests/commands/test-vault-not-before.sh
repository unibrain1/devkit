#!/bin/bash
#
# Tests the `Not before` column rules of the baalda-vault skill (issue #152).
# The GitHub Dashboard and the Herdr mod find the column by its header name,
# and the dashboard accepts only one YYYY-MM-DD date. So the skill text must
# keep the header names and the date form.
#
# The test checks that:
#   - SKILL.md names the column, the date form, and the due and scheduled
#     terms, and lists each column name.
#   - wrap step 7 updates `Not before`, writes one date with no time, and
#     clears the cell or writes the next date when the dated step is done.
#   - pickup lists the due rows first, names the other due rows in the
#     brief, and asks before it starts a scheduled row early.
#   - tidy step 3 reports a date more than 7 days past with no update since.
#
# ROOT points the test at a copy of the repo.
#
# Usage: bash tests/commands/test-vault-not-before.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The patterns quote Markdown code spans, so the backticks are literal text.
# shellcheck disable=SC2016

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
SKILL_DIR="$ROOT/plugins/brain/skills/baalda-vault"
REF="$SKILL_DIR/references"
SKILL="$SKILL_DIR/SKILL.md"

# has <label> <fixed-text> <file>
has() {
    if grep -qF -- "$2" "$3" 2>/dev/null; then
        pass "$1"
    else
        fail "$1" "not found in ${3#"$ROOT"/}: $2"
    fi
}

# SKILL.md documents the column and keeps the column names.
has "SKILL.md names the Not before column" 'The `Not before` column' "$SKILL"
has "SKILL.md gives one date with no time" 'one date `YYYY-MM-DD`, with no time' "$SKILL"
has "SKILL.md defines due" 'today or earlier is **due**' "$SKILL"
has "SKILL.md defines scheduled" 'a later date is **scheduled**' "$SKILL"
has "SKILL.md keeps the earliest open date" 'the cell holds the earliest open date' "$SKILL"
has "SKILL.md lists the column names" \
    'Activity, Project, State, Stage, Next step, Not before, Waiting on, Resume prompt, Prompt note, Updated.' "$SKILL"
has "SKILL.md forbids a column rename" 'Do not rename a column.' "$SKILL"

# wrap writes, clears or moves the date.
has "wrap updates the Not before cell" 'State, Stage, Next step, Not before,' "$REF/wrap.md"
has "wrap writes one date with no time" 'write that date in `Not before`: one `YYYY-MM-DD`, with no time.' "$REF/wrap.md"
has "wrap clears or moves the date when the step is done" \
    'When the dated step is done, clear the cell, or write the' "$REF/wrap.md"
has "wrap does not invent a date" 'Do not invent a date. If the user gave none, ask.' "$REF/wrap.md"

# pickup lists due rows first and asks before an early start.
has "pickup step 1 lists the due rows" 'the **due** rows: the rows whose `Not before` date' "$REF/pickup.md"
has "pickup shows the due rows first" '`waiting`: the due rows first,' "$REF/pickup.md"
has "pickup brief names the other due rows" 'other due row from step 1.' "$REF/pickup.md"
has "pickup says scheduled for a date" 'say "scheduled for <date>"' "$REF/pickup.md"
has "pickup asks and waits before an early start" \
    'whether to start before that date, and wait for the answer.' "$REF/pickup.md"

# tidy reports missed reminders.
has "tidy reports a date more than 7 days past" \
    'the rows whose `Not before` date' "$REF/tidy.md"
has "tidy checks for no update since the date" \
    'is more than 7 days before today, and whose Updated date is not later' "$REF/tidy.md"
has "tidy changes the cell only with the user's word" \
    "Change the cell only with the user's word." "$REF/tidy.md"

harness_report
