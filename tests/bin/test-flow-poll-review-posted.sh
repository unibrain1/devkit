#!/bin/bash
#
# Tests for flow-poll-review-posted: a failed query is retried, and only
# failures in a row, or a failure at the timeout, give exit 2.
#
# HERMETIC: the script runs from a temp folder next to a stub
# flow-check-review-posted. Each call of the stub reads the next word of
# STUB_ANSWERS: a number is the count, "fail" is exit 1. After the last word,
# the stub repeats it. A stub `sleep` on PATH returns at once and logs its
# argument. No network calls.
#
# Usage: bash tests/bin/test-flow-poll-review-posted.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"

TMPROOT="$(mktemp -d)" || exit 1
mkdir -p "$TMPROOT/scripts" "$TMPROOT/bin"
cp "$REAL_REPO/plugins/flow/bin/flow-poll-review-posted" "$TMPROOT/scripts/"

cat > "$TMPROOT/scripts/flow-check-review-posted" <<'STUB'
#!/bin/bash
echo x >> "$STUB_CALLS"
n="$(wc -l < "$STUB_CALLS")"
read -r -a answers <<< "$STUB_ANSWERS"
[ "$n" -gt "${#answers[@]}" ] && n="${#answers[@]}"
answer="${answers[$((n - 1))]}"
[ "$answer" = fail ] && { echo "stub: query failed" >&2; exit 1; }
echo "$answer"
STUB
cat > "$TMPROOT/bin/sleep" <<'STUB'
#!/bin/bash
echo "$1" >> "$STUB_SLEEPS"
STUB
chmod +x "$TMPROOT/scripts/flow-check-review-posted" "$TMPROOT/bin/sleep"

export STUB_CALLS="$TMPROOT/calls" STUB_SLEEPS="$TMPROOT/sleeps"

# scenario <label> <answers> <timeout> <want-exit> <want-calls> <want-text>
# The interval is 10 seconds.
scenario() {
    local out status calls
    : > "$STUB_CALLS"
    : > "$STUB_SLEEPS"
    out="$(STUB_ANSWERS="$2" PATH="$TMPROOT/bin:$PATH" \
        "$TMPROOT/scripts/flow-poll-review-posted" 9 10 "$3" 2>&1)"
    status=$?
    calls="$(wc -l < "$STUB_CALLS" | tr -d ' ')"
    if [ "$status" -eq "$4" ] && [ "$calls" -eq "$5" ] && printf '%s' "$out" | grep -qF -- "$6"; then
        pass "$1"
    else
        fail "$1" "exit: $status (want $4)" "calls: $calls (want $5)" "output: [$out]"
    fi
}

scenario "a review at the first query exits 0" "1" 60 0 1 "Review comment found after 0s."
scenario "one failed query and then a review exits 0" "fail 1" 60 0 2 "Review comment found after 10s."
if [ "$(cat "$STUB_SLEEPS")" = 10 ]; then
    pass "the poll waits one interval before a retry"
else
    fail "the poll waits one interval before a retry" "sleeps: [$(cat "$STUB_SLEEPS")]"
fi
scenario "two failed queries and then a review exits 0" "fail fail 1" 60 0 3 "Review comment found"
scenario "three failed queries in a row exit 2" "fail" 60 2 3 "3 times in a row"
scenario "a good query sets the failure count back to 0" "fail fail 0 fail fail 1" 90 0 6 "Review comment found"
scenario "no review before the timeout exits 1" "0" 30 1 3 "No review comment found after 30s."
scenario "an early failure and then no review exits 1" "fail 0" 30 1 3 "No review comment found"
scenario "a failed last query before the timeout exits 2" "0 0 fail" 30 2 3 "could not verify"
scenario "a count that is not a number exits 2" "abc" 30 2 1 "non-numeric"

harness_report
