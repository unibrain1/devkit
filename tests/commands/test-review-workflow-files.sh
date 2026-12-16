#!/bin/bash
#
# Tests that the flow commands get the review workflow files from
# flow-review-workflow-files, not from a file name in the command text
# (issue #76). The old Step 4 of /flow:review-milestone looked only for the
# caller, so it missed a PR that changed devkit's reusable review workflow.
#
# The test checks:
#   - No command file names claude-code-review.yml or claude-review.yml.
#     A file name is a project fact (devkit CLAUDE.md: "No project facts in
#     flow").
#   - Step 4 of review-milestone.md reads the PR file list and greps it with
#     the output of flow-review-workflow-files.
#   - Step 4 has a `gh run list --workflow` command that gets the name from
#     flow-review-workflow-files.
#   - Step 4 offers `Proceed without the CI review` or `Stop` for the
#     self-review case.
#   - The exit 4 branch of ship-issue records "no CI review" for the
#     self-review case and goes on. Two fixtures prove that this check can
#     fail.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands, and
# BRANCHES_FILE at a copy of the skill's ship-issue-branches.md.
#
# Usage: bash tests/commands/test-review-workflow-files.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
MILESTONE="$COMMANDS_DIR/review-milestone.md"

if [ ! -f "$MILESTONE" ]; then
    fail "review-milestone.md exists" "missing: $MILESTONE"
    harness_report
fi

# step4 <file>
# Prints the "### Step 4" section of <file>, up to the next "### " heading.
step4() {
    awk '/^### Step 4/ { on = 1; print; next } on && /^### / { exit } on' "$1"
}

hits="$(grep -l -E 'claude-code-review\.yml|claude-review\.yml' "$COMMANDS_DIR"/*.md 2>/dev/null)"
if [ -z "$hits" ]; then
    pass "no command file names a review workflow file"
else
    fail "no command file names a review workflow file" "found in: $(tr '\n' ' ' <<< "$hits")"
fi

STEP4="$(step4 "$MILESTONE")"
if [ -z "$STEP4" ]; then
    fail "review-milestone.md has a Step 4 section"
    harness_report
fi

if grep -qE 'pulls/[^ ]*/files' <<< "$STEP4" \
    && grep -qF 'files=$(flow-review-workflow-files)' <<< "$STEP4" \
    && grep -qF 'grep -Fx -f <(printf' <<< "$STEP4"; then
    pass "Step 4: the PR file list is checked against flow-review-workflow-files"
else
    fail "Step 4: the PR file list is checked against flow-review-workflow-files" \
        "no 'pulls/.../files' call, no 'files=\$(flow-review-workflow-files)', or no 'grep -Fx -f'"
fi

run_list="$(printf '%s\n' "$STEP4" | grep -E 'gh run list --workflow')"
if [ -n "$run_list" ] && ! grep -qv 'flow-review-workflow-files' <<< "$run_list"; then
    pass "Step 4: each gh run list --workflow gets the name from flow-review-workflow-files"
else
    fail "Step 4: each gh run list --workflow gets the name from flow-review-workflow-files" \
        "lines: [$run_list]"
fi

# The self-review case must offer a way past Step 4. Without it, a milestone
# that changes the review workflow can never finish.
if grep -qF '`Proceed without the CI review` or `Stop`' <<< "$STEP4"; then
    pass "Step 4: the self-review case offers Proceed without the CI review or Stop"
else
    fail "Step 4: the self-review case offers Proceed without the CI review or Stop"
fi

BRANCHES_FILE="${BRANCHES_FILE:-$REAL_REPO/plugins/flow/skills/workflow/references/ship-issue-branches.md}"

# self_review_goes_on <file>
# True when the `requires a merge to main first` item of the exit 4 section
# of <file> records the missing review and goes on. The item ends at the
# next "- " line. Text in another item or section does not count.
self_review_goes_on() {
    local text
    text="$(awk '
        /^## / { on = ($0 == "## ship-issue Step 4: Exit 4"); item = 0; next }
        !on { next }
        /^- / { item = index($0, "requires a merge to main first") > 0 }
        item' "$1" | tr '\n' ' ' | tr -s ' ')"
    grep -qF 'Record "no CI review: the branch changes a review workflow file"' <<< "$text" \
        && grep -qF 'Go on with Step 4, item 2.' <<< "$text"
}

if self_review_goes_on "$BRANCHES_FILE"; then
    pass "ship-issue exit 4: the self-review case records no CI review and goes on"
else
    fail "ship-issue exit 4: the self-review case records no CI review and goes on"
fi

# harness.sh removes $TMPROOT on exit.
TMPROOT="$(mktemp -d)"

# fixture <label> <sed-script>
# Edits a copy of the branches file. Passes when the check fails on the copy.
fixture() {
    sed "$2" "$BRANCHES_FILE" > "$TMPROOT/branches.md"
    if cmp -s "$BRANCHES_FILE" "$TMPROOT/branches.md"; then
        fail "$1" "the sed script changed nothing"
    elif self_review_goes_on "$TMPROOT/branches.md"; then
        fail "$1" "the check passed"
    else
        pass "$1"
    fi
}

fixture "fixture: a self-review case with no record fails" 's/Record "no CI review: the branch/Note "the branch/'
fixture "fixture: a self-review case that does not go on fails" 's/Go on with Step 4, item 2\./Stop./'

harness_report
