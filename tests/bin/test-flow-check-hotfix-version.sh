#!/bin/bash
#
# Tests for flow-check-hotfix-version: the next patch tag, a collision with
# a milestone branch on origin, a collision with an open GitHub milestone,
# no collision, the paginated milestones call, and the error exits.
#
# HERMETIC: each case uses a bare "origin" repo and a working clone under a
# temp dir. The shared stub `gh` (tests/lib/gh-stub.sh) goes first on PATH.
# Its STUB_EXTRA handler answers the milestones call from a fixture file.
# Each gh call goes to a log. No network calls.
#
# Usage: bash tests/bin/test-flow-check-hotfix-version.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"
# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/gh-stub.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-check-hotfix-version"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1

# A GIT_DIR or GIT_WORK_TREE from the caller would send the fixture's git
# commands to the caller's repo, not to $TMPROOT.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

export GIT_AUTHOR_NAME="test-check-hotfix-version"
export GIT_AUTHOR_EMAIL="test-check-hotfix-version@localhost"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

REPO_NAME="example-org/example-repo"

STUBDIR="$TMPROOT/bin"
gh_stub_install "$STUBDIR" || exit 1
export STUB_EXTRA="$TMPROOT/gh-extra"
cat > "$STUB_EXTRA" <<'STUB'
#!/bin/bash
# Exit 3: the call is not for this handler. The shared stub goes on.
# State files in $STUB_STATE: milestones.json (the open milestones; []
# when absent), fail_milestones (the milestones call fails).
S="$STUB_STATE"
case "$*" in
    "api repos/"*"/milestones?"*)
        if [ -f "$S/fail_milestones" ]; then
            echo "HTTP 502: simulated milestones failure (stub)" >&2
            exit 1
        fi
        filter="."
        while [ $# -gt 0 ]; do
            [ "$1" = "--jq" ] && filter="$2"
            shift
        done
        if [ -f "$S/milestones.json" ]; then
            jq -r "$filter" "$S/milestones.json"
        else
            echo '[]' | jq -r "$filter"
        fi ;;
    *)
        exit 3 ;;
esac
STUB
chmod +x "$STUB_EXTRA"

# setup_case <name>: a new bare origin, a clone with one commit on main, and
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

# run_check <args>...: run the script in $WORK. Sets OUT (stdout), ERR
# (stderr) and STATUS.
run_check() {
    local errfile="$STATE/stderr"
    OUT="$(cd "$WORK" && PATH="$STUBDIR:$PATH" STUB_STATE="$STATE" STUB_LOG="$STATE/calls" \
        STUB_REPO="$REPO_NAME" "$SCRIPT" "$@" 2>"$errfile")"
    STATUS=$?
    ERR="$(cat "$errfile")"
}

# expect_free <label> <last-tag> <next-tag>
expect_free() {
    run_check "$2"
    if [ "$STATUS" -eq 0 ] && [ "$OUT" = "$3" ]; then
        pass "$1"
    else
        fail "$1" "exit: $STATUS (want 0)" "stdout: [$OUT] (want $3)" "stderr: [$ERR]"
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

# --- No collision -> exit 0, prints the next tag --------------------------
setup_case free
echo '[{"title":"v1.5.0: Later"}]' > "$STATE/milestones.json"
expect_free "no collision -> v1.4.1" v1.4.0 v1.4.1
if grep -qxF "api repos/$REPO_NAME/milestones?state=open&per_page=100 --paginate --jq .[].title" "$STATE/calls"; then
    pass "milestones call -> --paginate"
else
    fail "milestones call -> --paginate" "calls: [$(cat "$STATE/calls")]"
fi
expect_free "patch 9 -> patch 10" v2.7.9 v2.7.10

# --- A milestone branch on origin -> exit 1 --------------------------------
setup_case branch
git -C "$WORK" push -q origin main:refs/heads/milestone/v1.4.1
expect_stop "milestone/v1.4.1 on origin -> exit 1" 1 "milestone/v1.4.1 exists on origin. The open milestone has the version v1.4.1" v1.4.0
if ! grep -q '/milestones' "$STATE/calls"; then
    pass "branch collision -> no milestones call"
else
    fail "branch collision -> no milestones call" "calls: [$(cat "$STATE/calls")]"
fi
# A branch for another version does not block.
setup_case otherbranch
git -C "$WORK" push -q origin main:refs/heads/milestone/v1.4.10
git -C "$WORK" push -q origin main:refs/heads/milestone/v1.5.0
expect_free "milestone/v1.4.10 and v1.5.0 on origin -> v1.4.1 free" v1.4.0 v1.4.1

# --- An open milestone with the next version -> exit 1 --------------------
setup_case milestone
for title in "v2.7.5 Loading & Interaction Polish" "v2.7.5: Polish" "v2.7.5"; do
    printf '[{"title":"v2.8.0"},{"title":"%s"}]' "$title" > "$STATE/milestones.json"
    expect_stop "open milestone '$title' -> exit 1" 1 "the open milestone '$title' has the version v2.7.5" v2.7.4
done

# --- Titles that only start like the next version do not block ------------
setup_case othermilestone
echo '[{"title":"v1.4.10: x"},{"title":"v1.4.1x"},{"title":"v1.4.1.1"}]' > "$STATE/milestones.json"
expect_free "open milestones v1.4.10, v1.4.1x, v1.4.1.1 -> v1.4.1 free" v1.4.0 v1.4.1

# --- Errors -> exit 1 -------------------------------------------------------
setup_case milestonefail
touch "$STATE/fail_milestones"
expect_stop "milestones call fails -> exit 1" 1 "cannot read the open milestones of $REPO_NAME" v1.4.0

setup_case noorigin
git -C "$WORK" remote remove origin
expect_stop "no origin -> exit 1" 1 "cannot read the branches on origin" v1.4.0

setup_case repofail
BINCOPY="$TMPROOT/bincopy"
cp -R "$REAL_REPO/plugins/flow/bin" "$BINCOPY"
printf '#!/bin/bash\necho "flow-repo: simulated failure (stub)" >&2\nexit 1\n' > "$BINCOPY/flow-repo"
chmod +x "$BINCOPY/flow-repo"
OUT="$(cd "$WORK" && PATH="$STUBDIR:$PATH" STUB_STATE="$STATE" STUB_LOG="$STATE/calls" \
    "$BINCOPY/flow-check-hotfix-version" v1.4.0 2>&1)"
STATUS=$?
if [ "$STATUS" -eq 1 ] && ! grep -q '/milestones' "$STATE/calls"; then
    pass "flow-repo fails -> exit 1, no milestones call"
else
    fail "flow-repo fails -> exit 1" "exit: $STATUS (want 1)" "calls: [$(cat "$STATE/calls")]" "output: [$OUT]"
fi

# --- Usage errors -> exit 2, no git or gh call -----------------------------
setup_case usage
expect_stop "no argument -> exit 2" 2 "Usage: flow-check-hotfix-version <last-tag>"
expect_stop "two arguments -> exit 2" 2 "Usage:" v1.4.0 v1.4.1
for bad in 1.4.0 v1.4 v1.4.0.1 v1.4.0-rc1 "" vx.y.z; do
    expect_stop "argument '$bad' -> exit 2" 2 "must be vX.Y.Z" "$bad"
done
if [ ! -s "$STATE/calls" ]; then
    pass "usage errors -> no gh call"
else
    fail "usage errors -> no gh call" "calls: [$(cat "$STATE/calls")]"
fi

rm -rf "$TMPROOT"
harness_report
