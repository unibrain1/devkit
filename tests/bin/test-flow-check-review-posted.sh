#!/bin/bash
#
# Regression test for flow-check-review-posted (#2314, #2506).
#
# The script counts the review verdicts for the head commit of a PR, on all
# pages of the PR comments. A comment counts only when the author is
# github-actions[bot], the last line of the body is a verdict line, and the
# SHA in the verdict is the head commit:
#
#   <!-- claude-review-verdict sha=<40 hex> blocking=<n> important=<n> run=<id> attempt=<n> -->
#
# The run attempt that the line names must be a run of the caller workflow,
# with a successful step "Verdict sha=<sha> blocking=<n> important=<n>"
# (issue #89). The stub serves the run fixtures from STUB_RUNS_DIR.
#
# The script keeps an exit-code contract: exit 0 with a count on stdout, or
# exit 1 with nothing on stdout when a gh call fails.
#
# HERMETIC: the shared stub in lib/gh-stub.sh goes first on PATH. It runs the
# real jq filter of the script on fixture JSON, once for each page, as real
# gh does with --paginate. It reads page 2 only with --paginate. No network
# and no real gh.
#
# Environment (optional): CHECK_POSTED_SCRIPT points the test at another copy
# of the script. The proof that a case can fail uses it with the file of
# origin/main.
#
# Usage: bash tests/bin/test-flow-check-review-posted.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"
# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/gh-stub.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
CHECK_SCRIPT="${CHECK_POSTED_SCRIPT:-$REAL_REPO/plugins/flow/bin/flow-check-review-posted}"
if [ ! -x "$CHECK_SCRIPT" ]; then
    echo "FAIL: $CHECK_SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1

STUBDIR="$TMPROOT/bin"
gh_stub_install "$STUBDIR" || exit 1

# --- Fixtures ----------------------------------------------------------------
# H1 is the head commit of the PR. H0 is an older commit of the same PR.
H1="9fceb02d0ae598e95dc970b74767f19372d61af8"
H0="3b18e512dba79e4c8300dd08aeb7f61b7a4f5da9"
BOT="github-actions[bot]"
T1="2026-10-20T10:00:00Z"
T2="2026-10-20T11:00:00Z"

# A fixture SHA with a wrong length would make the "old SHA" case pass for
# the wrong reason. So check the fixtures first.
if [ "${#H1}" -ne 40 ] || [ "${#H0}" -ne 40 ]; then
    echo "FAIL: fixture SHAs must be 40 characters" >&2
    exit 1
fi

# The run fixtures (issue #89). A verdict counts only when the run attempt
# that it names is a run of the caller and has a successful Verdict step
# with the same values.
CALLER_PATH=".github/workflows/claude-code-review.yml"
STUB_RUNS_DIR="$TMPROOT/runs"
export STUB_RUNS_DIR

# verdict_line <sha> <blocking> <important> <run> <attempt>: the exact line.
verdict_line() {
    printf '<!-- claude-review-verdict sha=%s blocking=%s important=%s run=%s attempt=%s -->' \
        "$1" "$2" "$3" "$4" "$5"
}

# verdict <sha> <blocking> <important>: a verdict line that its run
# confirms. Each distinct verdict gets its own run of the caller, with a
# successful Verdict step of the same values.
verdict() {
    local run
    run="$(printf '%s %s %s' "$1" "$2" "$3" | cksum | cut -d' ' -f1)"
    gh_stub_run "$run" 1 "$CALLER_PATH" success \
        "Verdict sha=$1 blocking=$2 important=$3" "Gate" > /dev/null 2>&1
    verdict_line "$1" "$2" "$3" "$run" 1
}

# review_body <verdict line>: a rendered review with the verdict as last line.
# It keeps a Strengths heading, as the old format had. So a case that expects
# "does not count" cannot pass only because the heading is missing.
review_body() {
    printf '%s\n\n### Strengths\n- The tests cover the change.\n\n### Notes\n- **Naming** (app/Car.php:12) — Consider a clearer name.\n\n%s\n' \
        'The change is small.' "$1"
}

# comment <id> <created_at> <login> <body>: one issue comment as GitHub sends it.
comment() {
    jq -cn --argjson id "$1" --arg created "$2" --arg login "$3" --arg body "$4" \
        '{id: $id, created_at: $created, updated_at: $created,
          user: {login: $login, type: "Bot"}, body: $body}'
}

# write_page <file> <comment-json>...: a page of comments as a JSON array.
write_page() {
    local file="$1"
    shift
    if [ "$#" -eq 0 ]; then
        echo '[]' > "$file"
    else
        printf '%s\n' "$@" | jq -s '.' > "$file"
    fi
}

printf '{"headRefOid": "%s"}\n' "$H1" > "$TMPROOT/pr.json"
STUB_PR_JSON="$TMPROOT/pr.json"
STUB_LOG="$TMPROOT/gh.log"
export STUB_PR_JSON STUB_LOG

# run_count <page1-file> [<page2-file>]: run the script on the fixtures. The
# script sends stdout to $TMPROOT/out and stderr to $TMPROOT/err.
run_count() {
    unset STUB_COMMENTS STUB_PAGE1 STUB_PAGE2
    STUB_PAGE1="$1"
    [ -n "${2:-}" ] && STUB_PAGE2="$2"
    export STUB_PAGE1
    [ -n "${2:-}" ] && export STUB_PAGE2
    : > "$STUB_LOG"
    PATH="$STUBDIR:$PATH" "$CHECK_SCRIPT" 1 > "$TMPROOT/out" 2> "$TMPROOT/err"
}

GOOD_H1="$(comment 101 "$T1" "$BOT" "$(review_body "$(verdict "$H1" 0 0)")")"
GOOD_H1_B="$(comment 102 "$T2" "$BOT" "$(review_body "$(verdict "$H1" 1 2)")")"

# --- C1: two verdicts for the head -> prints 2 -------------------------------
write_page "$TMPROOT/c1.json" "$GOOD_H1" "$GOOD_H1_B"
run_count "$TMPROOT/c1.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
if [ "$S" -eq 0 ] && [ "$OUT" = "2" ]; then
    pass "C1: two verdicts for the head -> prints 2, exit 0"
else
    fail "C1: two verdicts for the head -> prints 2, exit 0" \
        "exit: $S (want 0)" "stdout: [$OUT] (want [2])" "stderr: [$(cat "$TMPROOT/err")]"
fi

# --- C2: a verdict for an older SHA only -> prints 0 -------------------------
write_page "$TMPROOT/c2.json" "$(comment 101 "$T1" "$BOT" "$(review_body "$(verdict "$H0" 0 0)")")"
run_count "$TMPROOT/c2.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
if [ "$S" -eq 0 ] && [ "$OUT" = "0" ]; then
    pass "C2: a verdict for an older SHA only -> prints 0, exit 0"
else
    fail "C2: a verdict for an older SHA only -> prints 0, exit 0" \
        "exit: $S (want 0)" "stdout: [$OUT] (want [0])"
fi

# --- C3: a verdict from a human or claude[bot] does not count ----------------
write_page "$TMPROOT/c3.json" \
    "$(comment 101 "$T1" "octocat" "$(review_body "$(verdict "$H1" 0 0)")")" \
    "$(comment 102 "$T1" "claude[bot]" "$(review_body "$(verdict "$H1" 0 0)")")" \
    "$(comment 103 "$T2" "github-actions-evil" "$(review_body "$(verdict "$H1" 0 0)")")"
run_count "$TMPROOT/c3.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
if [ "$S" -eq 0 ] && [ "$OUT" = "0" ]; then
    pass "C3: verdicts from a human, claude[bot] and a look-alike login -> prints 0"
else
    fail "C3: verdicts from a human, claude[bot] and a look-alike login -> prints 0" \
        "exit: $S (want 0)" "stdout: [$OUT] (want [0])"
fi

# --- C4: the verdict is not the last line -> prints 0 ------------------------
NOT_LAST="$(printf '%s\n\n%s\n\nThanks for reading.\n' 'Summary.' "$(verdict "$H1" 0 0)")"
write_page "$TMPROOT/c4.json" "$(comment 101 "$T1" "$BOT" "$NOT_LAST")"
run_count "$TMPROOT/c4.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
if [ "$S" -eq 0 ] && [ "$OUT" = "0" ]; then
    pass "C4: a verdict that is not the last line -> prints 0"
else
    fail "C4: a verdict that is not the last line -> prints 0" \
        "exit: $S (want 0)" "stdout: [$OUT] (want [0])"
fi

# --- C5: an old-format review -> prints 0 ------------------------------------
OLD_REVIEW="$(printf '### Strengths\nGood tests.\n\n### Blocking\n- None.\n\nClaude completed this review.\n')"
write_page "$TMPROOT/c5.json" "$(comment 101 "$T1" "$BOT" "$OLD_REVIEW")" \
    "$(comment 102 "$T2" "claude[bot]" "$OLD_REVIEW")"
run_count "$TMPROOT/c5.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
if [ "$S" -eq 0 ] && [ "$OUT" = "0" ]; then
    pass "C5: an old-format review (Strengths, Blocking, no verdict line) -> prints 0"
else
    fail "C5: an old-format review (Strengths, Blocking, no verdict line) -> prints 0" \
        "exit: $S (want 0)" "stdout: [$OUT] (want [0])"
fi

# --- C6: one verdict on each of two pages -> prints 2 ------------------------
# Without --paginate the script sees page 1 only and prints 1.
write_page "$TMPROOT/c6a.json" "$GOOD_H1"
write_page "$TMPROOT/c6b.json" "$GOOD_H1_B"
run_count "$TMPROOT/c6a.json" "$TMPROOT/c6b.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
if [ "$S" -eq 0 ] && [ "$OUT" = "2" ] && grep -q -- '--paginate' "$STUB_LOG"; then
    pass "C6: one verdict on each of two pages -> prints 2, exit 0"
else
    fail "C6: one verdict on each of two pages -> prints 2, exit 0" \
        "exit: $S (want 0)" "stdout: [$OUT] (want [2])"
fi

# The only verdict is on page 2 (a PR with more than 30 comments).
write_page "$TMPROOT/c6c.json" "$(comment 90 "$T1" "octocat" "A human comment.")"
run_count "$TMPROOT/c6c.json" "$TMPROOT/c6b.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
if [ "$S" -eq 0 ] && [ "$OUT" = "1" ]; then
    pass "C6b: the only verdict is on page 2 -> prints 1, exit 0"
else
    fail "C6b: the only verdict is on page 2 -> prints 1, exit 0" \
        "exit: $S (want 0)" "stdout: [$OUT] (want [1])"
fi

# --- C7: gh fails -> exit 1, nothing on stdout -------------------------------
write_page "$TMPROOT/c7.json" "$GOOD_H1"
STUB_GH_FAIL_PR_VIEW=1 run_count "$TMPROOT/c7.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
ERR="$(cat "$TMPROOT/err")"
if [ "$S" -eq 1 ] && [ -z "$OUT" ] && [[ "$ERR" == *"cannot verify"* ]]; then
    pass "C7: gh call fails -> exit 1, empty stdout, 'cannot verify' on stderr"
else
    fail "C7: gh call fails -> exit 1, empty stdout, 'cannot verify' on stderr" \
        "exit: $S (want 1)" "stdout: [$OUT] (want empty)" "stderr: [$ERR]"
fi

# --- C7b: flow-repo cannot resolve the repo -> exit 1, nothing on stdout ----
STUB_GH_FAIL_REPO_VIEW=1 run_count "$TMPROOT/c7.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
ERR="$(cat "$TMPROOT/err")"
if [ "$S" -eq 1 ] && [ -z "$OUT" ] && [[ "$ERR" == *"flow-repo"* ]]; then
    pass "C7b: a repo that gh cannot resolve -> exit 1, empty stdout"
else
    fail "C7b: a repo that gh cannot resolve -> exit 1, empty stdout" \
        "exit: $S (want 1)" "stdout: [$OUT] (want empty)" "stderr: [$ERR]"
fi

# --- C8: the head lookup fails -> exit 1, nothing on stdout ------------------
STUB_GH_FAIL_PR_VIEW=1 run_count "$TMPROOT/c7.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
ERR="$(cat "$TMPROOT/err")"
printf '{"headRefOid": ""}\n' > "$TMPROOT/pr-empty.json"
STUB_PR_JSON="$TMPROOT/pr-empty.json" run_count "$TMPROOT/c7.json"; S_EMPTY=$?
OUT_EMPTY="$(cat "$TMPROOT/out")"
if [ "$S" -eq 1 ] && [ -z "$OUT" ] && [[ "$ERR" == *"head commit"* ]] \
    && [ "$S_EMPTY" -eq 1 ] && [ -z "$OUT_EMPTY" ]; then
    pass "C8: head lookup fails, or the head SHA is empty -> exit 1, empty stdout"
else
    fail "C8: head lookup fails, or the head SHA is empty -> exit 1, empty stdout" \
        "exits: $S $S_EMPTY (want 1 1)" "stdout: [$OUT] [$OUT_EMPTY] (want empty)" "stderr: [$ERR]"
fi

# --- Issue #89: a verdict line that its run does not confirm ---------------
# Each workflow that posts with GITHUB_TOKEN posts as github-actions[bot]. So
# a forged line has the right author, the right shape and the head SHA. Only
# the run check stops it.

# assert_count <label> <want count> [<stderr text>]: the last run_count
# exited 0 and printed <want count>. With a third argument, stderr has it.
assert_count() {
    local out err s="$S"
    out="$(cat "$TMPROOT/out")"
    err="$(cat "$TMPROOT/err")"
    if [ "$s" -eq 0 ] && [ "$out" = "$2" ] && { [ -z "${3:-}" ] || [[ "$err" == *"$3"* ]]; }; then
        pass "$1"
    else
        fail "$1" "exit: $s (want 0)" "stdout: [$out] (want [$2])" "stderr: [$err]"
    fi
}

# C9: a forged blocking=0 important=0 line that names a run with no fixture
# (HTTP 404). It does not count, and stderr names the comment.
write_page "$TMPROOT/c9.json" \
    "$(comment 201 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 999 1)")")"
run_count "$TMPROOT/c9.json"; S=$?
assert_count "C9: a forged zero verdict whose run does not exist -> prints 0, warns" 0 \
    "Skipped verdict comment 201: run 999 attempt 1 does not confirm it."

# C10: the run is another workflow (claude.yml), with a matching step name.
gh_stub_run 998 1 ".github/workflows/claude.yml" success "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c10.json" \
    "$(comment 202 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 998 1)")")"
run_count "$TMPROOT/c10.json"; S=$?
assert_count "C10: the named run is not the caller workflow -> prints 0, warns" 0 \
    "Skipped verdict comment 202"

# C11: the Verdict step of the caller run did not run (skipped).
gh_stub_run 997 1 "$CALLER_PATH" skipped "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c11.json" \
    "$(comment 203 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 997 1)")")"
run_count "$TMPROOT/c11.json"; S=$?
assert_count "C11: the Verdict step was skipped -> prints 0, warns" 0 "Skipped verdict comment 203"

# C12: attempt 2 has the matching step, but the line names attempt 1, which
# found blocking=2.
gh_stub_run 996 1 "$CALLER_PATH" success "Verdict sha=$H1 blocking=2 important=0"
gh_stub_run 996 2 "$CALLER_PATH" success "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c12.json" \
    "$(comment 204 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 996 1)")")"
run_count "$TMPROOT/c12.json"; S=$?
assert_count "C12: the named attempt has other counts -> prints 0, warns" 0 "Skipped verdict comment 204"

# C13: the step of the named run is for an older SHA.
gh_stub_run 995 1 "$CALLER_PATH" success "Verdict sha=$H0 blocking=0 important=0"
write_page "$TMPROOT/c13.json" \
    "$(comment 205 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 995 1)")")"
run_count "$TMPROOT/c13.json"; S=$?
assert_count "C13: the Verdict step has another SHA -> prints 0, warns" 0 "Skipped verdict comment 205"

# C13b: the line says important=0, but the Verdict step of the named run says
# important=2 (a review that did not read two files). Only important differs.
gh_stub_run 960 1 "$CALLER_PATH" success "Verdict sha=$H1 blocking=0 important=2"
write_page "$TMPROOT/c13b.json" \
    "$(comment 205 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 960 1)")")"
run_count "$TMPROOT/c13b.json"; S=$?
assert_count "C13b: only the important count differs from the step -> prints 0, warns" 0 "Skipped verdict comment 205"

# C13c: the reverse. The line says important=2, the step says important=0.
gh_stub_run 959 1 "$CALLER_PATH" success "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c13c.json" \
    "$(comment 205 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 2 959 1)")")"
run_count "$TMPROOT/c13c.json"; S=$?
assert_count "C13c: the line has more important than the step -> prints 0, warns" 0 "Skipped verdict comment 205"

# C14: a line with no run= and attempt= (a workflow older than v1.8.1) does
# not count, and it is not a verdict line, so no warning.
write_page "$TMPROOT/c14.json" "$(comment 206 "$T1" "$BOT" "$(review_body \
    "$(printf '<!-- claude-review-verdict sha=%s blocking=0 important=0 -->' "$H1")")")"
run_count "$TMPROOT/c14.json"; S=$?
assert_count "C14: an old-format verdict line -> prints 0" 0
if grep -q 'Skipped verdict' "$TMPROOT/err"; then
    fail "C14b: an old-format verdict line gets no warning" "stderr: [$(cat "$TMPROOT/err")]"
else
    pass "C14b: an old-format verdict line gets no warning"
fi

# C15: the run lookup fails with an error that is not a 404 -> exit 1.
write_page "$TMPROOT/c15.json" "$GOOD_H1"
STUB_GH_FAIL_RUNS=1 run_count "$TMPROOT/c15.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
ERR="$(cat "$TMPROOT/err")"
if [ "$S" -eq 1 ] && [ -z "$OUT" ] && [[ "$ERR" == *"cannot verify"* ]]; then
    pass "C15: the run lookup fails (not a 404) -> exit 1, empty stdout"
else
    fail "C15: the run lookup fails (not a 404) -> exit 1, empty stdout" \
        "exit: $S (want 1)" "stdout: [$OUT] (want empty)" "stderr: [$ERR]"
fi

# C16: the path must match exactly. A path with an "@<ref>" suffix does not
# confirm.
gh_stub_run 994 1 "$CALLER_PATH@refs/pull/1/merge" success "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c16.json" \
    "$(comment 207 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 994 1)")")"
run_count "$TMPROOT/c16.json"; S=$?
assert_count "C16: a caller path with an @ref suffix does not confirm -> prints 0, warns" 0 \
    "Skipped verdict comment 207"

# C16b: a run of the caller with code from another repo (a fork) does not
# confirm.
STUB_RUN_HEAD_REPO="other-org/fork" gh_stub_run 993 1 "$CALLER_PATH" success \
    "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c16b.json" \
    "$(comment 209 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 993 1)")")"
run_count "$TMPROOT/c16b.json"; S=$?
assert_count "C16b: a run with another head repository -> prints 0, warns" 0 \
    "Skipped verdict comment 209"

# C17: a forged line next to a real verdict: only the real one counts.
write_page "$TMPROOT/c17.json" "$GOOD_H1" \
    "$(comment 208 "$T2" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 999 1)")")"
run_count "$TMPROOT/c17.json"; S=$?
assert_count "C17: a real verdict and a forged one -> prints 1, warns" 1 "Skipped verdict comment 208"

# C18: the jobs call fails (not a 404), but the run call works -> exit 1.
write_page "$TMPROOT/c18.json" "$GOOD_H1"
STUB_GH_FAIL_JOBS=1 run_count "$TMPROOT/c18.json"; S=$?
OUT="$(cat "$TMPROOT/out")"
ERR="$(cat "$TMPROOT/err")"
if [ "$S" -eq 1 ] && [ -z "$OUT" ] && [[ "$ERR" == *"Could not read the jobs"* ]]; then
    pass "C18: the jobs lookup fails (not a 404) -> exit 1, empty stdout"
else
    fail "C18: the jobs lookup fails (not a 404) -> exit 1, empty stdout" \
        "exit: $S (want 1)" "stdout: [$OUT] (want empty)" "stderr: [$ERR]"
fi

# C19: a run number that GitHub rejects (HTTP 422) does not confirm and does
# not stop the check. STUB_EXTRA answers 422 for one huge run number.
printf '%s\n' '#!/bin/bash' 'case "$*" in' \
    '    *actions/runs/99999999999999999999/*) echo "gh: Validation Failed (HTTP 422)" >&2; exit 1 ;;' \
    'esac' 'exit 3' > "$TMPROOT/extra422.sh"
chmod +x "$TMPROOT/extra422.sh"
write_page "$TMPROOT/c19.json" "$GOOD_H1" \
    "$(comment 210 "$T2" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 99999999999999999999 1)")")"
STUB_EXTRA="$TMPROOT/extra422.sh" run_count "$TMPROOT/c19.json"; S=$?
assert_count "C19: a run number with HTTP 422 -> the real verdict counts, prints 1, warns" 1 \
    "Skipped verdict comment 210"

# C20: a copy of an old line. The real run ended at 10:30. The copy was
# posted at 12:00. It does not count, also though its run is real.
STUB_RUN_UPDATED="2026-10-20T10:30:00Z" gh_stub_run 980 1 "$CALLER_PATH" success \
    "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c20.json" \
    "$(comment 211 "2026-10-20T12:00:00Z" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 980 1)")")"
run_count "$TMPROOT/c20.json"; S=$?
assert_count "C20: a copy of an old line posted after its run ended -> prints 0, warns" 0 \
    "Skipped verdict comment 211"

# C21: a comment from before the run started does not count.
STUB_RUN_STARTED="2026-10-20T13:00:00Z" STUB_RUN_UPDATED="2026-10-20T14:00:00Z" \
    gh_stub_run 979 1 "$CALLER_PATH" success "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c21.json" \
    "$(comment 212 "2026-10-20T12:00:00Z" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 979 1)")")"
run_count "$TMPROOT/c21.json"; S=$?
assert_count "C21: a comment from before the run started -> prints 0, warns" 0 \
    "Skipped verdict comment 212"

# C22: a run that is still going has no end time. A comment after its start
# counts.
STUB_RUN_STATUS=in_progress STUB_RUN_UPDATED="2026-10-20T10:00:00Z" \
    gh_stub_run 978 1 "$CALLER_PATH" success "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c22.json" \
    "$(comment 213 "2026-10-20T12:00:00Z" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 978 1)")")"
run_count "$TMPROOT/c22.json"; S=$?
assert_count "C22: a run that is still going confirms a later comment -> prints 1" 1

# C23: two identical forged comments cost one run lookup (the cache).
write_page "$TMPROOT/c23.json" \
    "$(comment 214 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 999 1)")")" \
    "$(comment 215 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 999 1)")")"
run_count "$TMPROOT/c23.json"; S=$?
CALLS="$(grep -c 'actions/runs/999/attempts/1' "$STUB_LOG")"
if [ "$CALLS" -eq 1 ]; then
    pass "C23: two identical forged comments cost one run lookup"
else
    fail "C23: two identical forged comments cost one run lookup" "calls: $CALLS (want 1)"
fi

# C24: a comment with an empty time does not count, also when the run is
# still going. The comment record parse drops it first (a tab is IFS
# whitespace, so the empty field is lost and the verdict line is empty). The
# [ -n "$posted" ] guard in run_confirms is a second barrier that this test
# does not reach.
STUB_RUN_STATUS=in_progress gh_stub_run 977 1 "$CALLER_PATH" success \
    "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c24.json" \
    "$(comment 216 "" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 977 1)")")"
run_count "$TMPROOT/c24.json"; S=$?
assert_count "C24: a comment with an empty time -> prints 0" 0

# C25: a workflow path that holds "|" or a tab must not add fields to the run
# lookup. The path is the file name of a workflow that a PR can add.
FORGED_PATH="$CALLER_PATH|${STUB_REPO:-example-org/example-repo}|in_progress|2020-01-01T00:00:00Z|2099-01-01T00:00:00Z"
gh_stub_run 976 1 "$FORGED_PATH" success "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c25.json" \
    "$(comment 217 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 976 1)")")"
run_count "$TMPROOT/c25.json"; S=$?
assert_count "C25: a path that holds separators does not confirm -> prints 0, warns" 0 \
    "Skipped verdict comment 217"
gh_stub_run 975 1 "$CALLER_PATH"$'\t'"x" success "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c25b.json" \
    "$(comment 218 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 975 1)")")"
run_count "$TMPROOT/c25b.json"; S=$?
assert_count "C25b: a path that holds a tab does not confirm -> prints 0, warns" 0 \
    "Skipped verdict comment 218"

# C26: an empty run_started_at (an empty string, not null) does not confirm.
# A tab is IFS whitespace, so an empty field would shift the later fields.
STUB_RUN_STATUS=in_progress STUB_RUN_UPDATED=2026-10-19T00:00:00Z STUB_RUN_STARTED="" gh_stub_run 974 1 "$CALLER_PATH" success "Verdict sha=$H1 blocking=0 important=0"
write_page "$TMPROOT/c26.json" \
    "$(comment 219 "$T1" "$BOT" "$(review_body "$(verdict_line "$H1" 0 0 974 1)")")"
run_count "$TMPROOT/c26.json"; S=$?
assert_count "C26: an empty run start time does not confirm -> prints 0, warns" 0 \
    "Skipped verdict comment 219"

harness_report
