#!/bin/bash
#
# Tests for plugins/flow/bin/flow-project-check: a typo in a key name must
# fail loudly, because an absent optional key skips its step.
#
# HERMETIC: each case runs in a throwaway git repo (mktemp -d) with its own
# .claude/project.md.
#
# Usage: bash tests/bin/test-flow-project-check.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The project.md lines hold literal backticks, so single quotes are on purpose.
# shellcheck disable=SC2016
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-project-check"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(cd -P "$(mktemp -d)" && pwd)" || exit 1
export HOME="$TMPROOT/home"
export CLAUDE_CONFIG_DIR="$TMPROOT/cfg"
mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR/plugins"
PLUGINS="$CLAUDE_CONFIG_DIR/plugins"
# The gate runs only when CLAUDE_PLUGIN_ROOT is set. A case that tests the gate
# sets it, so the cases that test the keys never run it.
unset CLAUDE_PLUGIN_ROOT
REPO="$TMPROOT/repo"
git init -q "$REPO" >/dev/null 2>&1
cd "$REPO" || exit 1

# check <label> <want-exit> <want-stderr-substring or "">
check() {
    local label="$1" want_exit="$2" want_err="$3" err status
    err="$("$SCRIPT" 2>&1 >/dev/null)"
    status=$?
    if [ "$status" -eq "$want_exit" ] && { [ -z "$want_err" ] || [[ "$err" == *"$want_err"* ]]; }; then
        pass "$label"
    else
        fail "$label" "exit: $status (want $want_exit)" "stderr: [$err]"
    fi
}

check "no project.md exits 2" 2 "is missing. Create it."

project_md_write "$REPO" 'test: `make test`' 'lint: `make lint`'
check "only necessary keys exits 0" 0 ""

project_md_write "$REPO" 'test: `t`' 'test_quick: `q`' 'lint: `l`' 'format: `f`' 'verify: `v`' \
    'deploy: see docs/DEPLOY.md' 'standards: `a b`' 'plans: `p`' \
    'release_notes: `r/{version}.md`' 'ledger: `l.md`' 'private_paths: `p x`' \
    'milestone_setup: `s`' 'issue_checks: `i`' 'milestone_checks: `m`' \
    'release_checks: `r`' 'required_checks: `a, b / c`' 'release: `publish`' 'vault: `Projects/X/X.md`' \
    'deploy_on: `merge`'
check "every known key exits 0" 0 ""

for v in merge image push; do
    project_md_write "$REPO" 'test: `t`' 'lint: `l`' "deploy_on: \`$v\`"
    check "deploy_on $v exits 0" 0 ""
done

project_md_write "$REPO" 'test: `t`' 'lint: `l`' 'deploy_on: `release`'
check "deploy_on with a bad value exits 1" 1 "deploy_on is 'release'"
check "bad deploy_on names the allowed values" 1 "Allowed values: merge image push."

# An empty value is not an absent key. It must not fall back to merge.
project_md_write "$REPO" 'test: `t`' 'lint: `l`' 'deploy_on: ``'
check "empty deploy_on exits 1" 1 "deploy_on is ''"

project_md_write "$REPO" 'test: `t`' 'lint: `l`' 'deploy_ons: `merge`'
check "typo deploy_ons names deploy_on" 1 "Did you mean 'deploy_on'?"

project_md_write "$REPO" 'test: `t`' 'lint: `l`' 'release_check: `x`'
check "typo release_check exits 1" 1 "unknown key 'release_check'"
check "typo names the nearest key" 1 "Did you mean 'release_checks'?"
UPDATE_LINE="claude plugin marketplace update devkit && claude plugin uninstall flow@devkit --scope user && claude plugin install flow@devkit --scope user"
check "unknown key gives the update hint" 1 "If 'release_check' is a new key, flow may be old: run ${UPDATE_LINE}, then restart the session."
check "update hint names the one-line update" 1 "$UPDATE_LINE"

project_md_write "$REPO" 'test: `t`' 'lint: `l`' 'privat_paths: `x`'
check "typo privat_paths names private_paths" 1 "Did you mean 'private_paths'?"

project_md_write "$REPO" 'test: `t`'
check "missing lint exits 1" 1 "necessary key 'lint' is missing"

project_md_write "$REPO" 'lint: `l`' 'tests: `t`'
check "tests instead of test: unknown key" 1 "unknown key 'tests'"
check "tests instead of test: test is missing" 1 "necessary key 'test' is missing"

# Headings and prose lines are not keys.
printf '# Facts\n\nSome text: not a key.\n- test: `t`\n- lint: `l`\n' > .claude/project.md
check "prose lines are ignored" 0 ""

# The hint is only for an unknown key, not for a missing necessary key.
project_md_write "$REPO" 'test: `t`'
ERR_HINT="$("$SCRIPT" 2>&1 >/dev/null)"
if [[ "$ERR_HINT" != *"marketplace update"* ]]; then
    pass "missing key has no update hint"
else
    fail "missing key has no update hint" "stderr: [$ERR_HINT]"
fi

OUT_ARGS="$("$SCRIPT" extra 2>&1)"
STATUS_ARGS=$?
if [ "$STATUS_ARGS" -eq 2 ] && [[ "$OUT_ARGS" == *"Usage:"* ]]; then
    pass "an argument is a usage error"
else
    fail "an argument is a usage error" "exit: $STATUS_ARGS (want 2)" "output: [$OUT_ARGS]"
fi

# A run of allowed values is not an allowed value.
for v in 'merge image' 'image push' 'merge image push'; do
    project_md_write "$REPO" 'test: `t`' 'lint: `l`' "deploy_on: \`$v\`"
    check "deploy_on '$v' exits 1" 1 "deploy_on is '$v'"
done

# Exit 1 of flow-project-fact means "key absent". Any other exit code is a
# failure and must not pass as "absent". A copy of the script runs next to a
# stub fact script that fails for deploy_on.
STUB_DIR="$TMPROOT/stub-bin"
mkdir -p "$STUB_DIR"
cp "$SCRIPT" "$STUB_DIR/flow-project-check"
cp -R "$REAL_REPO/plugins/flow/bin/lib" "$STUB_DIR/lib"
cat > "$STUB_DIR/flow-project-fact" <<STUB
#!/bin/bash
if [ "\$1" = "deploy_on" ]; then echo boom >&2; exit 7; fi
exec "$REAL_REPO/plugins/flow/bin/flow-project-fact" "\$@"
STUB
chmod +x "$STUB_DIR/flow-project-check" "$STUB_DIR/flow-project-fact"
project_md_write "$REPO" 'test: `t`' 'lint: `l`' 'deploy_on: `merge`'
STUB_ERR="$("$STUB_DIR/flow-project-check" 2>&1 >/dev/null)"
STUB_RC=$?
if [ "$STUB_RC" -eq 1 ] && [[ "$STUB_ERR" == *"flow-project-fact failed with exit 7"* ]]; then
    pass "a failing flow-project-fact is not read as an absent key"
else
    fail "a failing flow-project-fact is not read as an absent key" "exit: $STUB_RC (want 1)" "stderr: [$STUB_ERR]"
fi

# The script says to keep DEPLOY_ON_VALUES in step with the docs. A value
# that the script allows and a doc lacks sends a repo down the wrong board
# path, so check that each script value is in both docs.
check_deploy_on_docs() {
    local values contract projmd v row
    values="$(sed -nE 's/^DEPLOY_ON_VALUES="([^"]*)"$/\1/p' "$SCRIPT")"
    contract="$1"
    projmd="$2"
    if [ -z "$values" ]; then
        fail "deploy_on docs: DEPLOY_ON_VALUES is readable" "no DEPLOY_ON_VALUES line in $SCRIPT"
        return
    fi
    row="$(grep -E '^\| `deploy_on` \|' "$projmd")"
    for v in $values; do
        if grep -qE "^\| \`$v\` \|" "$contract" && [[ "$row" == *"\`$v\`"* ]]; then
            pass "deploy_on docs list $v"
        else
            fail "deploy_on docs list $v" "board-contract.md row or project-md.md deploy_on row lacks \`$v\`"
        fi
    done
}
check_deploy_on_docs "$REAL_REPO/docs/board-contract.md" "$REAL_REPO/docs/project-md.md"

# Acceptance criterion 1 of #211: the Code row names the card for a major
# dependency update. The grep breaks if the table wording changes.
if grep -qE '^\| Code \|.*major dependency update' "$REAL_REPO/docs/board-contract.md"; then
    pass "board contract Code row has a major dependency update card"
else
    fail "board contract Code row has a major dependency update card" "no such Code row in docs/board-contract.md"
fi

# --- The plugin gate ---------------------------------------------------------
# A marketplace checkout and the install records, as flow-plugins reads them.
# The gate runs flow-plugins from the folder of the script, so it reads the
# same files.
gitc() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
ASD_SHA="9c351694439e0123456789abcdef0123456789ab"
ASD12="9c351694439e"
OLD12="aaaaaaaaaaaa"
MKT="$TMPROOT/marketplace"
mkdir -p "$MKT/.claude-plugin"
jq -n --arg sha "$ASD_SHA" '{name: "devkit", plugins: [
    {name: "flow", source: "./plugins/flow"},
    {name: "asd-ste100", source: {source: "url", url: "https://example.invalid/x.git", sha: $sha}}]}' \
    > "$MKT/.claude-plugin/marketplace.json"
git init -q "$MKT" >/dev/null 2>&1
gitc -C "$MKT" add -A >/dev/null
gitc -C "$MKT" commit -q -m one >/dev/null
HEAD12="$(git -C "$MKT" rev-parse HEAD | cut -c1-12)"
jq -n --arg l "$MKT" \
    '{devkit: {source: {source: "github", repo: "unibrain1/devkit", ref: "stable"}, installLocation: $l, autoUpdate: true}}' \
    > "$PLUGINS/known_marketplaces.json"

# write_installed <flow-version> <asd-version>: both at user scope.
write_installed() {
    jq -n --arg f "$1" --arg a "$2" \
        '{version: 2, plugins: {
            "flow@devkit": [{scope: "user", version: $f, gitCommitSha: ($f + "0000000000000000000000000000")}],
            "asd-ste100@devkit": [{scope: "user", version: $a, gitCommitSha: ($a + "0000000000000000000000000000")}]}}' \
        > "$PLUGINS/installed_plugins.json"
}

# A root that looks like an installed plugin: .../cache/devkit/flow/<sha12>.
root_of() { printf '%s/cache/devkit/flow/%s' "$TMPROOT" "$1"; }

project_md_write "$REPO" 'test: `t`' 'lint: `l`'

# gate <label> <want-exit> <want-stderr-substring or ""> <root or ""> [args]
# Sets GERR. An empty root leaves CLAUDE_PLUGIN_ROOT unset.
gate() {
    local label="$1" want_exit="$2" want_err="$3" root="$4" status
    shift 4
    if [ -n "$root" ]; then
        GERR="$(CLAUDE_PLUGIN_ROOT="$root" "$SCRIPT" "$@" 2>&1 >/dev/null)"
    else
        GERR="$(env -u CLAUDE_PLUGIN_ROOT "$SCRIPT" "$@" 2>&1 >/dev/null)"
    fi
    status=$?
    if [ "$status" -eq "$want_exit" ] && { [ -z "$want_err" ] || [[ "$GERR" == *"$want_err"* ]]; }; then
        pass "$label"
    else
        fail "$label" "exit: $status (want $want_exit)" "stderr: [$GERR]"
    fi
}

STALE_UPDATE="claude plugin marketplace update devkit && claude plugin uninstall flow@devkit --scope user && claude plugin install flow@devkit --scope user"

write_installed "$OLD12" "$ASD12"
gate "gate: CLAUDE_PLUGIN_ROOT unset, stale install -> no gate, exit 0" 0 "" ""
gate "gate: stale install -> exit 3" 3 "flow is old or missing" "$(root_of "$HEAD12")"
gate "gate: stale install -> the one-line update on stderr" 3 "Run: ${STALE_UPDATE}. Then restart the session." "$(root_of "$HEAD12")"
gate "gate: --no-plugin-gate on the same state -> exit 0" 0 "" "$(root_of "$HEAD12")" --no-plugin-gate
gate "gate: a --plugin-dir root with a stale install -> exit 0 (local copy runs)" 0 "" "$REAL_REPO/plugins/flow"

write_installed "$HEAD12" "$ASD12"
gate "gate: current install, a --plugin-dir root -> exit 0" 0 "" "$REAL_REPO/plugins/flow"
gate "gate: current install, running current -> exit 0" 0 "" "$(root_of "$HEAD12")"
gate "gate: current install, running old -> exit 3, restart" 3 "Restart the session." "$(root_of "$OLD12")"
if [[ "$GERR" != *"claude plugin"* ]]; then
    pass "gate: running old, install current -> no update command"
else
    fail "gate: running old, install current -> no update command" "stderr: [$GERR]"
fi

rm -f "$PLUGINS/installed_plugins.json"
gate "gate: no install -> exit 3, install-only fix" 3 "claude plugin marketplace update devkit && claude plugin install flow@devkit --scope user && claude plugin install asd-ste100@devkit --scope user" "$(root_of "$HEAD12")"

write_installed "$OLD12" "$OLD12"
gate "gate: two stale plugins -> one chain with both reinstalls" 3 "claude plugin marketplace update devkit && claude plugin uninstall flow@devkit --scope user && claude plugin install flow@devkit --scope user && claude plugin uninstall asd-ste100@devkit --scope user && claude plugin install asd-ste100@devkit --scope user" "$(root_of "$HEAD12")"

# A conflict alone is a warning. It does not stop the command.
write_installed "$HEAD12" "$ASD12"
mkdir -p "$REPO/.claude"
printf '{"enabledPlugins": {"flow@devkit": true}}\n' > "$REPO/.claude/settings.json"
gate "gate: conflict alone -> exit 0 with a warning" 0 "warning: conflict enabled flow@devkit" "$(root_of "$HEAD12")"
# A conflict with a stale install stops, and shows both.
write_installed "$OLD12" "$ASD12"
gate "gate: conflict and stale -> exit 3" 3 "flow is old or missing" "$(root_of "$HEAD12")"
if [[ "$GERR" == *"warning: conflict enabled flow@devkit"* ]]; then
    pass "gate: conflict and stale -> the warning is printed too"
else
    fail "gate: conflict and stale -> the warning is printed too" "stderr: [$GERR]"
fi
rm -f "$REPO/.claude/settings.json"

# A problem in the keys comes first. The gate does not run.
project_md_write "$REPO" 'test: `t`'
gate "gate: a key problem -> exit 1, not 3" 1 "necessary key 'lint' is missing" "$(root_of "$HEAD12")"
project_md_write "$REPO" 'test: `t`' 'lint: `l`'

# No jq: flow-plugins exits 2, so the gate does nothing.
NOJQ="$TMPROOT/nojq-bin"
mkdir -p "$NOJQ"
for t in bash git basename dirname cut tr cat sed grep awk printf env; do
    ln -s "$(command -v "$t")" "$NOJQ/$t"
done
NOJQ_ERR="$(PATH="$NOJQ" CLAUDE_PLUGIN_ROOT="$(root_of "$HEAD12")" /bin/bash "$SCRIPT" 2>&1 >/dev/null)"
NOJQ_RC=$?
if [ "$NOJQ_RC" -eq 0 ] && [ -z "$NOJQ_ERR" ]; then
    pass "gate: no jq on PATH, stale install -> exit 0, no output"
else
    fail "gate: no jq on PATH, stale install -> exit 0, no output" "exit: $NOJQ_RC" "stderr: [$NOJQ_ERR]"
fi

gate "usage: --no-plugin-gate with an extra argument -> exit 2" 2 "Usage:" "" --no-plugin-gate extra
gate "usage: an unknown option -> exit 2" 2 "Usage:" "" --nope

harness_report
