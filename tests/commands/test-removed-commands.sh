#!/bin/bash
#
# Tests that two commands replace five removed commands. A prompt or a doc
# that still names a removed command sends the user, or a model, to a
# command that does not exist.
#   - Issue #246: /flow:ship-issue replaces /flow:commit-push-pr,
#     /flow:address-pr-comments and /flow:finish-issue.
#   - Issue #272: /flow:ship-milestone replaces /flow:review-milestone and
#     /flow:release-milestone.
#
# The test checks that:
#   a. the five command files and the two branch reference files of #246
#      are absent.
#   b. no file in plugins/, docs/ (without docs/releases/ and docs/plans/) or
#      templates/, and not CLAUDE.md, names a removed command. The scripts
#      flow-commit-push-pr and flow-release-milestone and the plugin command
#      commit-commands:commit-push-pr are different things and are allowed.
#   c. the flow block template, each family CLAUDE.md that has a "per issue:"
#      line, and CLAUDE.md give the new command order. Each one has the
#      /flow:finish-milestone → /flow:ship-milestone line too.
#   d. each place of the hotfix path names /flow:ship-issue, and
#      ship-issue-branches.md has the hotfix section.
#   e. the number N in the CLAUDE.md text "The N `/flow:` commands" is the
#      number of *.md files in plugins/flow/commands/.
#
# Each check also runs on a broken copy of the tree, to prove that it can
# fail.
#
# ROOT points the test at a copy of the repo.
#
# Usage: bash tests/commands/test-removed-commands.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"

FLOW=plugins/flow
REF=$FLOW/skills/workflow/references
ORDER='per issue: /flow:start-issue → /flow:execute-plan → /flow:review-pr → /flow:ship-issue'
MILESTONE_ORDER='/flow:finish-milestone → /flow:ship-milestone'

# bad_files <root>: check a. Prints each file that must not exist.
bad_files() {
    local f
    for f in "$FLOW/commands/commit-push-pr.md" \
        "$FLOW/commands/address-pr-comments.md" \
        "$FLOW/commands/finish-issue.md" \
        "$FLOW/commands/review-milestone.md" \
        "$FLOW/commands/release-milestone.md" \
        "$REF/address-pr-comments-branches.md" \
        "$REF/finish-issue-branches.md"; do
        [ ! -e "$1/$f" ] || echo "exists: $f"
    done
}

# bad_names <root>: check b. Prints "<file>:<line>: <text>" for each line
# that names a removed command. The allowed names are cut from the line
# first, so a line with an allowed and a removed name still fails.
bad_names() {
    local root="$1"
    (
        cd "$root" || { echo "cannot read $root"; exit; }
        for p in plugins docs templates CLAUDE.md; do
            [ -e "$p" ] || echo "missing: $p"
        done
        find plugins docs templates CLAUDE.md \
            \( -path docs/releases -o -path docs/plans \) -prune -o -type f -print0 |
            xargs -0 awk '{
                t = $0
                gsub(/flow-commit-push-pr/, "", t)
                gsub(/commit-commands:commit-push-pr/, "", t)
                gsub(/flow-release-milestone/, "", t)
                if (t ~ /commit-push-pr|address-pr-comments|finish-issue|review-milestone|release-milestone/)
                    print FILENAME ":" FNR ": " $0
            }'
    )
}

# bad_order <root>: check c. Prints each file without the new order line.
bad_order() {
    local f families=0
    for f in "$1/$FLOW/templates"/*/CLAUDE.md; do
        grep -qF 'per issue:' "$f" 2>/dev/null || continue
        families=$((families + 1))
        grep -qF -- "$ORDER" "$f" || echo "no new order line: ${f#"$1"/}"
        grep -qF -- "$MILESTONE_ORDER" "$f" || echo "no ship-milestone order line: ${f#"$1"/}"
    done
    # With no family file, the loop above checks nothing.
    [ "$families" -gt 0 ] || echo "no family CLAUDE.md has a 'per issue:' line"
    for f in "$FLOW/templates/claude-block.md" CLAUDE.md; do
        grep -qF -- "$ORDER" "$1/$f" 2>/dev/null || echo "no new order line: $f"
        grep -qF -- "$MILESTONE_ORDER" "$1/$f" 2>/dev/null || echo "no ship-milestone order line: $f"
    done
}

# bad_hotfix <root>: check d. Prints each place of the hotfix path that does
# not name /flow:ship-issue.
bad_hotfix() {
    local f
    for f in "$FLOW/skills/hotfix/SKILL.md" "$REF/interrupts.md" "$REF/found-branches.md"; do
        grep -qF '/flow:ship-issue' "$1/$f" 2>/dev/null || echo "does not name /flow:ship-issue: $f"
    done
    f="$FLOW/commands/start-issue.md"
    awk 'on && /^###? / { exit } /^### Step 10/ { on = 1 } on' "$1/$f" 2>/dev/null |
        grep -qF '/flow:ship-issue' || echo "Step 10 does not name /flow:ship-issue: $f"
    f="$REF/ship-issue-branches.md"
    grep -qxF '## ship-issue Step 9: Hotfix mode' "$1/$f" 2>/dev/null ||
        echo "no heading '## ship-issue Step 9: Hotfix mode': $f"
}

# bad_count <root>: check e. Prints a reason when the number in CLAUDE.md
# is not the number of command files.
bad_count() {
    local want have
    want=$(grep -oE 'The [0-9]+ `/flow:` commands' "$1/CLAUDE.md" 2>/dev/null |
        head -n 1 | grep -oE '[0-9]+')
    if [ -z "$want" ]; then
        echo "CLAUDE.md has no text 'The N \`/flow:\` commands'"
        return
    fi
    have=$(find "$1/$FLOW/commands" -maxdepth 1 -name '*.md' 2>/dev/null | wc -l | tr -d ' ')
    [ "$have" -gt 0 ] || { echo "no command file in $FLOW/commands"; return; }
    [ "$want" = "$have" ] || echo "CLAUDE.md says $want commands, the folder has $have"
}

# check <label> <function>: the real tree passes <function>.
check() {
    local out
    out=$("$2" "$ROOT")
    if [ -z "$out" ]; then
        pass "$1"
    else
        fail "$1"
        printf '%s\n' "$out" | sed 's/^/      /'
    fi
}

check "the replaced command files and their references are absent" bad_files
check "no prompt or live doc names a replaced command" bad_names
check "the templates and CLAUDE.md give the new command order" bad_order
check "the hotfix path names /flow:ship-issue" bad_hotfix
check "the command count in CLAUDE.md is the number of command files" bad_count

# --- Fixtures: each check can fail ---

# harness.sh removes $TMPROOT on exit.
TMPROOT=$(mktemp -d)
n=0

# copy_tree: makes a new copy of the files that the checks read. Sets $tree.
copy_tree() {
    n=$((n + 1))
    tree="$TMPROOT/$n"
    mkdir -p "$tree/docs"
    cp -R "$ROOT/plugins" "$ROOT/templates" "$ROOT/CLAUDE.md" "$tree/"
    local e
    for e in "$ROOT/docs"/*; do
        case "${e##*/}" in releases | plans) continue ;; esac
        cp -R "$e" "$tree/docs/"
    done
}

# expect <label> <function> <fixed-string>: <function> on $tree prints
# <fixed-string>.
expect() {
    local out
    out=$("$2" "$tree")
    case "$out" in
        *"$3"*) pass "$1" ;;
        *) fail "$1" "want: $3" "got: $out" ;;
    esac
}

# expect_not <label> <function> <fixed-string>: <function> on $tree does not
# print <fixed-string>.
expect_not() {
    local out
    out=$("$2" "$tree")
    case "$out" in
        *"$3"*) fail "$1" "got: $out" ;;
        *) pass "$1" ;;
    esac
}

# edit <label> <file> <sed-script>: edits <file> in $tree. A script that
# changes nothing fails, or the fixture could pass on text that was never
# there.
edit() {
    sed "$3" "$tree/$2" > "$TMPROOT/edit"
    if cmp -s "$tree/$2" "$TMPROOT/edit"; then
        fail "$1" "the sed script changed nothing in $2"
        return 1
    fi
    cat "$TMPROOT/edit" > "$tree/$2"
}

# a. One fixture for each file.
for f in "$FLOW/commands/commit-push-pr.md" "$FLOW/commands/address-pr-comments.md" \
    "$FLOW/commands/finish-issue.md" "$FLOW/commands/review-milestone.md" \
    "$FLOW/commands/release-milestone.md" "$REF/address-pr-comments-branches.md" \
    "$REF/finish-issue-branches.md"; do
    copy_tree
    : > "$tree/$f"
    expect "a restored $f fails" bad_files "exists: $f"
done

# b. One fixture for each name and each searched place. All run on one copy,
# because each expected line names its own file.
copy_tree
mkdir -p "$tree/docs/releases" "$tree/docs/plans"
printf 'Type /flow:commit-push-pr.\n' > "$tree/plugins/zz-fixture.md"
printf 'one\nThen run address-pr-comments.\n' > "$tree/docs/zz-fixture.md"
printf 'See finish-issue Step 9.\n' > "$tree/templates/zz-fixture.md"
printf 'Run flow-commit-push-pr, then /flow:finish-issue.\n' > "$tree/plugins/zz-mixed.md"
printf 'Run flow-commit-push-pr, not commit-commands:commit-push-pr.\n' > "$tree/docs/zz-allowed.md"
printf 'Type /flow:finish-issue.\n' > "$tree/docs/releases/zz-fixture.md"
printf 'Type /flow:finish-issue.\n' > "$tree/docs/plans/zz-fixture.md"
expect "commit-push-pr in plugins/ fails" bad_names 'plugins/zz-fixture.md:1:'
expect "address-pr-comments in docs/ fails, with its line number" bad_names 'docs/zz-fixture.md:2:'
expect "finish-issue in templates/ fails" bad_names 'templates/zz-fixture.md:1:'
expect "a removed name next to an allowed name fails" bad_names 'plugins/zz-mixed.md:1:'
expect_not "the two allowed names pass" bad_names 'zz-allowed.md'
expect_not "docs/releases/ is not searched" bad_names 'docs/releases/zz-fixture.md'
expect_not "docs/plans/ is not searched" bad_names 'docs/plans/zz-fixture.md'
printf 'Type /flow:finish-issue.\n' > "$tree/CLAUDE.md"
expect "finish-issue in CLAUDE.md fails" bad_names 'CLAUDE.md:1:'
copy_tree
printf 'Type /flow:review-milestone.\n' > "$tree/plugins/zz-review.md"
printf 'one\ntwo\nSee release-milestone Step 5.\n' > "$tree/docs/zz-release.md"
printf 'Run flow-release-milestone, then /flow:release-milestone.\n' > "$tree/templates/zz-mixed.md"
printf 'The script flow-release-milestone merges the PR.\n' > "$tree/docs/zz-script.md"
expect "review-milestone in plugins/ fails" bad_names 'plugins/zz-review.md:1:'
expect "release-milestone in docs/ fails, with its line number" bad_names 'docs/zz-release.md:3:'
expect "release-milestone next to flow-release-milestone fails" bad_names 'templates/zz-mixed.md:1:'
expect_not "the script name flow-release-milestone passes" bad_names 'zz-script.md'

# c. One fixture for each kind of file, and one for a glob that finds nothing.
for f in "$FLOW/templates/claude-block.md" "$FLOW/templates/web-app/CLAUDE.md" CLAUDE.md; do
    copy_tree
    label="$f with another command order fails"
    edit "$label" "$f" 's|/flow:review-pr → /flow:ship-issue|/flow:review-pr → /flow:other|' &&
        expect "$label" bad_order "no new order line: $f"
done
copy_tree
rm -f "${tree:?}/${FLOW:?}/templates"/*/CLAUDE.md
expect "a tree with no family CLAUDE.md fails" bad_order "no family CLAUDE.md"
for f in "$FLOW/templates/claude-block.md" "$FLOW/templates/web-app/CLAUDE.md" CLAUDE.md; do
    copy_tree
    label="$f with the old milestone order fails"
    edit "$label" "$f" 's|/flow:finish-milestone → /flow:ship-milestone|/flow:finish-milestone → /flow:review-milestone|' &&
        expect "$label" bad_order "no ship-milestone order line: $f"
done

# d. One fixture for each place.
for f in "$FLOW/skills/hotfix/SKILL.md" "$REF/interrupts.md" "$REF/found-branches.md"; do
    copy_tree
    label="$f with no /flow:ship-issue fails"
    edit "$label" "$f" 's|/flow:ship-issue|/flow:other|g' &&
        expect "$label" bad_hotfix "does not name /flow:ship-issue: $f"
done
copy_tree
f="$FLOW/commands/start-issue.md"
label="start-issue Step 10 with no /flow:ship-issue fails"
edit "$label" "$f" '/^### Step 10/,/^## /s|/flow:ship-issue|/flow:other|g' &&
    expect "$label" bad_hotfix "Step 10 does not name /flow:ship-issue"
copy_tree
f="$REF/ship-issue-branches.md"
label="ship-issue-branches.md with no hotfix heading fails"
edit "$label" "$f" 's/^## ship-issue Step 9: Hotfix mode$/## ship-issue Step 9: Other/' &&
    expect "$label" bad_hotfix "no heading '## ship-issue Step 9: Hotfix mode'"

# e. A wrong number, a missing text, and a folder with one more file.
copy_tree
label="a wrong command count in CLAUDE.md fails"
edit "$label" CLAUDE.md 's|The [0-9][0-9]* `/flow:` commands|The 99 `/flow:` commands|' &&
    expect "$label" bad_count "CLAUDE.md says 99 commands"
copy_tree
label="a CLAUDE.md with no command count fails"
edit "$label" CLAUDE.md 's|The [0-9][0-9]* `/flow:` commands|The flow commands|' &&
    expect "$label" bad_count "no text 'The N"
copy_tree
: > "$tree/$FLOW/commands/zz-extra.md"
expect "a new command file with no count update fails" bad_count "the folder has"

harness_report
