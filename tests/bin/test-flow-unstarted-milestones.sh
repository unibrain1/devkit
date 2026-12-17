#!/bin/bash
#
# Tests for flow-unstarted-milestones: an open milestone with no branch on
# origin is listed, a milestone with a branch is not, the <version> limit,
# sealed and unsealed, the title forms, the version order, the paginated
# calls, and the error exits.
#
# HERMETIC: each case uses a bare "origin" repo and a working repo under a
# temp dir. The shared stub `gh` (tests/lib/gh-stub.sh) goes first on PATH.
# Its STUB_EXTRA handler answers the milestones and issues calls from
# fixture files. Each gh call goes to a log. No network calls.
#
# Usage: bash tests/bin/test-flow-unstarted-milestones.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"
# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/gh-stub.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-unstarted-milestones"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1

# A GIT_DIR or GIT_WORK_TREE from the caller would send the fixture's git
# commands to the caller's repo, not to $TMPROOT.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR

export GIT_AUTHOR_NAME="test-unstarted-milestones"
export GIT_AUTHOR_EMAIL="test-unstarted-milestones@localhost"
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
#   issues-<n>.json   The open issues of milestone <n>. An absent file means [].
#   fail_milestones, fail_issues   The call fails.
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
    "api repos/"*"/issues?milestone="*)
        if [ -f "$S/fail_issues" ]; then
            echo "HTTP 502: simulated issues failure (stub)" >&2
            exit 1
        fi
        n="${2#*milestone=}"
        n="${n%%&*}"
        file="$S/issues-$n.json" ;;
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

# branch <version>: push milestone/<version> to origin.
branch() {
    git -C "$WORK" push -q origin "main:refs/heads/milestone/$1"
}

# issues <milestone-number> <label-list>...: write the open issues of the
# milestone. Each argument is one issue, with its labels comma-separated
# ("-" for none, "pr" for a pull request).
issues() {
    local n="$1" json="[" sep="" i=0 labels
    shift
    for labels in "$@"; do
        i=$((i + 1))
        if [ "$labels" = "pr" ]; then
            json="$json$sep{\"number\":$i,\"labels\":[{\"name\":\"status:ready\"}],\"pull_request\":{}}"
        elif [ "$labels" = "-" ]; then
            json="$json$sep{\"number\":$i,\"labels\":[]}"
        else
            json="$json$sep{\"number\":$i,\"labels\":[$(printf '%s' "$labels" | tr ',' '\n' | sed 's/.*/{"name":"&"}/' | paste -sd, -)]}"
        fi
        sep=","
    done
    printf '%s]\n' "$json" > "$STATE/issues-$n.json"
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

# --- A sealed v4.3.0 with no branch, next to an unsealed v4.4.0 -------------
setup_case issue
echo '[{"number":7,"title":"v4.3.0: Planned"},{"number":8,"title":"v4.4.0: Next"}]' > "$STATE/milestones.json"
issues 7 status:ready status:ready,bug
issues 8 -
expect_out "no argument -> both listed, lowest first" \
    "v4.3.0${TAB}sealed${TAB}2${TAB}v4.3.0: Planned
v4.4.0${TAB}unsealed${TAB}1${TAB}v4.4.0: Next"
expect_out "argument v4.4.0 -> only the lower v4.3.0" \
    "v4.3.0${TAB}sealed${TAB}2${TAB}v4.3.0: Planned" v4.4.0
if grep -qxF "api repos/$REPO_NAME/milestones?state=open&per_page=100 --paginate --jq .[] | [.number, .title] | @tsv" "$STATE/calls" \
    && grep -qF "api repos/$REPO_NAME/issues?milestone=7&state=open&per_page=100 --paginate --jq" "$STATE/calls"; then
    pass "milestones and issues calls -> --paginate"
else
    fail "milestones and issues calls -> --paginate" "calls: [$(cat "$STATE/calls")]"
fi

# --- A branch on origin means the milestone started -------------------------
setup_case started
echo '[{"number":7,"title":"v4.3.0: Planned"}]' > "$STATE/milestones.json"
issues 7 status:ready
branch v4.3.0
expect_out "milestone/v4.3.0 on origin -> not listed" "" v4.4.0
if ! grep -q 'issues?milestone=7' "$STATE/calls"; then
    pass "started milestone -> no issues call"
else
    fail "started milestone -> no issues call" "calls: [$(cat "$STATE/calls")]"
fi
# Only the exact branch counts: milestone/v4.3.0x and v4.3.01 are other names.
setup_case nearbranch
echo '[{"number":7,"title":"v4.3.0"}]' > "$STATE/milestones.json"
issues 7 status:ready
branch v4.3.0x
branch v4.3.01
expect_out "milestone/v4.3.0x and v4.3.01 on origin -> v4.3.0 still listed" \
    "v4.3.0${TAB}sealed${TAB}1${TAB}v4.3.0" v4.4.0

# --- The <version> limit ----------------------------------------------------
setup_case limit
echo '[{"number":1,"title":"v4.4.0: Same"},{"number":2,"title":"v4.5.0: Higher"},{"number":3,"title":"v4.3.9: Lower"}]' > "$STATE/milestones.json"
expect_out "same and higher versions -> not listed" \
    "v4.3.9${TAB}unsealed${TAB}0${TAB}v4.3.9: Lower" v4.4.0

setup_case order
echo '[{"number":1,"title":"v1.10.0"},{"number":2,"title":"v1.9.0"},{"number":3,"title":"v1.9.10"},{"number":4,"title":"v1.9.2"}]' > "$STATE/milestones.json"
expect_out "version order: v1.9.2 < v1.9.10 < v1.10.0" \
    "v1.9.0${TAB}unsealed${TAB}0${TAB}v1.9.0
v1.9.2${TAB}unsealed${TAB}0${TAB}v1.9.2
v1.9.10${TAB}unsealed${TAB}0${TAB}v1.9.10
v1.10.0${TAB}unsealed${TAB}0${TAB}v1.10.0"
expect_out "argument v1.10.0 -> v1.9.x listed, v1.10.0 not" \
    "v1.9.0${TAB}unsealed${TAB}0${TAB}v1.9.0
v1.9.2${TAB}unsealed${TAB}0${TAB}v1.9.2
v1.9.10${TAB}unsealed${TAB}0${TAB}v1.9.10" v1.10.0

# --- Sealed and unsealed ----------------------------------------------------
setup_case seal
echo '[{"number":1,"title":"v2.0.0"},{"number":2,"title":"v2.1.0"},{"number":3,"title":"v2.2.0"}]' > "$STATE/milestones.json"
issues 1 status:ready -
issues 2 pr
issues 3 status:ready pr -
expect_out "an unready issue -> unsealed, a PR only -> 0 open, a PR beside issues -> not counted" \
    "v2.0.0${TAB}unsealed${TAB}2${TAB}v2.0.0
v2.1.0${TAB}unsealed${TAB}0${TAB}v2.1.0
v2.2.0${TAB}unsealed${TAB}2${TAB}v2.2.0"

# --- Title forms ------------------------------------------------------------
setup_case titles
echo '[{"number":1,"title":"v3.0.0"},{"number":2,"title":"v3.1.0: Theme"},{"number":3,"title":"v3.2.0 Theme"},{"number":4,"title":"v3.3.0x"},{"number":5,"title":"Backlog"},{"number":6,"title":"v3.4"},{"number":7,"title":"v3.5.0.1"}]' > "$STATE/milestones.json"
expect_out "version alone, with ':' or with a space matches. Other titles are skipped" \
    "v3.0.0${TAB}unsealed${TAB}0${TAB}v3.0.0
v3.1.0${TAB}unsealed${TAB}0${TAB}v3.1.0: Theme
v3.2.0${TAB}unsealed${TAB}0${TAB}v3.2.0 Theme
v3.5.0.1${TAB}unsealed${TAB}0${TAB}v3.5.0.1"

setup_case fourpart
echo '[{"number":1,"title":"v2.30.4.2: Later"},{"number":2,"title":"v2.30.4: Base"},{"number":3,"title":"v2.30.4.1: Fix"}]' > "$STATE/milestones.json"
expect_out "four-part argument -> the lower three-part and four-part versions" \
    "v2.30.4${TAB}unsealed${TAB}0${TAB}v2.30.4: Base
v2.30.4.1${TAB}unsealed${TAB}0${TAB}v2.30.4.1: Fix" v2.30.4.2

setup_case leadingzero
echo '[{"number":1,"title":"v1.010.0"},{"number":2,"title":"v1.9.0"},{"number":3,"title":"v1.08.0"}]' > "$STATE/milestones.json"
expect_out "leading zeros are decimal, not octal" \
    "v1.08.0${TAB}unsealed${TAB}0${TAB}v1.08.0
v1.9.0${TAB}unsealed${TAB}0${TAB}v1.9.0
v1.010.0${TAB}unsealed${TAB}0${TAB}v1.010.0"
expect_out "argument v1.010.0 -> v1.9.0 is lower" \
    "v1.08.0${TAB}unsealed${TAB}0${TAB}v1.08.0
v1.9.0${TAB}unsealed${TAB}0${TAB}v1.9.0" v1.010.0
expect_out "argument v1.09.0 -> only v1.08.0 is lower" \
    "v1.08.0${TAB}unsealed${TAB}0${TAB}v1.08.0" v1.09.0

setup_case none
expect_out "no open milestones -> empty output" "" v1.0.0

# --- Errors -> exit 1 -------------------------------------------------------
setup_case milestonefail
touch "$STATE/fail_milestones"
expect_stop "milestones call fails -> exit 1" 1 "cannot read the open milestones of $REPO_NAME"

setup_case issuesfail
echo '[{"number":7,"title":"v4.3.0: Planned"}]' > "$STATE/milestones.json"
touch "$STATE/fail_issues"
expect_stop "issues call fails -> exit 1" 1 "cannot read the open issues of milestone 'v4.3.0: Planned'"

setup_case noorigin
git -C "$WORK" remote remove origin
expect_stop "no origin -> exit 1" 1 "cannot read the branches on origin"

setup_case repofail
BINCOPY="$TMPROOT/bincopy"
cp -R "$REAL_REPO/plugins/flow/bin" "$BINCOPY"
printf '#!/bin/bash\necho "flow-repo: simulated failure (stub)" >&2\nexit 1\n' > "$BINCOPY/flow-repo"
chmod +x "$BINCOPY/flow-repo"
OUT="$(cd "$WORK" && PATH="$STUBDIR:$PATH" STUB_STATE="$STATE" STUB_LOG="$STATE/calls" \
    "$BINCOPY/flow-unstarted-milestones" 2>&1)"
STATUS=$?
if [ "$STATUS" -eq 1 ] && ! grep -q '/milestones' "$STATE/calls"; then
    pass "flow-repo fails -> exit 1, no milestones call"
else
    fail "flow-repo fails -> exit 1" "exit: $STATUS (want 1)" "calls: [$(cat "$STATE/calls")]" "output: [$OUT]"
fi

# --- Usage errors -> exit 2, no gh call -------------------------------------
setup_case usage
expect_stop "two arguments -> exit 2" 2 "Usage: flow-unstarted-milestones [<version>]" v1.0.0 v2.0.0
for bad in 4.4.0 v4.4 v4.4.0.1.2 v4.4.0-rc1 "" vx.y.z; do
    expect_stop "argument '$bad' -> exit 2" 2 "must be vX.Y.Z" "$bad"
done
if [ ! -s "$STATE/calls" ]; then
    pass "usage errors -> no gh call"
else
    fail "usage errors -> no gh call" "calls: [$(cat "$STATE/calls")]"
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
