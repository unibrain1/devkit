#!/bin/bash
#
# Tests for flow-unreleased-milestones: an open milestone below <version> with
# no release tag on origin is listed, a milestone with its tag is not, the
# strict version limit, the title forms, the version order, the open-state
# call, the lookalike refs, and the error exits.
#
# HERMETIC: each case uses a bare "origin" repo and a working repo under a
# temp dir. The shared stub `gh` (tests/lib/gh-stub.sh) goes first on PATH.
# Its STUB_EXTRA handler answers the milestones call from a fixture file.
# Each gh call goes to a log. No network calls.
#
# Usage: bash tests/bin/test-flow-unreleased-milestones.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"
# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/gh-stub.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-unreleased-milestones"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1

# A GIT_DIR or GIT_WORK_TREE from the caller would send the fixture's git
# commands to the caller's repo, not to $TMPROOT.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

export GIT_AUTHOR_NAME="test-unreleased-milestones"
export GIT_AUTHOR_EMAIL="test-unreleased-milestones@localhost"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

REPO_NAME="example-org/example-repo"
TAB="$(printf '\t')"

STUBDIR="$TMPROOT/bin"
gh_stub_install "$STUBDIR" || exit 1
export STUB_EXTRA="$TMPROOT/gh-extra"
cat > "$STUB_EXTRA" <<'STUB'
#!/bin/bash
# Exit 3: the call is not for this handler. The shared stub goes on.
# State files in $STUB_STATE:
#   milestones.json   The open milestones. An absent file means [].
#   fail_milestones   The call fails.
S="$STUB_STATE"
filter="."
for ((i = 1; i <= $#; i++)); do
    if [ "${!i}" = "--jq" ]; then
        j=$((i + 1))
        filter="${!j}"
    fi
done
case "$1 $2" in
    "api repos/"*"/milestones?"*)
        if [ -f "$S/fail_milestones" ]; then
            echo "HTTP 502: simulated milestones failure (stub)" >&2
            exit 1
        fi
        file="$S/milestones.json" ;;
    *)
        exit 3 ;;
esac
if [ -f "$file" ]; then
    jq -r "$filter" "$file"
else
    echo '[]' | jq -r "$filter"
fi
STUB
chmod +x "$STUB_EXTRA"

# setup_case <name>: a new bare origin, a working repo with one commit, and
# an empty state dir. Sets ORIGIN, WORK, STATE.
setup_case() {
    ORIGIN="$TMPROOT/$1/origin.git"
    WORK="$TMPROOT/$1/work"
    STATE="$TMPROOT/$1/state"
    mkdir -p "$STATE"
    git init -q --bare "$ORIGIN"
    git init -q -b main "$WORK"
    git -C "$WORK" commit -q --allow-empty -m init
    git -C "$WORK" remote add origin "$ORIGIN"
    git -C "$WORK" push -q origin main
    : > "$STATE/calls"
}

# tag <version>: push the lightweight tag <version> to origin.
tag() {
    git -C "$WORK" tag "$1"
    git -C "$WORK" push -q origin "refs/tags/$1"
}

# annotated_tag <version>: push the annotated tag <version> to origin.
annotated_tag() {
    git -C "$WORK" tag -a -m "release $1" "$1"
    git -C "$WORK" push -q origin "refs/tags/$1"
}

# run_check <args>...: run the script in $WORK. Sets OUT, ERR and STATUS.
run_check() {
    local errfile="$STATE/stderr"
    OUT="$(cd "$WORK" && PATH="$STUBDIR:$PATH" STUB_STATE="$STATE" STUB_LOG="$STATE/calls" \
        STUB_REPO="$REPO_NAME" "$SCRIPT" "$@" 2>"$errfile")"
    STATUS=$?
    ERR="$(cat "$errfile")"
}

# expect_out <label> <want-stdout> <args>...: exit 0 and this stdout.
expect_out() {
    local label="$1" want="$2"
    shift 2
    run_check "$@"
    if [ "$STATUS" -eq 0 ] && [ "$OUT" = "$want" ]; then
        pass "$label"
    else
        fail "$label" "exit: $STATUS (want 0)" "stdout: [$OUT]" "want: [$want]" "stderr: [$ERR]"
    fi
}

# expect_stop <label> <want-exit> <stderr-text> <args>...
expect_stop() {
    local label="$1" want="$2" text="$3"
    shift 3
    run_check "$@"
    if [ "$STATUS" -eq "$want" ] && [ -z "$OUT" ] && printf '%s' "$ERR" | grep -qF -- "$text"; then
        pass "$label"
    else
        fail "$label" "exit: $STATUS (want $want)" "stdout: [$OUT]" "stderr: [$ERR]"
    fi
}

# --- A lower milestone with no tag is listed --------------------------------
setup_case untagged
echo '[{"number":7,"title":"v4.3.0: Planned"}]' > "$STATE/milestones.json"
expect_out "lower milestone, no tag -> listed" \
    "v4.3.0${TAB}v4.3.0: Planned" v4.4.0
if grep -qF "milestones?state=open&per_page=100 --paginate" "$STATE/calls"; then
    pass "milestones call asks for state=open and --paginate"
else
    fail "milestones call asks for state=open and --paginate" "calls: [$(cat "$STATE/calls")]"
fi

# --- A tag on origin means the milestone is released ------------------------
setup_case tagged
echo '[{"number":7,"title":"v4.3.0: Done"}]' > "$STATE/milestones.json"
tag v4.3.0
expect_out "lightweight tag on origin -> not listed" "" v4.4.0

setup_case annotated
echo '[{"number":7,"title":"v4.3.0: Done"}]' > "$STATE/milestones.json"
annotated_tag v4.3.0
expect_out "annotated tag on origin -> not listed" "" v4.4.0

setup_case twomilestones
echo '[{"number":1,"title":"v4.2.0: Done"},{"number":2,"title":"v4.3.0: Open"}]' > "$STATE/milestones.json"
tag v4.2.0
expect_out "only the untagged milestone is listed" \
    "v4.3.0${TAB}v4.3.0: Open" v4.4.0

# --- Lookalike refs do not count --------------------------------------------
setup_case lookalike
echo '[{"number":7,"title":"v1.2.0"}]' > "$STATE/milestones.json"
tag v1.2.0-rc1
tag v1.2.01
git -C "$WORK" push -q origin "main:refs/heads/milestone/v1.2.0"
expect_out "tag v1.2.0-rc1, tag v1.2.01, branch milestone/v1.2.0 -> v1.2.0 still listed" \
    "v1.2.0${TAB}v1.2.0" v1.3.0

# --- The <version> limit is strict ------------------------------------------
setup_case limit
echo '[{"number":1,"title":"v4.4.0: Same"},{"number":2,"title":"v4.5.0: Higher"},{"number":3,"title":"v4.3.9: Lower"}]' > "$STATE/milestones.json"
expect_out "same and higher versions -> not listed" \
    "v4.3.9${TAB}v4.3.9: Lower" v4.4.0

# --- Order ------------------------------------------------------------------
setup_case order
echo '[{"number":1,"title":"v1.10.0"},{"number":2,"title":"v1.9.0"},{"number":3,"title":"v1.9.10"},{"number":4,"title":"v1.9.2"}]' > "$STATE/milestones.json"
expect_out "version order: v1.9.0 < v1.9.2 < v1.9.10 < v1.10.0" \
    "v1.9.0${TAB}v1.9.0
v1.9.2${TAB}v1.9.2
v1.9.10${TAB}v1.9.10
v1.10.0${TAB}v1.10.0" v2.0.0
expect_out "argument v1.10.0 -> v1.9.x listed, v1.10.0 not" \
    "v1.9.0${TAB}v1.9.0
v1.9.2${TAB}v1.9.2
v1.9.10${TAB}v1.9.10" v1.10.0

setup_case fourpart
echo '[{"number":1,"title":"v2.30.4.2: Later"},{"number":2,"title":"v2.30.4: Base"},{"number":3,"title":"v2.30.4.1: Fix"}]' > "$STATE/milestones.json"
expect_out "four-part argument -> the lower three-part and four-part versions" \
    "v2.30.4${TAB}v2.30.4: Base
v2.30.4.1${TAB}v2.30.4.1: Fix" v2.30.4.2

setup_case leadingzero
echo '[{"number":1,"title":"v1.010.0"},{"number":2,"title":"v1.9.0"},{"number":3,"title":"v1.08.0"}]' > "$STATE/milestones.json"
expect_out "leading zeros are decimal, not octal" \
    "v1.08.0${TAB}v1.08.0
v1.9.0${TAB}v1.9.0
v1.010.0${TAB}v1.010.0" v2.0.0
expect_out "argument v1.09.0 -> only v1.08.0 is lower" \
    "v1.08.0${TAB}v1.08.0" v1.09.0

# --- Title forms ------------------------------------------------------------
setup_case titles
echo '[{"number":1,"title":"v3.0.0"},{"number":2,"title":"v3.1.0: Theme"},{"number":3,"title":"v3.2.0 Theme"},{"number":4,"title":"v3.3.0x"},{"number":5,"title":"Backlog"},{"number":6,"title":"v3.4"},{"number":7,"title":"v3.5.0.1"}]' > "$STATE/milestones.json"
expect_out "version alone, with ':' or with a space matches. Other titles are skipped" \
    "v3.0.0${TAB}v3.0.0
v3.1.0${TAB}v3.1.0: Theme
v3.2.0${TAB}v3.2.0 Theme
v3.5.0.1${TAB}v3.5.0.1" v9.0.0

setup_case none
expect_out "no open milestones -> empty output" "" v1.0.0

# --- Errors -> exit 1 -------------------------------------------------------
setup_case milestonefail
touch "$STATE/fail_milestones"
expect_stop "milestones call fails -> exit 1" 1 "cannot read the open milestones of $REPO_NAME" v1.0.0

setup_case noorigin
git -C "$WORK" remote remove origin
expect_stop "no origin -> exit 1" 1 "cannot read the tags on origin" v1.0.0

setup_case repofail
BINCOPY="$TMPROOT/bincopy"
cp -R "$REAL_REPO/plugins/flow/bin" "$BINCOPY"
printf '#!/bin/bash\necho "flow-repo: simulated failure (stub)" >&2\nexit 1\n' > "$BINCOPY/flow-repo"
chmod +x "$BINCOPY/flow-repo"
OUT="$(cd "$WORK" && PATH="$STUBDIR:$PATH" STUB_STATE="$STATE" STUB_LOG="$STATE/calls" \
    "$BINCOPY/flow-unreleased-milestones" v1.0.0 2>&1)"
STATUS=$?
if [ "$STATUS" -eq 1 ] && ! grep -q '/milestones' "$STATE/calls"; then
    pass "flow-repo fails -> exit 1, no milestones call"
else
    fail "flow-repo fails -> exit 1" "exit: $STATUS (want 1)" "calls: [$(cat "$STATE/calls")]" "output: [$OUT]"
fi

# --- Usage errors -> exit 2, no gh call -------------------------------------
setup_case usage
expect_stop "no argument -> exit 2" 2 "Usage: flow-unreleased-milestones <version>"
expect_stop "two arguments -> exit 2" 2 "Usage: flow-unreleased-milestones <version>" v1.0.0 v2.0.0
for bad in 1.2 v1.2 v1.2.0.1.2 v1.2.0-rc1 "" vx.y.z; do
    expect_stop "argument '$bad' -> exit 2" 2 "must be vX.Y.Z" "$bad"
done
if [ ! -s "$STATE/calls" ]; then
    pass "usage errors -> no gh call"
else
    fail "usage errors -> no gh call" "calls: [$(cat "$STATE/calls")]"
fi

# --- The script changes nothing ---------------------------------------------
setup_case readonly
echo '[{"number":7,"title":"v4.3.0"}]' > "$STATE/milestones.json"
run_check v4.4.0
if ! grep -qE -- '-X|POST|PATCH|DELETE' "$STATE/calls"; then
    pass "no POST, PATCH or DELETE call"
else
    fail "no POST, PATCH or DELETE call" "calls: [$(cat "$STATE/calls")]"
fi

# --- No LINES or COLUMNS variable -------------------------------------------
# bash 5.3 overwrites both in a terminal. These tests have no terminal, so
# only a check of the code can catch it.
BAD="$(grep -v '^[[:space:]]*#' "$SCRIPT" | grep -nwE 'LINES|COLUMNS')"
if [ -z "$BAD" ]; then
    pass "the script has no LINES or COLUMNS variable"
else
    fail "the script has no LINES or COLUMNS variable" "lines: [$BAD]"
fi

rm -rf "$TMPROOT"
harness_report
