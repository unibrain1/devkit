#!/bin/bash
#
# Tests that Step 2 of /flow:release-milestone has a path for a milestone PR
# with no Claude verdict because of the self-review limit (issue #71).
# Before the fix, each exit 2 of flow-check-blocking-findings stopped the
# release, so a milestone that changed a review workflow file could not
# release.
#
# The test checks that the Step 2 section of release-milestone.md:
#   - reads the PR file list and greps it with the output of
#     flow-review-workflow-files, as /flow:review-milestone Step 4 does.
#   - asks with AskUserQuestion, with the options
#     `A person reviewed the PR — continue` and `Stop`.
# It also checks that Step 5 shows the choice.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands.
#
# Usage: bash tests/commands/test-release-self-review.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
RELEASE="$COMMANDS_DIR/release-milestone.md"
OPTION='`A person reviewed the PR — continue` and `Stop`'

if [ ! -f "$RELEASE" ]; then
    fail "release-milestone.md exists" "missing: $RELEASE"
    harness_report
fi

# section <file> <heading prefix>
# Prints the "### <heading prefix>" section of <file>, up to the next
# "### " heading.
section() {
    awk -v h="### $2" 'index($0, h) == 1 { on = 1; print; next } on && /^### / { exit } on' "$1"
}

STEP2="$(section "$RELEASE" "Step 2")"
if [ -z "$STEP2" ]; then
    fail "release-milestone.md has a Step 2 section"
    harness_report
fi

if grep -qE 'pulls/[^ ]*/files' <<< "$STEP2" \
    && grep -qF 'files=$(flow-review-workflow-files)' <<< "$STEP2" \
    && grep -qF 'grep -Fx -f <(printf' <<< "$STEP2"; then
    pass "Step 2: the PR file list is checked against flow-review-workflow-files"
else
    fail "Step 2: the PR file list is checked against flow-review-workflow-files" \
        "no 'pulls/.../files' call, no 'files=\$(flow-review-workflow-files)', or no 'grep -Fx -f'"
fi

if grep -qF 'AskUserQuestion' <<< "$STEP2" && grep -qF "$OPTION" <<< "$STEP2"; then
    pass "Step 2: the self-review case asks with AskUserQuestion: person reviewed, or Stop"
else
    fail "Step 2: the self-review case asks with AskUserQuestion: person reviewed, or Stop" \
        "no AskUserQuestion or no option text [$OPTION]"
fi

if grep -qF 'Do this check only when `flow-check-blocking-findings`' <<< "$STEP2" \
    && grep -qF 'On Exit 0, go to the scope' <<< "$STEP2"; then
    pass "Step 2: the self-review check runs only on Exit 2 with no verdict"
else
    fail "Step 2: the self-review check runs only on Exit 2 with no verdict" \
        "no condition line before the self-review check"
fi

if grep -qF 'as above' <<< "$STEP2"; then
    fail "Step 2: no 'as above' pointer to text that moved out of the command"
else
    pass "Step 2: no 'as above' pointer to text that moved out of the command"
fi

STEP5="$(section "$RELEASE" "Step 5")"
if grep -qF 'A person reviewed the PR.' <<< "$STEP5"; then
    pass "Step 5: the summary shows the person review"
else
    fail "Step 5: the summary shows the person review"
fi

harness_report
