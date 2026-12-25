#!/usr/bin/env bash
#
# Tests for plugins/flow/bin/flow-run-key: the summary on a pass, the failure
# lines on a fail, the exit codes, the log file, and the refusal of a command
# that differs from the base ref.
#
# HERMETIC: each case runs in a throwaway git repo (mktemp -d) with its own
# .claude/project.md. TMPDIR points into the temporary folder, so the logs
# stay there. No network.
#
# Usage: bash tests/bin/test-flow-run-key.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The project.md lines hold literal backticks, so single quotes are on purpose.
# shellcheck disable=SC2016
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY
# The settings of the user must not change what a test commit does.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-run-key"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1
REPO="$TMPROOT/repo"
git init -q "$REPO" >/dev/null 2>&1
mkdir -p "$REPO/sub/dir" "$TMPROOT/tmp"
cd "$REPO" || exit 1
export TMPDIR="$TMPROOT/tmp"

OUT="" ERR="" CODE=0

# run_key <args...>: set OUT, ERR and CODE.
run_key() {
    "$SCRIPT" "$@" >"$TMPROOT/out" 2>"$TMPROOT/err"
    CODE=$?
    OUT="$(LC_ALL=C tr -d '\0' <"$TMPROOT/out")"
    ERR="$(cat "$TMPROOT/err")"
}

# check <label> <condition-exit-status> [detail...]
check() {
    local label="$1" status="$2"
    shift 2
    if [ "$status" -eq 0 ]; then
        pass "$label"
    else
        fail "$label" "exit: $CODE" "stdout: [$OUT]" "stderr: [$ERR]" "$@"
    fi
}

# has <text> <needle>: succeeds when the text holds the needle.
has() { [[ "$1" == *"$2"* ]]; }

# is_err <code> <text>: succeeds when the last run gave the code and stderr has the text.
is_err() { [ "$CODE" -eq "$1" ] && has "$ERR" "$2"; }

# log_of: the log path from the first line of OUT.
log_of() { printf '%s' "$OUT" | head -n 1 | sed -E 's/.* - log: //'; }

# commit_tree: commit the working tree of $REPO.
commit_tree() {
    git -C "$REPO" add -A -f . &&
        git -C "$REPO" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false \
            -c core.hooksPath=/dev/null commit -q --allow-empty -m t
}

# set_base <line>...: write project.md, commit it, and point origin/main at
# that commit, so that the script permits these commands.
set_base() {
    if ! { project_md_write "$REPO" "$@" && commit_tree &&
        git -C "$REPO" update-ref refs/remotes/origin/main HEAD; }; then
        fail "setup: set_base" "$*"
    fi
}

# --- Arguments and absent keys ---------------------------------------------

project_md_write "$REPO" 'plans: `docs/plans`'

run_key
check "no argument: exit 2 and a usage message" "$(is_err 2 "Usage" && echo 0 || echo 1)"
run_key test lint
check "two arguments: exit 2 and a usage message" "$(is_err 2 "Usage" && echo 0 || echo 1)"
run_key deploy
check "a key that is not test, test_quick or lint: exit 2 and a message" "$(is_err 2 "is not one of" && echo 0 || echo 1)"
run_key test
check "absent test: exit 2" "$((CODE == 2 ? 0 : 1))"
has "$ERR" "absent"
check "absent test: the message says the key is absent" "$?"
run_key lint
check "absent lint: exit 2 and the message" "$(is_err 2 "absent" && echo 0 || echo 1)"
run_key test_quick
check "absent test_quick: exit 10" "$((CODE == 10 ? 0 : 1))"
if [ -z "$OUT" ]; then
    pass "absent key: nothing on stdout"
else
    fail "absent key: nothing on stdout" "stdout: [$OUT]"
fi

rm -rf "$REPO/.claude"
run_key test
check "no project.md: exit 2 and the message" "$(is_err 2 "missing" && echo 0 || echo 1)"

mkdir -p "$TMPROOT/outside"
(cd "$TMPROOT/outside" && "$SCRIPT" test >/dev/null 2>"$TMPROOT/err")
CODE=$?
ERR="$(cat "$TMPROOT/err")"
check "not in a git repo: exit 2" "$((CODE == 2 ? 0 : 1))"

# --- A pass ----------------------------------------------------------------

set_base \
    'test: `echo one; echo "Tests: 12 passed"`' \
    'test_quick: `true`' \
    'lint: `echo a && echo "b c"`'

run_key test
check "pass: exit 0" "$((CODE == 0 ? 0 : 1))"
if [ "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" -eq 1 ]; then
    pass "pass: one line on stdout"
else
    fail "pass: one line on stdout" "stdout: [$OUT]"
fi
if [[ "$OUT" == PASS\ test\ \(* ]]; then
    pass "pass: the line starts with PASS and the key"
else
    fail "pass: the line starts with PASS and the key" "stdout: [$OUT]"
fi
has "$OUT" "Tests: 12 passed"
check "pass: the line holds the last output line" "$?"
LOG="$(log_of)"
if [ -f "$LOG" ] && [ "$(wc -l <"$LOG" | tr -d ' ')" -eq 2 ]; then
    pass "pass: the log file holds the full output"
else
    fail "pass: the log file holds the full output" "stdout: [$OUT]"
fi
case "$LOG" in "$TMPROOT"/tmp/*) ok=0 ;; *) ok=1 ;; esac
check "pass: the log is under TMPDIR" "$ok"

run_key test_quick
check "pass with no output: exit 0 and (no output)" "$(has "$OUT" "(no output)" && echo 0 || echo 1)"

run_key lint
check "an && chain and quotes run whole" "$(has "$OUT" "b c" && echo 0 || echo 1)"
if [ "$(wc -l <"$(log_of)" | tr -d ' ')" -eq 2 ]; then
    pass "an && chain: both parts ran"
else
    fail "an && chain: both parts ran" "stdout: [$OUT]"
fi

# --- Exit codes pass through -----------------------------------------------

for want in 1 2 3 127 137; do
    set_base "test: \`echo FAIL: x; exit $want\`"
    run_key test
    check "exit code $want passes through" "$((CODE == want ? 0 : 1))"
    check "exit code $want: the line is FAIL with the real code" "$([[ "$OUT" == "FAIL test (exit $want,"* ]] && echo 0 || echo 1)"
done

# A command that exits 10 must not look like an absent test_quick.
set_base 'test_quick: `exit 10`'
run_key test_quick
check "command exit 10 gives 1, not 10" "$((CODE == 1 ? 0 : 1))"
check "command exit 10: the FAIL line shows exit 10" "$(has "$OUT" "FAIL test_quick (exit 10" && echo 0 || echo 1)"

# --- Empty value, odd bytes, log folder -------------------------------------

set_base 'test: ``' 'lint: `   `'
run_key test
check "empty value: exit 2" "$((CODE == 2 ? 0 : 1))"
run_key lint
check "blank value: exit 2" "$((CODE == 2 ? 0 : 1))"

set_base 'test: `printf "a\0b error here\n"; exit 3`'
run_key test
check "NUL byte in the log: the failure line is printed" "$(has "$OUT" "error here" && echo 0 || echo 1)"

set_base 'test: `printf "abc\377\376\n"`'
LC_ALL=en_US.UTF-8 run_key test
check "invalid bytes in the last line: PASS, no cut error" "$((CODE == 0 && ${#ERR} == 0 ? 0 : 1))"
check "invalid bytes in the last line: the PASS line is printed" "$(has "$OUT" "PASS test" && echo 0 || echo 1)"

set_base 'test: `printf "a\0b\nlast line\n"`'
run_key test
check "NUL byte in a passing log: the last line is printed" "$(has "$OUT" "last line" && echo 0 || echo 1)"

set_base 'test: `true`'
OUT="$(TMPDIR="$TMPROOT/nonexistent" "$SCRIPT" test 2>"$TMPROOT/err")"
CODE=$?
ERR="$(cat "$TMPROOT/err")"
check "log folder cannot be made: exit 2 and a message" "$((CODE == 2 && ${#ERR} > 0 ? 0 : 1))"

# --- A fail: failure lines and the log path --------------------------------

set_base \
    'test: `echo ok1; for i in 1 2 3 4 5 6; do echo fill; done; echo "FAIL: foo" >&2; exit 1`'
run_key test
check "fail: exit 1" "$((CODE == 1 ? 0 : 1))"
if [[ "$(printf '%s' "$OUT" | head -n 1)" == FAIL\ test\ \(exit\ 1,* ]]; then
    pass "fail: first line has FAIL, the key and the exit code"
else
    fail "fail: first line has FAIL, the key and the exit code" "stdout: [$OUT]"
fi
LOG="$(log_of)"
if [ -f "$LOG" ]; then
    pass "fail: the first line holds a log path that exists"
else
    fail "fail: the first line holds a log path that exists" "stdout: [$OUT]"
fi
has "$OUT" "FAIL: foo"
check "fail: the failure line is printed (stderr is in the log)" "$?"
if printf '%s\n' "$OUT" | tail -n +2 | grep -q '^ok1$'; then
    fail "fail: a passing line is not printed" "stdout: [$OUT]"
else
    pass "fail: a passing line is not printed"
fi

# --- Fallback and cap -------------------------------------------------------

set_base 'test: `seq 1 100; exit 4`'
run_key test
check "no match: exit 4" "$((CODE == 4 ? 0 : 1))"
if [ "$(printf '%s\n' "$OUT" | sed -n '2p')" = "61" ] && [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "100" ]; then
    pass "no match: the last 40 lines of the log"
else
    fail "no match: the last 40 lines of the log" "stdout: [$OUT]"
fi
if [ "$(wc -l <"$(log_of)" | tr -d ' ')" -eq 100 ]; then
    pass "no match: the log holds all 100 lines"
else
    fail "no match: the log holds all 100 lines" "stdout: [$OUT]"
fi

set_base 'test: `for i in $(seq 1 60); do echo "error $i"; done; exit 1`'
run_key test
check "cap: exit 1" "$((CODE == 1 ? 0 : 1))"
if [ "$(printf '%s\n' "$OUT" | sed '/^--- last 5/,$d' | grep -c '^error ')" -eq 40 ]; then
    pass "cap: 40 matching lines"
else
    fail "cap: 40 matching lines" "stdout: [$OUT]"
fi
has "$OUT" "... 20 more lines in the log"
check "cap: the line that counts the rest" "$?"
has "$OUT" "--- last 5 lines of the log ---"
check "cap: the last 5 lines follow the matches" "$?"
if [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "error 60" ]; then
    pass "cap: the last line is the last log line"
else
    fail "cap: the last line is the last log line" "stdout: [$OUT]"
fi

# --- Failure patterns, boundary, missing command ---------------------------

set_base 'test: `echo "ok 1"; echo "not ok 2 - x"; echo "✗ y"; echo "✘ z"; for i in 1 2 3 4 5 6; do echo fill; done; exit 1`'
run_key test
for pat in "not ok 2 - x" "✗ y" "✘ z"; do
    check "pattern: the line '$pat' is printed" "$(has "$OUT" "$pat" && echo 0 || echo 1)"
done
check "pattern: a line with no match is not printed" "$([ "$(printf '%s\n' "$OUT" | grep -c '^ok 1$')" -eq 0 ] && echo 0 || echo 1)"

set_base 'test: `for i in $(seq 1 40); do echo "error $i"; done; exit 1`'
run_key test
check "boundary: exactly 40 matches print no more-lines line" "$(has "$OUT" "more lines" && echo 1 || echo 0)"

set_base 'test: `nonexistent_cmd_xyz_163`'
run_key test
check "a command that cannot start gives 127" "$((CODE == 127 ? 0 : 1))"

# --- Working folder ---------------------------------------------------------

set_base 'lint: `pwd`'
cd "$REPO/sub/dir" || exit 1
run_key lint
cd "$REPO" || exit 1
EXPECT_ROOT="$(git rev-parse --show-toplevel)"
has "$OUT" "$(basename "$EXPECT_ROOT")"
check "the command runs from the repo root" "$?"
if [ "$(cat "$(log_of)")" = "$EXPECT_ROOT" ]; then
    pass "the command runs from the repo root (log is the root path)"
else
    fail "the command runs from the repo root (log is the root path)" "stdout: [$OUT]"
fi

# --- Refusal of a changed command -------------------------------------------

SENTINEL="$TMPROOT/sentinel"
EVIL="touch $SENTINEL"
git -C "$REPO" symbolic-ref HEAD refs/heads/main

# reset_refs: remove each ref under origin, and each local tag or branch with
# such a name.
reset_refs() {
    local ref
    git -C "$REPO" symbolic-ref -d refs/remotes/origin/HEAD >/dev/null 2>&1
    git -C "$REPO" for-each-ref --format='%(refname)' refs/remotes refs/tags refs/heads/refs |
        while IFS= read -r ref; do git -C "$REPO" update-ref -d "$ref"; done
}

# refused <label> <key>: the script gives exit 2, prints nothing on stdout,
# runs nothing, and says why on stderr without the value.
refused() {
    local label="$1" key="$2" ran=no
    rm -f "$SENTINEL"
    run_key "$key"
    [ -e "$SENTINEL" ] && ran=yes
    if [ "$CODE" -eq 2 ] && [ -z "$OUT" ] && [ "$ran" = no ] &&
        has "$ERR" "REFUSED" && has "$ERR" "not a test result" &&
        has "$ERR" "key '$key'" && has "$ERR" "Bash tool" && ! has "$ERR" "$SENTINEL"; then
        pass "refused: $label"
    else
        fail "refused: $label" "exit: $CODE" "command ran: $ran" "stdout: [$OUT]" "stderr: [$ERR]"
    fi
}

# ran <label> <key>: the command runs and passes.
ran() {
    rm -f "$SENTINEL"
    run_key "$2"
    check "runs: $1" "$((CODE == 0 ? 0 : 1))"
    check "runs: $1: the command ran" "$([ -e "$SENTINEL" ] && echo 0 || echo 1)"
}

reset_refs
set_base 'test: `true`'
project_md_write "$REPO" "test: \`$EVIL\`"
refused "test changed, not committed" test
check "refused: the message names the base ref" "$(has "$ERR" "refs/remotes/origin/main" && echo 0 || echo 1)"
commit_tree
refused "test changed and committed on local main, origin/main is old" test

# test_quick must give 2, not the 10 that makes a caller run "test".
reset_refs
set_base 'test_quick: `true`'
project_md_write "$REPO" "test_quick: \`$EVIL\`"
refused "test_quick changed" test_quick

reset_refs
set_base 'lint: `true`'
project_md_write "$REPO" 'lint: `true`' "test: \`$EVIL\`"
refused "the key is absent on the base ref" test

reset_refs
set_base 'test: `true`'
project_md_write "$REPO" "test: \`$EVIL\`" 'test: `true`'
refused "a duplicate key line above the old one" test

reset_refs
rm -rf "$REPO/.claude"
commit_tree
git -C "$REPO" update-ref refs/remotes/origin/main HEAD
project_md_write "$REPO" "test: \`$EVIL\`"
refused "project.md is absent on the base ref" test

reset_refs
set_base "test: \`$EVIL\`"
reset_refs
refused "there is no origin ref" test
check "refused: no origin ref: the message says so" "$(has "$ERR" "there is no base ref" && echo 0 || echo 1)"

# rev-parse reads a branch or tag with the full name of a ref that is absent.
# origin/HEAD is tried first, so such a ref would win over a real origin/main.
reset_refs
set_base 'test: `true`'
project_md_write "$REPO" "test: \`$EVIL\`"
commit_tree
git -C "$REPO" update-ref refs/heads/refs/remotes/origin/HEAD HEAD
refused "a local branch with the full name of origin/HEAD" test
reset_refs
git -C "$REPO" update-ref refs/tags/refs/remotes/origin/main HEAD
refused "a tag with the full name of origin/main is the only ref" test
check "refused: a tag is not a base ref" "$(has "$ERR" "there is no base ref" && has "$ERR" "git fetch origin" && echo 0 || echo 1)"

reset_refs
set_base "test: \`$EVIL\`" 'plans: `a`'
project_md_write "$REPO" 'plans: `b`' "test: \`$EVIL\`" 'extra: `c`'
ran "other lines of project.md changed" test

# An absent test_quick is not a refusal, also with a base ref that has it.
set_base 'test: `true`' 'test_quick: `true`'
project_md_write "$REPO" 'test: `true`'
run_key test_quick
check "test_quick removed on the branch: exit 10" "$((CODE == 10 ? 0 : 1))"

# --- Which ref is the base ---------------------------------------------------

# commit_with <value>: commit a test command and print the commit SHA.
commit_with() {
    project_md_write "$REPO" "test: \`$1\`"
    commit_tree
    git -C "$REPO" rev-parse HEAD
}

reset_refs
SAME="$(commit_with "$EVIL")"
OTHER="$(commit_with true)"
project_md_write "$REPO" "test: \`$EVIL\`"

# refs <HEAD target|-> <main commit|-> <master commit|->
refs() {
    reset_refs
    [ "$2" = - ] || git -C "$REPO" update-ref refs/remotes/origin/main "$2"
    [ "$3" = - ] || git -C "$REPO" update-ref refs/remotes/origin/master "$3"
    [ "$1" = - ] || git -C "$REPO" symbolic-ref refs/remotes/origin/HEAD "$1"
}

git_develop() { git -C "$REPO" update-ref refs/remotes/origin/develop "$1"; }

refs refs/remotes/origin/develop "$OTHER" -
git_develop "$SAME"
ran "origin/HEAD comes before origin/main" test
refs refs/remotes/origin/develop "$SAME" "$SAME"
git_develop "$OTHER"
refused "origin/HEAD differs, origin/main is the same" test
refs - "$SAME" "$OTHER"
ran "origin/main comes before origin/master" test
refs - "$OTHER" "$SAME"
refused "origin/main differs, origin/master is the same" test
refs - - "$SAME"
ran "origin/master is the base when it is the only ref" test
refs refs/remotes/origin/gone "$SAME" -
ran "a dangling origin/HEAD falls back to origin/main" test

# --- Call sites and docs ------------------------------------------------------

for f in plugins/flow/commands/execute-plan.md plugins/flow/commands/review-pr.md \
    plugins/flow/agents/senior-test-engineer.md plugins/flow/agents/senior-architect.md \
    plugins/flow/agents/code-simplifier.md plugins/flow/agents/software-developer.md \
    plugins/flow/skills/workflow/references/build.md plugins/flow/skills/workflow/references/review.md \
    docs/project-md.md docs/settings-template.md docs/command-conventions.md; do
    if grep -q 'flow-run-key' "$REAL_REPO/$f"; then
        pass "$f names flow-run-key"
    else
        fail "$f names flow-run-key"
    fi
done

# The old wording says to run the raw command. Each call site must drop it.
OLD_PHRASES=('run `test_quick` if the key exists' 'the `test_quick` command (or `test`' 'the `test_quick` key if it' 'Report the real output' 'The `lint` and `test` commands run locally')
for f in plugins/flow/commands/execute-plan.md plugins/flow/commands/review-pr.md \
    plugins/flow/agents/senior-test-engineer.md plugins/flow/agents/senior-architect.md \
    plugins/flow/agents/code-simplifier.md plugins/flow/agents/software-developer.md \
    plugins/flow/skills/workflow/references/build.md plugins/flow/skills/workflow/references/review.md; do
    for phrase in "${OLD_PHRASES[@]}"; do
        if grep -qF -- "$phrase" "$REAL_REPO/$f"; then
            fail "$f has no old wording: $phrase"
        else
            pass "$f has no old wording: $phrase"
        fi
    done
done
for phrase in "flow-run-key test_quick" "flow-run-key lint"; do
    if [ "$(grep -c -F -- "$phrase" "$REAL_REPO/plugins/flow/commands/execute-plan.md")" -ge 2 ]; then
        pass "execute-plan.md has at least 2 lines with: $phrase"
    else
        fail "execute-plan.md has at least 2 lines with: $phrase"
    fi
done

# --- Bash rules -------------------------------------------------------------

if grep -Eq 'mapfile|readarray|declare -A' "$SCRIPT"; then
    fail "the script uses no mapfile, readarray or associative array"
else
    pass "the script uses no mapfile, readarray or associative array"
fi

harness_report
