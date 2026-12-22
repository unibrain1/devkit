#!/bin/bash
#
# Tests the text of /flow:plan-milestone Step 2a, the step that asks the open
# questions of the project. The test checks that:
#   - Step 2a is after Step 2 and before Step 3. It names the note, the
#     "repo:" line, AskUserQuestion, and the reference section.
#   - The reference section has the question form: Keep, Drop, Other, 4 lines
#     in one call, Next round, the stop option, "(asked <date>)", and the
#     three groups in order, with the Group 1 triggers and the Group 2
#     subjects. It has the oldest-first rule, the separate call for the stop
#     question, the "## <Hub>" section, and the rule for a round with lines
#     of more than one group.
#   - Step 2a names the rounds of 4 and the stop after each round.
#   - A missing tool or hub is skipped and listed, and the text says
#     "Continue." after each. A failed read and a failed vault call are
#     skipped too. An empty section gives "No open questions.". Step 2a
#     never stops the command. Step 5 has "Skipped steps".
#   - Step 2a and the reference section name no vault write tool. Step 5
#     names /brain:wrap. The Important section says the command never writes
#     the vault.
#   - plan.md has "### Open questions" in "## 2. Plan", and that part names
#     Step 2a and /brain:wrap. wrap.md names /flow:plan-milestone. Step 0a
#     lists the task.
#   - Step 2 still asks no question.
# Each check function also runs on one or more changed copies of the file,
# and must fail there. Not each phrase has its own changed copy.
#
# The checks are phrase checks on the command text. They cannot check what a
# model does at run time.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands,
# REFERENCES_DIR at a copy of plugins/flow/skills/workflow/references, and
# WRAP_FILE at a copy of the wrap.md file.
#
# Usage: bash tests/commands/test-plan-milestone-open-questions.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
REFERENCES_DIR="${REFERENCES_DIR:-$REAL_REPO/plugins/flow/skills/workflow/references}"
WRAP_FILE="${WRAP_FILE:-$REAL_REPO/plugins/brain/skills/baalda-vault/references/wrap.md}"

PLAN="$COMMANDS_DIR/plan-milestone.md"
BRANCHES="$REFERENCES_DIR/plan-milestone-branches.md"
PLAN_REF="$REFERENCES_DIR/plan.md"

H_2A='## Step 2a: Ask the open questions of the project'
H_REF='## plan-milestone Step 2a: Open questions'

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

# flat <text>
# Joins the lines and squeezes the spaces, so a phrase that wraps in the
# file still matches.
flat() {
    printf '%s\n' "$1" | tr '\n' ' ' | tr -s ' '
}

# has <text> <fixed-string>
has() {
    case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac
}

# need <text> <label> <fixed-string>...
# Prints one line for each fixed string that <text> lacks.
need() {
    local text="$1" label="$2" s
    shift 2
    for s in "$@"; do
        has "$text" "$s" || echo "$label: no '$s'"
    done
}

# line_of <file> <heading>
# Prints the line number of the first line that equals <heading>, or 0.
line_of() {
    local n
    n=$(grep -nxF -- "$2" "$1" | head -n 1 | cut -d: -f1)
    echo "${n:-0}"
}

# pos_of <text> <fixed-string>
# Prints the offset of the first <fixed-string> in <text>, or -1.
pos_of() {
    local rest="${1%%"$2"*}"
    if has "$1" "$2"; then echo "${#rest}"; else echo -1; fi
}

# --- The checks. Each prints a line for a rule that the file breaks.
# chk_place, chk_form and chk_step2 stop at the first line when their heading
# or section is absent. The other checks go on.

# chk_place <plan-file>
# Where Step 2a stands and what it names.
chk_place() {
    local l2 l2a l3 text
    l2=$(line_of "$1" '## Step 2: Pick the theme')
    l2a=$(line_of "$1" "$H_2A")
    l3=$(line_of "$1" '## Step 3: Gate every candidate')
    if [ "$l2a" -eq 0 ]; then echo "no '$H_2A' heading"; return; fi
    if [ "$l2" -eq 0 ] || [ "$l3" -eq 0 ]; then echo "no Step 2 or Step 3 heading"; return; fi
    if [ "$l2a" -le "$l2" ] || [ "$l2a" -ge "$l3" ]; then
        echo "Step 2a (line $l2a) is not between Step 2 (line $l2) and Step 3 (line $l3)"
    fi
    text=$(flat "$(section "$1" "$H_2A")")
    need "$text" "Step 2a" 'Inbox/Open questions.md' 'repo:' 'AskUserQuestion' \
        'rounds of 4' 'stop after each round' \
        '"plan-milestone Step 2a: Open questions"'
}

# chk_form <branches-file>
# The question form in the reference section.
chk_form() {
    local text p1 p2 p3 g1 g2
    text=$(section "$1" "$H_REF")
    if [ -z "$text" ]; then echo "no '$H_REF' section"; return; fi
    text=$(flat "$text")
    need "$text" "reference" 'AskUserQuestion' '`Keep`' '`Drop`' '`Other`' \
        '4 lines in one AskUserQuestion call' 'Next round' \
        'Stop — the rest stay open' '(asked <date>)' 'oldest' \
        'with no date is last' 'separate AskUserQuestion call' \
        'Read the `## <Hub>` section' 'A round can hold lines of more than one group'
    p1=$(pos_of "$text" 'Group 1:')
    p2=$(pos_of "$text" 'Group 2:')
    p3=$(pos_of "$text" 'Group 3:')
    if [ "$p1" -lt 0 ] || [ "$p2" -lt 0 ] || [ "$p3" -lt 0 ]; then
        echo "reference: a group is missing (Group 1: $p1, Group 2: $p2, Group 3: $p3)"
    elif [ "$p1" -gt "$p2" ] || [ "$p2" -gt "$p3" ]; then
        echo "reference: the groups are not in the order 1, 2, 3"
    else
        g1="${text:$p1:$((p2 - p1))}"
        need "$g1" "Group 1" '#<number>' 'vX.Y.Z' 'milestone'
        g2="${text:$p2:$((p3 - p2))}"
        need "$g2" "Group 2" 'theme' 'candidate'
    fi
}

# after_phrase <text> <phrase>
# Prints a line when <text> has no <phrase>, or when "Continue." does not
# follow <phrase> in the next 40 characters.
after_phrase() {
    local rest
    if ! has "$1" "$2"; then echo "reference: no '$2'"; return; fi
    rest="${1#*"$2"}"
    has "${rest:0:40}" 'Continue.' || echo "reference: no 'Continue.' after '$2'"
}

# chk_skip <plan-file> <branches-file>
# A missing tool or hub never stops the command.
chk_skip() {
    local ref step2a step5
    ref=$(flat "$(section "$2" "$H_REF")")
    after_phrase "$ref" 'open questions: no Baalda tools'
    after_phrase "$ref" 'open questions: no hub for this repo'
    need "$ref" "reference" 'No open questions.' '"Skipped steps" list of Step 5' \
        'If the read fails, add the reason to the skipped list. Continue.' \
        'Then go to Step 3 of the command'
    step5=$(section "$1" '## Step 5: Output summary')
    need "$step5" "Step 5" 'Skipped steps'
    step2a=$(flat "$(section "$1" "$H_2A")")
    has "$step2a" 'Stop.' && echo "Step 2a: has 'Stop.'"
    has "$step2a" 'This step never stops the command' ||
        echo "Step 2a: no 'This step never stops the command'"
    return 0
}

# chk_novault <plan-file> <branches-file>
# The command reads the vault and never writes it.
chk_novault() {
    local text t
    text="$(section "$1" "$H_2A")
$(section "$2" "$H_REF")"
    for t in edit_note append_note create_note update_note move_note delete_note; do
        has "$text" "$t" && echo "Step 2a or reference: names '$t'"
    done
    need "$(section "$1" '## Step 5: Output summary')" "Step 5" '/brain:wrap'
    need "$(flat "$(section "$1" '## Important')")" "Important" 'reads the vault and never writes it'
    return 0
}

# chk_docs <plan-ref-file> <wrap-file> <plan-file>
# The other texts name the new step.
chk_docs() {
    local text rest
    text=$(section "$1" '## 2. Plan')
    if ! printf '%s\n' "$text" | grep -qxF '### Open questions'; then
        echo "plan.md: no '### Open questions' in '## 2. Plan'"
    else
        text=$(flat "$(section "$1" '### Open questions')")
        need "$text" "plan.md Open questions" 'Step 2a' '/brain:wrap'
    fi
    text=$(flat "$(cat "$2")")
    if ! has "$text" 'answered an open line'; then
        echo "wrap.md: no sentence about an answered open line"
    else
        rest="${text#*answered an open line}"
        has "${rest:0:120}" '/flow:plan-milestone' || echo "wrap.md: the answered-line sentence does not name /flow:plan-milestone"
    fi
    need "$(section "$3" '## Step 0a: Initialize TaskList')" "Step 0a" 'open questions'
}

# chk_step2 <plan-file>
chk_step2() {
    local text
    text=$(section "$1" '## Step 2: Pick the theme')
    if [ -z "$text" ]; then echo 'no "## Step 2: Pick the theme" section'; return; fi
    has "$text" 'AskUserQuestion' && echo "Step 2: has AskUserQuestion"
    return 0
}

# --- The real files ---

for f in "$PLAN" "$BRANCHES" "$PLAN_REF" "$WRAP_FILE"; do
    [ -r "$f" ] || fail "the test can read $f"
done

# run_real <label> <function> <args...>
run_real() {
    local label="$1" out
    shift
    out=$("$@")
    if [ -z "$out" ]; then pass "$label"; else fail "$label" "$out"; fi
}

run_real "Step 2a is between Step 2 and Step 3 and names its inputs" chk_place "$PLAN"
run_real "the reference section has the question form and the groups" chk_form "$BRANCHES"
run_real "a missing tool or hub is skipped and the command goes on" chk_skip "$PLAN" "$BRANCHES"
run_real "Step 2a writes no vault note and Step 5 names /brain:wrap" chk_novault "$PLAN" "$BRANCHES"
run_real "plan.md, wrap.md and Step 0a name the new step" chk_docs "$PLAN_REF" "$WRAP_FILE" "$PLAN"
run_real "Step 2 asks no question" chk_step2 "$PLAN"

# --- Negative controls: each check must fail on a changed copy ---

# harness.sh removes $TMPROOT on exit.
TMPROOT=$(mktemp -d)

# mutate <source-file> <name> <sed-script>
# Writes $TMPROOT/<name>.md, a copy of <source-file> changed by
# <sed-script>. Prints the path.
mutate() {
    sed "$3" "$1" > "$TMPROOT/$2.md"
    echo "$TMPROOT/$2.md"
}

# expect_fail <label> <pattern> <function> <args...>
# Passes when the check prints a line that matches <pattern>.
expect_fail() {
    local label="$1" pattern="$2" out
    shift 2
    out=$("$@")
    if printf '%s\n' "$out" | grep -qE "$pattern"; then
        pass "$label"
    else
        fail "$label" "check output: [$out]"
    fi
}

# Where Step 2a stands
p=$(mutate "$PLAN" no-2a 's/^## Step 2a: Ask the open questions of the project$/## Step 2a: Other/')
expect_fail "a missing Step 2a heading fails" 'no .## Step 2a' chk_place "$p"

p=$(mutate "$PLAN" late-step2 '/^## Step 2: Pick the theme$/d')
printf '\n## Step 2: Pick the theme\n' >> "$p"
expect_fail "Step 2a before Step 2 fails" 'is not between Step 2' chk_place "$p"

p=$(mutate "$PLAN" no-note '/^## Step 2a/,/^## Step 3/s#Inbox/Open questions.md#the inbox#')
expect_fail "Step 2a with no note name fails" "no 'Inbox/Open questions.md'" chk_place "$p"

p=$(mutate "$PLAN" no-repo '/^## Step 2a/,/^## Step 3/s/repo:/repository/')
expect_fail "Step 2a with no repo: line fails" "no 'repo:'" chk_place "$p"

p=$(mutate "$PLAN" no-ask-2a '/^## Step 2a/,/^## Step 3/s/AskUserQuestion/a question/')
expect_fail "Step 2a with no AskUserQuestion fails" "Step 2a: no 'AskUserQuestion'" chk_place "$p"

p=$(mutate "$PLAN" no-ref-name '/^## Step 2a/,/^## Step 3/s/plan-milestone Step 2a: Open questions/the reference/')
expect_fail "Step 2a with no reference section name fails" "no '\"plan-milestone Step 2a" chk_place "$p"

# The question form
p=$(mutate "$BRANCHES" no-ref-heading "s/^$H_REF\$/## plan-milestone Step 2a: Other/")
expect_fail "a missing reference section fails" 'no .## plan-milestone Step 2a' chk_form "$p"

p=$(mutate "$BRANCHES" no-keep 's/`Keep`/`Hold`/')
expect_fail "a reference with no Keep option fails" "no '\`Keep\`'" chk_form "$p"

p=$(mutate "$BRANCHES" no-drop 's/`Drop`/`Cut`/')
expect_fail "a reference with no Drop option fails" "no '\`Drop\`'" chk_form "$p"

p=$(mutate "$BRANCHES" no-other 's/`Other`/`Text`/')
expect_fail "a reference with no Other fails" "no '\`Other\`'" chk_form "$p"

p=$(mutate "$BRANCHES" no-four 's/Ask 4 lines in one AskUserQuestion call/Ask all lines in one AskUserQuestion call/')
expect_fail "a reference with no 4-line round fails" "no '4 lines in one" chk_form "$p"

p=$(mutate "$BRANCHES" no-next 's/`Next round`/`Go`/')
expect_fail "a reference with no Next round fails" "no 'Next round'" chk_form "$p"

p=$(mutate "$BRANCHES" no-stop 's/Stop — the rest stay open/Stop/')
expect_fail "a reference with no stop option fails" "no 'Stop — the rest stay open'" chk_form "$p"

p=$(mutate "$BRANCHES" no-asked 's/(asked <date>)/(date)/g')
expect_fail "a reference with no (asked <date>) fails" "no '\(asked <date>\)'" chk_form "$p"

p=$(mutate "$BRANCHES" swap-groups 's/Group 2:/GroupTMP:/; s/Group 3:/Group 2:/; s/GroupTMP:/Group 3:/')
expect_fail "groups in the wrong order fail" 'not in the order' chk_form "$p"

p=$(mutate "$BRANCHES" no-group3 's/Group 3:/Other lines:/')
expect_fail "a missing Group 3 fails" 'a group is missing' chk_form "$p"

p=$(mutate "$BRANCHES" no-issue-ref 's/`#<number>`/`an issue`/')
expect_fail "Group 1 with no #<number> fails" "Group 1: no '#<number>'" chk_form "$p"

p=$(mutate "$BRANCHES" no-version 's/`vX.Y.Z`/`a version`/')
expect_fail "Group 1 with no vX.Y.Z fails" "Group 1: no 'vX.Y.Z'" chk_form "$p"

p=$(mutate "$BRANCHES" no-milestone-word 's/the word `milestone`/the word `release`/')
expect_fail "Group 1 with no milestone word fails" "Group 1: no 'milestone'" chk_form "$p"

p=$(mutate "$PLAN" no-rounds '/^## Step 2a/,/^## Step 3/s/in rounds of 4 with a stop after each round/in one call/')
expect_fail "Step 2a with no rounds of 4 fails" "Step 2a: no 'rounds of 4'" chk_place "$p"

p=$(mutate "$BRANCHES" no-oldest 's/oldest/newest/')
expect_fail "a reference with no oldest-first rule fails" "no 'oldest'" chk_form "$p"

p=$(mutate "$BRANCHES" no-separate 's/separate/second/')
expect_fail "a reference with no separate stop call fails" "no 'separate AskUserQuestion call'" chk_form "$p"

p=$(mutate "$BRANCHES" no-theme 's/about the draft theme or a Step 1 candidate/about other work/')
expect_fail "Group 2 with no theme or candidate fails" "Group 2: no 'theme'" chk_form "$p"

p=$(mutate "$BRANCHES" no-none-text 's/No open questions\./Nothing./')
expect_fail "a reference with no empty-section text fails" "no 'No open questions.'" chk_skip "$PLAN" "$p"

p=$(mutate "$BRANCHES" no-hub-section 's/`## <Hub>` section/section/')
expect_fail "a reference with no hub section read fails" "no 'Read the \`## <Hub>\` section'" chk_form "$p"

p=$(mutate "$BRANCHES" no-mixed-round 's/A round can hold lines of more than/A round holds lines of/')
expect_fail "a reference with no mixed-round rule fails" "no 'A round can hold lines" chk_form "$p"

p=$(mutate "$BRANCHES" read-stop 's/fails, add the reason to the skipped list\. Continue\./fails, stop./')
expect_fail "a failed read that stops the command fails" "no 'If the read fails" chk_skip "$PLAN" "$p"

p=$(mutate "$BRANCHES" call-stop 's/^Step 3 of the command\./Step 5 of the command./')
expect_fail "a failed vault call that does not go to Step 3 fails" "no 'Then go to Step 3" chk_skip "$PLAN" "$p"

# The skips
p=$(mutate "$BRANCHES" tools-stop '/^1\. Load the Baalda/,/^2\. Search/s/ Continue\.$/ Stop./')
expect_fail "no Continue. after the missing-tools text fails" "no 'Continue.' after 'open questions: no Baalda tools'" \
    chk_skip "$PLAN" "$p"

p=$(mutate "$BRANCHES" hub-stop '/^2\. Search/,/^3\. Read/s/ Continue\.$/ Stop./')
expect_fail "no Continue. after the missing-hub text fails" "no 'Continue.' after 'open questions: no hub for this repo'" \
    chk_skip "$PLAN" "$p"

p=$(mutate "$BRANCHES" no-tools-text 's/open questions: no Baalda tools/open questions: tools gone/')
expect_fail "a reference with no missing-tools skip text fails" "no 'open questions: no Baalda tools'" \
    chk_skip "$PLAN" "$p"

p=$(mutate "$BRANCHES" no-hub-text 's/open questions: no hub for this/open questions: hub gone for this/')
expect_fail "a reference with no missing-hub skip text fails" "no 'open questions: no hub for this repo'" \
    chk_skip "$PLAN" "$p"

p=$(mutate "$PLAN" no-skipped 's/Skipped steps/Omitted steps/g')
expect_fail "Step 5 with no Skipped steps fails" "Step 5: no 'Skipped steps'" chk_skip "$p" "$BRANCHES"

p=$(mutate "$PLAN" has-stop '/^## Step 2a/,/^## Step 3/s/^This step never stops the command\./Stop. This step never stops the command./')
expect_fail "a Stop. in Step 2a fails" "Step 2a: has 'Stop.'" chk_skip "$p" "$BRANCHES"

p=$(mutate "$PLAN" no-never-stops 's/This step never stops the command/This step may stop the command/')
expect_fail "Step 2a that may stop the command fails" "no 'This step never stops the command'" chk_skip "$p" "$BRANCHES"

# No vault writes
p=$(mutate "$PLAN" write-2a '/^## Step 2a/,/^## Step 3/s/^still decides\./still decides. Then call edit_note./')
expect_fail "a vault write tool in Step 2a fails" "names 'edit_note'" chk_novault "$p" "$BRANCHES"

p=$(mutate "$BRANCHES" write-ref 's/^6\. Keep the answered/6. Call move_note. Keep the answered/')
expect_fail "a vault write tool in the reference section fails" "names 'move_note'" chk_novault "$PLAN" "$p"

p=$(mutate "$PLAN" no-wrap-step5 's#/brain:wrap#/brain:other#g')
expect_fail "Step 5 with no /brain:wrap fails" "Step 5: no '/brain:wrap'" chk_novault "$p" "$BRANCHES"

p=$(mutate "$PLAN" vault-writes 's/This command reads the vault and never writes it\./This command writes the vault./')
expect_fail "an Important section that allows vault writes fails" "Important: no 'reads the vault" chk_novault "$p" "$BRANCHES"

# The other texts
p=$(mutate "$PLAN_REF" no-oq-heading 's/^### Open questions$/### Questions/')
expect_fail "plan.md with no Open questions heading fails" "no '### Open questions'" chk_docs "$p" "$WRAP_FILE" "$PLAN"

p=$(mutate "$PLAN_REF" no-step2a 's/Step 2a/the step/g')
expect_fail "plan.md that does not name Step 2a fails" "no 'Step 2a'" chk_docs "$p" "$WRAP_FILE" "$PLAN"

p=$(mutate "$PLAN_REF" no-wrap-ref 's#/brain:wrap#/brain:other#g')
expect_fail "plan.md that does not name /brain:wrap fails" "plan.md Open questions: no '/brain:wrap'" chk_docs "$p" "$WRAP_FILE" "$PLAN"

p=$(mutate "$WRAP_FILE" no-plan-name 's#/flow:plan-milestone#/flow:other#g')
expect_fail "wrap.md that does not name /flow:plan-milestone fails" 'does not name /flow:plan-milestone' chk_docs "$PLAN_REF" "$p" "$PLAN"

p=$(mutate "$PLAN" no-task '/^## Step 0a:/,/^## Step 0a1/s/open questions, //')
expect_fail "Step 0a with no open questions task fails" "Step 0a: no 'open questions'" chk_docs "$PLAN_REF" "$WRAP_FILE" "$p"

# Step 2 holds
p=$(mutate "$PLAN" step2-ask '/^## Step 2:/,/^## Step 2a/s/^The draft is the yardstick/Ask with AskUserQuestion. The draft is the yardstick/')
expect_fail "Step 2 with an AskUserQuestion fails" 'Step 2: has AskUserQuestion' chk_step2 "$p"

harness_report
