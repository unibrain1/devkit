#!/bin/bash
#
# Tests that each decision gate in the flow commands asks with
# AskUserQuestion, not with a plain-text question. A plain-text question
# ends the turn as done, not as waiting for the user, so a session monitor
# does not show it. The test checks:
#   - start-issue.md Step 9 asks for plan approval with AskUserQuestion,
#     with the options `Approve` and `Change it`, and asks again after an
#     edit.
#   - start-issue.md Hard Constraint 1 asks again with AskUserQuestion, and
#     a reply that changes the subject is not approval.
#   - each gate section in the GATES list names AskUserQuestion.
#   - the scan: in each command, each paragraph that asks the user names
#     AskUserQuestion or says `as plain text`. A list item is a paragraph.
#     Code fences do not count. A negation ("do not ask") does not count.
#   - no command has an old plain-text approval phrase.
#   - one question, not two (#244): start-issue.md Step 9 has the option
#     `Approve and run /flow:execute-plan`, and Step 10 asks nothing.
#     finish-issue.md Step 4.7 asks nothing, and Step 4.8 has the options
#     `Merge`, `I reviewed the diff. Merge`, and `Stop`.
#   - docs/command-conventions.md has a "## Questions" section that names
#     AskUserQuestion.
#   - the list rule (#244): the "## Questions" sections of
#     docs/command-conventions.md and the flow:workflow SKILL.md say that
#     question text with more than one item is a numbered list, with a
#     blank line between items.
#
# The checks are phrase checks on the command text. They cannot check what
# a model does at run time.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands, and
# CONVENTIONS_FILE at a copy of docs/command-conventions.md.
#
# Usage: bash tests/commands/test-ask-gates.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
CONVENTIONS_FILE="${CONVENTIONS_FILE:-$REAL_REPO/docs/command-conventions.md}"
SKILL_FILE="${SKILL_FILE:-$REAL_REPO/plugins/flow/skills/workflow/SKILL.md}"
# A command moves a rare branch to a <command>-branches.md file here. The
# scan reads those files too, so a moved ask keeps its check.
REFERENCES_DIR="${REFERENCES_DIR:-$REAL_REPO/plugins/flow/skills/workflow/references}"

# One gate on each line: <file>|<heading>. The scan finds some of these
# gates. This list also pins each gate by section, so the check holds when
# a gate uses words the scan does not match.
GATES='start-issue.md|### Step 2.5: Resume an Existing Plan
start-issue.md|### Step 3: Verify the Base Branch and Determine Issue Branch Name
start-issue.md|### Step 5.5: Triage Pre-Existing Issues Found During Exploration
found.md|### Step 2: Classify — Containment
found.md|### Step 3: Classify — Necessity (in scope) or Emergency (out of scope)
found.md|### Step 3b: Classify — Defect or cleanup (defer paths only)
address-pr-comments.md|## Step 5.5: Local review on full branch diff (before committing) — gated
groom-backlog.md|## Step 4: Present and confirm once
deps.md|## Step 4: Decide the needs-decision PRs
plan-milestone.md|## Step 1: Read the signals
finish-milestone.md|### Step 1: Verify the milestone branch exists
finish-milestone.md|### Step 3.6: Check for leftover plan files
finish-issue.md|### Step 1: Determine the issue number and PR
finish-issue.md|### Step 3: Monitor CI checks
finish-issue.md|### Step 4.8: Ask for the merge confirmation
review-milestone.md|### Step 3: Create the PR targeting main, or reuse the open one
release-milestone.md|### Step 2: Verify preconditions
execute-plan.md|### Step 1: Locate the Plan File
execute-plan.md|### Step 6.4: Resolve the Base Ref
commit-push-pr.md|## Your task
ship-issue.md|## Step 1: Find the issue, the PR, and where to continue
ship-issue.md|## Step 2: Check the branch before the push
ship-issue.md|## Step 5: Sort the findings and fix the Blocking items
ship-issue.md|## Step 6: Ask for the merge approval
review-pr.md|## Step 1: Run the verification suite
new-project.md|## Hard constraints
setup.md|## Hard constraints'

# Old plain-text approval phrases. No command may have one.
OLD_PHRASES='ask again: "|If in doubt, ask: "|let me know if|Should I proceed with the plan as written'

# The scan. A paragraph ends at a blank line, a heading, a code fence, or
# the start of a list item. A "> " quote prefix is removed first.
ASK_WORDS='ask the user|ask if|ask whether|ask how|ask for approval|ask for confirmation|confirm with the user|stop and ask|reply yes|press enter|list the numbers'
NOT_ASK_WORDS="do not ask|don't ask|never ask|without asking|not ask"
SCAN_AWK='
function flush(   t) {
    if (para != "") {
        t = tolower(para)
        gsub(notask, "", t)
        if (t ~ ask && t !~ /askuserquestion|as plain text/)
            printf "plain-text ask: %s:%d: %s\n", name, start, substr(para, 1, 90)
    }
    para = ""
}
FNR == 1 { flush(); fence = 0; name = FILENAME; sub(/.*\//, "", name) }
/^[[:space:]]*(>[[:space:]]*)?```/ { flush(); fence = !fence; next }
fence { next }
{
    line = $0
    sub(/^[[:space:]]*>[[:space:]]?/, "", line)
    if (line ~ /^[[:space:]]*$/ || line ~ /^#/) { flush(); next }
    if (line ~ /^[[:space:]]*([-*]|[0-9]+\.)[[:space:]]/) flush()
    if (para == "") { start = FNR; para = line } else para = para " " line
}
END { flush() }
'

# section <file> <heading>
# Prints the section that starts at the line <heading> and ends before the
# next heading of the same or a higher level. A "#" line in a code fence is
# a shell comment, not a heading.
section() {
    awk -v h="$2" '
        function level(s) { match(s, /^#+/); return RLENGTH }
        /^[[:space:]]*```/ { fence = !fence }
        !fence && $0 == h { on = 1; lv = level($0); print; next }
        on && !fence && /^#+ / && level($0) <= lv { exit }
        on { print }
    ' "$1"
}

# has <text> <fixed-string>
# A case match starts no process. The quoted "$2" matches as fixed text.
has() {
    case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac
}

# bad_plan_gate <dir>
# Prints one line for each rule that start-issue.md breaks at the plan gate.
bad_plan_gate() {
    local file="$1/start-issue.md" text
    text=$(section "$file" '### Step 9: Write the Plan File and Present for Approval')
    if [ -z "$text" ]; then
        echo "start-issue.md: no Step 9 section"
    else
        has "$text" 'AskUserQuestion' || echo "Step 9: no AskUserQuestion"
        has "$text" '`Approve`' || echo "Step 9: no \`Approve\` option"
        has "$text" '`Change it`' || echo "Step 9: no \`Change it\` option"
        printf '%s\n' "$text" | tr '\n' ' ' |
            grep -qE 'Ask with AskUserQuestion: "Do you approve.*`Approve`.*`Change it`' ||
            echo "Step 9: no 'Ask with AskUserQuestion: \"Do you approve' with \`Approve\` and \`Change it\` after it"
        printf '%s\n' "$text" | tr '\n' ' ' |
            grep -qE 'edit the plan file.*ask again with AskUserQuestion' ||
            echo "Step 9: does not ask again with AskUserQuestion after an edit"
    fi
    # Join the quote lines, so that a phrase can wrap.
    text=$(awk '/^> \*\*1\. PLAN APPROVAL/ { on = 1 } on && /^>$/ { exit } on { sub(/^> ?/, ""); print }' "$file" | tr '\n' ' ')
    if [ -z "$text" ]; then
        echo "start-issue.md: no Hard Constraint 1"
    else
        has "$text" 'Ask again with AskUserQuestion' || echo "Hard Constraint 1: does not ask again with AskUserQuestion"
        has "$text" 'changes the' || echo "Hard Constraint 1: does not say that a change of subject is not approval"
        has "$text" 'not approval' || echo "Hard Constraint 1: does not say 'not approval'"
    fi
}

# bad_one_ask <dir>
# Prints one line for each place that asks two questions where one does
# (#244): the plan approval holds the hand-off, and the merge question
# holds the risk-flag diff review.
bad_one_ask() {
    local text
    text=$(section "$1/start-issue.md" '### Step 9: Write the Plan File and Present for Approval')
    has "$text" '- `Approve and run /flow:execute-plan` (Recommended)' ||
        echo "start-issue.md Step 9: no \`Approve and run /flow:execute-plan\` option"
    has "$text" '- `Approve` —' || echo "start-issue.md Step 9: no \`Approve\` option bullet"
    text=$(section "$1/start-issue.md" '### Step 10: Hand Off to /flow:execute-plan')
    if [ -z "$text" ]; then
        echo "start-issue.md: no Step 10 section"
    elif has "$text" 'AskUserQuestion' || has "$text" 'What next'; then
        echo "start-issue.md Step 10: asks a hand-off question"
    elif ! printf '%s\n' "$text" | tr '\n' ' ' |
        grep -qE '`Approve and run /flow:execute-plan`\*\* — start `/flow:execute-plan` with +the Skill tool'; then
        echo "start-issue.md Step 10: the run answer does not start /flow:execute-plan"
    fi
    text=$(section "$1/finish-issue.md" '### Step 4.7: Check the risk flag')
    if [ -z "$text" ]; then
        echo "finish-issue.md: no Step 4.7 section"
    elif has "$text" 'AskUserQuestion'; then
        echo "finish-issue.md Step 4.7: asks a separate risk-flag question"
    elif ! printf '%s\n' "$text" | tr '\n' ' ' | grep -q 'Record "diff review *needed" for Step 4.8'; then
        echo "finish-issue.md Step 4.7: does not record the diff review"
    fi
    text=$(section "$1/finish-issue.md" '### Step 5: Squash-merge the PR' | tr '\n' ' ')
    has "$text" 'only `I reviewed the diff. Merge` allows the merge' ||
        echo "finish-issue.md Step 5: a plain Merge can pass the diff review"
    text=$(section "$1/finish-issue.md" '### Step 4.8: Ask for the merge confirmation')
    printf '%s\n' "$text" | tr '\n' ' ' |
        grep -qE 'When Step 4.7 recorded "diff review needed".*the first option is `I reviewed the diff. Merge` in place of `Merge`' ||
        echo "finish-issue.md Step 4.8: no diff-review rule for the risk flag"
    has "$text" '`I reviewed the diff. Merge`' ||
        echo "finish-issue.md Step 4.8: no \`I reviewed the diff. Merge\` option"
    has "$text" '`Merge`' || echo "finish-issue.md Step 4.8: no \`Merge\` option"
    has "$text" '`Stop`' || echo "finish-issue.md Step 4.8: no \`Stop\` option"
}

# bad_gates <dir>
# Prints one line for each gate section that does not name AskUserQuestion.
bad_gates() {
    local file heading text
    printf '%s\n' "$GATES" | while IFS='|' read -r file heading; do
        text=$(section "$1/$file" "$heading")
        if [ -z "$text" ]; then
            echo "$file: no section '$heading'"
        elif ! has "$text" 'AskUserQuestion'; then
            echo "$file '$heading': no AskUserQuestion"
        fi
    done
}

# bad_phrases <file...>
# Prints each line that has an old plain-text approval phrase. The scan
# finds an "Ask for approval." with no tool in its paragraph.
bad_phrases() {
    grep -nE "$OLD_PHRASES" "$@" | sed 's|^|plain-text phrase: |'
}

# bad_scan <file...>
# Prints each paragraph that asks the user with no AskUserQuestion and no
# `as plain text`.
bad_scan() {
    awk -v ask="$ASK_WORDS" -v notask="$NOT_ASK_WORDS" "$SCAN_AWK" "$@"
}

# bad_branches <dir>
# Runs the phrase check and the scan on the <dir>/*-branches.md files.
bad_branches() {
    # An unmatched glob stays literal, and grep and awk then print to stderr
    # only. Say so on stdout, or the check passes with nothing scanned.
    [ -e "$(set -- "$1"/*-branches.md; echo "$1")" ] || { echo "no *-branches.md file in $1"; return; }
    bad_phrases "$1"/*-branches.md
    bad_scan "$1"/*-branches.md
}

# bad_commands <dir>
bad_commands() {
    bad_plan_gate "$1"
    bad_one_ask "$1"
    bad_gates "$1"
    bad_phrases "$1"/*.md
    bad_scan "$1"/*.md
}

# bad_conventions <file>
bad_conventions() {
    local text
    text=$(section "$1" '## Questions')
    if [ -z "$text" ]; then
        echo 'no "## Questions" section'
    elif ! has "$text" 'AskUserQuestion'; then
        echo 'Questions: no AskUserQuestion'
    fi
}

# bad_list_rule <file>
# Prints one line for each part of the list rule that the "## Questions"
# section of <file> does not state.
bad_list_rule() {
    local text
    text=$(section "$1" '## Questions')
    if [ -z "$text" ]; then
        echo "$1: no \"## Questions\" section"
        return
    fi
    has "$text" 'numbered list' || echo "$1 Questions: no 'numbered list'"
    has "$text" 'blank line between' || echo "$1 Questions: no 'blank line between'"
}

# --- The real files ---

out=$(bad_commands "$COMMANDS_DIR")
if [ -z "$out" ]; then
    pass "each decision gate asks with AskUserQuestion"
else
    fail "each decision gate asks with AskUserQuestion" "$out"
fi

out=$(bad_branches "$REFERENCES_DIR")
if [ -z "$out" ]; then
    pass "each ask in a command's branch reference names AskUserQuestion or plain text"
else
    fail "each ask in a command's branch reference names AskUserQuestion or plain text" "$out"
fi

out=$(bad_conventions "$CONVENTIONS_FILE")
if [ -z "$out" ]; then
    pass "command-conventions.md states the Questions rule"
else
    fail "command-conventions.md states the Questions rule" "$out"
fi

# --- Fixtures: each check can fail ---

# harness.sh removes $TMPROOT on exit.
TMPROOT=$(mktemp -d)

# mutate <name> <file> <sed-script>
# Copies the commands to $TMPROOT/<name>, and edits <file> there with
# <sed-script>. Prints the new folder.
mutate() {
    local dir="$TMPROOT/$1"
    mkdir -p "$dir"
    cp "$COMMANDS_DIR"/*.md "$dir/"
    sed "$3" "$COMMANDS_DIR/$2" > "$dir/$2"
    echo "$dir"
}

# expect_fail <label> <pattern> <dir>
# Passes when bad_commands on <dir> prints a line that matches <pattern>.
expect_fail() {
    # Capture first: grep -q exits at the first match and breaks the pipe.
    local out
    out=$(bad_commands "$3")
    if printf '%s\n' "$out" | grep -qE "$2"; then
        pass "$1"
    else
        fail "$1"
    fi
}

# The Step 9 text before the fix.
dir=$(mutate old-step9 start-issue.md '/^### Step 9/,/^### Step 10/{
s/AskUserQuestion/a question/g
s/`Change it`/a change/g
}')
expect_fail "start-issue.md Step 9 with no AskUserQuestion fails" 'Step 9: no AskUserQuestion' "$dir"
expect_fail "start-issue.md Step 9 with no \`Change it\` fails" 'Step 9: no .Change it' "$dir"

# One fixture for each Step 9 and Hard Constraint 1 phrase check.
dir=$(mutate no-approve start-issue.md '/^### Step 9/,/^### Step 10/s/`Approve`/`OK`/g')
expect_fail "start-issue.md Step 9 with no \`Approve\` option fails" 'Step 9: no .Approve. option' "$dir"

dir=$(mutate no-do-you start-issue.md 's/Ask with AskUserQuestion: "Do you approve/Ask with AskUserQuestion: "Is it OK/')
expect_fail "start-issue.md Step 9 with no 'Do you approve' question fails" "Step 9: no 'Ask with AskUserQuestion" "$dir"

dir=$(mutate no-edit start-issue.md '/^### Step 9/,/^### Step 10/s/edit the plan file/change the plan file/g')
expect_fail "start-issue.md Step 9 with no ask-again after an edit fails" 'Step 9: does not ask again' "$dir"

dir=$(mutate no-subject start-issue.md 's/^> the plan approved until the answer is `Approve`\. If the user changes the$/> the plan approved until the answer is `Approve`. If the user moves the/')
expect_fail "start-issue.md Hard Constraint 1 with no change of subject fails" 'Hard Constraint 1: does not say that a change of subject' "$dir"

dir=$(mutate no-not-approval start-issue.md 's/^> subject or gives partial feedback, that is not approval\. Ask again with$/> subject or gives partial feedback, wait. Ask again with/')
expect_fail "start-issue.md Hard Constraint 1 with no 'not approval' fails" "Hard Constraint 1: does not say 'not approval'" "$dir"

dir=$(mutate old-phrase start-issue.md 's/^partial feedback is NOT approval\.$/partial feedback is NOT approval. If in doubt, ask: "Should I proceed with the plan as written?"/')
expect_fail "start-issue.md with the old plain-text question fails" 'plain-text phrase' "$dir"

dir=$(mutate hc1 start-issue.md 's/^> AskUserQuestion\.$/> "Should I proceed?"/; s/^> for approval\. Ask for approval with AskUserQuestion (Step 9)\. Do not mark$/> for approval. Do not mark/')
expect_fail "start-issue.md Hard Constraint 1 with no AskUserQuestion fails" 'Hard Constraint 1: does not ask again' "$dir"

# One fixture for each one-question check (#244).
dir=$(mutate no-run start-issue.md '/^### Step 9/,/^### Step 10/s/`Approve and run \/flow:execute-plan`/`Approve`/g')
expect_fail "start-issue.md Step 9 with no run option fails" 'Step 9: no .Approve and run' "$dir"

dir=$(mutate old-menu start-issue.md '/^### Step 10/a\
Then ask via AskUserQuestion — "Plan approved. What next?"
')
expect_fail "start-issue.md Step 10 with the old hand-off menu fails" 'Step 10: asks a hand-off question' "$dir"

dir=$(mutate old-risk finish-issue.md '/^### Step 4.7/a\
The user must review the diff. Ask with AskUserQuestion: `I reviewed the diff` or `Stop`.
')
expect_fail "finish-issue.md Step 4.7 with a separate risk-flag question fails" 'Step 4.7: asks a separate' "$dir"

dir=$(mutate no-reviewed finish-issue.md '/^### Step 4.8/,/^### Step 5/s/`I reviewed the diff\. Merge`/`Merge`/g')
expect_fail "finish-issue.md Step 4.8 with no diff-review option fails" 'Step 4.8: no .I reviewed the diff' "$dir"

dir=$(mutate no-approve-bullet start-issue.md '/^   - `Approve` —/d')
expect_fail "start-issue.md Step 9 with no \`Approve\` bullet fails" 'Step 9: no .Approve. option bullet' "$dir"

dir=$(mutate no-run-branch start-issue.md '/^### Step 10/,/^## Critical Rules/s/the Skill tool/a menu/')
expect_fail "start-issue.md Step 10 with no run branch fails" 'Step 10: the run answer does not start' "$dir"

dir=$(mutate no-record finish-issue.md '/^### Step 4.7/,/^### Step 4.8/s/Record "diff review/Note "diff review/')
expect_fail "finish-issue.md Step 4.7 with no diff-review record fails" 'Step 4.7: does not record' "$dir"

dir=$(mutate no-rule finish-issue.md '/^When Step 4.7 recorded "diff review needed", add/,/^question is the diff review/d')
expect_fail "finish-issue.md Step 4.8 with no diff-review rule fails" 'Step 4.8: no diff-review rule' "$dir"

dir=$(mutate plain-merge finish-issue.md '/^### Step 5/,$s/allows the merge/is usual/')
expect_fail "finish-issue.md Step 5 that accepts a plain Merge fails" 'Step 5: a plain Merge can pass' "$dir"

dir=$(mutate gate review-milestone.md 's/^  AskUserQuestion\. Put each PR in an option\. Use at most 4 options\. The user$/  me. Use at most 4 options. The user/')
expect_fail "review-milestone.md Step 3 with no AskUserQuestion fails" "review-milestone.md .*no AskUserQuestion" "$dir"

dir=$(mutate np new-project.md '/^## Hard constraints$/,/^## Step 1/s/AskUserQuestion/a question/g')
expect_fail "new-project.md hard constraints with no AskUserQuestion fails" "new-project.md '## Hard constraints': no AskUserQuestion" "$dir"


# append <name> <file> <text>
# Copies the commands to $TMPROOT/<name>, and adds <text> as a new
# paragraph at the end of <file> there. Prints the new folder.
append() {
    local dir="$TMPROOT/$1"
    mkdir -p "$dir"
    cp "$COMMANDS_DIR"/*.md "$dir/"
    printf '\n%s\n' "$3" >> "$dir/$2"
    echo "$dir"
}

dir=$(append bare new-issue.md 'Show the diff. Ask for approval.')
expect_fail "a bare 'Ask for approval.' fails" 'plain-text ask: new-issue\.md' "$dir"

# new-issue.md is not in GATES. Only the scan can find this ask.
dir=$(append new-ask new-issue.md 'If more than one file matches, stop and ask the
user which file to review.')
expect_fail "a new plain-text ask in a file not in GATES fails" 'plain-text ask: new-issue\.md' "$dir"

# The release-milestone.md Step 5 text before the fix.
dir=$(append old-step5 release-milestone.md '**Ask the user to confirm before proceeding. This is the point of no
return** — everything after this step is `flow-release-milestone` running
the merge, which cannot be undone by re-running the command.')
expect_fail "the old release-milestone.md Step 5 confirmation fails" 'plain-text ask: release-milestone\.md' "$dir"

# A negation, the plain-text marker, a code fence, and AskUserQuestion on
# another line of the same list item pass the scan.
dir=$(append scan-ok new-issue.md 'Do not ask the user for the branch name.

Ask the user as plain text for the title.

```text
stop and ask the user
```

- If two files match, ask the user which one to use, with
  AskUserQuestion.')
out=$(bad_scan "$dir"/*.md | grep 'new-issue\.md' || true)
if [ -z "$out" ]; then
    pass "the scan passes a negation, the marker, a code fence, and a wrapped AskUserQuestion"
else
    fail "the scan passes a negation, the marker, a code fence, and a wrapped AskUserQuestion" "$out"
fi

dir=$(mutate heading found.md 's/^### Step 3b: Classify/### Step 3c: Classify/')
expect_fail "a renamed gate heading fails" "found.md: no section" "$dir"

refs="$TMPROOT/refs"
mkdir -p "$refs"
cp "$REFERENCES_DIR"/*-branches.md "$refs"/
printf '\nIf two files match, ask the user which one to use.\n' >> "$refs/found-branches.md"
if bad_branches "$refs" | grep -q 'plain-text ask: found-branches\.md'; then
    pass "a plain-text ask in a branch reference fails"
else
    fail "a plain-text ask in a branch reference fails"
fi

for f in "$CONVENTIONS_FILE" "$SKILL_FILE"; do
    out=$(bad_list_rule "$f")
    if [ -z "$out" ]; then
        pass "$(basename "$f") states the list rule for question text"
    else
        fail "$(basename "$f") states the list rule for question text" "$out"
    fi
done

skill="$TMPROOT/SKILL.md"
sed 's/blank line between items/space between items/' "$SKILL_FILE" > "$skill"
if bad_list_rule "$skill" | grep -q "no 'blank line between'"; then
    pass "SKILL.md with no blank-line rule fails"
else
    fail "SKILL.md with no blank-line rule fails"
fi

conv="$TMPROOT/conventions.md"
sed '/^## Questions$/,/^## Style$/{/^## Style$/!d;}' "$CONVENTIONS_FILE" > "$conv"
if bad_conventions "$conv" | grep -q 'no "## Questions" section'; then
    pass "command-conventions.md with no Questions section fails"
else
    fail "command-conventions.md with no Questions section fails"
fi

harness_report
