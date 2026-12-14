#!/bin/bash
#
# Tests for plugins/flow/bin/flow-local-drift: three read-only checks of the
# local config (too many allow rules, an unpinned npx MCP package, a gone
# project path in .claude.json).
#
# HERMETIC: the repo is a throwaway git repo (mktemp -d). HOME and
# CLAUDE_CONFIG_DIR point into $TMPROOT, so the files on the machine never
# change a result. A failing npx stub is first in PATH. It writes a marker
# file, so a run of npx would show.
#
# Usage: bash tests/bin/test-flow-local-drift.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-local-drift"

TMPROOT="$(cd -P "$(mktemp -d)" && pwd)" || exit 1
export HOME="$TMPROOT/home"
export CLAUDE_CONFIG_DIR="$TMPROOT/cfg"
mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR"
CJ="$CLAUDE_CONFIG_DIR/.claude.json"
USER_SETTINGS="$CLAUDE_CONFIG_DIR/settings.json"

STUBS="$TMPROOT/stubs"
MARKER="$TMPROOT/npx-ran"
mkdir -p "$STUBS"
printf '#!/bin/bash\ntouch "%s"\nexit 1\n' "$MARKER" > "$STUBS/npx"
chmod +x "$STUBS/npx"
PATH="$STUBS:$PATH"

REPO="$TMPROOT/repo"
git init -q "$REPO" >/dev/null 2>&1
mkdir -p "$REPO/sub/dir"
cd "$REPO" || exit 1

# reset: remove every file that a case writes.
reset() {
    rm -rf "$REPO/.claude" "$REPO/.mcp.json" "$CJ" "$USER_SETTINGS" \
        "$HOME/.claude.json" "$HOME/.claude" "$MARKER"
    mkdir -p "$REPO/.claude"
}

# allow_json <n>: a settings file with <n> allow rules.
allow_json() {
    jq -n --argjson n "$1" '{permissions: {allow: [range($n) | "Bash(cmd\(.))"]}}'
}

# mcp_json <command> <args-json>: a file with one server "srv".
mcp_json() {
    jq -n --arg c "$1" --argjson a "$2" '{mcpServers: {srv: {command: $c, args: $a, env: {TOKEN: "s3cret-token"}}}}'
}

# expect <label> <want-rc> <want-stdout> [want-stderr-substring]
# Runs in the current folder. The marker file must never exist.
expect() {
    local out rc err
    out="$(bash "$SCRIPT" 2>"$TMPROOT/stderr")"
    rc=$?
    err="$(cat "$TMPROOT/stderr")"
    if [ "$rc" -ne "$2" ] || [ "$out" != "$3" ]; then
        fail "$1" "exit: $rc (want $2)" "stdout: [$out]" "want:   [$3]" "stderr: [$err]"
    elif [ -n "${4:-}" ] && [[ "$err" != *"$4"* ]]; then
        fail "$1" "stderr: [$err]" "want substring: [$4]"
    elif [ -z "${4:-}" ] && [ -n "$err" ]; then
        fail "$1" "stderr: [$err] (want empty)"
    elif [ -e "$MARKER" ]; then
        fail "$1" "npx ran"
    else
        pass "$1"
    fi
}

# --- No files ---------------------------------------------------------------
reset
expect "no files -> exit 0, no output" 0 ""

# --- Allow rules ------------------------------------------------------------
for spec in ".claude/settings.local.json|.claude/settings.local.json" \
    ".claude/settings.json|.claude/settings.json" \
    "USER|$USER_SETTINGS"; do
    where="${spec%%|*}"
    label="${spec#*|}"
    if [ "$where" = USER ]; then target="$USER_SETTINGS"; else target="$REPO/$where"; fi
    reset
    allow_json 100 > "$target"
    expect "allow: 100 rules in $label -> silent" 0 ""
    allow_json 101 > "$target"
    expect "allow: 101 rules in $label -> allow line" 1 "allow ${label} 101"
done

reset
jq -n '{permissions: {deny: [range(200) | "Bash(x\(.))"]}}' > .claude/settings.json
expect "allow: 200 deny rules -> silent" 0 ""
printf '{"other": 1}\n' > .claude/settings.json
expect "allow: no permissions key -> silent" 0 ""
printf '{"permissions": {"allow": "Bash(x)"}}\n' > .claude/settings.json
expect "allow: allow is not an array -> silent" 0 ""
printf '{"permissions": "all"}\n' > .claude/settings.json
expect "allow: permissions is not an object -> silent" 0 ""

reset
allow_json 101 > .claude/settings.json
allow_json 150 > .claude/settings.local.json
expect "allow: two files over the limit -> two lines" 1 \
    "allow .claude/settings.json 101
allow .claude/settings.local.json 150"

# --- npx --------------------------------------------------------------------
npx_case() {
    # npx_case <label> <command> <args-json> <want-rc> <want-stdout>
    reset
    mcp_json "$2" "$3" > .mcp.json
    expect "npx: $1" "$4" "$5"
}
npx_case "-y pkg -> flagged" npx '["-y","pkg"]' 1 "npx .mcp.json srv pkg"
npx_case "pkg@latest -> flagged" npx '["pkg@latest"]' 1 "npx .mcp.json srv pkg@latest"
npx_case "@scope/pkg -> flagged" npx '["@scope/pkg"]' 1 "npx .mcp.json srv @scope/pkg"
npx_case "@scope/pkg@latest -> flagged" npx '["@scope/pkg@latest"]' 1 "npx .mcp.json srv @scope/pkg@latest"
npx_case "pkg@1.2.3 -> silent" npx '["pkg@1.2.3"]' 0 ""
npx_case "@scope/pkg@1.2.3 -> silent" npx '["@scope/pkg@1.2.3"]' 0 ""
npx_case "--yes pkg@1 -> silent" npx '["--yes","pkg@1"]' 0 ""
npx_case "pkg@^1.2 -> silent" npx '["pkg@^1.2"]' 0 ""
npx_case "/opt/homebrew/bin/npx is checked" /opt/homebrew/bin/npx '["-y","pkg"]' 1 "npx .mcp.json srv pkg"
npx_case "uvx is ignored" uvx '["pkg"]' 0 ""
npx_case "command mynpx is ignored" mynpx '["pkg"]' 0 ""
npx_case "only flag arguments -> silent" npx '["-y"]' 0 ""
npx_case "no args array -> no error" npx 'null' 0 ""
# An option value is never the package, and it is never printed.
npx_case "option value is skipped, secret not shown" npx '["-y","--api-key","sk-SECRET123","pkg"]' 1 "npx .mcp.json srv pkg"
npx_case "header value is skipped, pinned package silent" npx '["--header","Authorization: Bearer TOK","pkg@1"]' 0 ""
npx_case "option with = takes no next item" npx '["--registry=https://u:p@x.io","@scope/pkg"]' 1 "npx .mcp.json srv @scope/pkg"
npx_case "text that is not a package name is hidden" npx '["pkg\u0001 x@latest"]' 1 "npx .mcp.json srv <non-registry-spec>"
npx_case "URL with a token is hidden" npx '["-y","https://host/x.tgz?token=SECRETABC"]' 1 "npx .mcp.json srv <non-registry-spec>"
npx_case "-- ends the options" npx '["--","pkg"]' 1 "npx .mcp.json srv pkg"
npx_case "unlisted boolean option does not hide the package" npx '["--silent","pkg-a@latest"]' 1 "npx .mcp.json srv pkg-a@latest"
npx_case "--no-fund does not hide the package" npx '["--no-fund","pkg-a"]' 1 "npx .mcp.json srv pkg-a"
npx_case "unknown option swallows the package -> reported as unknown" npx '["--unlisted-flag","pkg-a"]' 1 "npx .mcp.json srv <unknown-package>"
npx_case "number argument is kept" npx '["-y","--port",8080,"pkg-a"]' 1 "npx .mcp.json srv pkg-a"
npx_case "pkg@* is not a pin" npx '["pkg@*"]' 1 "npx .mcp.json srv pkg@?"
npx_case "pkg@next is not a pin" npx '["pkg@next"]' 1 "npx .mcp.json srv pkg@next"
npx_case "URL with user info and a digit host is not a pin" npx '["https://u@10.0.0.1/x.tgz"]' 1 "npx .mcp.json srv <non-registry-spec>"
npx_case "URL with user info is not a pin" npx '["https://u@host/x.tgz"]' 1 "npx .mcp.json srv <non-registry-spec>"

reset
jq -n '{mcpServers: {srv: {command: "npx"}}}' > .mcp.json
expect "npx: no args key -> no error" 0 ""
printf '{"mcpServers": {"a": "npx", "b": null, "c": {"command": 5, "args": ["x"]}}}\n' > .mcp.json
expect "npx: odd server values -> no error" 0 ""
printf '{"mcpServers": ["npx"]}\n' > .mcp.json
expect "npx: mcpServers is an array -> no error" 0 ""

reset
mcp_json npx '["-y","pkg"]' > .mcp.json
OUT="$(bash "$SCRIPT" 2>&1)"
case "$OUT" in
    *s3cret-token* | *TOKEN*) fail "npx: an env token never shows in the output" "output: [$OUT]" ;;
    *) pass "npx: an env token never shows in the output" ;;
esac

reset
jq -n '{mcpServers: {top: {command: "npx", args: ["toppkg"]}}}' > "$CJ"
expect "npx: top-level mcpServers in .claude.json -> flagged" 1 "npx ${CJ} top toppkg"
jq -n --arg r "$REPO" '{projects: {($r): {mcpServers: {mine: {command: "npx", args: ["minepkg"]}}}}}' > "$CJ"
expect "npx: projects[<repo>].mcpServers -> flagged" 1 "npx ${CJ} mine minepkg"
jq -n --arg r "$TMPROOT/other" '{projects: {($r): {mcpServers: {theirs: {command: "npx", args: ["theirpkg"]}}}}}' > "$CJ"
mkdir -p "$TMPROOT/other"
expect "npx: another repo's projects entry -> ignored" 0 ""
jq -n --arg r "$REPO" '{projects: {($r): "text"}}' > "$CJ"
expect "npx: projects entry is not an object -> no error" 0 ""

# --- Gone paths -------------------------------------------------------------
reset
mkdir -p "$TMPROOT/there is" "$TMPROOT/here"
jq -n --arg a "$TMPROOT/here" '{projects: {($a): {}}}' > "$CJ"
expect "gone: existing folder -> silent" 0 ""
jq -n --arg a "$TMPROOT/gone" '{projects: {($a): {}}}' > "$CJ"
expect "gone: gone folder -> flagged" 1 "gone-path ${TMPROOT}/gone"
jq -n '{projects: {"/Volumes/Foo/x": {}}}' > "$CJ"
expect "gone: /Volumes/Foo/x -> skipped" 0 ""
jq -n '{projects: {"/Volumesx/y": {}}}' > "$CJ"
expect "gone: /Volumesx/y -> flagged" 1 "gone-path /Volumesx/y"
jq -n --arg a "$TMPROOT/there is" --arg b "$TMPROOT/no such dir" '{projects: {($a): {}, ($b): {}}}' > "$CJ"
expect "gone: a path with a space is handled" 1 "gone-path ${TMPROOT}/no such dir"
printf '{"projects": {}}\n' > "$CJ"
expect "gone: empty projects -> silent" 0 ""
printf '{"other": 1}\n' > "$CJ"
expect "gone: no projects key -> silent" 0 ""
printf '{"projects": ["/gone"]}\n' > "$CJ"
expect "gone: projects is an array -> silent" 0 ""

# --- .claude.json location --------------------------------------------------
reset
jq -n '{projects: {"/gone/in/home": {}}}' > "$HOME/.claude.json"
expect "location: CLAUDE_CONFIG_DIR set, file only in HOME -> silent" 0 ""
OUT="$(env -u CLAUDE_CONFIG_DIR bash "$SCRIPT" 2>&1)"
RC=$?
if [ "$RC" -eq 1 ] && [ "$OUT" = "gone-path /gone/in/home" ]; then
    pass "location: CLAUDE_CONFIG_DIR unset -> HOME/.claude.json"
else
    fail "location: CLAUDE_CONFIG_DIR unset -> HOME/.claude.json" "exit: $RC" "output: [$OUT]"
fi
mkdir -p "$HOME/.claude"
allow_json 101 > "$HOME/.claude/settings.json"
OUT="$(env -u CLAUDE_CONFIG_DIR bash "$SCRIPT" 2>&1)"
RC=$?
want="allow ${HOME}/.claude/settings.json 101
gone-path /gone/in/home"
if [ "$RC" -eq 1 ] && [ "$OUT" = "$want" ]; then
    pass "location: CLAUDE_CONFIG_DIR unset -> HOME/.claude/settings.json"
else
    fail "location: CLAUDE_CONFIG_DIR unset -> HOME/.claude/settings.json" "exit: $RC" "output: [$OUT]"
fi

# --- Robustness -------------------------------------------------------------
# A finding in one file and bad JSON in another: the finding still shows.
reset
allow_json 101 > .claude/settings.json
for bad in ".claude/settings.local.json" ".mcp.json" "$CJ" "$USER_SETTINGS"; do
    rm -f .claude/settings.local.json .mcp.json "$CJ" "$USER_SETTINGS"
    case "$bad" in /*) target="$bad" ;; *) target="$REPO/$bad" ;; esac
    printf '{ not json' > "$target"
    expect "bad JSON in $bad, finding in settings.json -> finding and stderr note" 1 \
        "allow .claude/settings.json 101" "cannot parse"
done
for content in "" "[]" '"text"'; do
    printf '%s' "$content" > "$USER_SETTINGS"
    expect "settings that is [$content] -> skipped with a note" 1 \
        "allow .claude/settings.json 101" "cannot parse"
done

reset
printf '{ not json' > .claude/settings.json
expect "bad JSON alone, no finding -> exit 2" 2 "" "cannot parse"
reset
printf '{ not json' > "$CJ"
expect "bad .claude.json alone, no finding -> exit 2" 2 "" "cannot parse"

# Not in a git repo.
mkdir -p "$TMPROOT/nogit"
(
    cd "$TMPROOT/nogit" || exit 1
    out="$(bash "$SCRIPT" 2>"$TMPROOT/stderr")"
    rc=$?
    if [ "$rc" -eq 2 ] && [ -z "$out" ] && grep -q "not in a git repository" "$TMPROOT/stderr"; then
        echo "PASS"
    else
        echo "FAIL exit=$rc out=[$out]"
    fi
) > "$TMPROOT/nogit.out"
if [ "$(cat "$TMPROOT/nogit.out")" = "PASS" ]; then
    pass "not in a git repo -> exit 2"
else
    fail "not in a git repo -> exit 2" "$(cat "$TMPROOT/nogit.out")"
fi

# No jq: the same fixture gives 1 with jq.
reset
allow_json 101 > .claude/settings.json
expect "no-jq pair: with jq the fixture gives 1" 1 "allow .claude/settings.json 101"
NOJQ="$TMPROOT/nojq-bin"
mkdir -p "$NOJQ"
for t in bash git basename dirname cat sed awk grep head tail mktemp diff mv rm cut tr wc; do
    ln -s "$(command -v "$t")" "$NOJQ/$t"
done
OUT="$(PATH="$NOJQ" /bin/bash "$SCRIPT" 2>"$TMPROOT/stderr")"
RC=$?
if [ "$RC" -eq 2 ] && [ -z "$OUT" ] && grep -q "jq is not installed" "$TMPROOT/stderr"; then
    pass "no jq -> exit 2 with a note"
else
    fail "no jq -> exit 2 with a note" "exit: $RC" "output: [$OUT]" "stderr: [$(cat "$TMPROOT/stderr")]"
fi

# A run from a subfolder uses the repo root.
reset
allow_json 101 > .claude/settings.json
mcp_json npx '["pkg"]' > .mcp.json
cd "$REPO/sub/dir" || exit 1
expect "a run from a subfolder uses the repo root" 1 "allow .claude/settings.json 101
npx .mcp.json srv pkg"
cd "$REPO" || exit 1

# Read-only: a hash of the fixture files is the same before and after.
reset
allow_json 101 > .claude/settings.json
mcp_json npx '["pkg"]' > .mcp.json
jq -n '{projects: {"/gone/x": {}}}' > "$CJ"
hash_files() { (cd "$TMPROOT" && find repo home cfg -type f ! -path 'repo/.git/*' -exec cksum {} + | sort); }
before="$(hash_files)"
bash "$SCRIPT" >/dev/null 2>&1
after="$(hash_files)"
if [ -n "$before" ] && [ "$before" = "$after" ]; then
    pass "read-only: the fixture files are the same after a run"
else
    fail "read-only: the fixture files are the same after a run"
fi

# HOME and CLAUDE_CONFIG_DIR unset: no abort, no false finding.
reset
out="$(env -u HOME -u CLAUDE_CONFIG_DIR bash "$SCRIPT" 2>"$TMPROOT/stderr")"
rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ] && [ ! -s "$TMPROOT/stderr" ]; then
    pass "HOME unset -> exit 0, no output"
else
    fail "HOME unset -> exit 0, no output" "exit: $rc" "stdout: [$out]" "stderr: [$(cat "$TMPROOT/stderr")]"
fi

harness_report
