#!/bin/bash
#
# Tests that /flow:ship-milestone (issue #272) keeps the rules of the two
# commands that it replaced, /flow:review-milestone and
# /flow:release-milestone. The one merge approval must stay before the
# release script. A person-review question must not come back in a second
# step.
#
# The test checks that:
#   a. ship-milestone.md exists, and its frontmatter has `model: sonnet`
#      and `argument-hint: "<version>"`.
#   b. the order in the file is: flow-verify-ci-review, the "Exit 2, fix
#      the findings" reference, the `Merge and release` approval, and
#      `flow-release-milestone --reviewed-sha`.
#   c. the approval options are `Stop` and `Merge and release`, and Step 7
#      says not to mark an option `(Recommended)`.
#   d. Step 8 names the tag, the GitHub release, and the `stable` move
#      after the tag push.
#   e. the person-review question occurs in Step 4 only. Step 5 skips its
#      findings check when Step 4 recorded a person review, and Step 7
#      shows the person review in the summary. No "as above" pointer
#      remains.
#   f. finish-milestone.md names /flow:ship-milestone in its frontmatter
#      description and in its Step 10 section. It does not name
#      review-milestone or release-milestone. The script name
#      flow-release-milestone is allowed.
#   g. ship-milestone.md and milestone-branches.md have no text of the old
#      notes-removal resume: `Resume before the merge`, `diff-filter=D`,
#      and `removal-sha`. The script keeps the notes in the repo.
#
#   h. Step 8.5 sits after Step 8 and before Step 9. It runs
#      `flow-devkit-pins --templates` before `--bump`, it is for the devkit
#      repo only, and Step 7 names the pin PRs.
#
# Each check also runs on a broken copy, to prove that it can fail.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands.
#
# Usage: bash tests/commands/test-ship-milestone.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
SHIP="$COMMANDS_DIR/ship-milestone.md"
FINISH="$COMMANDS_DIR/finish-milestone.md"
PERSON='A person reviewed the PR — continue'

# The harness removes $TMPROOT on exit.
TMPROOT="$(mktemp -d)" || exit 1

for f in "$SHIP" "$FINISH"; do
    if [ ! -f "$f" ]; then
        fail "command file exists" "missing: $f"
        harness_report
    fi
done

# frontmatter <file>: prints the lines between the first two "---" lines.
frontmatter() {
    awk '/^---$/ { n++; next } n == 1' "$1"
}

# section <file> <step>: prints the "### Step <step>:" section of <file>,
# up to the next "### " heading.
section() {
    awk -v h="### Step $2:" 'index($0, h) == 1 { on = 1; print; next } on && /^### / { exit } on' "$1"
}

# flat <text-on-stdin>: puts the text on one line, so a wrapped phrase
# still matches.
flat() {
    tr '\n' ' ' | tr -s ' '
}

# line_of <file> <fixed-string>: prints the number of the first line that
# has the string, or nothing.
line_of() {
    grep -nF -- "$2" "$1" | head -n 1 | cut -d: -f1
}

MILESTONE_BRANCHES="$REAL_REPO/plugins/flow/skills/workflow/references/milestone-branches.md"
if [ ! -f "$MILESTONE_BRANCHES" ]; then
    fail "milestone-branches.md exists" "missing: $MILESTONE_BRANCHES"
    harness_report
fi

# --- Checks. Each prints one reason line for each problem. ---

# bad_frontmatter <file>: check a.
bad_frontmatter() {
    local fm
    fm="$(frontmatter "$1")"
    grep -qxF 'model: sonnet' <<< "$fm" || echo "frontmatter has no 'model: sonnet'"
    grep -qxF 'argument-hint: "<version>"' <<< "$fm" ||
        echo "frontmatter has no 'argument-hint: \"<version>\"'"
}

# bad_order <file>: check b.
bad_order() {
    local pair name text n prev=0
    for pair in 'verify|flow-verify-ci-review' \
        'exit2|Exit 2, fix the findings' \
        'releasechecks|### Step 6: Run the release checks' \
        'required|flow-check-required-checks <pr-number>' \
        'approve|Merge and release' \
        'script|flow-release-milestone --reviewed-sha'; do
        name="${pair%%|*}" text="${pair#*|}"
        n="$(line_of "$1" "$text")"
        if [ -z "$n" ]; then
            echo "no line for: $name"
            return
        fi
        if [ "$n" -le "$prev" ]; then
            echo "out of order: $name (line $n) is not after the line $prev"
        fi
        prev="$n"
    done
}

# bad_approval <file>: check c.
bad_approval() {
    local step7 rest
    step7="$(section "$1" 7 | flat)"
    case "$step7" in
        *'AskUserQuestion'*) ;;
        *) echo "Step 7 has no AskUserQuestion" ;;
    esac
    case "$step7" in
        *'The options are `Stop` and `Merge and release`, in that order.'*) ;;
        *) echo "Step 7 does not give the options Stop and Merge and release, in that order" ;;
    esac
    case "$step7" in
        *'Do not mark an option `(Recommended)`'*) ;;
        *) echo "Step 7 does not say 'Do not mark an option (Recommended)'" ;;
    esac
    # Remove the one allowed mention. Any other mention marks an option.
    rest="${step7//'Do not mark an option `(Recommended)`'/}"
    case "$rest" in
        *'(Recommended)'*) echo "Step 7 marks an option (Recommended)" ;;
    esac
}

# bad_script_step <file>: check d.
bad_script_step() {
    local step8 phrase
    step8="$(section "$1" 8 | flat)"
    for phrase in 'tags the merge commit' \
        'creates the GitHub release' \
        'moves `stable` to the release commit after the tag push'; do
        case "$step8" in
            *"$phrase"*) ;;
            *) echo "Step 8 does not say: $phrase" ;;
        esac
    done
}

# bad_person_review <file>: check e.
bad_person_review() {
    local steps count text
    # Each heading that holds the question, with no fenced "#" line.
    steps="$(awk -v p="$PERSON" '
        /^[ \t]*(```|~~~)/ { fence = !fence }
        !fence && /^##+ / { h = $0 }
        index($0, p) { print (h == "" ? "(before any heading)" : h) }
    ' "$1" | sort -u)"
    count="$(grep -c . <<< "$steps")"
    if [ "$count" -ne 1 ]; then
        echo "the person-review question is in $count sections, not 1: $(tr '\n' ';' <<< "$steps")"
    elif [ "${steps#'### Step 4:'}" = "$steps" ]; then
        echo "the person-review question is not in Step 4: $steps"
    fi
    text="$(section "$1" 4 | flat)"
    case "$text" in
        *'AskUserQuestion'*"$PERSON"*'`Stop`'*) ;;
        *) echo "Step 4 does not ask the person-review question with AskUserQuestion" ;;
    esac
    case "$(section "$1" 5 | flat)" in
        *'If Step 4 recorded a person review, skip this check'*) ;;
        *) echo "Step 5 does not skip the findings check after a person review" ;;
    esac
    case "$(section "$1" 7 | flat)" in
        *'A person reviewed the PR.'*) ;;
        *) echo "Step 7 does not show the person review in the summary" ;;
    esac
    if grep -qF 'as above' "$1"; then
        echo "the file has an 'as above' pointer"
    fi
}

# bad_finish <file>: check f.
bad_finish() {
    local desc hits
    desc="$(frontmatter "$1" | grep '^description:')"
    case "$desc" in
        *'/flow:ship-milestone'*) ;;
        *) echo "the frontmatter description does not name /flow:ship-milestone" ;;
    esac
    case "$(section "$1" 10 | flat)" in
        *'/flow:ship-milestone'*) ;;
        *) echo "Step 10 does not name /flow:ship-milestone" ;;
    esac
    # Cut the script name first, so a line with both names still fails.
    hits="$(sed 's/flow-release-milestone//g' "$1" | grep -nE 'review-milestone|release-milestone')"
    if [ -n "$hits" ]; then
        echo "names a removed command: $hits"
    fi
}

# bad_removal_resume <file>: check g.
bad_removal_resume() {
    local text
    for text in 'Resume before the merge' 'diff-filter=D' 'removal-sha'; do
        if grep -qF -- "$text" "$1"; then
            echo "has the old notes-removal text: $text"
        fi
    done
}

# bad_pin_step <file>: check h.
bad_pin_step() {
    local s8 s85 s9 step85 step7 t b phrase
    s8="$(line_of "$1" '### Step 8:')"
    s85="$(line_of "$1" '### Step 8.5:')"
    s9="$(line_of "$1" '### Step 9:')"
    if [ -z "$s85" ]; then
        echo "no Step 8.5 heading"
        return
    fi
    if [ -z "$s8" ] || [ -z "$s9" ] || [ "$s85" -le "$s8" ] || [ "$s85" -ge "$s9" ]; then
        echo "Step 8.5 is not after Step 8 and before Step 9"
    fi
    step85="$(awk -v h='### Step 8.5:' 'index($0, h) == 1 { on = 1; print; next } on && /^### / { exit } on' "$1" | flat)"
    t="$(printf '%s' "$step85" | grep -ob 'flow-devkit-pins --templates' | head -n 1 | cut -d: -f1)"
    b="$(printf '%s' "$step85" | grep -ob 'flow-devkit-pins --bump' | head -n 1 | cut -d: -f1)"
    if [ -z "$t" ] || [ -z "$b" ]; then
        echo "Step 8.5 does not run both --templates and --bump"
    elif [ "$t" -ge "$b" ]; then
        echo "Step 8.5 runs --bump before --templates"
    fi
    case "$step85" in
        *'Run this step only in the devkit repo'*) ;;
        *) echo "Step 8.5 does not say devkit only" ;;
    esac
    step7="$(section "$1" 7 | flat)"
    for phrase in 'It also opens a PR that moves the template pins' \
        'the devkit pin PRs in the caller repos'; do
        case "$step7" in
            *"$phrase"*) ;;
            *) echo "Step 7 does not say: $phrase" ;;
        esac
    done
    for phrase in 'only when a reusable workflow changed' \
        'also when the first one exits non-zero' \
        'Do not run `flow-release-milestone` again' \
        'each `manual` line and each `exists` line'; do
        case "$step85" in
            *"$phrase"*) ;;
            *) echo "Step 8.5 does not say: $phrase" ;;
        esac
    done
    case "$(section "$1" 9 | flat)" in
        *'Pin PRs:'*) ;;
        *) echo "Step 9 has no Pin PRs: line" ;;
    esac
    case "$(awk '/^## Important/ { on = 1; next } /^## / { on = 0 } on' "$1" | flat)" in
        *'`devkit-pin/$ARGUMENTS` and the PR through the GitHub API'*) ;;
        *) echo "Important does not say the bump makes the devkit-pin/ branch and PR" ;;
    esac
}

# check <label> <function> <file>: the real file passes <function>.
check() {
    local out
    out="$("$2" "$3")"
    if [ -z "$out" ]; then
        pass "$1"
    else
        fail "$1"
        printf '%s\n' "$out" | sed 's/^/      /'
    fi
}

check "a. ship-milestone.md has model sonnet and the version hint" bad_frontmatter "$SHIP"
check "b. the approval is after the CI review and before the release script" bad_order "$SHIP"
check "c. the approval options are Stop and Merge and release, none recommended" bad_approval "$SHIP"
check "d. Step 8 names the tag, the GitHub release, and the stable move" bad_script_step "$SHIP"
check "e. the person-review question is in Step 4 only" bad_person_review "$SHIP"
check "f. finish-milestone.md hands off to /flow:ship-milestone only" bad_finish "$FINISH"
check "g. ship-milestone.md has no notes-removal resume text" bad_removal_resume "$SHIP"
check "h. Step 8.5 runs --templates then --bump, devkit only, and Step 7 names the pin PRs" bad_pin_step "$SHIP"
check "g. milestone-branches.md has no notes-removal resume text" bad_removal_resume "$MILESTONE_BRANCHES"

if [ ! -e "$REAL_REPO/tests/commands/test-release-self-review.sh" ]; then
    pass "the old test-release-self-review.sh is gone"
else
    fail "the old test-release-self-review.sh is gone" "its checks live in this file now"
fi

# --- Fixtures: each check can fail ---

n=0

# mutate <file> <sed-script>: copies <file> and applies the script. Sets
# $copy. A script that changes nothing fails, or the fixture could pass on
# text that is not there. Returns 1 then.
mutate() {
    n=$((n + 1))
    copy="$TMPROOT/$n.md"
    sed "$2" "$1" > "$copy"
    if cmp -s "$1" "$copy"; then
        fail "fixture $n" "the sed script changed nothing: $2"
        return 1
    fi
}

# expect <label> <function> <file> <fixed-string>: <function> on <file>
# prints <fixed-string>.
expect() {
    local out
    out="$("$2" "$3")"
    case "$out" in
        *"$4"*) pass "$1" ;;
        *) fail "$1" "want: $4" "got: $out" ;;
    esac
}

# expect_clean <label> <function> <file>: <function> on <file> prints
# nothing.
expect_clean() {
    local out
    out="$("$2" "$3")"
    if [ -z "$out" ]; then pass "$1"; else fail "$1" "got: $out"; fi
}

# insert_after <file> <heading-prefix> <text>: copies <file> to $copy and
# adds the <text> line after the line that starts with <heading-prefix>.
insert_after() {
    n=$((n + 1))
    copy="$TMPROOT/$n.md"
    awk -v h="$2" -v t="$3" '{ print } index($0, h) == 1 { print ""; print t }' "$1" > "$copy"
    if cmp -s "$1" "$copy"; then
        fail "fixture $n" "no line starts with: $2"
        return 1
    fi
}

# g. Each old text, added to each real file, makes the check fail.
for gfile in "$SHIP" "$MILESTONE_BRANCHES"; do
    for gtext in 'Resume before the merge' 'diff-filter=D' 'removal-sha'; do
        n=$((n + 1))
        copy="$TMPROOT/$n.md"
        { cat "$gfile"; printf '\n%s\n' "A line with $gtext in it."; } > "$copy"
        expect "g. a copy of $(basename "$gfile") with '$gtext' fails" bad_removal_resume "$copy" "$gtext"
    done
done

# a.
mutate "$SHIP" 's/^model: sonnet$/model: opus/' &&
    expect "a. a model other than sonnet fails" bad_frontmatter "$copy" "no 'model: sonnet'"
mutate "$SHIP" 's/^argument-hint: "<version>"$/argument-hint: "<name>"/' &&
    expect "a. a changed argument-hint fails" bad_frontmatter "$copy" "no 'argument-hint"
mutate "$SHIP" 's/^model: sonnet$/# model: sonnet/' &&
    expect "a. a commented-out model line fails" bad_frontmatter "$copy" "no 'model: sonnet'"

# b. The approval after the script call.
n=$((n + 1))
copy="$TMPROOT/$n.md"
grep -vF 'The options are `Stop` and `Merge and release`' "$SHIP" > "$copy"
printf '%s\n' 'The options are `Stop` and `Merge and release`.' >> "$copy"
if cmp -s "$SHIP" "$copy"; then
    fail "b. fixture: the approval moved after the script call" "nothing moved"
else
    expect "b. an approval after the script call fails" bad_order "$copy" "out of order: script"
fi
mutate "$SHIP" 's/Exit 2, fix the findings/Exit 2, stop/' &&
    expect "b. a missing Exit 2 reference fails" bad_order "$copy" "no line for: exit2"
mutate "$SHIP" 's/flow-release-milestone --reviewed-sha/flow-release-milestone/' &&
    expect "b. a script call with no --reviewed-sha fails" bad_order "$copy" "no line for: script"
# The CI review check after the approval.
n=$((n + 1))
copy="$TMPROOT/$n.md"
{
    grep -vF 'flow-verify-ci-review' "$SHIP"
    printf '%s\n' 'flow-verify-ci-review <pr-number>'
} > "$copy"
expect "b. a CI review check after the approval fails" bad_order "$copy" "out of order"
# The release checks and the required checks after the approval.
for pair in 'releasechecks|### Step 6: Run the release checks' 'required|flow-check-required-checks <pr-number>'; do
    n=$((n + 1))
    copy="$TMPROOT/$n.md"
    {
        grep -vF "${pair#*|}" "$SHIP"
        printf '%s\n' "${pair#*|}"
    } > "$copy"
    expect "b. ${pair%%|*} after the approval fails" bad_order "$copy" "out of order"
done

# c.
mutate "$SHIP" 's/^an option `(Recommended)`\. On/`Merge and release` is `(Recommended)`. On/' &&
    expect "c. a missing 'do not mark Recommended' sentence fails" bad_approval "$copy" "does not say 'Do not mark"
mutate "$SHIP" 's/The options are `Stop` and `Merge and release`, in that order/The options are `Stop` and `Merge`, in that order/' &&
    expect "c. other options fail" bad_approval "$copy" "does not give the options"
n=$((n + 1))
copy="$TMPROOT/$n.md"
awk '{ print } index($0, "### Step 7:") == 1 { print ""; print "The best option is `Merge and release` `(Recommended)`." }' "$SHIP" > "$copy"
expect "c. an option marked Recommended fails" bad_approval "$copy" "marks an option (Recommended)"
mutate "$SHIP" '/^### Step 7:/,/^### Step 8:/s/AskUserQuestion/a question/g' &&
    expect "c. a Step 7 with no AskUserQuestion fails" bad_approval "$copy" "no AskUserQuestion"

# d.
mutate "$SHIP" 's/ after the tag push (Step 12b/ (Step 12b/' &&
    expect "d. a stable move with no 'after the tag push' fails" bad_script_step "$copy" "after the tag push"
mutate "$SHIP" 's/tags the merge commit/makes a tag/' &&
    expect "d. a Step 8 with no tag text fails" bad_script_step "$copy" "tags the merge commit"
mutate "$SHIP" 's/creates the$/makes the/' &&
    expect "d. a Step 8 with no GitHub release text fails" bad_script_step "$copy" "creates the GitHub release"

# e. A second question in Step 5, and in Step 7. The question moved out of
# Step 4.
insert_after "$SHIP" '### Step 5:' "Ask with AskUserQuestion. The options are \`$PERSON\` and \`Stop\`." &&
    expect "e. a second person-review question in Step 5 fails" bad_person_review "$copy" "in 2 sections"
insert_after "$SHIP" '### Step 7:' "Ask with AskUserQuestion. The options are \`$PERSON\` and \`Stop\`." &&
    expect "e. a second person-review question in Step 7 fails" bad_person_review "$copy" "in 2 sections"
mutate "$SHIP" "s/$PERSON/A person reviewed it/g" &&
    expect "e. a Step 4 with no person-review question fails" bad_person_review "$copy" "in 0 sections"
mutate "$SHIP" 's/If Step 4 recorded$/If Step 4 found/' &&
    expect "e. a Step 5 that does not skip after a person review fails" bad_person_review "$copy" "Step 5 does not skip"
mutate "$SHIP" 's/A person reviewed the PR\."/The PR has no review."/' &&
    expect "e. a Step 7 summary with no person review fails" bad_person_review "$copy" "Step 7 does not show"
n=$((n + 1))
copy="$TMPROOT/$n.md"
{ cat "$SHIP"; printf '\n%s\n' 'Ask the person as above.'; } > "$copy"
expect "e. an 'as above' pointer fails" bad_person_review "$copy" "'as above' pointer"

# f.
mutate "$FINISH" '/^description:/s|/flow:ship-milestone|/flow:other|' &&
    expect "f. a description with no /flow:ship-milestone fails" bad_finish "$copy" "description does not name"
mutate "$FINISH" '/^### Step 10/,$s|/flow:ship-milestone|/flow:other|g' &&
    expect "f. a Step 10 with no /flow:ship-milestone fails" bad_finish "$copy" "Step 10 does not name"
n=$((n + 1))
copy="$TMPROOT/$n.md"
{ cat "$FINISH"; printf '\n%s\n' 'Then type /flow:review-milestone.'; } > "$copy"
expect "f. a name review-milestone fails" bad_finish "$copy" "names a removed command"
n=$((n + 1))
copy="$TMPROOT/$n.md"
{ cat "$FINISH"; printf '\n%s\n' 'Then type /flow:release-milestone.'; } > "$copy"
expect "f. a name release-milestone fails" bad_finish "$copy" "names a removed command"
n=$((n + 1))
copy="$TMPROOT/$n.md"
{ cat "$FINISH"; printf '\n%s\n' 'Run flow-release-milestone and then /flow:release-milestone.'; } > "$copy"
expect "f. a removed name next to the script name fails" bad_finish "$copy" "names a removed command"
n=$((n + 1))
copy="$TMPROOT/$n.md"
{ cat "$FINISH"; printf '\n%s\n' 'The script flow-release-milestone does the merge.'; } > "$copy"
expect_clean "f. the script name alone passes" bad_finish "$copy"

# h.
mutate "$SHIP" 's/^### Step 8\.5:/### Step 8.6:/' &&
    expect "h. a missing Step 8.5 heading fails" bad_pin_step "$copy" "no Step 8.5 heading"
n=$((n + 1))
copy="$TMPROOT/$n.md"
{
    awk '/^### Step 8\.5:/ { skip = 1; next } /^### / { skip = 0 } !skip' "$SHIP"
    printf '%s\n' '### Step 8.5: moved' 'flow-devkit-pins --templates x' 'flow-devkit-pins --bump x'
} > "$copy"
expect "h. a Step 8.5 after Step 9 fails" bad_pin_step "$copy" "not after Step 8 and before Step 9"
mutate "$SHIP" 's/flow-devkit-pins --templates <version>/flow-devkit-pins --other <version>/' &&
    expect "h. a missing --templates call fails" bad_pin_step "$copy" "does not run both"
n=$((n + 1))
copy="$TMPROOT/$n.md"
sed -e 's/^flow-devkit-pins --templates <version>$/TMPL/' \
    -e 's/^flow-devkit-pins --bump <version>$/flow-devkit-pins --templates <version>/' \
    -e 's/^TMPL$/flow-devkit-pins --bump <version>/' "$SHIP" > "$copy"
expect "h. --bump before --templates fails" bad_pin_step "$copy" "runs --bump before --templates"
mutate "$SHIP" 's/Run this step only in the devkit repo/Run this step in each repo/' &&
    expect "h. a Step 8.5 that is not devkit only fails" bad_pin_step "$copy" "does not say devkit only"
mutate "$SHIP" 's/that moves the template pins/that moves a pin/' &&
    expect "h. a Step 7 with no template pin text fails" bad_pin_step "$copy" "Step 7 does not say: It also opens"
mutate "$SHIP" 's/devkit pin PRs in the caller repos/PRs in the caller repos/' &&
    expect "h. a Step 7 with no caller PR text fails" bad_pin_step "$copy" "the devkit pin PRs in the caller repos"
mutate "$SHIP" 's/only when a reusable workflow changed/in each case/' &&
    expect "h. a Step 8.5 with no changed-workflow rule fails" bad_pin_step "$copy" "only when a reusable workflow changed"
mutate "$SHIP" 's/^- Pin PRs:/- Pins:/' &&
    expect "h. a Step 9 with no Pin PRs line fails" bad_pin_step "$copy" "no Pin PRs: line"
mutate "$SHIP" 's/`devkit-pin\/\$ARGUMENTS` and the PR/the branch and the PR/' &&
    expect "h. an Important with no devkit-pin/ bullet fails" bad_pin_step "$copy" "Important does not say"
mutate "$SHIP" 's/also when the first one exits non-zero/in order/' &&
    expect "h. a Step 8.5 that does not run both commands fails" bad_pin_step "$copy" "also when the first one"
mutate "$SHIP" 's/^`flow-release-milestone` again./Run it again./' &&
    expect "h. a Step 8.5 with no do-not-rerun rule fails" bad_pin_step "$copy" "flow-release-milestone"
mutate "$SHIP" 's/each `manual` line and each `exists` line/each line/' &&
    expect "h. a Step 8.5 with no manual/exists rule fails" bad_pin_step "$copy" "manual"

harness_report
