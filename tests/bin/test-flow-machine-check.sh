#!/bin/bash
#
# Tests for plugins/flow/bin/flow-machine-check: the check that this machine
# has the tools that the flow commands use.
#
# HERMETIC: each case runs the script with PATH set to one stub folder only.
# The stub folder holds a stub uname and the stub tools that the case
# selects, so the real tools on this machine never change a result.
#
# Usage: bash tests/bin/test-flow-machine-check.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-machine-check"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(cd -P "$(mktemp -d)" && pwd)" || exit 1

# make_stubs <dir> <os> <gh-auth-rc> <tool>...: a stub folder with a uname
# that prints <os>, and one stub for each <tool>. The gh stub exits
# <gh-auth-rc> for "gh auth status".
make_stubs() {
    local dir="$1" os="$2" auth_rc="$3" tool
    shift 3
    rm -rf "$dir"
    mkdir -p "$dir"
    printf '#!/bin/sh\necho %s\n' "$os" > "$dir/uname"
    chmod +x "$dir/uname"
    # The script starts with "#!/usr/bin/env bash", so env must find bash.
    ln -s "$(command -v bash)" "$dir/bash"
    for tool in "$@"; do
        if [ "$tool" = "gh" ]; then
            # The stub reads its own $1 and $2, so single quotes are on purpose.
            # shellcheck disable=SC2016
            printf '#!/bin/sh\n[ "$1 $2" = "auth status" ] && exit %s\nexit 0\n' "$auth_rc" > "$dir/gh"
        else
            printf '#!/bin/sh\nexit 0\n' > "$dir/$tool"
        fi
        chmod +x "$dir/$tool"
    done
}

# run <stub-dir> <args...>: sets OUT, ERR, RC.
run() {
    local dir="$1"
    shift
    OUT="$(PATH="$dir" "$SCRIPT" "$@" 2>"$TMPROOT/stderr")"
    RC=$?
    ERR="$(cat "$TMPROOT/stderr")"
}

# expect <label> <want-rc> <want-stdout>
expect() {
    if [ "$RC" -eq "$2" ] && [ "$OUT" = "$3" ]; then
        pass "$1"
    else
        fail "$1" "exit: $RC (want $2)" "stdout: [$OUT]" "want:   [$3]" "stderr: [$ERR]"
    fi
}

STUBS="$TMPROOT/stubs"

make_stubs "$STUBS" Darwin 0 git gh jq pre-commit op
run "$STUBS"
expect "all tools present, gh logged in: exit 0, no output" 0 ""

make_stubs "$STUBS" Darwin 0 git gh pre-commit op
run "$STUBS"
expect "jq absent on Darwin: missing line with brew, exit 1" 1 \
    "missing jq  install: brew install jq"

make_stubs "$STUBS" Darwin 0 git gh jq pre-commit
run "$STUBS"
expect "only op absent: optional line, exit 0" 0 \
    "optional op  install: brew install --cask 1password-cli"

make_stubs "$STUBS" Darwin 1 git gh jq pre-commit op
run "$STUBS"
expect "gh auth status fails: not-logged-in line, exit 1" 1 \
    "not-logged-in gh  fix: gh auth login"

make_stubs "$STUBS" Darwin 1 git jq pre-commit op
run "$STUBS"
expect "gh absent: missing line only, no not-logged-in line" 1 \
    "missing gh  install: brew install gh"

make_stubs "$STUBS" Linux 0 git gh pre-commit
run "$STUBS"
expect "uname not Darwin: docs URLs in place of brew" 1 \
    "missing jq  install: https://jqlang.github.io/jq/download/
optional op  install: https://developer.1password.com/docs/cli/get-started/"

make_stubs "$STUBS" Darwin 0 git gh jq pre-commit op
run "$STUBS" --extra
if [ "$RC" -eq 2 ] && [ -z "$OUT" ] && [ -n "$ERR" ]; then
    pass "extra argument: exit 2, usage on stderr"
else
    fail "extra argument: exit 2, usage on stderr" "exit: $RC (want 2)" "stdout: [$OUT]" "stderr: [$ERR]"
fi

harness_report
