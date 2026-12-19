#!/bin/bash
#
# Tests that the flow commands get the review workflow files from
# flow-review-workflow-files, not from a file name in the command text
# (issue #76). The old Step 4 of /flow:review-milestone (now Step 4 of
# /flow:ship-milestone) looked only for the
# caller, so it missed a PR that changed devkit's reusable review workflow.
#
# The test checks:
#   - No command file names claude-code-review.yml or claude-review.yml.
#     A file name is a project fact (devkit CLAUDE.md: "No project facts in
#     flow").
#   - Step 4 of ship-milestone.md reads the PR file list and greps it with
#     the output of flow-review-workflow-files.
#   - The Exit 4 file check of Step 4 runs with stubs. It prints its exit
#     code: 0 for a match, 1 for no match, 2 for a failed step (issue #280).
#   - Step 4 has a `gh run list --workflow` command that gets the name from
#     flow-review-workflow-files.
#   - Step 4 offers `A person reviewed the PR — continue` or `Stop` for the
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
MILESTONE="$COMMANDS_DIR/ship-milestone.md"

if [ ! -f "$MILESTONE" ]; then
    fail "ship-milestone.md exists" "missing: $MILESTONE"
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
    fail "ship-milestone.md has a Step 4 section"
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
if grep -qF '`A person reviewed the PR — continue` and `Stop`' <<< "$STEP4"; then
    pass "Step 4: the self-review case offers a person review or Stop"
else
    fail "Step 4: the self-review case offers a person review or Stop"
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

# Issue #86 and #199: a [skip-review] title fails the required check, so the
# commands stop on exit 3 and name the person-reviewed label for an edited PR.
SHIP="$COMMANDS_DIR/ship-issue.md"
text_has() { # <label> <file> <phrase>
    if tr -s ' \n' '  ' < "$2" | grep -qF -- "$3"; then pass "$1"; else fail "$1" "missing: $3"; fi
}
text_has "ship-milestone exit 3: stops and says the check fails" "$MILESTONE" 'The review job fails for this tag, so the required check fails (issue #86). Stop.'
text_has "ship-milestone exit 3: says to add the deep-review label" "$MILESTONE" 'Then add the `deep-review` label to the PR'
text_has "ship-milestone exit 4: names the person-reviewed label" "$MILESTONE" 'adds the `person-reviewed` label'
text_has "ship-issue exit 3: stops and says the check fails" "$SHIP" 'The review job fails for this tag, so the required check fails (issue #86). Stop.'
if tr -s ' \n' '  ' < "$SHIP" | grep -qF 'Record "no CI review: the title has'; then
    fail "ship-issue exit 3: no longer records no CI review and goes on"
else
    pass "ship-issue exit 3: no longer records no CI review and goes on"
fi
text_has "ship-issue exit 4: names the person-reviewed label" "$BRANCHES_FILE" 'adds the `person-reviewed` label'

# Issue #280: run the Exit 4 file check of ship-milestone Step 4, not only
# grep its text. The old `&&` chain printed nothing both for "no match" and
# for a failed step, so a failed check read as "no review workflow file
# changed". The block must print its exit code, and a failed step must not
# give exit 1.
# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/gh-stub.sh"

# The bash fence of Step 4 that reads the PR file list.
FILE_CHECK="$(awk '
    /^ *```bash$/ { on = 1; block = ""; next }
    on && /^ *```$/ { on = 0; if (block ~ /pulls\/<pr-number>\/files/) { printf "%s", block; exit } next }
    on { block = block $0 "\n" }' <<< "$STEP4")"
if [ -n "$FILE_CHECK" ]; then
    pass "Step 4: the Exit 4 file check block exists"
else
    fail "Step 4: the Exit 4 file check block exists"
    harness_report
fi
printf '%s\n' "${FILE_CHECK//<pr-number>/7}" > "$TMPROOT/file-check.sh"

STUBS="$TMPROOT/stubs"
gh_stub_install "$STUBS"
# A fake flow-review-workflow-files. STUB_WF_EXIT set: exit with it and
# print nothing, as a silent failure does.
cat > "$STUBS/flow-review-workflow-files" <<'STUB'
#!/usr/bin/env bash
[ -n "${STUB_WF_EXIT:-}" ] && exit "$STUB_WF_EXIT"
printf '%s\n' .github/workflows/claude-code-review.yml .github/workflows/claude-review.yml
STUB
chmod +x "$STUBS/flow-review-workflow-files"
# A grep that fails as on a read error (exit 2), in its own folder so that
# only the grep-error case puts it first in PATH.
mkdir -p "$TMPROOT/badgrep"
printf '#!/usr/bin/env bash\nexit 2\n' > "$TMPROOT/badgrep/grep"
chmod +x "$TMPROOT/badgrep/grep"

jq -n '[{filename: "README.md"}, {filename: ".github/workflows/claude-code-review.yml"}]' > "$TMPROOT/match.json"
jq -n '[{filename: "README.md"}]' > "$TMPROOT/nomatch.json"

# file_check <label> <expected stdout> <env assignment>...
# Runs the extracted block with the stubs and compares its stdout.
file_check() {
    local label="$1" want="$2" got
    shift 2
    got="$(env PATH="$STUBS:$PATH" REPO=example-org/example-repo "$@" \
        bash "$TMPROOT/file-check.sh" 2>/dev/null)"
    if [ "$got" = "$want" ]; then
        pass "$label"
    else
        fail "$label" "want [$want], got [$got]"
    fi
}

file_check "file check: a match prints the path and exit 0" \
    "$(printf '%s\n%s' .github/workflows/claude-code-review.yml 'file check exit: 0')" \
    STUB_PR_FILES="$TMPROOT/match.json"
file_check "file check: no match prints exit 1 only" \
    'file check exit: 1' \
    STUB_PR_FILES="$TMPROOT/nomatch.json"
file_check "file check: a silent flow-review-workflow-files failure prints exit 2" \
    'file check exit: 2' \
    STUB_PR_FILES="$TMPROOT/match.json" STUB_WF_EXIT=1
file_check "file check: a gh api failure prints exit 2" \
    'file check exit: 2' \
    STUB_PR_FILES="$TMPROOT/match.json" STUB_GH_FAIL=1
file_check "file check: a grep error prints exit 2" \
    'file check exit: 2' \
    PATH="$TMPROOT/badgrep:$STUBS:$PATH" STUB_PR_FILES="$TMPROOT/nomatch.json"

harness_report
