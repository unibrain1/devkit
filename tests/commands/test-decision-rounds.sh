#!/bin/bash
#
# Tests that the commands with a list of decisions ask all of them in one
# question, not one at a time. Two rules apply:
#   - Batched: a list of items with a recommended action asks one batched
#     question ("Accept all recommended, except ...?"). Checked by
#     bad_batched on review-pr Step 6, address-pr-comments Steps 5, 5.5 and
#     7, ship-issue Steps 5 and 6, groom-backlog Step 4, start-issue
#     Step 5.5, finish-milestone
#     Steps 2 and 3.6, execute-plan Steps 3, 6.6 and 8, and the
#     release-milestone Step 2 section of references/milestone-branches.md.
#   - Real choice: each decision gets its own question. Checked by bad_step
#     on finish-milestone Step 6.5 and new-project Steps 2 to 5.
# A batched step must cite the skill's "Decision rounds" section, name the
# batched question and the "Accept all recommended" (or "Approve all", in
# groom-backlog) option, and act only after the call. A real-choice step
# must also state the limit of at most 4 questions in one call, name the
# "(Recommended)" option, and, when it
# can need more than one call, forbid other work between the calls. No step
# may ask a follow-up question or offer a `Defer` option. In review-pr
# Step 6, the "Blocking false positives" paragraph must state its own list.
# finish-milestone Step 2 must recommend `Finish it first` and must never
# recommend `Leave it out`, and execute-plan Step 8 must recommend
# `Do the work now` and never `Mark N/A`, so one click cannot lose work.
# review-pr Step 6, address-pr-comments Step 7, and ship-issue Step 6 must
# recommend
# `Skip entirely` only for an item that is not a defect. The round
# method of start-issue must state the cheapest-fix rule. No command in the
# folder may tell the model to ask one item at a time. The test also checks
# the "## Decision rounds" section of the workflow skill's review.md.
#
# The checks are phrase checks on the command text. They cannot check what
# a model does at run time.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands,
# REFERENCES_DIR at a copy of the skill's references folder, and
# SKILL_FILE at a copy of the skill's review.md.
#
# Usage: bash tests/commands/test-decision-rounds.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
REFERENCES_DIR="${REFERENCES_DIR:-$REAL_REPO/plugins/flow/skills/workflow/references}"
SKILL_FILE="${SKILL_FILE:-$REAL_REPO/plugins/flow/skills/workflow/references/review.md}"

# Text that tells the model to ask, or act, one item at a time.
SEQUENTIAL='one at a time|one by one|in turn|continue to the next|before (you ask|moving to) the next'

# section <file> <heading>
# Prints the section that starts at the line <heading> and ends before the
# next heading of the same or a higher level. A # line in a code fence is
# not a heading.
section() {
    awk -v h="$2" '
        function level(s) { match(s, /^#+/); return RLENGTH }
        /^[ ]*```/ { fence = !fence }
        !fence && $0 == h { on = 1; lv = level($0); print; next }
        on && !fence && /^#+ / && level($0) <= lv { exit }
        on { print }
    ' "$1"
}

# bad_step <file> <heading> <calls>
# Prints one line for each round rule that the step breaks. <calls> is
# "many" when the step can need more than one AskUserQuestion call, and
# "one" otherwise. No output means that the step passes.
bad_step() {
    local text
    text=$(section "$1" "$2")
    if [ -z "$text" ]; then
        echo "no section '$2'"
        return
    fi
    if ! printf '%s\n' "$text" | grep -q 'references/review.md' ||
        ! printf '%s\n' "$text" | grep -q '"Decision rounds"'; then
        echo "$2: no citation of references/review.md, \"Decision rounds\""
    fi
    printf '%s\n' "$text" | grep -q 'at most 4' || echo "$2: no 'at most 4' limit"
    printf '%s\n' "$text" | grep -qF '(Recommended)' || echo "$2: no '(Recommended)' option"
    printf '%s\n' "$text" | grep -qiE 'after the (last )?call' || echo "$2: does not act after the last call"
    if printf '%s\n' "$text" | grep -qiE 'follow-up (question|`?AskUserQuestion)'; then
        echo "$2: asks a follow-up question"
    fi
    if printf '%s\n' "$text" | grep -qF '`Defer`'; then
        echo "$2: offers a \`Defer\` option"
    fi
    if [ "$3" = many ]; then
        printf '%s\n' "$text" | grep -qE '([Dd]o|with) no other work between the calls' ||
            echo "$2: does not forbid other work between the calls"
    else
        printf '%s\n' "$text" | grep -q 'one AskUserQuestion call' ||
            echo "$2: does not ask in one AskUserQuestion call"
    fi
}

# bad_batched <file> <heading>
# Prints one line for each batched-question rule that the step breaks. No
# output means that the step passes.
bad_batched() {
    local text
    # Join the lines, so a phrase that wraps in the Markdown still matches.
    text=$(section "$1" "$2" | tr '\n' ' ' | tr -s ' ')
    if [ -z "$text" ]; then
        echo "no section '$2'"
        return
    fi
    if ! printf '%s\n' "$text" | grep -q 'references/review.md' ||
        ! printf '%s\n' "$text" | grep -q '"Decision rounds"'; then
        echo "$2: no citation of references/review.md, \"Decision rounds\""
    fi
    printf '%s\n' "$text" | grep -qiE 'one batched question' || echo "$2: no 'one batched question'"
    printf '%s\n' "$text" | grep -qE 'Accept all recommended|Approve all' || echo "$2: no 'Accept all recommended' option"
    printf '%s\n' "$text" | grep -qiE 'after the (last )?call' || echo "$2: does not act after the call"
    if printf '%s\n' "$text" | grep -qiE 'follow-up (question|`?AskUserQuestion)'; then
        echo "$2: asks a follow-up question"
    fi
    if printf '%s\n' "$text" | grep -qF '`Defer`'; then
        echo "$2: offers a \`Defer\` option"
    fi
    if printf '%s\n' "$text" | grep -qiE 'one (item|decision|section|find|issue|file|line) in each question'; then
        echo "$2: asks one question for each item"
    fi
}

# bad_false_positives <file>
# Prints one line for each round rule that the "Blocking false positives"
# paragraph of review-pr Step 6 breaks. The paragraph ends at a blank line.
# The rest of Step 6 states the rules for both lists, so a check of the
# whole step cannot see a paragraph that lost its own round.
bad_false_positives() {
    local text
    text=$(section "$1" '## Step 6: Handle findings' |
        awk '/^\*\*Blocking false positives\.\*\*/ { on = 1 } on && /^$/ { exit } on { print }' |
        tr '\n' ' ' | tr -s ' ')
    if [ -z "$text" ]; then
        echo "Step 6: no 'Blocking false positives' paragraph"
        return
    fi
    printf '%s\n' "$text" | grep -qE 'false-positive list' ||
        echo "Blocking false positives: does not ask in a list"
    printf '%s\n' "$text" | grep -qF 'before, the Recommendation list' ||
        echo "Blocking false positives: does not come before the Recommendation list"
    printf '%s\n' "$text" | grep -qiE 'after the call' ||
        echo "Blocking false positives: does not act after the call"
}

# bad_round_method <file>
# Prints one line for each rule that the round method of start-issue
# breaks: it must recommend the cheapest fix first, and refuse an
# overengineered fix for a rare problem or one with an easy workaround.
bad_round_method() {
    local text
    text=$(section "$1" '#### The round method' | tr '\n' ' ' | tr -s ' ')
    if [ -z "$text" ]; then
        echo "no section 'The round method'"
        return
    fi
    printf '%s\n' "$text" | grep -qi 'cheapest fix first' || echo "round method: no 'cheapest fix first'"
    printf '%s\n' "$text" | grep -qi 'overengineer' || echo "round method: no 'overengineer' rule"
    printf '%s\n' "$text" | grep -qiE 'rare or has an easy workaround' ||
        echo "round method: no 'rare or has an easy workaround'"
}

# bad_safe_default <file>
# Prints a line for each phrase that finish-milestone Step 2 lacks: the
# `Finish it first` recommendation, and the ban on recommending
# `Leave it out`. One click on "Accept all recommended" must not drop open
# issues from a release.
bad_safe_default() {
    local text
    text=$(section "$1" '### Step 2: Check for open issues still in the milestone' | tr '\n' ' ' | tr -s ' ')
    printf '%s\n' "$text" | grep -qE 'recommended action is[[:space:]]+`Finish it first`' ||
        echo "finish-milestone Step 2: does not recommend 'Finish it first'"
    printf '%s\n' "$text" | grep -qF 'Never recommend `Leave it out`' ||
        echo "finish-milestone Step 2: does not forbid recommending 'Leave it out'"
}

# bad_step8_default <file>
# Prints a line for each phrase that execute-plan Step 8 lacks: the
# `Do the work now` recommendation, and the ban on recommending
# `Mark N/A with a reason`. One click on "Accept all recommended" must not
# drop planned work.
bad_step8_default() {
    local text
    text=$(section "$1" '### Step 8: Confirm Plan Completeness' | tr '\n' ' ' | tr -s ' ')
    printf '%s\n' "$text" | grep -qF 'Recommend `Do the work now`' ||
        echo "execute-plan Step 8: does not recommend 'Do the work now'"
    printf '%s\n' "$text" | grep -qF 'Never recommend `Mark N/A with a reason`' ||
        echo "execute-plan Step 8: does not forbid recommending 'Mark N/A'"
}

# bad_skip_clause <file> <heading>
# Prints a line when the step does not limit a `Skip entirely`
# recommendation to an item that is not a defect.
bad_skip_clause() {
    section "$1" "$2" | tr '\n' ' ' | tr -s ' ' |
        grep -qF 'Recommend `Skip entirely` only for an item that is not a defect' ||
        echo "$2: does not limit the 'Skip entirely' recommendation"
}

# bad_sequential <file>
# Prints each line of <file> that tells the model to ask one at a time.
bad_sequential() {
    grep -inE "$SEQUENTIAL" "$1" | sed 's/^/asks one at a time: /'
}

# bad_commands <dir>
# Runs every check on the commands in <dir>.
bad_commands() {
    bad_batched "$1/review-pr.md" '## Step 6: Handle findings'
    bad_batched "$1/address-pr-comments.md" '## Step 5: Fix Blocking Items'
    bad_batched "$1/address-pr-comments.md" '## Step 5.5: Local review on full branch diff (before committing) — gated'
    bad_batched "$1/address-pr-comments.md" '## Step 7: Present Advisory Items'
    bad_batched "$1/ship-issue.md" '## Step 5: Sort the findings and fix the Blocking items'
    bad_batched "$1/ship-issue.md" '## Step 6: Ask for the merge approval'
    bad_batched "$1/groom-backlog.md" '## Step 4: Present and confirm once'
    bad_batched "$1/deps.md" '## Step 4: Decide the needs-decision PRs'
    bad_batched "$1/start-issue.md" '### Step 5.5: Triage Pre-Existing Issues Found During Exploration'
    bad_batched "$1/finish-milestone.md" '### Step 2: Check for open issues still in the milestone'
    bad_batched "$1/finish-milestone.md" '### Step 3.6: Check for leftover plan files'
    bad_batched "$1/execute-plan.md" '### Step 3: Re-Verify Checklist Against Repo State'
    bad_batched "$1/execute-plan.md" '### Step 6.6: Cleanup Ledger Check'
    bad_batched "$1/execute-plan.md" '### Step 8: Confirm Plan Completeness'
    bad_step "$1/finish-milestone.md" '### Step 6.5: Release retrospective — three questions' one
    bad_step "$1/new-project.md" '## Step 2: Ask the setup questions' many
    bad_step "$1/new-project.md" '## Step 3: Recommend the family' one
    bad_step "$1/new-project.md" '## Step 4: Ask the family questions' many
    bad_step "$1/new-project.md" '## Step 5: Ask the commands' many
    bad_false_positives "$1/review-pr.md"
    bad_round_method "$1/start-issue.md"
    bad_batched "$REFERENCES_DIR/milestone-branches.md" '## release-milestone Step 2: Scope check exit 1'
    bad_safe_default "$1/finish-milestone.md"
    bad_step8_default "$1/execute-plan.md"
    bad_skip_clause "$1/review-pr.md" '## Step 6: Handle findings'
    bad_skip_clause "$1/address-pr-comments.md" '## Step 7: Present Advisory Items'
    bad_skip_clause "$1/ship-issue.md" '## Step 6: Ask for the merge approval'
    for file in "$1"/*.md; do
        bad_sequential "$file"
    done
}

# bad_skill <file>
# Prints one line for each rule that <file> breaks. The "## Decision rounds"
# section states the limit, the recommended option, the batched question,
# the real-choice rule (with free text and "Accept, except"), the blank
# line between items, the cheapest-fix rule (with "overengineer" and "rare
# or has an easy workaround"), and the safe-default rule. The file must
# not say that review-pr asks one Recommendation at a time.
bad_skill() {
    local text
    text=$(section "$1" '## Decision rounds')
    if [ -z "$text" ]; then
        echo 'no "## Decision rounds" section'
        return
    fi
    printf '%s\n' "$text" | grep -q 'at most 4' || echo "Decision rounds: no 'at most 4' limit"
    printf '%s\n' "$text" | grep -qF '(Recommended)' || echo "Decision rounds: no '(Recommended)' option"
    printf '%s\n' "$text" | grep -qF 'Accept all recommended, except' || echo "Decision rounds: no batched question"
    printf '%s\n' "$text" | grep -qi 'real choice' || echo "Decision rounds: no real-choice rule"
    printf '%s\n' "$text" | grep -qi 'blank line between items' || echo "Decision rounds: no blank line between items"
    printf '%s\n' "$text" | grep -qi 'cheapest fix' || echo "Decision rounds: no cheapest-fix rule"
    printf '%s\n' "$text" | grep -qi 'overengineer' || echo "Decision rounds: no overengineer rule"
    printf '%s\n' "$text" | grep -qi 'rare or has an easy workaround' || echo "Decision rounds: no rare-or-easy-workaround rule"
    printf '%s\n' "$text" | grep -qi 'needs free text' || echo "Decision rounds: no free-text rule"
    printf '%s\n' "$text" | grep -qF 'typed in `Accept, except`' ||
        printf '%s\n' "$text" | grep -qF 'types in `Accept, except`' || echo "Decision rounds: no Accept-except exception rule"
    printf '%s\n' "$text" | grep -qi 'must never lose work' || echo "Decision rounds: no safe-default rule"
    if grep -qi 'one Recommendation at a time' "$1"; then
        echo "says one Recommendation at a time"
    fi
}

# --- The real files ---

out=$(bad_commands "$COMMANDS_DIR")
if [ -z "$out" ]; then
    pass "each decision step asks its decisions in one round"
else
    fail "each decision step asks its decisions in one round" "$out"
fi

out=$(bad_skill "$SKILL_FILE")
if [ -z "$out" ]; then
    pass "the skill states the Decision rounds rule"
else
    fail "the skill states the Decision rounds rule" "$out"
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

dir=$(mutate walk review-pr.md '/^\*\*If there are Recommendation items:\*\*$/a\
Walk them one at a time, not as a single batch ask.
')
expect_fail "review-pr.md that walks items one at a time fails" 'asks one at a time' "$dir"

dir=$(mutate turn finish-milestone.md 's/^Ask the three questions in one/Ask each question in turn, in one/')
expect_fail "finish-milestone.md that asks each question in turn fails" 'asks one at a time' "$dir"

dir=$(mutate next address-pr-comments.md '/^After the call, act on each answer in item order:$/i\
Continue to the next Advisory item.
')
expect_fail "address-pr-comments.md that continues to the next item fails" 'asks one at a time' "$dir"

# Step 5 keeps the phrase, so only a check of Step 7 alone can see this.
dir=$(mutate step7-batch address-pr-comments.md '/^## Step 7/,/^## Step 8/s/one batched/one/')
expect_fail "address-pr-comments.md Step 7 with no batched question fails" 'Step 7.*one batched question' "$dir"

dir=$(mutate work review-pr.md 's/one batched question/one question/g')
expect_fail "review-pr.md with no batched question fails" 'Step 6.*one batched question' "$dir"

dir=$(mutate act review-pr.md 's/[Aa]fter the call/after each answer/g')
expect_fail "review-pr.md that acts before the call ends fails" 'act after the call' "$dir"

dir=$(mutate followup address-pr-comments.md '/^After the call, act on each answer in item order:$/i\
Then ask a follow-up AskUserQuestion to pick the destination.
')
expect_fail "address-pr-comments.md with a follow-up question fails" 'Step 7.*follow-up question' "$dir"

dir=$(mutate defer review-pr.md 's/^   | Any other item | `Fix now`, `Cleanup ledger`, `Skip entirely` |$/   | Any other item | `Fix now`, `Defer`, `Skip entirely` |/')
expect_fail "review-pr.md with a Defer option fails" 'Defer. option' "$dir"

# Replace the paragraph with its text from before the round rule, so the
# paragraph has no list.
dir=$(mutate fp review-pr.md '/^\*\*Blocking false positives\.\*\*/,/^$/c\
**Blocking false positives.** If a Blocking item looks like a false\
positive, do not fix it. Present it to the user. Ask via `AskUserQuestion`,\
options `False positive` and `Fix it`. The user decides:\

')
expect_fail "review-pr.md with no false-positive round fails" 'Blocking false positives: does not ask in a list' "$dir"

dir=$(mutate calls finish-milestone.md 's/in one AskUserQuestion call/in three AskUserQuestion calls/')
expect_fail "finish-milestone.md that asks in three calls fails" 'one AskUserQuestion call' "$dir"

dir=$(mutate groom-each groom-backlog.md 's/^Ask the user about all sections in one batched question with$/Put one section in each question, with/')
expect_fail "groom-backlog.md that asks one section in each question fails" 'Step 4.*one batched question' "$dir"

dir=$(mutate groom-cite groom-backlog.md 's/"Decision rounds", says\. The question is/says. The question is/')
expect_fail "groom-backlog.md with no Decision rounds citation fails" 'Step 4.*no citation' "$dir"

# The reference file is outside the commands folder, so the fixture edits a copy.
mkdir -p "$TMPROOT/refs"
cp "$REFERENCES_DIR"/*.md "$TMPROOT/refs/"
sed 's/in one batched question with AskUserQuestion/one at a time with AskUserQuestion/' \
    "$REFERENCES_DIR/milestone-branches.md" > "$TMPROOT/refs/milestone-branches.md"
out=$(bad_batched "$TMPROOT/refs/milestone-branches.md" '## release-milestone Step 2: Scope check exit 1')
if printf '%s\n' "$out" | grep -q 'one batched question'; then
    pass "milestone-branches.md with no batched question fails"
else
    fail "milestone-branches.md with no batched question fails"
fi

dir=$(mutate rare start-issue.md 's/rare or has an easy workaround/uncommon/')
expect_fail "start-issue.md with no rare-or-easy-workaround rule fails" 'rare or has an easy workaround' "$dir"

dir=$(mutate cheap start-issue.md 's/Recommend the cheapest fix first/Recommend a good fix/')
expect_fail "start-issue.md with no cheapest-fix rule fails" 'cheapest fix first' "$dir"

dir=$(mutate over start-issue.md 's/overengineer/overbuild/')
expect_fail "start-issue.md with no overengineer rule fails" 'overengineer' "$dir"

dir=$(mutate n-a execute-plan.md 's/ Never recommend$/ Do not recommend/')
expect_fail "execute-plan.md that recommends Mark N/A fails" "Step 8: does not forbid" "$dir"

dir=$(mutate skip-rp review-pr.md 's/Recommend `Skip entirely` only for an item that is/Recommend `Skip entirely` for an item that is/')
expect_fail "review-pr.md with an open Skip entirely recommendation fails" "Step 6.*Skip entirely" "$dir"

dir=$(mutate skip-ap address-pr-comments.md 's/Recommend `Skip entirely` only for an item that is/Recommend `Skip entirely` for an item that is/')
expect_fail "address-pr-comments.md with an open Skip entirely recommendation fails" "Step 7.*Skip entirely" "$dir"

dir=$(mutate unsafe finish-milestone.md 's/The recommended action is$/The recommended action is `Leave it out`. Not/')
expect_fail "finish-milestone.md that recommends Leave it out fails" "Step 2: does not recommend" "$dir"

dir=$(mutate unsafe2 finish-milestone.md 's/Never recommend `Leave it out`\. //')
expect_fail "finish-milestone.md with no Leave-it-out ban fails" "does not forbid" "$dir"

dir=$(mutate ledger execute-plan.md 's/^  - Collect every new item before you ask\.$/  - Ask about the items one at a time./')
expect_fail "execute-plan.md that asks one ledger item at a time fails" 'asks one at a time' "$dir"

# Step 6.6 keeps the phrase, so only a check of Step 8 alone can see this.
dir=$(mutate step8-batch execute-plan.md '/^### Step 8/,/^### Step 9/s/one batched/one/')
expect_fail "execute-plan.md Step 8 with no batched question fails" 'Step 8.*one batched question' "$dir"

# A command outside the decision steps gets the phrase check too.
dir=$(mutate other commit-push-pr.md 's/in two separate Bash calls:/one at a time:/')
expect_fail "commit-push-pr.md with one-at-a-time wording fails" 'asks one at a time' "$dir"

dir=$(mutate rec finish-milestone.md 's/(Recommended)/(Preferred)/g')
expect_fail "finish-milestone.md with no '(Recommended)' option fails" 'Recommended' "$dir"

dir=$(mutate cite review-pr.md 's/references\/review\.md`, "Decision rounds"/references\/review.md`/')
expect_fail "review-pr.md with no Decision rounds citation fails" 'no citation' "$dir"

dir=$(mutate heading address-pr-comments.md 's/^## Step 7: Present Advisory Items$/## Step 7: Advisory/')
expect_fail "address-pr-comments.md with a renamed Step 7 fails" 'no section' "$dir"

grep -v '^## Decision rounds$' "$SKILL_FILE" > "$TMPROOT/no-section.md"
if bad_skill "$TMPROOT/no-section.md" | grep -q 'no "## Decision rounds" section'; then
    pass "review.md with no Decision rounds section fails"
else
    fail "review.md with no Decision rounds section fails"
fi

# The limit in another section of review.md does not count.
awk '/^## / { on = ($0 == "## Decision rounds") }
     on { gsub(/at most 4/, "up to four") } { print }
     END { print "## Other"; print "at most 4" }' "$SKILL_FILE" > "$TMPROOT/limit-elsewhere.md"
if bad_skill "$TMPROOT/limit-elsewhere.md" | grep -q "no 'at most 4' limit"; then
    pass "review.md with the limit outside Decision rounds fails"
else
    fail "review.md with the limit outside Decision rounds fails"
fi

sed 's/must never lose work/may lose work/' "$SKILL_FILE" > "$TMPROOT/unsafe-skill.md"
if bad_skill "$TMPROOT/unsafe-skill.md" | grep -q 'no safe-default rule'; then
    pass "review.md with no safe-default rule fails"
else
    fail "review.md with no safe-default rule fails"
fi

sed 's/cheapest fix/quick fix/g' "$SKILL_FILE" > "$TMPROOT/cheap-skill.md"
if bad_skill "$TMPROOT/cheap-skill.md" | grep -q 'no cheapest-fix rule'; then
    pass "review.md with no cheapest-fix rule fails"
else
    fail "review.md with no cheapest-fix rule fails"
fi

# skill_mutant <name> <sed-script> <expected output>
# Passes when bad_skill on a copy of review.md with the edit prints the line.
skill_mutant() {
    sed "$2" "$SKILL_FILE" > "$TMPROOT/$1.md"
    if bad_skill "$TMPROOT/$1.md" | grep -qF "$3"; then
        pass "review.md with $1 fails"
    else
        fail "review.md with $1 fails"
    fi
}

skill_mutant "no overengineer rule" 's/overengineer/overbuild/g' 'no overengineer rule'
skill_mutant "no rare-or-easy-workaround rule" 's/rare or has an easy workaround/uncommon/' 'no rare-or-easy-workaround rule'
skill_mutant "no free-text rule" 's/needs free text/needs a word/' 'no free-text rule'
skill_mutant "no Accept-except exception rule" 's/user types in `Accept, except`/user adds/' 'no Accept-except exception rule'

{ cat "$SKILL_FILE"; echo '- `/flow:review-pr` asks about one Recommendation at a time.'; } \
    > "$TMPROOT/one-recommendation.md"
if bad_skill "$TMPROOT/one-recommendation.md" | grep -q 'one Recommendation at a time'; then
    pass "review.md that asks one Recommendation at a time fails"
else
    fail "review.md that asks one Recommendation at a time fails"
fi

harness_report
