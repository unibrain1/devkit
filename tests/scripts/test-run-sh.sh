#!/bin/bash
#
# Tests for tests/run.sh. Each scenario copies run.sh to a temp tests folder
# with fake test files, runs it, and checks the order, the exit code, and the
# output. Parallel and serial runs are proved with marker files, not timing.
#
# Usage: bash tests/scripts/test-run-sh.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.
#
# RUN_SH overrides the copied runner. The proof-of-failure steps use it.

# The fake test files are single-quoted on purpose. They expand when they run.
# shellcheck disable=SC2016

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
RUN_SH="${RUN_SH:-$REAL_REPO/tests/run.sh}"
if [ ! -f "$RUN_SH" ]; then
    echo "FAIL: $RUN_SH not found" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1

# mkcase <name>: makes $TMPROOT/<name> with a copy of run.sh. Prints the folder.
mkcase() {
    mkdir -p "$TMPROOT/$1"
    cp "$RUN_SH" "$TMPROOT/$1/run.sh"
    echo "$TMPROOT/$1"
}

# fake <file> <body>: writes a fake test file.
fake() {
    mkdir -p "$(dirname "$1")"
    printf '#!/bin/bash\n%s\n' "$2" > "$1"
}

# Marker folder of a fake file: <case>/marks, found from the file location.
MARKS='marks="$(cd "$(dirname "$0")/.." && pwd)/marks"; mkdir -p "$marks"'
# Waits at most 10 s for a marker file. Exit 1 when it does not appear.
WAIT='for _ in $(seq 1 100); do [ -e "$marks/$other" ] && break; sleep 0.1; done; [ -e "$marks/$other" ] || exit 1'

# runit <case-dir> [VAR=value ...]: runs the copied run.sh. Sets out and rc.
# The caller env must not leak TESTS_JOBS or TESTS_INNER_JOBS into a case.
runit() {
    local dir="$1"
    shift
    out="$(env -u TESTS_JOBS -u TESTS_INNER_JOBS "$@" bash "$dir/run.sh" 2>&1)"
    rc=$?
}

# 1. Mixed pass and fail: report is in sorted order, not in finish order.
# The first file is slow, so a runner that prints at finish time fails.
d="$(mkcase order)"
fake "$d/a/test-a.sh" 'sleep 1; exit 0'
fake "$d/b/test-b.sh" 'echo "b broke"; exit 1'
fake "$d/c/test-c.sh" 'exit 0'
runit "$d" TESTS_JOBS=3
expect="$(printf 'PASS: a/test-a.sh\nFAIL: b/test-b.sh\nPASS: c/test-c.sh')"
got="$(echo "$out" | grep -E '^(PASS|FAIL):')"
if [ "$got" = "$expect" ]; then
    pass "report lists files in sorted order"
else
    fail "report lists files in sorted order" "got: [$got]"
fi

# 2. Exit code: 1 with a failure, 0 when all pass.
if [ "$rc" -eq 1 ]; then
    pass "exit 1 when a file fails"
else
    fail "exit 1 when a file fails" "exit: $rc"
fi
d="$(mkcase allpass)"
fake "$d/a/test-a.sh" 'exit 0'
fake "$d/b/test-b.sh" 'exit 0'
runit "$d" TESTS_JOBS=2
if [ "$rc" -eq 0 ]; then
    pass "exit 0 when all files pass"
else
    fail "exit 0 when all files pass" "exit: $rc" "output: [$out]"
fi

# 3. Output shows only for the failed file, indented 6 spaces.
d="$(mkcase output)"
fake "$d/a/test-a.sh" 'echo "quiet pass line"; exit 0'
fake "$d/b/test-b.sh" 'echo "loud fail line"; echo "second line" >&2; exit 1'
runit "$d" TESTS_JOBS=2
if echo "$out" | grep -q '^      loud fail line$' \
    && echo "$out" | grep -q '^      second line$' \
    && ! echo "$out" | grep -q 'quiet pass line'; then
    pass "output shows only for the failed file, indented"
else
    fail "output shows only for the failed file, indented" "output: [$out]"
fi

# 4. Summary line.
if echo "$out" | grep -q '^2 file(s) run, 1 failed\.$'; then
    pass "summary line"
else
    fail "summary line" "output: [$out]"
fi

# 5. Parallel: each file waits for the marker of the other file.
d="$(mkcase parallel)"
fake "$d/a/test-a.sh" "$MARKS"'; other=b; touch "$marks/a"; '"$WAIT"
fake "$d/b/test-b.sh" "$MARKS"'; other=a; touch "$marks/b"; '"$WAIT"
runit "$d" TESTS_JOBS=2
if [ "$rc" -eq 0 ]; then
    pass "TESTS_JOBS=2 runs two files at the same time"
else
    fail "TESTS_JOBS=2 runs two files at the same time" "exit: $rc" "output: [$out]"
fi

# 6. TESTS_JOBS=1: one file at a time, in sorted order.
d="$(mkcase serial)"
fake "$d/a/test-a.sh" "$MARKS"'; sleep 0.5; [ ! -e "$marks/b" ] || exit 1; touch "$marks/a"'
fake "$d/b/test-b.sh" "$MARKS"'; [ -e "$marks/a" ] || exit 1; touch "$marks/b"'
runit "$d" TESTS_JOBS=1
if [ "$rc" -eq 0 ]; then
    pass "TESTS_JOBS=1 runs one file at a time in sorted order"
else
    fail "TESTS_JOBS=1 runs one file at a time in sorted order" "exit: $rc" "output: [$out]"
fi

# 7. TESTS_INNER_JOBS: the runner sets a positive integer.
d="$(mkcase inner)"
fake "$d/a/test-a.sh" 'echo "inner=[${TESTS_INNER_JOBS:-unset}]"; exit 1'
runit "$d" TESTS_JOBS=2
val="$(echo "$out" | sed -n 's/^ *inner=\[\(.*\)\]$/\1/p')"
case "$val" in
    '' | *[!0-9]* | 0) fail "runner sets TESTS_INNER_JOBS" "value: [$val]" ;;
    *) pass "runner sets TESTS_INNER_JOBS to a positive integer" ;;
esac

# 8. TESTS_INNER_JOBS: a value from the caller passes through.
runit "$d" TESTS_JOBS=2 TESTS_INNER_JOBS=7
val="$(echo "$out" | sed -n 's/^ *inner=\[\(.*\)\]$/\1/p')"
if [ "$val" = "7" ]; then
    pass "caller TESTS_INNER_JOBS passes through"
else
    fail "caller TESTS_INNER_JOBS passes through" "value: [$val]"
fi

# 9. A bad TESTS_JOBS exits 2 and runs no file.
d="$(mkcase badjobs)"
fake "$d/a/test-a.sh" 'exit 0'
for bad in abc 0 -1 1.5; do
    runit "$d" TESTS_JOBS="$bad"
    if [ "$rc" -eq 2 ] && ! echo "$out" | grep -q '^PASS'; then
        pass "TESTS_JOBS=$bad exits 2"
    else
        fail "TESTS_JOBS=$bad exits 2" "exit: $rc" "output: [$out]"
    fi
done

# 9b. A leading zero is a decimal job count. Bash reads 08 as octal by default
# and prints an arithmetic error, but the run goes on, so check the output.
d="$(mkcase leadzero)"
fake "$d/a/test-a.sh" 'exit 0'
for lz in 08 09 010; do
    runit "$d" TESTS_JOBS="$lz"
    if [ "$rc" -eq 0 ] && echo "$out" | grep -q '^PASS: a/test-a.sh$' \
        && ! echo "$out" | grep -q 'too great'; then
        pass "TESTS_JOBS=$lz is a decimal count"
    else
        fail "TESTS_JOBS=$lz is a decimal count" "exit: $rc" "output: [$out]"
    fi
done

# 10. A file name with a space works.
d="$(mkcase space)"
fake "$d/a b/test-x.sh" 'exit 0'
runit "$d" TESTS_JOBS=2
if [ "$rc" -eq 0 ] && echo "$out" | grep -q '^PASS: a b/test-x.sh$'; then
    pass "file name with a space"
else
    fail "file name with a space" "exit: $rc" "output: [$out]"
fi

harness_report
