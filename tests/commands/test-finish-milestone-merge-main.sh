#!/usr/bin/env bash
# shellcheck disable=SC2016 # the backticks and $ARGUMENTS are literal Markdown text
#
# Tests that /flow:finish-milestone merges `main` into the milestone branch
# before its first check. Without the merge, the milestone PR is behind
# `main`, strict branch protection blocks it, and the tests and the review run
# again after the PR opens.
#
# The test reads command text only. It runs no git command. It checks exact
# wording, so change the text and this test together.
#   1. Step 3 has a bash block with the pull, the fetch, and the merge, in this
#      order. The next heading after Step 3 is Step 3.5, the first check.
#   2. The conflict block lists the files, then aborts the merge. The case
#      "The list has files" stops with no later step and no marker, and shows
#      the file list. The case "The list is empty" stops and shows the merge
#      output.
#   3. Step 10 writes the marker `sha:` from the pushed tip, after the push.
#   4. "Running the command again" says that the merge changes the tip.
#   5. ship.md lists the merge in "Finish the milestone".
#
# Each rule has a negative fixture: a changed copy of the text that must fail.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands/.
# SHIP_REF points the test at a copy of ship.md.
#
# Usage: bash tests/commands/test-finish-milestone-merge-main.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
SHIP_REF="${SHIP_REF:-$REAL_REPO/plugins/flow/skills/workflow/references/ship.md}"
TMPROOT="$(mktemp -d)"

# section <file> <heading-prefix> — the lines after the heading that starts
# with the prefix, up to the next "### " heading. The heading line is not
# included.
section() {
    awk -v h="$2" 'index($0, h) == 1 {on = 1; next} on && /^### / {exit} on' "$1"
}

# bash_lines <text> — the lines inside the bash code fences of the text.
bash_lines() {
    printf '%s\n' "$1" | awk '/^ *```bash$/ {on = 1; next} /^ *```$/ {on = 0} on'
}

# line_of <text> <whole-line> — the number of the first line that equals the
# string, or 0.
line_of() {
    local n
    n="$(printf '%s\n' "$1" | grep -nxF -- "$2" | head -n 1 | cut -d: -f1)"
    echo "${n:-0}"
}

# flat <text> — the text as one line, with single spaces.
flat() {
    printf '%s\n' "$1" | tr '\n' ' ' | tr -s ' '
}

# problems <file> — prints one line for each broken rule. It checks <file>
# (the command text) and the ship.md text in SHIP_REF. It stops early when
# Step 3 is missing.
problems() {
    local file="$1" s3 code s10 pull fetch merge next push sha list abort
    local f3 has_seg empty_seg
    s3="$(section "$file" '### Step 3: ')"
    if [ -z "$s3" ]; then
        echo "no Step 3 section"
        return
    fi
    code="$(bash_lines "$s3")"
    pull="$(line_of "$code" 'git pull --ff-only origin milestone/$ARGUMENTS')"
    fetch="$(line_of "$code" 'git fetch origin main:main')"
    merge="$(line_of "$code" 'git merge --no-edit main')"
    list="$(line_of "$code" '  git diff --name-only --diff-filter=U')"
    abort="$(line_of "$code" '  git merge --abort')"
    [ "$pull" -gt 0 ] || echo "Step 3 bash block does not pull the milestone branch"
    [ "$fetch" -gt "$pull" ] || echo "Step 3 bash block does not fetch main after the pull"
    [ "$merge" -gt "$fetch" ] || echo "Step 3 bash block does not merge main after the fetch"
    [ "$list" -gt "$merge" ] || echo "Step 3 bash block does not list the conflicted files after the merge"
    [ "$abort" -gt "$list" ] || echo "Step 3 bash block does not abort the merge after the file list"

    next="$(awk 'index($0, "### Step 3: ") == 1 {on = 1; next} on && /^### / {print; exit}' "$file")"
    case "$next" in
        '### Step 3.5:'*) ;;
        *) echo "the step after Step 3 is not Step 3.5 (got: ${next:-none})" ;;
    esac

    f3="$(flat "$s3")"
    case "$f3" in
        *'**The list has files**'*'**The list is empty**'*)
            has_seg="${f3#*'**The list has files**'}"
            has_seg="${has_seg%%'**The list is empty**'*}"
            empty_seg="${f3#*'**The list is empty**'}"
            case "$has_seg" in
                *'Stop. Do not run Step 3.5 or any later step, and do not write the marker. Show the file list.'*) ;;
                *) echo "the case 'The list has files' does not stop, run no later step, write no marker, and show the file list" ;;
            esac
            case "$empty_seg" in
                *'Stop. Show the output of the merge.'*) ;;
                *) echo "the case 'The list is empty' does not stop and show the merge output" ;;
            esac
            ;;
        *) echo "Step 3 does not have the cases 'The list has files' and 'The list is empty', in this order" ;;
    esac

    s10="$(section "$file" '### Step 10: ')"
    push="$(line_of "$(bash_lines "$s10")" 'git push origin milestone/$ARGUMENTS')"
    sha="$(line_of "$(bash_lines "$s10")" 'sha: $(git rev-parse origin/milestone/$ARGUMENTS)')"
    [ "$push" -gt 0 ] || echo "Step 10 does not push the milestone branch"
    [ "$sha" -gt "$push" ] || echo "Step 10 does not write sha: from the pushed tip after the push"

    case "$(flat "$(cat "$file")")" in
        *'The merge of `main` in Step 3 is such a commit when `main` moved.'*) ;;
        *) echo "'Running the command again' does not say that the merge of Step 3 changes the tip" ;;
    esac

    grep -qF 'Merges `main` into the milestone branch before the first check.' "$SHIP_REF" \
        || echo "ship.md does not list the merge of main"
}

# check <label> <file> <expect: pass|fail>
check() {
    local label="$1" file="$2" expect="$3" out
    out="$(problems "$file")"
    if { [ "$expect" = pass ] && [ -z "$out" ]; } || { [ "$expect" = fail ] && [ -n "$out" ]; }; then
        pass "$label"
    else
        fail "$label" "expected $expect, problems: [${out:-none}]"
    fi
}

REAL="$COMMANDS_DIR/finish-milestone.md"
check "finish-milestone merges main in Step 3 and stops on a conflict" "$REAL" pass

# --- Negative fixtures: the check can fail -----------------------------------
# fixture <name> <command> [arg ...] — runs the command on the real file,
# writes the result to a copy, and prints the copy's path. Returns 1 when the
# command changed nothing, so that a stale edit cannot pass as a fixture.
fixture() {
    local out="$TMPROOT/$1.md"
    shift
    "$@" "$REAL" > "$out"
    cmp -s "$out" "$REAL" && return 1
    echo "$out"
}

# unchanged <name> — reports a failed fixture: the edit matched nothing in
# the real file.
unchanged() { fail "negative fixture $1: the edit finds its text" "the edit changed nothing in finish-milestone.md"; }

if f="$(fixture no-merge sed -e '/^git merge --no-edit main$/d')"; then
    check "negative fixture: no merge of main fails" "$f" fail
else
    unchanged no-merge
fi

if f="$(fixture no-fetch sed -e '/^git fetch origin main:main$/d')"; then
    check "negative fixture: no fetch of main fails" "$f" fail
else
    unchanged no-fetch
fi

if f="$(fixture no-abort sed -e '/^  git merge --abort$/d')"; then
    check "negative fixture: no abort on a conflict fails" "$f" fail
else
    unchanged no-abort
fi

if f="$(fixture no-files sed -e '/--diff-filter=U/d')"; then
    check "negative fixture: no conflict file list fails" "$f" fail
else
    unchanged no-files
fi

if f="$(fixture no-stop sed -e 's/Stop\. Do not run Step 3\.5/Continue. Do not run Step 3.5/')"; then
    check "negative fixture: no stop on a conflict fails" "$f" fail
else
    unchanged no-stop
fi

# The merge moves out of Step 3 into the Step 3.5 section.
if f="$(fixture merge-late awk '
    /^git merge --no-edit main$/ {next}
    {print}
    /^### Step 3\.5:/ {print "git merge --no-edit main"}')"; then
    check "negative fixture: merge in the Step 3.5 section fails" "$f" fail
else
    unchanged merge-late
fi

# A new step between Step 3 and Step 3.5 would run before the first check.
if f="$(fixture step-between awk '
    /^### Step 3\.5:/ {print "### Step 3.4: A check before 3.5"; print ""}
    {print}')"; then
    check "negative fixture: a step between Step 3 and Step 3.5 fails" "$f" fail
else
    unchanged step-between
fi

if f="$(fixture abort-first awk '
    /^  git diff --name-only --diff-filter=U$/ {held = $0; next}
    {print}
    /^  git merge --abort$/ {print held}')"; then
    check "negative fixture: abort before the file list fails" "$f" fail
else
    unchanged abort-first
fi

if f="$(fixture no-empty-stop sed -e 's/Stop\. Show the output/Show the output/')"; then
    check "negative fixture: no stop on an empty file list fails" "$f" fail
else
    unchanged no-empty-stop
fi

if f="$(fixture prose-only sed -e 's/^\( *\)```bash$/\1```text/')"; then
    check "negative fixture: commands outside a bash block fail" "$f" fail
else
    unchanged prose-only
fi

if f="$(fixture no-rerun-note sed -e 's/The merge of `main` in Step 3 is such a/The merge of main is a/')"; then
    check "negative fixture: no tip note in Running again fails" "$f" fail
else
    unchanged no-rerun-note
fi

if f="$(fixture no-empty-case sed -e 's/The list is empty/The list has no case/')"; then
    check "negative fixture: no empty-list case fails" "$f" fail
else
    unchanged no-empty-case
fi

if f="$(fixture sha-not-pushed sed -e 's|sha: $(git rev-parse origin/milestone/$ARGUMENTS)|sha: $(git rev-parse HEAD)|')"; then
    check "negative fixture: marker sha: not from the pushed tip fails" "$f" fail
else
    unchanged sha-not-pushed
fi

# ship.md without the merge item fails.
SHIP_FIX="$TMPROOT/ship.md"
sed -e '/^2\. Merges `main`/d' "$SHIP_REF" > "$SHIP_FIX"
if cmp -s "$SHIP_FIX" "$SHIP_REF"; then
    unchanged ship-no-merge
else
    SHIP_REF="$SHIP_FIX" check "negative fixture: ship.md without the merge item fails" "$REAL" fail
fi

harness_report
