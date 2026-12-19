#!/bin/bash
#
# Tests plugins/flow/commands/ship-issue.md, the command that takes an issue
# from commit to merge, and Step 0.5 of review-pr.md, which commits first.
#
# The test checks that ship-issue.md:
#   - declares one `model:` and has Steps 0 to 9 in order.
#   - calls each script of the path, and names none of the three commands
#     that it replaces. So the user types no other command before the merge.
#   - asks for the approval before the only `gh pr merge`, and merges only
#     the commit that the checks ran on.
#   - marks the PR ready only after the approval, because `gh pr ready`
#     starts a second review run.
#   - checks the docs before the push, and makes no push with no Blocking
#     finding.
#   - stops on a failed check or an open Blocking finding.
#   - has a row for each PR state, so a second run continues.
#
# The checks are phrase checks on the command text. They cannot check what
# a model does at run time.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands.
#
# Usage: bash tests/commands/test-ship-issue.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
SHIP="$COMMANDS_DIR/ship-issue.md"
REVIEW="$COMMANDS_DIR/review-pr.md"

# section <file> <heading-prefix>
# Prints the "## " section whose heading starts with <heading-prefix>, on
# one line with single spaces, so that a phrase can wrap.
section() {
    awk -v h="$2" '
        /^[ ]*```/ { fence = !fence }
        !fence && /^## / { on = (index($0, h) == 1) }
        on { print }
    ' "$1" | tr '\n' ' ' | tr -s ' '
}

# need <text> <fixed-string> <message>
# Prints <message> when <text> does not have <fixed-string>.
need() {
    case "$1" in *"$2"*) ;; *) echo "$3" ;; esac
}

# line_of <file> <regex>: the number of the first line that matches.
line_of() { grep -nE -- "$2" "$1" | head -1 | cut -d: -f1; }

# bad_frame <file>: the frontmatter, the step order, and the scripts.
bad_frame() {
    local steps script old
    [ "$(awk '/^---$/ { n++; next } n == 1' "$1" | grep '^model:')" = 'model: sonnet' ] ||
        echo "does not declare one model: sonnet"
    steps=$(grep -oE '^## Step [0-9]+' "$1" | grep -oE '[0-9]+' | tr '\n' ' ')
    [ "$steps" = '0 1 2 3 4 5 6 7 8 9 ' ] || echo "the steps are: $steps"
    for script in flow-commit-push-pr flow-verify-ci-review flow-fetch-pr-findings \
        flow-check-required-checks; do
        grep -qE "^ *$script( |\$)" "$1" || echo "does not run $script"
    done
    for old in commit-push-pr address-pr-comments finish-issue; do
        ! grep -qF "/flow:$old" "$1" || echo "names /flow:$old"
    done
}

# bad_merge <file>: the approval, the merge, and the ready call.
bad_merge() {
    local ask ready merge text
    ask=$(line_of "$1" '^\*\*Question 2, always\.\*\*')
    ready=$(line_of "$1" '^gh pr ready ')
    merge=$(line_of "$1" '^gh pr merge ')
    if [ -z "$ask" ] || [ -z "$ready" ] || [ -z "$merge" ]; then
        echo "no merge question, gh pr ready, or gh pr merge"
        return
    fi
    [ "$(grep -cE '^ *gh pr merge ' "$1")" = 1 ] || echo "more than one gh pr merge"
    [ "$(grep -cE '^ *gh pr ready ' "$1")" = 1 ] || echo "more than one gh pr ready"
    [ "$ask" -lt "$merge" ] || echo "the merge comes before the approval"
    [ "$ask" -lt "$ready" ] || echo "gh pr ready comes before the approval"
    sed -n "${merge}p" "$1" | grep -qF -- '--match-head-commit <reviewed-sha>' ||
        echo "the merge does not name the reviewed commit"
    sed -n "${merge}p" "$1" | grep -qF -- '--squash --delete-branch' ||
        echo "the merge is not a squash merge that deletes the branch"
    text=$(section "$1" '## Step 4:')
    need "$text" 'If it is not the output of `git rev-parse HEAD`, another push moved the PR. Stop.' \
        "Step 4 accepts a head that another push moved"
    text=$(section "$1" '## Step 6:')
    need "$text" "grep -qE '^\\*\\*Risk flag:\\*\\* no(" "Step 6 does not read the risk flag"
    need "$text" 'the user must review the diff before the merge' "Step 6 lets an unknown risk flag pass"
    need "$text" 'Always ask, in each repo.' "Step 6 does not always ask"
    need "$text" 'with one AskUserQuestion call' "Step 6 does not use one AskUserQuestion call"
    need "$text" 'The options are `Merge` and `Stop`.' "Step 6 has no Merge and Stop options"
    need "$text" '`I reviewed the diff. Merge`' "Step 6 has no diff-review option for a risk flag"
    need "$text" 'the merge answer is void' "Step 6 keeps the approval after a code change"
    text=$(section "$1" '## Step 7:')
    need "$text" 'only when the user approved the merge in Step 6 of this run' "Step 7 does not need the approval"
}

# bad_one_wait <file>: no second push and no second wait on a clean PR.
bad_one_wait() {
    local docs push text
    docs=$(line_of "$1" '^4\. \*\*Documentation\.\*\*')
    push=$(line_of "$1" '^ *flow-commit-push-pr ')
    [ "${docs:-9999}" -lt "${push:-0}" ] || echo "the documentation check does not come before the push"
    text=$(section "$1" '## Step 5:')
    need "$text" '**No open Blocking item.** Make no commit and no push.' "Step 5 can push with no Blocking item"
    text=$(section "$1" '## Step 6:')
    need "$text" 'Step 8 writes the ledger line after the merge' "a ledger item needs a push before the merge"
    ! printf '%s' "$text" | grep -qF '`Fix now`' || echo "Step 6 offers Fix now"
    text=$(section "$1" '## Step 7:')
    need "$text" 'Do not wait for it.' "Step 7 waits for the second review run"
}

# bad_stops <file>: a failed check or an open finding stops the command.
bad_stops() {
    local text
    need "$(tr '\n' ' ' < "$1")" '**Stop** means: do not merge, name the cause' "Stop does not mean: no merge, name the cause"
    text=$(section "$1" '## Step 4:')
    need "$text" 'could not check. Stop.' "Step 4 goes on when the review could not be checked"
    need "$text" 'gh pr checks <pr-number> --repo <repo> --watch' "Step 4 does not wait for the checks"
    need "$text" 'Every check that the command lists must pass' "Step 4 does not need every check"
    need "$text" 'If a check failed, go to Step 5.' "Step 4 ignores a failed check"
    need "$text" 'this run did not run its command on the code of `<reviewed-sha>`, run it now, as in Step 2, items 2 and 3.' \
        "Step 4 can reach the merge with no issue checks"
    need "$text" 'on the code of `<reviewed-sha>`, do it now. A push by hand' \
        "Step 4 can reach the merge with a stale risk flag"
    text=$(section "$1" '## Step 8:')
    # The check must be next to the push: a rerun can skip the earlier parts.
    need "$text" 'Before each push, also on a rerun, list the commits that the push sends.' \
        "Step 8 can push a local commit that no review saw"
    [ "$(line_of "$1" '^ *git log --format=%s origin/<base-branch>')" -lt \
        "$(line_of "$1" '^ *git push origin <base-branch>')" ] 2>/dev/null ||
        echo "Step 8 does not list the commits before the push"
    text=$(section "$1" '## PR body records')
    need "$text" 'With or without a plan, set the risk flag again' \
        "a PR with no plan keeps a stale risk flag"
    text=$(section "$1" '## Step 5:')
    need "$text" 'stop. Name the check and the cause.' "Step 5 does not name a failed check"
    need "$text" 'If a Blocking item is still open after the second round, stop. Name each open item.' \
        "Step 5 does not stop on an open Blocking item"
    need "$text" 'Also post one PR comment' "Step 5 does not tell the CI review about a false positive"
    need "$text" 'Only these sources can give a Blocking item' "Step 5 fixes a finding from any author"
    need "$text" 'is `OWNER`, `MEMBER`, or `COLLABORATOR`.' "Step 5 does not limit Blocking to trusted authors"
    need "$text" 'Put each other comment in Informational' "Step 5 does not make another author Informational"
    need "$text" 'It is not "no findings".' "Step 5 reads a failed fetch as a clean PR"
}

# bad_resume <file>: one row for each PR state.
bad_resume() {
    local text row
    text=$(section "$1" '## Step 1:')
    need "$text" 'select(.isCrossRepository | not)' "Step 1 can use a PR from a fork"
    need "$text" 'stop unless it is `main` or matches `^milestone/[A-Za-z0-9._-]+$`' "Step 1 takes a base branch that is not safe in a shell"
    need "$text" '--state all' "Step 1 does not list PRs of every state"
    need "$text" '(issue|bug|feature)/<issue-number>-' "Step 1 PR filter does not accept the legacy branch names"
    need "$text" 'The legacy names `bug/<number>-*`' "Step 1 does not name bug/ and feature/ as legacy"
    for row in '| No PR | Step 2 |' 'The script in Step 3 reuses the PR |' \
        '| Open PR, nothing to push | Step 4 |' '| Merged PR | Step 8.' \
        '| Closed PR that did not merge, and no open PR | Stop.'; do
        need "$text" "$row" "Step 1 has no row: $row"
    done
}

# bad_close <file>: the risk flag count, the combine group, and the delete.
bad_close() {
    local text
    text=$(section "$1" '## Step 6:')
    need "$text" 'exits `0` and the second prints `1`' "Step 6 accepts a second risk flag line"
    text=$(section "$1" '## PR body records')
    need "$text" 'if the edit that changes the risk flag to `yes` fails, stop.' "a failed risk flag edit goes on"
    text=$(section "$1" '## Step 8:')
    need "$text" "grep -E '^\*\*Combine group:\*\* combined with' <plan-file>" "Step 8 does not read the group from the plan"
    need "$text" '[ "$(git rev-parse "refs/heads/<issue-branch>")" = "$merged" ]' "Step 8 deletes a branch that is not at the merged head"
}

# bad_review_commit <file>: review-pr Step 0.5 commits, then checks again.
bad_review_commit() {
    local text
    text=$(section "$1" '## Step 0.5:')
    need "$text" '`commit-commands:commit` skill through the Skill tool' "Step 0.5 does not run the commit skill"
    need "$text" 'on an `issue/` branch, or a legacy `bug/` or `feature/`' "Step 0.5 does not limit the branch"
    need "$text" 'Then run `git status --porcelain` again.' "Step 0.5 does not check the status again"
    need "$text" 'on any other branch** — stop' "Step 0.5 does not stop on another branch"
}

# check <label> <function> <file>
check() {
    local out
    if [ ! -f "$3" ]; then
        fail "$1" "no file at $3"
        return
    fi
    out=$("$2" "$3")
    if [ -z "$out" ]; then pass "$1"; else fail "$1" "$out"; fi
}

check "one model, the steps in order, and each script" bad_frame "$SHIP"
check "the approval comes before gh pr ready and the merge" bad_merge "$SHIP"
check "a clean PR has one push and one wait" bad_one_wait "$SHIP"
check "a failed check or an open Blocking finding stops the command" bad_stops "$SHIP"
check "a second run continues from the PR state" bad_resume "$SHIP"
check "the risk flag, the combine group, and the branch delete" bad_close "$SHIP"
check "review-pr Step 0.5 commits uncommitted work" bad_review_commit "$REVIEW"

# --- Fixtures: each check can fail ---

TMPROOT=$(mktemp -d)

# expect_fail <label> <function> <file> <sed-script> <want>
# Edits a copy of <file>. Passes when <function> prints <want>.
expect_fail() {
    local out
    sed -E "$4" "$3" > "$TMPROOT/copy.md"
    if cmp -s "$3" "$TMPROOT/copy.md"; then
        fail "$1" "the sed script changed nothing"
        return
    fi
    out=$("$2" "$TMPROOT/copy.md")
    if printf '%s\n' "$out" | grep -qF -- "$5"; then
        pass "$1"
    else
        fail "$1" "want: $5" "got: $out"
    fi
}

expect_fail "another model fails" bad_frame "$SHIP" 's/^model: sonnet$/model: opus/' 'model: sonnet'
expect_fail "a missing step fails" bad_frame "$SHIP" '/^## Step 7:/d' 'the steps are'
expect_fail "a missing script call fails" bad_frame "$SHIP" '/^ *flow-check-required-checks /d' 'does not run flow-check-required-checks'
expect_fail "a hand-off to an old command fails" bad_frame "$SHIP" 's/^Write terse status lines\.$/Type \/flow:finish-issue./' 'names /flow:finish-issue'
expect_fail "an early gh pr ready fails" bad_merge "$SHIP" 's/^flow-fetch-pr-findings <pr-number>$/gh pr ready 1/' 'gh pr ready comes before the approval'
expect_fail "an early merge fails" bad_merge "$SHIP" 's/^flow-fetch-pr-findings <pr-number>$/gh pr merge 1/' 'the merge comes before the approval'
expect_fail "a merge of any commit fails" bad_merge "$SHIP" 's/ --match-head-commit <reviewed-sha>//' 'does not name the reviewed commit'
expect_fail "a merge commit fails" bad_merge "$SHIP" 's/ --squash --delete-branch/ --merge/' 'not a squash merge'
expect_fail "a missing risk flag check fails" bad_merge "$SHIP" '/^grep -qE .*Risk flag/d' 'does not read the risk flag'
expect_fail "no approval rule fails" bad_merge "$SHIP" 's/^Always ask, in each repo\./Ask when needed./' 'does not always ask'
expect_fail "a push with no Blocking item fails" bad_one_wait "$SHIP" 's/Make no commit and no push\./Push again./' 'can push with no Blocking item'
expect_fail "a documentation check after the push fails" bad_one_wait "$SHIP" 's/^4\. \*\*Documentation\.\*\*/4. Docs./' 'documentation check does not come before'
expect_fail "a Fix now option fails" bad_one_wait "$SHIP" 's/^\| Any other item \| /&`Fix now`, /' 'offers Fix now'
expect_fail "a wait for the second review run fails" bad_one_wait "$SHIP" 's/Do not wait for it\./Wait for it./' 'waits for the second review run'
expect_fail "no stop after two rounds fails" bad_stops "$SHIP" 's/still open after the second round/open/' 'does not stop on an open Blocking item'
expect_fail "a stop with no cause fails" bad_stops "$SHIP" 's/do not merge, name the cause/do not merge/' 'name the cause'
expect_fail "a false positive with no PR comment fails" bad_stops "$SHIP" 's/Also post one PR comment/Go on/' 'about a false positive'
expect_fail "a rerun with no issue checks fails" bad_stops "$SHIP" 's/run it now, as in Step 2, items 2 and 3\./skip it./' 'no issue checks'
expect_fail "a Blocking item from any author fails" bad_stops "$SHIP" 's/is `OWNER`, `MEMBER`, or `COLLABORATOR`\./is anyone./' 'trusted authors'
expect_fail "another author as Blocking fails" bad_stops "$SHIP" 's/Put each other comment in/Put each comment in/' 'another author Informational'
expect_fail "a stale risk flag fails" bad_stops "$SHIP" 's/do it now\. A push by hand/go on. A push by hand/' 'stale risk flag'
expect_fail "a push of a local commit fails" bad_stops "$SHIP" '/git log --format=%s origin/d' 'does not list the commits before the push'
expect_fail "a risk flag that needs a plan fails" bad_stops "$SHIP" 's/^or without a plan, set the risk flag/or else set the risk flag/; s/plan, replace the bullets under `## Delta from plan` by the Step 3 rule. With$/plan, replace the bullets. Only/' 'no plan keeps a stale risk flag'
expect_fail "an unsafe base branch fails" bad_resume "$SHIP" 's/stop unless it is `main`/go on if it is `main`/' 'not safe in a shell'
expect_fail "a PR from a fork fails" bad_resume "$SHIP" 's/select\(\.isCrossRepository \| not\) \| //' 'PR from a fork'
expect_fail "a missing PR state fails" bad_resume "$SHIP" '/^   \| Merged PR \|/d' 'no row: | Merged PR'
expect_fail "a second risk flag line fails" bad_close "$SHIP" 's/and the second prints `1`/and go on/' 'second risk flag line'
expect_fail "a failed risk flag edit that goes on fails" bad_close "$SHIP" 's/to `yes` fails,$/to `yes` works,/' 'failed risk flag edit goes on'
expect_fail "no combine group from the plan fails" bad_close "$SHIP" '/combined with. <plan-file>/d' 'group from the plan'
expect_fail "a delete with unpushed commits fails" bad_close "$SHIP" 's/ && \[ "\$\(git rev-parse .*= "\$merged" \]//' 'not at the merged head'
expect_fail "review-pr with no commit skill fails" bad_review_commit "$REVIEW" 's/`commit-commands:commit` skill/`commit` text/' 'does not run the commit skill'

harness_report
