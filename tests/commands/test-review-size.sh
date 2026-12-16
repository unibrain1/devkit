#!/bin/bash
#
# Tests that the review is sized to the diff and that the simplify pass runs
# only on request. The rules are phrase checks on the text of the two
# commands and the workflow skill. They cannot check what a model does at
# run time.
#
# The test checks that:
#   - both commands call `flow-review-fingerprint --size`.
#   - the two commands, SKILL.md and review.md do not state the number of the
#     size limit.
#   - both commands limit the small round to 3 lanes, in one lane order, and
#     run `flow:security-reviewer` at each size.
#   - review-pr.md has the case "same fingerprint, small: no agents" and the
#     text-only case, and an old plan never counts as a text-only edit.
#   - review-pr.md gives the code reviewer the acceptance criteria.
#   - execute-plan.md stamps two lines and keeps both after a text-only edit.
#   - review.md describes the size rule.
#   - execute-plan.md Step 6.8 runs only on request. `all` leaves out
#     `simplify`. The argument `simplify` runs it.
#   - no command, agent, or skill file says that the simplify pass always runs.
#   - a failed script means a full review, and a run with named aspects
#     writes no stamp.
#   - the spec lane does not repeat the small round.
#
# Prove each test can fail: the test copies plugins/flow to a temp folder,
# breaks one rule in the copy, and expects the rule check to report that
# rule. The mutation cases are the break-it check.
#
# ROOT points the test at a copy of the repo.
#
# Usage: bash tests/commands/test-review-size.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"

TMP=$(mktemp -d)
cleanup() { rm -rf "$TMP"; }

# flat <file>
# Prints <file> on one line with single spaces, so that a phrase can wrap.
flat() {
    tr '\n' ' ' < "$1" | tr -s ' '
}

# rule_failures <plugin-dir>
# Prints one line for each rule that the text under <plugin-dir> breaks.
# Prints nothing when every rule holds.
rule_failures() {
    local plugin="$1"
    local exec_file="$plugin/commands/execute-plan.md"
    local review_file="$plugin/commands/review-pr.md"
    local skill_file="$plugin/skills/workflow/SKILL.md"
    local refs_file="$plugin/skills/workflow/references/review.md"
    local exec_flat review_flat refs_flat step68 f text

    exec_flat=$(flat "$exec_file")
    review_flat=$(flat "$review_file")
    refs_flat=$(flat "$refs_file")
    step68=$(awk '/^### Step 6\.8/ { on = 1; print; next } on && /^### / { exit } on' "$exec_file" | tr '\n' ' ' | tr -s ' ')

    # need <rule> <text> <fixed-string>...
    need() {
        local rule="$1" hay="$2" want
        shift 2
        for want in "$@"; do
            case "$hay" in *"$want"*) ;; *) echo "$rule: missing: $want" ;; esac
        done
    }

    need size-call "$exec_flat" 'Run `flow-review-fingerprint --size <base-ref>` (the base'
    need size-call "$review_flat" 'flow-review-fingerprint --size "origin/$BASE"'

    for f in "$exec_file" "$review_file" "$skill_file" "$refs_file"; do
        text=$(flat "$f")
        if printf '%s\n' "$text" | grep -qiE '(limit|below|under|than)[^.|]{0,30}[^0-9A-Za-z](50|fifty)([^0-9A-Za-z]|$)|(^|[^0-9A-Za-z])(50|fifty) (changed |code )?lines'; then
            echo "no-limit-number: $(basename "$f") states the number of the limit"
        fi
    done

    need small-round-3-lanes "$exec_flat" 'run at most 3 lanes'
    need small-round-3-lanes "$review_flat" 'The small round: at most 3 lanes'
    need small-round-3-lanes "$refs_flat" '`small`: at most 3 lanes'
    need lane-order "$exec_flat" '`flow:silent-failure-hunter`, `flow:pr-test-analyzer`, and `flow:comment-analyzer`, in this order'
    need lane-order "$refs_flat" '`flow:silent-failure-hunter`, `flow:pr-test-analyzer`, and `flow:comment-analyzer`, to fill the places that are left'
    need lane-order "$review_flat" '"One review round"'

    need security-both-sizes "$exec_flat" \
        'The security rule, at both sizes' '`security: yes`' \
        'You see a change to forms, database queries, or auth' \
        '`security: no` never stops the reviewer'
    need security-both-sizes "$refs_flat" \
        'The security rule holds at both sizes' \
        'or when the diff changes forms, queries, or auth' \
        '`security: no` never stops the reviewer'
    need security-both-sizes "$review_flat" '`security` | `flow:security-reviewer`'

    need same-fingerprint-small "$review_flat" \
        '`review: small`, and the stamp names `code-reviewer` | None, because'
    need security-after-fix "$exec_flat" \
        'If the security rule applies after a fix, and `flow:security-reviewer` did not see the final diff, run it before you record the fingerprint'
    need security-after-fix "$review_flat" \
        '`review:` and `security:` lines' \
        'If the security rule applies, or the script exits non-zero, also run `flow:security-reviewer` on the same diff as `flow:code-reviewer`' \
        'One exception: run `flow:security-reviewer` when the security rule applies and the stamp does not name it' \
        'When the diff is `small`, also `flow:security-reviewer`, if the security rule applies and the stamp does not name it'
    need security-after-fix "$refs_flat" \
        'One exception: `flow:security-reviewer` runs when the security rule applies and the stamp does not name it'
    need same-fingerprint-full "$review_flat" \
        '`review: full` | Each applicable lane that the stamp does not name'
    need same-fingerprint-full "$refs_flat" \
        'Same fingerprint and `full`: it runs only the applicable lanes that the stamp does not name'
    need not-in-both "$refs_flat" 'in `/flow:execute-plan` or in `/flow:review-pr`, not in both'
    need fallback-full "$exec_flat" 'exits non-zero, treat the diff as `full`'
    need fallback-full "$review_flat" 'exits non-zero, treat the diff as `full`'
    need fallback-full "$refs_flat" 'If the script fails, treat the diff as `full`'
    need docs-only-small "$refs_flat" 'A diff of tests or Markdown docs only is always `small`'
    need no-second-spec "$review_flat" \
        'the diff is `full` or `$ARGUMENTS` names `spec`' \
        'Do not run it on a small diff' \
        'Do not run it when the stamp names `spec`'
    need no-second-spec "$refs_flat" 'No separate `spec` lane runs'
    need no-partial-stamp "$review_flat" 'A run with named aspects never writes the stamp'
    need text-only-case "$review_flat" \
        '(a text-only edit), and the stamp names `code-reviewer` | `flow:code-reviewer` on the full branch diff' \
        'also each applicable lane that the stamp does not name, `spec` included' \
        'never counts as a text-only edit'

    need criteria-for-code-reviewer "$review_flat" \
        'add the acceptance criteria of every issue of the branch to the `flow:code-reviewer` prompt'
    need criteria-for-code-reviewer "$exec_flat" \
        'Give it the acceptance criteria of every issue in the plan'

    need two-line-stamp "$exec_flat" 'Code fingerprint: <code-fingerprint hash>' \
        '`security-reviewer` | Step 7 | `security`' \
        'Only `/flow:review-pr` stamps `spec`' \
        'After a text-only change, keep both lines'
    need two-line-stamp "$review_flat" 'Code fingerprint: <code-fingerprint hash>' \
        '`security-reviewer` | `security`' \
        'Write or replace both lines'

    need size-rule-described "$refs_flat" \
        '`flow-review-fingerprint --size` prints `review: small` or `review: full`' \
        'The script holds the size limit and counts the lines'

    need simplify-on-request "$step68" \
        'Run this step only when the user asked for the simplify pass for this issue in this conversation' \
        'Otherwise go to Step 7' \
        'Do not list this step as skipped'
    need simplify-on-request "$exec_flat" 'Add a task for the simplify pass only when the user asked for it'
    need simplify-on-request "$review_flat" \
        'every applicable aspect except `simplify`' \
        'Only the argument `simplify` runs that lane' \
        'Do not write the stamp'
    need simplify-on-request "$(flat "$skill_file")" 'The `/simplify` pass runs only when the user asks for it'
    need simplify-on-request "$refs_flat" 'The `/simplify` pass runs only when the user asks for it'

    for f in "$plugin"/commands/*.md "$plugin"/agents/*.md "$plugin"/skills/*/SKILL.md "$plugin"/skills/*/references/*.md; do
        text=$(flat "$f")
        if printf '%s\n' "$text" | grep -qiE '(always|every time|each time)[^.]{0,60}simplif|simplif[^.]{0,60}(always|every time|each time)|runs the `?/simplify`? pass[^.]{0,3}(itself|first|runs one)'; then
            echo "no-simplify-always: $(basename "$f") says that the simplify pass always runs"
        fi
    done
}

# mutate <plugin-dir> <file under plugin-dir> <old> <new>
# Replaces the text <old> with <new> in one file. A space in <old> matches
# any run of white space, so that a phrase can wrap. Fails when <old> is
# absent, so a stale mutation cannot pass by doing nothing.
mutate() {
    python3 -I - "$1/$2" "$3" "$4" <<'PY'
import re, sys
path, old, new = sys.argv[1:4]
text = open(path).read()
pattern = r"\s+".join(re.escape(w) for w in old.split(" "))
result, count = re.subn(pattern, lambda m: new, text, count=1)
if count != 1:
    sys.exit("mutation text not found: " + old)
open(path, "w").write(result)
PY
}

# expect_rule_fails <label> <rule> <file> <old> <new>
# Breaks one rule in a copy and expects rule_failures to name that rule.
expect_rule_fails() {
    local label="$1" rule="$2" dir out
    dir=$(mktemp -d "$TMP/copy.XXXXXX")
    cp -R "$ROOT/plugins/flow/." "$dir/"
    if ! mutate "$dir" "$3" "$4" "$5" 2> "$dir/mutate.err"; then
        fail "$label" "$(cat "$dir/mutate.err")"
        return
    fi
    out=$(rule_failures "$dir")
    if printf '%s\n' "$out" | grep -q "^$rule:"; then
        pass "$label"
    else
        fail "$label" "rule $rule did not fail on the changed copy"
    fi
}

real=$(rule_failures "$ROOT/plugins/flow")
if [ -z "$real" ]; then
    pass "the commands and the skill hold every review-size rule"
else
    fail "the commands and the skill hold every review-size rule" "$real"
fi

EXEC=commands/execute-plan.md
REVIEW=commands/review-pr.md
REFS=skills/workflow/references/review.md

expect_rule_fails "a command that drops --size fails" size-call \
    "$EXEC" 'Run `flow-review-fingerprint --size <base-ref>` (the base' 'Run `flow-review-fingerprint <base-ref>` (the base'
expect_rule_fails "a stated size limit fails" no-limit-number \
    "$REFS" 'The script holds the size limit' 'The size limit is 50 lines. The script holds the size limit'
expect_rule_fails "a small round of 4 lanes fails" small-round-3-lanes \
    "$REVIEW" 'The small round: at most 3 lanes' 'The small round: at most 4 lanes'
expect_rule_fails "a changed lane order fails" lane-order \
    "$EXEC" '`flow:pr-test-analyzer`, and `flow:comment-analyzer`, in this order' '`flow:comment-analyzer`, and `flow:pr-test-analyzer`, in this order'
expect_rule_fails "a security reviewer that a no can stop fails (execute-plan)" security-both-sizes \
    "$EXEC" '`security: no` never stops the reviewer.' '`security: no` stops the reviewer.'
expect_rule_fails "a security rule with no auth case fails (review.md)" security-both-sizes \
    "$REFS" 'or when the diff changes forms, queries, or auth' 'or when the diff changes forms'
expect_rule_fails "no security aspect in review-pr fails" security-both-sizes \
    "$REVIEW" '| `security` | `flow:security-reviewer` |' '| `security` | `flow:other` |'
expect_rule_fails "agents on a same-fingerprint small diff fail" same-fingerprint-small \
    "$REVIEW" 'None, because the round ran already.' 'All lanes.'
expect_rule_fails "an old plan that counts as a text-only edit fails" text-only-case \
    "$REVIEW" 'never counts as a text-only edit' 'counts as a text-only edit'
expect_rule_fails "a code reviewer with no criteria fails" criteria-for-code-reviewer \
    "$REVIEW" 'add the acceptance criteria of every issue of the branch to the `flow:code-reviewer` prompt' 'add nothing to the `flow:code-reviewer` prompt'
expect_rule_fails "a stamp that is deleted after a text-only edit fails" two-line-stamp \
    "$EXEC" 'After a text-only change, keep both lines' 'After a text-only change, delete both lines'
expect_rule_fails "a review.md with no size rule fails" size-rule-described \
    "$REFS" 'The script holds the size limit and counts the lines.' ''
expect_rule_fails "a Step 6.8 that always runs fails" simplify-on-request \
    "$EXEC" 'Run this step only when the user asked for the simplify pass for this issue in this conversation.' 'Run this step.'
expect_rule_fails "an all aspect that includes simplify fails" simplify-on-request \
    "$REVIEW" 'every applicable aspect except `simplify`' 'every applicable aspect'
expect_rule_fails "a skill that says simplify always runs fails" no-simplify-always \
    skills/workflow/SKILL.md '## Hand-offs between commands' 'The simplify pass always runs.

## Hand-offs between commands'

expect_rule_fails "a fix with no security review fails (execute-plan)" security-after-fix \
    "$EXEC" 'If the security rule applies after a fix,' 'If you want,'
expect_rule_fails "a stamp with no security review fails (review-pr)" security-after-fix \
    "$REVIEW" 'One exception: run `flow:security-reviewer` when the security rule applies and the stamp does not name it' ''
expect_rule_fails "a Step 6 fix with no security review fails (review-pr)" security-after-fix \
    "$REVIEW" 'If the security rule applies, or the script exits non-zero, also run' 'If you want, also run'
expect_rule_fails "a text-only edit with no security review fails" security-after-fix \
    "$REVIEW" 'When the diff is `small`, also `flow:security-reviewer`' 'When the diff is `small`, only `flow:code-reviewer`'
expect_rule_fails "a same-fingerprint full diff that runs all lanes fails" same-fingerprint-full \
    "$REVIEW" '`review: full` | Each applicable lane that the stamp does not name' '`review: full` | Each applicable lane'
expect_rule_fails "a round in both commands fails" not-in-both \
    "$REFS" 'or in `/flow:review-pr`, not in both' 'and in `/flow:review-pr`'
expect_rule_fails "no fallback to a full review fails (execute-plan)" fallback-full \
    "$EXEC" 'treat the diff as `full`' 'go on'
expect_rule_fails "no fallback to a full review fails (review-pr)" fallback-full \
    "$REVIEW" 'treat the diff as `full`' 'go on'
expect_rule_fails "a docs-only diff that is not small fails" docs-only-small \
    "$REFS" 'A diff of tests or Markdown docs only is always `small`.' ''
expect_rule_fails "a spec lane on a small diff fails" no-second-spec \
    "$REVIEW" 'Do not run it on a small diff' 'Run it on a small diff'
expect_rule_fails "a text-only edit that drops an unclean lane fails" text-only-case \
    "$REVIEW" ', also each applicable lane that the stamp does not name, `spec` included' ''
expect_rule_fails "a stamp from a run with named aspects fails" no-partial-stamp \
    "$REVIEW" 'A run with named aspects never writes the stamp' 'A run with named aspects writes the stamp'
expect_rule_fails "a build.md that runs the simplify pass fails" no-simplify-always \
    skills/workflow/references/build.md 'runs one review round' 'runs the `/simplify` pass, runs one review round'

harness_report
