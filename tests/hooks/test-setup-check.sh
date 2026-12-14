#!/bin/bash
#
# Tests for plugins/flow/hooks/setup-check.sh, the SessionStart check. It
# must print nothing when the repo has no .claude/project.md (#208) or is set
# up, one line when a flow repo is not, and always exit 0, so it never blocks a
# session.
#
# HERMETIC: each case runs in a throwaway git repo (mktemp -d). The hook
# calls flow-plugins, so CLAUDE_CONFIG_DIR and HOME point into $TMPROOT. The
# plugin installs on the machine never change a result.
#
# Usage: bash tests/hooks/test-setup-check.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The project.md lines hold literal backticks, so single quotes are on purpose.
# shellcheck disable=SC2016
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
HOOK="$REAL_REPO/plugins/flow/hooks/setup-check.sh"
export CLAUDE_PLUGIN_ROOT="$REAL_REPO/plugins/flow"

TMPROOT="$(cd -P "$(mktemp -d)" && pwd)" || exit 1
export HOME="$TMPROOT/home"
export CLAUDE_CONFIG_DIR="$TMPROOT/cfg"
mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR/plugins"
PLUGINS="$CLAUDE_CONFIG_DIR/plugins"

# check <label> <want-stdout>
check() {
    local out rc
    out="$("$BASH" "$HOOK" </dev/null 2>&1)"
    rc=$?
    if [ "$rc" -eq 0 ] && [ "$out" = "$2" ]; then
        pass "$1"
    else
        fail "$1" "exit: $rc (want 0)" "output: [$out]" "want:   [$2]"
    fi
}

gitc() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }

# A marketplace with flow (relative source) and asd-ste100 (sha source), and
# the install records at user scope.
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
jq -n --arg l "$MKT" '{devkit: {source: {source: "github", repo: "unibrain1/devkit", ref: "stable"}, installLocation: $l}}' > "$PLUGINS/known_marketplaces.json"

# write_install <flow-version> <asd-version>: both at user scope.
write_install() {
    jq -n --arg f "$1" --arg a "$2" \
        '{version: 2, plugins: {
            "flow@devkit": [{scope: "user", version: $f, gitCommitSha: ($f + "0000000000000000000000000000")}],
            "asd-ste100@devkit": [{scope: "user", version: $a, gitCommitSha: ($a + "0000000000000000000000000000")}]}}' \
        > "$PLUGINS/installed_plugins.json"
}

FLOW_REINSTALL="claude plugin uninstall flow@devkit --scope user && claude plugin install flow@devkit --scope user"
ASD_REINSTALL="claude plugin uninstall asd-ste100@devkit --scope user && claude plugin install asd-ste100@devkit --scope user"

mkdir -p "$TMPROOT/nogit"
cd "$TMPROOT/nogit" || exit 1
write_install "$OLD12" "$OLD12"
check "outside a git repo -> silent" ""

# --- #208: no .claude/project.md -> nothing, whatever else is wrong -------
REPO="$TMPROOT/repo"
git init -q "$REPO" >/dev/null 2>&1
cd "$REPO" || exit 1
write_install "$HEAD12" "$ASD12"
check "#208 no project.md, plugins current -> silent" ""
write_install "$OLD12" "$OLD12"
check "#208 no project.md, no CLAUDE.md, stale plugins -> silent" ""
rm -f "$PLUGINS/installed_plugins.json"
check "#208 no project.md, missing plugins -> silent" ""
printf '# Project\n' > CLAUDE.md
mkdir -p .claude
printf '{"enabledPlugins": {"flow@devkit": true}}\n' > .claude/settings.json
check "#208 no project.md, CLAUDE.md with no flow block, repo conflict -> silent" ""
rm -f .claude/settings.json CLAUDE.md

# --- A flow repo: project.md exists ---------------------------------------
project_md_write "$REPO" 'test: `make test`' 'lint: `make lint`'
write_install "$HEAD12" "$ASD12"
check "project.md, no CLAUDE.md -> one line" "flow: CLAUDE.md is missing. Run /flow:setup."

printf '# Project\n' > CLAUDE.md
check "no block -> one line" "flow: the CLAUDE.md flow block is missing. Run /flow:setup."

"$CLAUDE_PLUGIN_ROOT/bin/flow-claude-block" --apply >/dev/null
check "set up, plugins current -> silent" ""

sed -i.bak -E 's/^<!-- flow:begin rev [0-9]+ -->$/<!-- flow:begin rev 0 -->/' CLAUDE.md && rm -f CLAUDE.md.bak
REV="$(sed -nE '1s/^<!-- flow:begin rev ([0-9]+) -->$/\1/p' "$CLAUDE_PLUGIN_ROOT/templates/claude-block.md")"
check "old block -> one line" \
    "flow: the CLAUDE.md flow block is old (rev 0, current rev ${REV}). Run /flow:setup."
"$CLAUDE_PLUGIN_ROOT/bin/flow-claude-block" --apply >/dev/null

# --- The plugin line --------------------------------------------------------
write_install "$OLD12" "$ASD12"
check "B25 stale flow -> one line with the update chain" \
    "flow: a flow plugin is old or missing. Run: claude plugin marketplace update devkit && ${FLOW_REINSTALL}. Then restart the session."

write_install "$OLD12" "$OLD12"
check "two stale plugins -> one chain with both reinstalls" \
    "flow: a flow plugin is old or missing. Run: claude plugin marketplace update devkit && ${FLOW_REINSTALL} && ${ASD_REINSTALL}. Then restart the session."

rm -f "$PLUGINS/installed_plugins.json"
check "B30 missing plugins -> install-only chain" \
    "flow: a flow plugin is old or missing. Run: claude plugin marketplace update devkit && claude plugin install flow@devkit --scope user && claude plugin install asd-ste100@devkit --scope user. Then restart the session."

write_install "$HEAD12" "$ASD12"
check "B26 all plugins current -> silent" ""

# An installed flow runs from .../cache/<mkt>/<plugin>/<sha12>.
CACHE_ROOT="$TMPROOT/cache/devkit/flow/${OLD12}"
mkdir -p "$(dirname "$CACHE_ROOT")"
cp -R "$REAL_REPO/plugins/flow" "$CACHE_ROOT"
CLAUDE_PLUGIN_ROOT="$CACHE_ROOT" check "B27 running flow stale, install current -> restart sentence" \
    "flow: the running flow plugin is old and its install is current. Restart the session."
write_install "$OLD12" "$ASD12"
CLAUDE_PLUGIN_ROOT="$CACHE_ROOT" check "B27 running flow stale, install stale -> update chain" \
    "flow: a flow plugin is old or missing. Run: claude plugin marketplace update devkit && ${FLOW_REINSTALL}. Then restart the session."

# The problems join in one line, in the order: block, plugin.
rm -f CLAUDE.md
write_install "$OLD12" "$ASD12"
check "block problem and stale plugin -> one line with both parts" \
    "flow: CLAUDE.md is missing. Run /flow:setup. a flow plugin is old or missing. Run: claude plugin marketplace update devkit && ${FLOW_REINSTALL}. Then restart the session."
printf '# Project\n' > CLAUDE.md
"$CLAUDE_PLUGIN_ROOT/bin/flow-claude-block" --apply >/dev/null

# --- The conflict sentence --------------------------------------------------
write_install "$HEAD12" "$ASD12"
mkdir -p .claude
printf '{"enabledPlugins": {"flow@devkit": true}}\n' > .claude/settings.json
check "conflict enabled -> conflict sentence" \
    "flow: the plugin install has conflicts (conflict enabled flow@devkit). Run /flow:setup --check."
jq -n '{extraKnownMarketplaces: {devkit: {source: {source: "github", repo: "unibrain1/devkit", ref: "v1.0.0"}}}, enabledPlugins: {"asd-ste100@devkit": true}}' \
    > .claude/settings.json
check "conflict marketplace and enabled -> both named in one sentence" \
    "flow: the plugin install has conflicts (conflict marketplace devkit, conflict enabled asd-ste100@devkit). Run /flow:setup --check."
write_install "$OLD12" "$ASD12"
check "conflict marketplace and stale plugin -> conflict only, no install line" \
    "flow: the plugin install has conflicts (conflict marketplace devkit, conflict enabled asd-ste100@devkit). Run /flow:setup --check."
rm -f .claude/settings.json
write_install "$HEAD12" "$ASD12"
# The machine devkit entry is on main: a conflict, and no install line.
jq -n --arg l "$MKT" '{devkit: {source: {source: "github", repo: "unibrain1/devkit", ref: "main"}, installLocation: $l}}' > "$PLUGINS/known_marketplaces.json"
write_install "$OLD12" "$ASD12"
check "machine entry on main, stale plugin -> conflict source only" \
    "flow: the plugin install has conflicts (conflict source devkit). Run /flow:setup --check."
jq -n --arg l "$MKT" '{devkit: {source: {source: "github", repo: "unibrain1/devkit", ref: "stable"}, installLocation: $l}}' > "$PLUGINS/known_marketplaces.json"
write_install "$HEAD12" "$ASD12"

# --- Silent paths -----------------------------------------------------------
write_install "$OLD12" "$OLD12"
# B31: no jq on PATH. flow-plugins exits 2, so the hook says nothing about
# plugins. The install is stale, so with jq the hook prints a line.
NOJQ="$TMPROOT/nojq-bin"
mkdir -p "$NOJQ"
for t in bash git basename dirname cat sed awk grep head tail mktemp diff mv rm cut tr wc; do
    ln -s "$(command -v "$t")" "$NOJQ/$t"
done
PATH="$NOJQ" check "B31 no jq -> silent about plugins, exit 0" ""

# B32: git cannot read the .git of the marketplace checkout. flow-plugins
# exits 2, so the hook says nothing about plugins.
mv "$MKT/.git" "$TMPROOT/mkt-git"
printf 'gitdir: %s\n' "$TMPROOT/no-such-dir" > "$MKT/.git"
check "B32 marketplace .git that git cannot read -> silent, exit 0" ""
rm -f "$MKT/.git"
mv "$TMPROOT/mkt-git" "$MKT/.git"

printf '{ not json' > "$PLUGINS/installed_plugins.json"
check "B28 bad JSON -> silent, exit 0" ""
write_install "$OLD12" "$OLD12"

rm -f "$CACHE_ROOT/bin/flow-plugins"
CLAUDE_PLUGIN_ROOT="$CACHE_ROOT" check "B29 no flow-plugins in the plugin root -> silent" ""

harness_report
