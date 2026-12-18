#!/bin/bash
#
# Tests the report and the single question of /flow:groom-backlog (a new milestone comes only from /flow:plan-milestone):
#
# - The report has no new-milestone section. The command makes no new
#   milestone, it does not run flow-unstarted-milestones, and the branches
#   file has no new-milestone heading.
# - Closures keep their reason: the Reason column, `--reason "not planned"`,
#   and the closure comment.
# - Step 3 keeps the three repo checks: branch, open PR, active milestone.
# - The age-out rule stays: the command cites its reference heading, and it
#   keeps the Age-out table and the `Marked stale:` warning.
# - The command asks one question: one line with AskUserQuestion, the
#   batched question "Accept all recommended, except …?" with the options
#   `Accept all recommended (Recommended)` and `Accept, except`.
#
# Mutated copies prove that each check can fail.
#
# The checks are phrase checks on the command text. They cannot check what
# a model does at run time. A second question that does not name
# AskUserQuestion passes the count.
#
# Usage: bash tests/commands/test-groom-backlog.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the $REPO and backticks are command text
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
CMD="$REAL_REPO/plugins/flow/commands/groom-backlog.md"
BRANCHES="$REAL_REPO/plugins/flow/skills/workflow/references/groom-backlog-branches.md"
TMPROOT="$(mktemp -d)" || exit 1

# section <file> <heading>: the section from <heading> to the next heading
# of the same or a higher level. A # line in a code fence is not a heading.
section() {
    awk -v h="$2" '
        function level(s) { match(s, /^#+/); return RLENGTH }
        /^[ ]*```/ { fence = !fence }
        !fence && $0 == h { on = 1; lv = level($0); print; next }
        on && !fence && /^#+ / && level($0) <= lv { exit }
        on { print }
    ' "$1"
}

# has <text> <fixed-phrase> <problem>: print <problem> when the phrase is
# absent.
has() {
    printf '%s\n' "$1" | grep -qF -- "$2" || echo "$3"
}

# bad_groom <command-file> <branches-file>: print each problem.
bad_groom() {
    local f="$1" b="$2" step3 step4 step5 joined asks
    step3="$(section "$f" '## Step 3: For survivors, recommend placement')"
    step4="$(section "$f" '## Step 4: Present and confirm once' | tr '\n' ' ' | tr -s ' ')"
    step5="$(section "$f" '## Step 5: Execute')"
    joined="$(tr '\n' ' ' < "$f" | tr -s ' ')"

    # No new milestone.
    grep -qiE '^#+ .*new milestone' "$f" && echo "the report has a new-milestone section"
    grep -qF '## Planned milestones with no branch' "$f" && echo "the report has a planned-milestone section"
    grep -qE 'gh api +repos/\$REPO/milestones' "$f" && echo "Step 5 creates a milestone"
    grep -qF 'start-milestone' "$f" && echo "the command names /flow:start-milestone"
    has "$(printf '%s' "$step3" | tr '\n' ' ' | tr -s ' ')" 'Do not propose a new milestone.' "Step 3 does not refuse a new milestone"
    grep -qF 'flow-unstarted-milestones' "$f" && echo "the command runs flow-unstarted-milestones"
    grep -qF 'New milestone number' "$b" && echo "the branches file has the new-milestone heading"

    # Closures keep their reasons.
    has "$step4" '## Recommended closures | # | Title | Reason' "the closures table has no Reason column"
    has "$step5" 'gh issue close NNN --repo $REPO --reason "not planned"' "Step 5 closes with no reason"
    has "$step5" '--comment "<one-line reason, matching the table>"' "the closure has no reason comment"
    has "$joined" 'A closure comment states the reason' "no closure-comment rule"

    # The checks against the repo.
    has "$step3" "git ls-remote --heads origin '*/<n>-*'" "Step 3 has no branch check"
    has "$step3" 'gh pr list --repo $REPO --state open' "Step 3 has no open-PR check"
    has "$step3" 'flow-find-milestone-branch <version>' "Step 3 has no active-milestone check"

    # The age-out rule.
    has "$joined" '"groom-backlog Step 3.5: Age-out"' "Step 3.5 does not cite the age-out rule"
    grep -qF '## groom-backlog Step 3.5: Age-out' "$b" || echo "the branches file has no age-out heading"
    has "$step4" '## Age-out |' "the report has no Age-out table"
    has "$joined" '180 days' "the command has no 180-day rule"
    has "$joined" '14 days' "the command has no 14-day rule"
    has "$joined" 'stale-no-demand' "the command has no stale-no-demand close"
    has "$step5" '--body "Marked stale:' "Step 5 has no stale warning"

    # One question.
    asks="$(grep -c 'AskUserQuestion' "$f")"
    [ "$asks" -eq 1 ] || echo "AskUserQuestion is in $asks lines, not 1"
    has "$step4" 'one batched question' "Step 4 has no batched question"
    has "$step4" 'This is the only question of the command.' "Step 4 does not say it is the only question"
    has "$step4" '"Accept all recommended, except …?"' "Step 4 has no 'Accept all recommended, except' question"
    has "$step4" '`Accept all recommended (Recommended)`' "Step 4 has no recommended option"
    has "$step4" '`Accept, except`' "Step 4 has no 'Accept, except' option"
    grep -qF 'Approve all' "$f" && echo "the command has an 'Approve all' option"
}

# expect <label> <want: ok|bad> <command-file> [<branches-file>]
expect() {
    local out
    if [ ! -r "$3" ] || [ ! -r "${4:-$BRANCHES}" ]; then
        fail "$1" "no file to check (a control sed changed nothing)"
        return
    fi
    out="$(bad_groom "$3" "${4:-$BRANCHES}")"
    if { [ "$2" = ok ] && [ -z "$out" ]; } || { [ "$2" = bad ] && [ -n "$out" ]; }; then
        pass "$1"
    else
        fail "$1" "problems: [$out]"
    fi
}

# mutate <name> <source-file> <sed-script>: a copy of the file, edited by
# the sed script. The caller runs it in $(...), so a failure cannot count
# there. When the sed script changes nothing, mutate prints no path. Then
# expect fails the control, because it has no file to read.
mutate() {
    local out="$TMPROOT/$1.md"
    sed "$3" "$2" > "$out"
    if cmp -s "$out" "$2"; then
        echo "control $1: the sed script changed nothing" >&2
        return 0
    fi
    printf '%s' "$out"
}

expect "groom-backlog.md: no new milestone, reasons, checks, age-out, one question" ok "$CMD"

# Controls.
expect "control: a new-milestone section fails" bad \
    "$(mutate newms "$CMD" 's/^## Age-out$/## Recommended new milestone(s)\
\
## Age-out/')"
expect "control: a reworded new-milestone heading fails" bad \
    "$(mutate reword "$CMD" 's/^## Age-out$/## Recommended new milestones\
\
## Age-out/')"
expect "control: a new milestone as a target fails" bad \
    "$(mutate target "$CMD" 's/^  propose a new milestone\.$/  propose one./')"
expect "control: a start-milestone hand-off fails" bad \
    "$(mutate handoff "$CMD" 's/^- If there is a target milestone, say:/- If there is a planned milestone, type `\/flow:start-milestone`. If there is a target milestone, say:/')"
expect "control: no 180-day rule fails" bad \
    "$(mutate no180 "$CMD" 's/180 days/90 days/g')"
expect "control: a milestone create call fails" bad \
    "$(mutate create "$CMD" 's/^gh issue edit NNN --repo \$REPO --add-label "stale"$/gh api repos\/$REPO\/milestones -f title="x"\
&/')"
expect "control: the unstarted-milestone check fails" bad \
    "$(mutate unstarted "$CMD" 's/^git branch --list .\*\/<n>-\*.$/&\
flow-unstarted-milestones/')"
expect "control: the new-milestone heading in the branches file fails" bad "$CMD" \
    "$(mutate branches "$BRANCHES" 's/^## groom-backlog Step 3.5: Age-out$/## groom-backlog Step 3: New milestone number\
\
&/')"
expect "control: a closure with no reason comment fails" bad \
    "$(mutate nocomment "$CMD" '/--comment "<one-line reason, matching the table>"/d')"
expect "control: no active-milestone check fails" bad \
    "$(mutate nocheck "$CMD" '/^flow-find-milestone-branch <version>$/d')"
expect "control: no Reason column fails" bad \
    "$(mutate noreason "$CMD" 's/^| # | Title | Reason (signal/| # | Title | Cause (signal/')"
expect "control: no open-PR check fails" bad \
    "$(mutate nopr "$CMD" 's/^gh pr list --repo \$REPO --state open/gh pr list --repo $REPO --state all/')"
expect "control: no stale warning fails" bad \
    "$(mutate nostale "$CMD" 's/--body "Marked stale:/--body "Old:/')"
expect "control: no age-out heading in the branches file fails" bad "$CMD" \
    "$(mutate noageout "$BRANCHES" 's/^## groom-backlog Step 3.5: Age-out$/## Other/')"
expect "control: no Age-out table fails" bad \
    "$(mutate noage "$CMD" 's/^## Age-out$/## Stale/')"
expect "control: the Approve all option fails" bad \
    "$(mutate approve "$CMD" 's/`Accept all recommended$/`Approve all/')"
expect "control: a second question fails" bad \
    "$(mutate second "$CMD" 's/^Only after approval\.$/Only after approval. Ask again with AskUserQuestion./')"

rm -rf "$TMPROOT"
harness_report
