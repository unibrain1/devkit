#!/bin/bash
#
# Tests the model, drop and token-cost rules of the flow commands and agents.
# Review and advice work runs on sonnet, a full model ID goes out of date,
# and a dropped command must not stay named in a prompt or a doc.
#
# The test checks that:
#   - the agents folder holds at least one agent.
#   - each agent declares `model: sonnet`.
#   - no command declares a full `claude-` model ID.
#   - commands/security-review.md is absent, and no prompt or live doc names
#     `/flow:security-review`.
#   - finish-milestone.md Step 9.8 runs flow-review-workflow-files, warns
#     that the PR gets no CI review, and offers `Run the local deep review`.
#   - execute-plan.md gives opus only to a Large plan that changes code
#     logic, and tells implementation agents not to run the test command.
#   - ship-issue.md Step 3 writes one count line for the review decisions, and
#     copies the Deferred: lines and the Found in passing section. A fixture
#     for each phrase proves that the check can fail.
#   - plan-milestone.md recommends a split for a large issue.
#
# ROOT points the test at a copy of the repo.
#
# Usage: bash tests/commands/test-models-and-drops.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
CMDS="$ROOT/plugins/flow/commands"
AGENTS="$ROOT/plugins/flow/agents"

# flat <file>
# Prints <file> on one line with single spaces, so that a phrase can wrap.
flat() {
    tr '\n' ' ' < "$1" | tr -s ' '
}

# check_none <label> <hits>
# Passes when <hits> is empty. Else prints the hits.
check_none() {
    if [ -z "$2" ]; then
        pass "$1"
    else
        fail "$1" "$2"
    fi
}

# check <label> <file> <fixed-string>
check() {
    if flat "$2" | grep -qF -- "$3"; then
        pass "$1"
    else
        fail "$1" "not in $(basename "$2"): $3"
    fi
}

# grep -L on an unmatched glob prints nothing, so an empty folder would pass.
if ls "$AGENTS"/*.md > /dev/null 2>&1; then
    pass "the agents folder holds at least one agent"
else
    fail "the agents folder holds at least one agent" "no .md file in $AGENTS"
fi
check_none "each agent declares model: sonnet" "$(grep -Lx 'model: sonnet' "$AGENTS"/*.md)"
check_none "no command declares a full claude- model ID" "$(grep -n '^model: claude-' "$CMDS"/*.md)"

if [ ! -e "$CMDS/security-review.md" ]; then
    pass "commands/security-review.md is absent"
else
    fail "commands/security-review.md is absent"
fi

check_none "no prompt or live doc names /flow:security-review" \
    "$(cd "$ROOT" && grep -rnF --exclude-dir=releases --exclude-dir=plans \
        '/flow:security-review' plugins docs CLAUDE.md README.md 2>/dev/null)"

STEP98=$(awk '/^### Step 9\.8/ { on = 1; print; next } on && /^### / { exit } on' "$CMDS/finish-milestone.md")
if [ -z "$STEP98" ]; then
    fail "finish-milestone.md has a Step 9.8 section"
else
    step98=$(printf '%s\n' "$STEP98" | tr '\n' ' ' | tr -s ' ')
    missing=""
    for want in 'flow-review-workflow-files' 'This milestone PR gets no CI review, because it changes `<file>`.' \
        '`Run the local deep review` (Recommended)' '`Skip`'; do
        case "$step98" in *"$want"*) ;; *) missing="$missing [$want]" ;; esac
    done
    if [ -z "$missing" ]; then
        pass "finish-milestone Step 9.8 runs only on a review-workflow change, with the warning"
    else
        fail "finish-milestone Step 9.8 runs only on a review-workflow change, with the warning" "missing:$missing"
    fi
fi

check "execute-plan gives opus only to a Large plan that changes code logic" \
    "$CMDS/execute-plan.md" 'Pass `model: "opus"` only for a Large-tier plan that changes code logic.'
check "execute-plan tells implementation agents not to run the test command" \
    "$CMDS/execute-plan.md" 'Do not run the `test` or `test_quick` command.'
# step3_has <file> <fixed-string>
# True when the "## Step 3:" section of <file> has <fixed-string>. The same
# phrase in another step does not count.
step3_has() {
    awk '/^## / { on = /^## Step 3:/ } on' "$1" | tr '\n' ' ' | tr -s ' ' | grep -qF -- "$2"
}

# check_step3 <label> <fixed-string> <sed-script>
# Checks ship-issue.md, then a copy that <sed-script> broke.
check_step3() {
    local copy
    if step3_has "$CMDS/ship-issue.md" "$2"; then
        pass "$1"
    else
        fail "$1" "not in ship-issue.md Step 3: $2"
    fi
    copy=$(mktemp)
    sed "$3" "$CMDS/ship-issue.md" > "$copy"
    if cmp -s "$CMDS/ship-issue.md" "$copy"; then
        fail "fixture: $1" "the sed script changed nothing"
    elif step3_has "$copy" "$2"; then
        fail "fixture: $1" "the check passed on the broken copy"
    else
        pass "fixture: $1, and the check fails without it"
    fi
    rm -f "$copy"
}

check_step3 "ship-issue writes one count line for the review decisions" \
    'do not copy it. Write one count line' 's/Write one count line/Write each line/'
check_step3 "ship-issue copies the Deferred: lines" \
    'copy each `Deferred:` line, word for word.' 's/copy each `Deferred:` line/skip each `Deferred:` line/'
check_step3 "ship-issue copies the Found in passing section" \
    "Copy the plan's \`## Found in passing\` section, if it has one, word for word" \
    "s/Copy the plan's \`## Found in passing\`/Skip the plan's \`## Found in passing\`/"
check "plan-milestone recommends a split for a large issue" \
    "$CMDS/plan-milestone.md" 'Recommend a split for an issue that touches more than about 15 files'

# A command reads a moved branch through a pointer:
# `${CLAUDE_PLUGIN_ROOT}/skills/workflow/references/<file>`, "<heading>".
# A renamed file or heading leaves the command with no instruction.
REFS="$ROOT/plugins/flow/skills/workflow/references"
PREFIX='\$\{CLAUDE_PLUGIN_ROOT\}/skills/workflow/references/'
all_flat=$(for f in "$CMDS"/*.md; do flat "$f"; echo; done)
bad=""
for file in $(printf '%s\n' "$all_flat" | grep -oE "${PREFIX}[a-z-]+\.md" | sed 's|.*/||' | sort -u); do
    [ -f "$REFS/$file" ] || bad="$bad
missing file: $file"
done
pairs=$(printf '%s\n' "$all_flat" | grep -oE "${PREFIX}[a-z-]+\\.md\`,? \"[^\"]+\"" \
    | sed -E 's|.*/references/([a-z-]+\.md)`,? "([^"]+)"|\1\|\2|' | sort -u)
while IFS='|' read -r file head; do
    [ -n "$file" ] || continue
    grep -qxF "## $head" "$REFS/$file" 2>/dev/null || bad="$bad
missing heading: $file: ## $head"
done <<EOF
$pairs
EOF
if [ -z "$pairs" ]; then
    fail "each branch pointer in a command names a file and heading that exist" "no pointer found"
else
    check_none "each branch pointer in a command names a file and heading that exist" "$bad"
fi

harness_report
