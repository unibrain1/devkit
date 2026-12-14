#!/usr/bin/env bash
#
# Tests for flow-move-stable: create `stable`, fast-forward it, skip when it is
# already there, refuse a commit that is not a descendant, skip a repo with no
# marketplace.json, and never force.
#
# HERMETIC: a bare "origin" repo and a working clone under a temp dir. Real
# git runs against them. No network calls.
#
# Usage: bash tests/bin/test-flow-move-stable.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-move-stable"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
export GIT_AUTHOR_NAME="test-move-stable"
export GIT_AUTHOR_EMAIL="test-move-stable@localhost"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

# setup_case <name> [nomarket|othermarket|badmarket]
# Sets ORIGIN and WORK. WORK has one commit C1 on main, pushed. C1 has a
# marketplace.json named devkit unless the second argument is "nomarket" (no
# file) or "othermarket" (a file with another name).
setup_case() {
    local dir="$TMPROOT/$1"
    ORIGIN="$dir/origin.git"
    WORK="$dir/work"
    mkdir -p "$dir"
    git init -q --bare "$ORIGIN"
    git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
    git clone -q "$ORIGIN" "$WORK" 2>/dev/null
    (
        cd "$WORK" || exit 1
        git checkout -q -b main
        if [ "${2:-}" != "nomarket" ]; then
            mkdir -p .claude-plugin
            if [ "${2:-}" = "othermarket" ]; then
                echo '{"name": "other"}' > .claude-plugin/marketplace.json
            elif [ "${2:-}" = "badmarket" ]; then
                echo '{ not json' > .claude-plugin/marketplace.json
            else
                echo '{"name": "devkit"}' > .claude-plugin/marketplace.json
            fi
            git add .claude-plugin/marketplace.json
        fi
        echo one > file.txt
        git add file.txt
        git commit -q -m one
        git push -q origin main
    ) || exit 1
}

# commit <message>: a commit on the current branch of WORK. Prints its SHA.
commit() {
    (
        cd "$WORK" || exit 1
        echo "$1" >> file.txt
        git commit -q -am "$1"
        git rev-parse HEAD
    )
}

stable_sha() { git -C "$ORIGIN" rev-parse -q --verify refs/heads/stable 2>/dev/null; }

# run_move <args...>: runs the script in WORK. Sets OUT and STATUS.
run_move() {
    OUT="$(cd "$WORK" && "$SCRIPT" "$@" 2>&1)"
    STATUS=$?
}

# check <label> <want-exit> <want-stable> [<output-fragment>]
check() {
    local label="$1" want_exit="$2" want_stable="$3" frag="${4:-}" have
    have="$(stable_sha)"
    if [ "$STATUS" -eq "$want_exit" ] && [ "$have" = "$want_stable" ] \
        && { [ -z "$frag" ] || printf '%s' "$OUT" | grep -qF -- "$frag"; }; then
        pass "$label"
    else
        fail "$label" "exit: $STATUS (want $want_exit)" "stable: [$have] (want [$want_stable])" \
            "want output to hold: [$frag]" "output: [$OUT]"
    fi
}

# --- stable absent -> created ----------------------------------------------
setup_case create
C1="$(git -C "$WORK" rev-parse HEAD)"
run_move "$C1"
check "stable absent -> created at the commit, exit 0" 0 "$C1" "stable is at $C1."

# --- fast-forward ----------------------------------------------------------
setup_case ff
C1="$(git -C "$WORK" rev-parse HEAD)"
run_move "$C1"
C2="$(commit two)"
git -C "$WORK" push -q origin main
run_move "$C2"
check "stable at C1, move to C2 -> fast-forward, exit 0" 0 "$C2"

# --- already at the commit ------------------------------------------------
setup_case same
C1="$(git -C "$WORK" rev-parse HEAD)"
run_move "$C1"
run_move "$C1"
check "stable already at the commit -> skip, exit 0" 0 "$C1" "Skip."

# --- the commit is an ancestor (older) -> refuse ---------------------------
setup_case older
C1="$(git -C "$WORK" rev-parse HEAD)"
C2="$(commit two)"
git -C "$WORK" push -q origin main
run_move "$C2"
run_move "$C1"
check "stable ahead of the commit -> exit 1, stable unchanged" 1 "$C2" "not an ancestor"

# --- diverged stable -> exit 1, never forced -------------------------------
setup_case diverged
C1="$(git -C "$WORK" rev-parse HEAD)"
run_move "$C1"
git -C "$WORK" checkout -q -b other
S2="$(commit stable-only)"
git -C "$WORK" push -q origin "other:refs/heads/stable"
git -C "$WORK" checkout -q main
D2="$(commit main-only)"
run_move "$D2"
check "diverged stable -> exit 1, not forced, stable unchanged" 1 "$S2" "not an ancestor"

# --- commit that origin has not got, local only ---------------------------
setup_case localonly
C1="$(git -C "$WORK" rev-parse HEAD)"
run_move "$C1"
C2="$(commit local-only)"
run_move "$C2"
check "commit only in the local clone -> pushed with stable, exit 0" 0 "$C2"

# --- unknown commit --------------------------------------------------------
setup_case unknown
run_move 0123456789abcdef0123456789abcdef01234567
check "unknown commit -> exit 2, no stable" 2 "" "is not a commit"

# --- usage errors ----------------------------------------------------------
setup_case usage
run_move
check "no argument -> exit 2, usage, no stable" 2 "" "Usage:"
run_move a b
check "two arguments -> exit 2, usage, no stable" 2 "" "Usage:"
run_move ""
check "empty argument -> exit 2, usage, no stable" 2 "" "Usage:"

# --- no marketplace.json ---------------------------------------------------
setup_case nomarket nomarket
C1="$(git -C "$WORK" rev-parse HEAD)"
run_move "$C1"
check "no marketplace.json -> skip, exit 0, nothing pushed" 0 "" "named devkit"

# --- marketplace.json with another name -----------------------------------
setup_case othermarket othermarket
C1="$(git -C "$WORK" rev-parse HEAD)"
run_move "$C1"
check "marketplace.json named other -> skip, exit 0, nothing pushed" 0 "" "named devkit"

# --- marketplace.json that does not parse --------------------------------
setup_case badmarket badmarket
C1="$(git -C "$WORK" rev-parse HEAD)"
run_move "$C1"
check "marketplace.json does not parse -> exit 2, nothing pushed" 2 "" "cannot parse"

# --- origin unreadable -----------------------------------------------------
setup_case noorigin
C1="$(git -C "$WORK" rev-parse HEAD)"
git -C "$WORK" remote set-url origin "$TMPROOT/does-not-exist.git"
run_move "$C1"
if [ "$STATUS" -eq 2 ] && printf '%s' "$OUT" | grep -qF "cannot read origin"; then
    pass "origin unreadable -> exit 2"
else
    fail "origin unreadable -> exit 2" "exit: $STATUS" "output: [$OUT]"
fi

harness_report
