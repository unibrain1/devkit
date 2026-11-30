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
#   - commit-push-pr.md writes one count line for the review decisions.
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
check "commit-push-pr writes one count line for the review decisions" \
    "$CMDS/commit-push-pr.md" 'do not copy it. Write one count line'
check "commit-push-pr copies the Deferred: lines" \
    "$CMDS/commit-push-pr.md" 'copy each `Deferred:` line, word for word.'
check "commit-push-pr copies Found in passing, with its Fixed in this PR: lines" \
    "$CMDS/commit-push-pr.md" 'Its `Fixed in this PR:` lines reach the PR body this way.'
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
