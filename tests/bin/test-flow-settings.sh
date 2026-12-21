#!/bin/bash
#
# Tests for plugins/flow/bin/flow-settings: --status and --apply of the allow
# entries in .claude/settings.json. --apply must keep each other key, never
# write through a symbolic link, and never write when nothing is missing.
#
# HERMETIC: each case runs in a throwaway git repo (mktemp -d). The cases use
# a fake plugin tree with a fixture template of three rules (A, B, C) and a
# second B, to test that the script lists each rule once. One case runs the
# real script with the real template.
#
# Usage: bash tests/bin/test-flow-settings.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

# The write-failure case makes a folder read-only. Make all of $TMPROOT
# writable again, so rm -rf can remove it.
# shellcheck disable=SC2329 # called only through the EXIT trap
cleanup() {
    cd / || true
    if [ -n "${TMPROOT:-}" ]; then
        chmod -R u+rwx "$TMPROOT" 2>/dev/null
        rm -rf "$TMPROOT"
    fi
}

IS_ROOT=0
[ "$(id -u)" -eq 0 ] && IS_ROOT=1

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
REAL_SCRIPT="$REAL_REPO/plugins/flow/bin/flow-settings"

TMPROOT="$(cd -P "$(mktemp -d)" && pwd)" || exit 1
PLUGIN="$TMPROOT/plugin"
SCRIPT="$PLUGIN/bin/flow-settings"
TPL="$PLUGIN/templates/other/.claude/settings.json"
OUTSIDE="$TMPROOT/outside"

mkdir -p "$PLUGIN/bin" "$(dirname "$TPL")" "$OUTSIDE"
cp "$REAL_SCRIPT" "$SCRIPT"
chmod 755 "$SCRIPT"
printf '{"permissions":{"allow":["A","B","C","B"]},"env":{"X":"1"}}\n' > "$TPL"

# new_repo <name>: make an empty git repo in $TMPROOT and cd into it.
new_repo() {
    REPO="$TMPROOT/$1"
    git init -q "$REPO" >/dev/null 2>&1
    cd "$REPO" || exit 1
}

# put <json>: write .claude/settings.json in the current repo.
put() {
    mkdir -p .claude
    printf '%s' "$1" > .claude/settings.json
}

# run <args...>: run the fixture script. Sets OUT, ERR, RC.
run() {
    OUT="$("$SCRIPT" "$@" 2>"$TMPROOT/stderr")"
    RC=$?
    ERR="$(cat "$TMPROOT/stderr")"
}

# expect_rc <label> <want-rc>
expect_rc() {
    if [ "$RC" -eq "$2" ]; then
        pass "$1"
    else
        fail "$1" "exit: $RC (want $2)" "stdout: [$OUT]" "stderr: [$ERR]"
    fi
}

# expect_run <label> <want-rc> <want-stdout> <args...>
expect_run() {
    local label="$1" rc="$2" want="$3"
    shift 3
    run "$@"
    if [ "$RC" -eq "$rc" ] && [ "$OUT" = "$want" ]; then
        pass "$label"
    else
        fail "$label" "exit: $RC (want $rc)" "stdout: [$OUT]" "want:   [$want]" "stderr: [$ERR]"
    fi
}

# expect_eq <label> <got> <want>
expect_eq() {
    if [ "$2" = "$3" ]; then
        pass "$1"
    else
        fail "$1" "got:  [$2]" "want: [$3]"
    fi
}

allow() { jq -c '.permissions.allow' .claude/settings.json; }

MISSING_ALL="missing A
missing B
missing C"

# --- 1-4: status ---------------------------------------------------------

new_repo c1
put '{"permissions":{"allow":["A","B","C"]}}'
expect_run "1 status, all present -> 0, no output" 0 "" --status

new_repo c2
put '{"permissions":{"allow":["A"]}}'
expect_run "2 status, allow=[A] -> missing B, C in order, 1" 1 "missing B
missing C" --status

new_repo c3
put '{"permissions":{"allow":["A"],"ask":["B"],"deny":["C"]}}'
expect_run "3 status, B in ask, C in deny -> 0, no output" 0 "" --status

new_repo c4
put '{}'
expect_run "4 status, {} -> three missing, 1" 1 "$MISSING_ALL" --status

# --- 5-13: apply ---------------------------------------------------------

new_repo c5
put '{"permissions":{"allow":["A"]}}'
run --apply
expect_rc "5 apply, allow=[A] -> 0" 0
expect_eq "5 allow is [A,B,C]" "$(allow)" '["A","B","C"]'
expect_run "5 status after apply -> 0" 0 "" --status

new_repo c6
put '{"permissions":{"allow":["Z","A","Y"]}}'
run --apply
expect_rc "6 apply, allow=[Z,A,Y] -> 0" 0
expect_eq "6 entries appended in order" "$(allow)" '["Z","A","Y","B","C"]'

new_repo c7
put '{"zzz":{"k":[1,2]},"hooks":{"Stop":[]},"attribution":{"commit":""},"env":{"E":"1"},"permissions":{"allow":["A"],"ask":["Q"],"deny":["D"],"extra":true},"unknown":7}'
before="$(jq -S 'del(.permissions.allow)' .claude/settings.json)"
run --apply
expect_rc "7 apply, other keys -> 0" 0
expect_eq "7 all but allow is the same" "$(jq -S 'del(.permissions.allow)' .claude/settings.json)" "$before"
expect_eq "7 allow changed" "$(allow)" '["A","B","C"]'

new_repo c8
put '{"permissions":{"allow":["A"],"ask":["B"],"deny":["C"]}}'
run --apply
expect_rc "8 apply, B in ask, C in deny -> 0" 0
expect_eq "8 allow, ask, deny unchanged" "$(jq -c '.permissions' .claude/settings.json)" '{"allow":["A"],"ask":["B"],"deny":["C"]}'

new_repo c9
put '{"permissions":{"allow":["A"]}}'
run --apply
cp .claude/settings.json "$TMPROOT/c9.first"
run --apply
expect_rc "9 apply two times: second -> 0" 0
if cmp -s .claude/settings.json "$TMPROOT/c9.first"; then
    pass "9 second apply leaves the file the same"
else
    fail "9 second apply leaves the file the same"
fi

new_repo c10
put '{
    "permissions": {
        "allow": ["A", "B", "C"]
    }
}'
cp .claude/settings.json "$TMPROOT/c10.first"
run --apply
expect_rc "10 apply, nothing missing -> 0" 0
if cmp -s .claude/settings.json "$TMPROOT/c10.first"; then
    pass "10 file is byte for byte the same (4-space, no final newline)"
else
    fail "10 file is byte for byte the same (4-space, no final newline)"
fi

new_repo c11
put '{"hooks":{}}'
run --apply
expect_rc "11 apply, {hooks} -> 0" 0
expect_eq "11 allow made, hooks kept" "$(jq -c '[.permissions.allow, .hooks]' .claude/settings.json)" '[["A","B","C"],{}]'

new_repo c12
put '{"permissions":{"deny":["D"]}}'
run --apply
expect_rc "12 apply, only deny -> 0" 0
expect_eq "12 allow made, deny kept" "$(jq -c '.permissions' .claude/settings.json)" '{"deny":["D"],"allow":["A","B","C"]}'

new_repo c13
put '{"permissions":{"allow":["A"]}}'
run --apply
expect_rc "13 apply -> 0" 0
expect_eq "13 output is 2-space indent with a final newline" \
    "$(cat .claude/settings.json; echo x)" "$(jq --indent 2 . .claude/settings.json; echo x)"
if [ -z "$(find .claude -name '.settings.*')" ]; then
    pass "13 no temp file is left"
else
    fail "13 no temp file is left" "$(find .claude -name '.settings.*')"
fi

# --- 14: not valid JSON --------------------------------------------------

new_repo c14
put '{"permissions": '
cp .claude/settings.json "$TMPROOT/c14.first"
run --status
expect_rc "14 status, bad JSON -> 2" 2
run --apply
expect_rc "14 apply, bad JSON -> 2" 2
if cmp -s .claude/settings.json "$TMPROOT/c14.first"; then
    pass "14 bad JSON file is unchanged"
else
    fail "14 bad JSON file is unchanged"
fi

# --- 15: symbolic link ---------------------------------------------------

new_repo c15
mkdir .claude
printf '{}' > "$OUTSIDE/real.json"
ln -s "$OUTSIDE/real.json" .claude/settings.json
run --apply
expect_rc "15 apply, file is a link -> 2" 2
run --status
expect_rc "15 status, file is a link -> 2" 2
if [ -L .claude/settings.json ] && [ "$(cat "$OUTSIDE/real.json")" = "{}" ]; then
    pass "15 link kept, outside file unchanged"
else
    fail "15 link kept, outside file unchanged"
fi
rm .claude/settings.json
ln -s "$OUTSIDE/none.json" .claude/settings.json
run --apply
expect_rc "15 apply, dangling link -> 2" 2
if [ ! -e "$OUTSIDE/none.json" ]; then
    pass "15 dangling link target not made"
else
    fail "15 dangling link target not made"
fi
new_repo c15b
mkdir "$OUTSIDE/dotclaude"
printf '{}' > "$OUTSIDE/dotclaude/settings.json"
ln -s "$OUTSIDE/dotclaude" .claude
run --apply
expect_rc "15 apply, .claude is a link -> 2" 2
expect_eq "15 file behind the .claude link unchanged" "$(cat "$OUTSIDE/dotclaude/settings.json")" "{}"

# --- 16, 17: no file, no repo --------------------------------------------

new_repo c16
run --apply
expect_rc "16 apply, no file -> 2" 2
run --status
expect_rc "16 status, no file -> 2" 2
if [ ! -e .claude ]; then
    pass "16 no file or folder made"
else
    fail "16 no file or folder made"
fi

mkdir -p "$TMPROOT/nogit"
cd "$TMPROOT/nogit" || exit 1
run --status
expect_rc "17 status outside a git repo -> 2" 2
run --apply
expect_rc "17 apply outside a git repo -> 2" 2

# --- 18: usage -----------------------------------------------------------

new_repo c18
put '{}'
for args in "" "--bogus" "--status --apply" "--status extra"; do
    # shellcheck disable=SC2086 # split the arguments on purpose
    run $args
    expect_rc "18 usage: [${args}] -> 2" 2
    case "$ERR" in
        *Usage:*) pass "18 usage text on stderr: [${args}]" ;;
        *) fail "18 usage text on stderr: [${args}]" "stderr: [$ERR]" ;;
    esac
done
expect_eq "18 usage errors leave the file" "$(cat .claude/settings.json)" "{}"

# --- 19: template --------------------------------------------------------

new_repo c19
put '{"permissions":{"allow":["A"]}}'
cp .claude/settings.json "$TMPROOT/c19.first"
cp "$TPL" "$TMPROOT/tpl.good"
rm "$TPL"
run --status
expect_rc "19 status, template missing -> 2" 2
run --apply
expect_rc "19 apply, template missing -> 2" 2
printf '{"permissions": ' > "$TPL"
run --status
expect_rc "19 status, template bad JSON -> 2" 2
run --apply
expect_rc "19 apply, template bad JSON -> 2" 2
printf '{"permissions":{"allow":"A"}}' > "$TPL"
run --apply
expect_rc "19 apply, template allow not an array -> 2" 2
cp "$TMPROOT/tpl.good" "$TPL"
if cmp -s .claude/settings.json "$TMPROOT/c19.first"; then
    pass "19 target unchanged"
else
    fail "19 target unchanged"
fi

# --- 20: no jq -----------------------------------------------------------

NOJQ="$TMPROOT/nojq-bin"
mkdir -p "$NOJQ"
for t in bash env git basename dirname cat; do
    ln -s "$(command -v "$t")" "$NOJQ/$t"
done
new_repo c20
put '{}'
OUT="$(PATH="$NOJQ" "$SCRIPT" --status 2>"$TMPROOT/stderr")"
RC=$?
ERR="$(cat "$TMPROOT/stderr")"
expect_rc "20 no jq -> 2" 2
case "$ERR" in
    *jq*) pass "20 message names jq" ;;
    *) fail "20 message names jq" "stderr: [$ERR]" ;;
esac

# --- 21: write failure ---------------------------------------------------

if [ "$IS_ROOT" -eq 1 ]; then
    echo "SKIP: 21 read-only folder (root ignores the mode)"
else
    new_repo c21
    put '{"permissions":{"allow":["A"]}}'
    cp .claude/settings.json "$TMPROOT/c21.first"
    chmod 555 .claude
    run --apply
    chmod 755 .claude
    expect_rc "21 apply, .claude read-only -> 3" 3
    if cmp -s .claude/settings.json "$TMPROOT/c21.first"; then
        pass "21 target unchanged"
    else
        fail "21 target unchanged"
    fi
    if [ -z "$(find .claude -name '.settings.*')" ]; then
        pass "21 no temp file left"
    else
        fail "21 no temp file left" "$(find .claude -name '.settings.*')"
    fi
fi

# --- 22: subfolder -------------------------------------------------------

new_repo c22
put '{}'
mkdir -p sub/dir
cd sub/dir || exit 1
run --apply
expect_rc "22 apply from a subfolder -> 0" 0
expect_eq "22 the file at the git top changed" "$(cd "$REPO" && allow)" '["A","B","C"]'
if [ ! -e .claude ]; then
    pass "22 no .claude in the subfolder"
else
    fail "22 no .claude in the subfolder"
fi
cd "$REPO" || exit 1

# --- 23: wrong types, two documents, empty file --------------------------

new_repo c23
for bad in '{"permissions":[]}' '{"permissions":"x"}' '{"permissions":{"allow":"A"}}' \
    '{"permissions":{"ask":{}}}' '{"permissions":{"deny":"D"}}' '[]' '{} {}' ''; do
    put "$bad"
    run --apply
    expect_rc "23 apply, $bad -> 2" 2
    run --status
    expect_rc "23 status, $bad -> 2" 2
    expect_eq "23 file unchanged: $bad" "$(cat .claude/settings.json)" "$bad"
done

# --- 25: file mode (mktemp makes 600, so the test uses 640), symbolic link on PATH, broader project rule -----------

new_repo c25a
put '{}'
chmod 640 .claude/settings.json
run --apply
expect_rc "25 apply, mode 640 file -> 0" 0
expect_eq "25 the file mode stays 640" "$(find .claude/settings.json -perm 640)" ".claude/settings.json"

mkdir -p "$TMPROOT/linkbin"
ln -s "$SCRIPT" "$TMPROOT/linkbin/flow-settings"
new_repo c25b
put '{}'
OUT="$("$TMPROOT/linkbin/flow-settings" --status 2>"$TMPROOT/stderr")"
RC=$?
ERR="$(cat "$TMPROOT/stderr")"
expect_rc "25 status through a link to the script -> 1" 1
expect_eq "25 the link finds the template next to the real script" "$OUT" "$(printf 'missing A\nmissing B\nmissing C')"

new_repo c25c
put '{"permissions":{"allow":["Bash(flow-*)"]}}'
run --status
expect_rc "25 status, broader project rule -> 1" 1
expect_eq "25 a broader project rule does not count" "$OUT" "$(printf 'missing A\nmissing B\nmissing C')"

# --- 24: real script, real template --------------------------------------

new_repo c24
put '{}'
run_real_out="$("$REAL_SCRIPT" --status 2>"$TMPROOT/stderr")"
RC=$?
ERR="$(cat "$TMPROOT/stderr")"
OUT="$run_real_out"
expect_rc "24 real script, real template -> 1" 1
case "$OUT" in
    *"missing Bash(flow-repo:*)"*) pass "24 output has missing Bash(flow-repo:*)" ;;
    *) fail "24 output has missing Bash(flow-repo:*)" "stdout: [$OUT]" "stderr: [$ERR]" ;;
esac

harness_report
