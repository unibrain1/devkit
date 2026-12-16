#!/bin/bash
#
# Tests for flow-fetch-pr-findings: inline review comments, check runs, and
# annotations are read from every page (--paginate), and the temp file does
# not stay after the script ends.
#
# HERMETIC: a stub `gh` goes first on PATH. It answers only the calls the
# script makes and exits 99 on anything else. STUB_GH_FAIL=1 makes the inline
# comment call fail. The check-run and annotation calls give page 2 only with
# --paginate, and run the real jq on each page, as real gh does.
# STUB_ANNOTATIONS_FAIL=1 makes the annotation call fail. No network calls.
#
# Usage: bash tests/bin/test-flow-fetch-pr-findings.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-fetch-pr-findings"

TMPROOT="$(mktemp -d)" || exit 1

mkdir -p "$TMPROOT/bin"
cat > "$TMPROOT/bin/gh" <<'STUB'
#!/bin/bash
filter="${*: -1}"
# pages <page-1> <page-2>
pages() {
    printf '%s' "$1" | jq -c "$filter" || exit 1
    case "$args" in *--paginate*) printf '%s' "$2" | jq -c "$filter" || exit 1 ;; esac
}
args="$*"
case "$args" in
  "repo view "*)
    [ "${STUB_REPO_FAIL:-0}" = "1" ] && { echo "gh: simulated repo failure" >&2; exit 1; }
    echo "example-org/example-repo" ;;
  *"--json reviews,comments"*) echo '{"reviews":[],"comments":[]}' ;;
  "api --paginate repos/example-org/example-repo/pulls/9/comments --jq "*)
    [ "${STUB_GH_FAIL:-0}" = "1" ] && { echo "gh: simulated failure" >&2; exit 1; }
    pages '[{"path":"a.php","line":1,"body":"page one","user":{"login":"x"},"author_association":"OWNER"}]' \
          '[{"path":"b.php","line":2,"body":"page two","user":{"login":"y"},"author_association":"NONE"}]' ;;
  *headRefOid*) echo abc123 ;;
  *"/commits/abc123/check-runs --jq "*)
    [ "${STUB_CHECKS:-0}" = "1" ] || exit 0
    pages '{"check_runs":[{"name":"lint","conclusion":"success","id":1,"output":{"summary":null}},{"name":"test","conclusion":"failure","id":2,"output":{"summary":"one"}}]}' \
          '{"check_runs":[{"name":"scan","conclusion":"failure","id":3,"output":{"summary":"two"}}]}' ;;
  *"/check-runs/"*"/annotations --jq "*)
    [ "${STUB_ANNOTATIONS_FAIL:-0}" = "1" ] && { echo "gh: simulated failure" >&2; exit 1; }
    pages '[{"path":"a","start_line":1,"message":"page one","annotation_level":"failure"}]' \
          '[{"path":"b","start_line":2,"message":"page two","annotation_level":"failure"}]' ;;
  *) echo "stub gh: unexpected argv: $*" >&2; exit 99 ;;
esac
STUB
chmod +x "$TMPROOT/bin/gh"

# --- Case 1: inline comments from two pages become one array ---------------
OUT1="$(PATH="$TMPROOT/bin:$PATH" "$SCRIPT" 9 2>&1)"
STATUS1=$?
N1="$(printf '%s' "$OUT1" | jq '.inline_comments | length' 2>/dev/null)"
B1="$(printf '%s' "$OUT1" | jq -r '.inline_comments[1].body' 2>/dev/null)"
if [ "$STATUS1" -eq 0 ] && [ "$N1" = "2" ] && [ "$B1" = "page two" ]; then
    pass "Case 1: inline comments from both pages are combined"
else
    fail "Case 1: inline comments from both pages are combined" "exit: $STATUS1" "output: [$OUT1]"
fi

# ship-issue decides from `association` which comments can be Blocking.
A1="$(printf '%s' "$OUT1" | jq -r '[.inline_comments[] | .user + ":" + .association] | join(" ")' 2>/dev/null)"
if [ "$A1" = "x:OWNER y:NONE" ]; then
    pass "Case 1: each inline comment has the association of its author"
else
    fail "Case 1: each inline comment has the association of its author" "got: [$A1]" "output: [$OUT1]"
fi

# --- Case 2: the inline comment call fails -> exit 1 -----------------------
OUT2="$(STUB_GH_FAIL=1 PATH="$TMPROOT/bin:$PATH" "$SCRIPT" 9 2>&1)"
STATUS2=$?
if [ "$STATUS2" -eq 1 ] && printf '%s' "$OUT2" | grep -q 'pulls/comments failed'; then
    pass "Case 2: a failed inline comment call exits 1"
else
    fail "Case 2: a failed inline comment call exits 1" "exit: $STATUS2 (want 1)" "output: [$OUT2]"
fi

# --- Case 3: flow-repo cannot resolve the repo -> exit 1 -------------------
OUT3="$(STUB_REPO_FAIL=1 PATH="$TMPROOT/bin:$PATH" "$SCRIPT" 9 2>&1)"
STATUS3=$?
if [ "$STATUS3" -eq 1 ] && printf '%s' "$OUT3" | grep -q 'flow-repo'; then
    pass "Case 3: a repo that gh cannot resolve exits 1"
else
    fail "Case 3: a repo that gh cannot resolve exits 1" "exit: $STATUS3 (want 1)" "output: [$OUT3]"
fi

# --- Case 4: check runs and annotations from page 2 are in the output ------
# TMPDIR is a private folder, so a temp file that stays is easy to see.
mkdir -p "$TMPROOT/tmp"
OUT4="$(TMPDIR="$TMPROOT/tmp" STUB_CHECKS=1 PATH="$TMPROOT/bin:$PATH" "$SCRIPT" 9 2>&1)"
STATUS4=$?
GOT4="$(printf '%s' "$OUT4" | jq -r '[.failed_checks[] | .name + ":" + (.annotations | map(.message) | join("+"))] | join(" ")' 2>/dev/null)"
if [ "$STATUS4" -eq 0 ] && [ "$GOT4" = "test:page one+page two scan:page one+page two" ]; then
    pass "Case 4: failed checks and annotations from both pages are combined"
else
    fail "Case 4: failed checks and annotations from both pages are combined" "exit: $STATUS4" "got: [$GOT4]" "output: [$OUT4]"
fi

# --- Case 5: no temp file stays, after a success or a failure --------------
LEFT_OK="$(ls -A "$TMPROOT/tmp")"
OUT5="$(TMPDIR="$TMPROOT/tmp" STUB_CHECKS=1 STUB_ANNOTATIONS_FAIL=1 PATH="$TMPROOT/bin:$PATH" "$SCRIPT" 9 2>&1)"
STATUS5=$?
LEFT_FAIL="$(ls -A "$TMPROOT/tmp")"
if [ "$STATUS5" -eq 1 ] && printf '%s' "$OUT5" | grep -q 'annotations failed for check run 2: gh: simulated failure'; then
    pass "Case 5: a failed annotation call exits 1 and shows the gh error"
else
    fail "Case 5: a failed annotation call exits 1 and shows the gh error" "exit: $STATUS5 (want 1)" "output: [$OUT5]"
fi
if [ -z "$LEFT_OK$LEFT_FAIL" ] && ! grep -q '/tmp/fetch-pr-findings' "$SCRIPT"; then
    pass "Case 5: no temp file stays, and the script has no fixed /tmp path"
else
    fail "Case 5: no temp file stays, and the script has no fixed /tmp path" "after success: [$LEFT_OK]" "after failure: [$LEFT_FAIL]"
fi

harness_report
