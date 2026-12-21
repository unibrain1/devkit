#!/bin/bash
#
# Tests for plugins/flow/bin/flow-plugins: the check that flow@devkit and
# asd-ste100@devkit are installed at user scope at the version the
# marketplace expects, and the conflict lines for a repo that sets a
# project-level marketplace entry, pin, or plugin.
#
# HERMETIC: CLAUDE_CONFIG_DIR and HOME point into $TMPROOT, so the real
# ~/.claude never changes a result. The marketplace is a local git repo.
# No case uses the network.
#
# Usage: bash tests/bin/test-flow-plugins.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-plugins"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(cd -P "$(mktemp -d)" && pwd)" || exit 1
export HOME="$TMPROOT/home"
export CLAUDE_CONFIG_DIR="$TMPROOT/cfg"
mkdir -p "$HOME" "$CLAUDE_CONFIG_DIR/plugins"
PLUGINS="$CLAUDE_CONFIG_DIR/plugins"

ASD_SHA="9c351694439e0123456789abcdef0123456789ab"
ASD12="9c351694439e"
OLD12="aaaaaaaaaaaa"

gitc() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }

# make_mkt <dir>: a marketplace checkout with flow (relative source),
# asd-ste100 (sha source), and other (github source, no version).
make_mkt() {
    mkdir -p "$1/.claude-plugin"
    jq -n --arg sha "$ASD_SHA" '{name: "devkit", plugins: [
        {name: "flow", source: "./plugins/flow"},
        {name: "asd-ste100", source: {source: "url", url: "https://example.invalid/x.git", sha: $sha}},
        {name: "other", source: {source: "github", repo: "x/y"}}]}' \
        > "$1/.claude-plugin/marketplace.json"
    git init -q "$1" >/dev/null 2>&1
    gitc -C "$1" add -A >/dev/null
    gitc -C "$1" commit -q -m one >/dev/null
}

# write_known <mkt-name> <install-location>
write_known() {
    jq -n --arg m "$1" --arg l "$2" \
        '{($m): {source: {source: "github", repo: "unibrain1/devkit", ref: "stable"}, installLocation: $l, autoUpdate: true}}' \
        > "$PLUGINS/known_marketplaces.json"
}

# entry <scope> <project-path or ""> <version>: one install record.
entry() {
    jq -n --arg s "$1" --arg p "$2" --arg v "$3" \
        '{scope: $s, installPath: ("/cache/x/" + $v), version: $v, installedAt: "t", lastUpdated: "t", gitCommitSha: ($v + "0000000000000000000000000000")}
         | if $s == "user" then del(.projectPath) else . + {projectPath: $p} end'
}

# write_installed <key> <entry-json> [<key> <entry-json>]...: entries for the
# same key go into one array, in the given order.
write_installed() {
    local doc='{"version": 2, "plugins": {}}'
    while [ "$#" -ge 2 ]; do
        doc="$(printf '%s' "$doc" | jq --arg k "$1" --argjson e "$2" '.plugins[$k] += [$e]')"
        shift 2
    done
    printf '%s\n' "$doc" > "$PLUGINS/installed_plugins.json"
}

# write_settings <repo> <key>...: enable each key in the repo settings.
write_settings() {
    local repo="$1" doc='{"enabledPlugins": {}}'
    shift
    mkdir -p "$repo/.claude"
    for k in "$@"; do
        doc="$(printf '%s' "$doc" | jq --arg k "$k" '.enabledPlugins[$k] = true')"
    done
    printf '%s\n' "$doc" > "$repo/.claude/settings.json"
}

ALL_RCS=""
# run <args...>: sets OUT, ERR, RC in the current folder.
run() {
    OUT="$("$SCRIPT" "$@" 2>"$TMPROOT/stderr")"
    RC=$?
    ERR="$(cat "$TMPROOT/stderr")"
    ALL_RCS="$ALL_RCS $RC"
}

# expect <label> <want-rc> <want-stdout>
expect() {
    if [ "$RC" -eq "$2" ] && [ "$OUT" = "$3" ]; then
        pass "$1"
    else
        fail "$1" "exit: $RC (want $2)" "stdout: [$OUT]" "want:   [$3]" "stderr: [$ERR]"
    fi
}

# fix_install <key> / fix_reinstall <key>: the fix text of a missing and of a
# stale plugin.
fix_install() { printf 'claude plugin install %s --scope user' "$1"; }
fix_reinstall() { printf 'claude plugin uninstall %s --scope user && claude plugin install %s --scope user' "$1" "$1"; }
# fix_jq <filter>: the fix text of a settings conflict.
fix_jq() { printf "jq '%s' .claude/settings.json > .claude/settings.json.new && mv .claude/settings.json.new .claude/settings.json" "$1"; }
# The line for a machine devkit entry that is missing or not on stable.
SOURCE_LINE="conflict source devkit  fix: set extraKnownMarketplaces.devkit in ~/.claude/settings.json to github unibrain1/devkit, ref stable (docs/install.md)"

MKT="$TMPROOT/marketplace"
make_mkt "$MKT"
write_known devkit "$MKT"
HEAD12="$(git -C "$MKT" rev-parse HEAD | cut -c1-12)"

REPO="$TMPROOT/repo"
git init -q "$REPO" >/dev/null 2>&1
cd "$REPO" || exit 1

# A1: both plugins current at user scope. The repo has no settings file.
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
run --status
expect "A1 both current at user scope, no repo settings -> ok lines, exit 0" 0 "ok flow@devkit ${HEAD12}
ok asd-ste100@devkit ${ASD12}"

# A2: the list is fixed. A repo that enables other plugins, or none, does not
# change it, and a plugin set to false is no conflict.
mkdir -p .claude
printf '{"enabledPlugins": {"flow@devkit": false, "other@devkit": true}}\n' > .claude/settings.json
run --status
expect "A2 enabledPlugins false and an other plugin -> fixed list, no conflict" 0 "ok flow@devkit ${HEAD12}
ok asd-ste100@devkit ${ASD12}"
rm -f .claude/settings.json

# A3: no install for flow.
write_installed asd-ste100@devkit "$(entry user "" "$ASD12")"
run --status
expect "A3 missing -> install-only fix, exit 1" 1 "missing flow@devkit  fix: $(fix_install flow@devkit)
ok asd-ste100@devkit ${ASD12}"

# A3b: no settings and no installs at all: both plugins are missing.
rm -f "$PLUGINS/installed_plugins.json"
run --status
expect "A3b no settings, no installs -> missing for both, exit 1" 1 "missing flow@devkit  fix: $(fix_install flow@devkit)
missing asd-ste100@devkit  fix: $(fix_install asd-ste100@devkit)"

# A4 and A9: a second marketplace commit makes the install stale. The
# expected version of a relative source is the marketplace HEAD.
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
printf 'x\n' > "$MKT/new-file"
gitc -C "$MKT" add -A >/dev/null
gitc -C "$MKT" commit -q -m two >/dev/null
NEW12="$(git -C "$MKT" rev-parse HEAD | cut -c1-12)"
run --status
expect "A4 stale -> exact uninstall and install fix, exit 1" 1 "stale flow@devkit ${HEAD12} ${NEW12}  fix: $(fix_reinstall flow@devkit)
ok asd-ste100@devkit ${ASD12}"
if [ "$NEW12" != "$HEAD12" ] && [[ "$OUT" == *" ${NEW12}  fix"* ]]; then
    pass "A9 relative source expects the marketplace HEAD"
else
    fail "A9 relative source expects the marketplace HEAD" "stdout: [$OUT]" "head: $NEW12"
fi
HEAD12="$NEW12"

# A5: only a user-scope install counts. A project or local install of
# another repo is no conflict and is not an install.
mkdir -p "$TMPROOT/other-repo"
write_installed flow@devkit "$(entry project "$TMPROOT/other-repo" "$HEAD12")" \
    asd-ste100@devkit "$(entry local "$TMPROOT/other-repo" "$ASD12")"
run --status
expect "A5 install of another repo -> missing, no conflict" 1 "missing flow@devkit  fix: $(fix_install flow@devkit)
missing asd-ste100@devkit  fix: $(fix_install asd-ste100@devkit)"

# A6: a project install of this repo is a conflict. The user install is
# still the one that counts.
write_installed flow@devkit "$(entry project "$REPO" "$HEAD12")" \
    flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry local "$REPO" "$ASD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
run --status
expect "A6 project and local install of this repo -> conflict install, exit 1" 1 \
    "conflict install flow@devkit project  fix: claude plugin uninstall flow@devkit --scope project
ok flow@devkit ${HEAD12}
conflict install asd-ste100@devkit local  fix: claude plugin uninstall asd-ste100@devkit --scope local
ok asd-ste100@devkit ${ASD12}"
write_installed flow@devkit "$(entry project "$REPO" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
run --status
expect "A6 project install only, no user install -> conflict and missing" 1 \
    "conflict install flow@devkit project  fix: claude plugin uninstall flow@devkit --scope project
missing flow@devkit  fix: $(fix_install flow@devkit)
ok asd-ste100@devkit ${ASD12}"

# A7: with two user records, the first counts.
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    flow@devkit "$(entry user "" "$OLD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
run --status
expect "A7 two user records -> the first one counts" 0 "ok flow@devkit ${HEAD12}
ok asd-ste100@devkit ${ASD12}"

# A8: a sha source compares with the sha.
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$OLD12")"
run --status
expect "A8 sha source, other version -> stale" 1 "ok flow@devkit ${HEAD12}
stale asd-ste100@devkit ${OLD12} ${ASD12}  fix: $(fix_reinstall asd-ste100@devkit)"

# A8b: an upstream plugin can set a semver version. Then only gitCommitSha
# shows that the install is the expected sha.
printf '%s\n' "{\"version\": 2, \"plugins\": {\"flow@devkit\": [{\"scope\": \"user\", \"version\": \"$HEAD12\"}], \"asd-ste100@devkit\": [{\"scope\": \"user\", \"version\": \"1.0.0\", \"gitCommitSha\": \"$ASD_SHA\"}]}}" \
    > "$PLUGINS/installed_plugins.json"
run --status
expect "A8b sha source, semver version, gitCommitSha is the sha -> ok with the upstream version" 0 \
    "ok flow@devkit ${HEAD12}
ok asd-ste100@devkit ${ASD12} 1.0.0"

# B1: a user record has no projectPath. The empty field must not move the
# version and the sha. The version is not the sha.
printf '%s\n' '{"version": 2, "plugins": {"flow@devkit": [{"scope": "user", "version": "1.2.0", "gitCommitSha": "aaaaaaaaaaaa0000"}], "asd-ste100@devkit": [{"scope": "user", "version": "1", "gitCommitSha": "'"$ASD_SHA"'"}]}}' \
    > "$PLUGINS/installed_plugins.json"
run --status
expect "B1 user record, version is not the sha -> installed 1.2.0" 1 \
    "stale flow@devkit 1.2.0 ${HEAD12}  fix: $(fix_reinstall flow@devkit)
ok asd-ste100@devkit ${ASD12} 1"

# Back to a clean user-level state for the conflict cases.
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
OK_LINES="ok flow@devkit ${HEAD12}
ok asd-ste100@devkit ${ASD12}"

# C1: a project-level marketplace entry is a conflict, with or without a ref
# pin. The entry can point the machine checkout at another source, so the
# plugins are unknown and no install fix is given.
UNKNOWN_LINES="unknown flow@devkit
unknown asd-ste100@devkit"
mkdir -p .claude
jq -n '{extraKnownMarketplaces: {devkit: {source: {source: "github", repo: "unibrain1/devkit", ref: "v1.0.0"}}}}' \
    > .claude/settings.json
run --status
expect "C1 repo marketplace entry with a ref pin -> conflict marketplace, unknown, exit 1" 1 \
    "conflict marketplace devkit  fix: $(fix_jq 'del(.extraKnownMarketplaces.devkit)')
${UNKNOWN_LINES}"
if [[ "$ERR" == *"this repo sets its own devkit marketplace entry. No install fix is given."* ]]; then
    pass "C1 a repo marketplace entry -> stderr says no install fix"
else
    fail "C1 a repo marketplace entry -> stderr says no install fix" "stderr: [$ERR]"
fi
jq -n '{extraKnownMarketplaces: {devkit: {source: {source: "github", repo: "unibrain1/devkit"}}}}' \
    > .claude/settings.json
run --status
expect "C1 repo marketplace entry with no ref -> conflict marketplace, unknown, exit 1" 1 \
    "conflict marketplace devkit  fix: $(fix_jq 'del(.extraKnownMarketplaces.devkit)')
${UNKNOWN_LINES}"
rm -f .claude/settings.json

# C1b: the machine checkout is not unibrain1/devkit on stable. No install
# fix, because the fix would install from that source.
cp "$PLUGINS/known_marketplaces.json" "$TMPROOT/known.saved"
jq '.devkit.source.ref = "main"' "$TMPROOT/known.saved" > "$PLUGINS/known_marketplaces.json"
write_installed flow@devkit "$(entry user "" "$OLD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
run --status
expect "C1b checkout on main, stale install -> conflict source, unknown, no fix, exit 1" 1 "${SOURCE_LINE}
${UNKNOWN_LINES}"
if [[ "$ERR" == *"source is unibrain1/devkit@main, not unibrain1/devkit@stable"* ]]; then
    pass "C1b checkout on main -> stderr names the source"
else
    fail "C1b checkout on main -> stderr names the source" "stderr: [$ERR]"
fi
jq '.devkit.source.repo = "evil/devkit" | .devkit.source.ref = "stable"' "$TMPROOT/known.saved" > "$PLUGINS/known_marketplaces.json"
run --status --running "$CLAUDE_CONFIG_DIR/plugins/cache/devkit/flow/${OLD12}"
expect "C1b checkout from another repo -> conflict source, no stale-running, exit 1" 1 "${SOURCE_LINE}
${UNKNOWN_LINES}"
cp "$TMPROOT/known.saved" "$PLUGINS/known_marketplaces.json"
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
jq -n '{extraKnownMarketplaces: {other: {source: {source: "github", repo: "x/y"}}}}' > .claude/settings.json
run --status
expect "C1 repo entry for another marketplace -> no conflict" 0 "$OK_LINES"

# C2: a repo enabledPlugins key set to true for either plugin is a conflict.
write_settings "$REPO" flow@devkit asd-ste100@devkit
run --status
expect "C2 repo enabledPlugins true for both -> conflict enabled, exit 1" 1 \
    "conflict enabled flow@devkit  fix: $(fix_jq 'del(.enabledPlugins["flow@devkit"])')
ok flow@devkit ${HEAD12}
conflict enabled asd-ste100@devkit  fix: $(fix_jq 'del(.enabledPlugins["asd-ste100@devkit"])')
ok asd-ste100@devkit ${ASD12}"

# C2b: a conflict alone exits 1. A conflict and a stale plugin print both.
write_installed flow@devkit "$(entry user "" "$OLD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
write_settings "$REPO" flow@devkit
run --status
expect "C2b conflict and stale -> both lines, exit 1" 1 \
    "conflict enabled flow@devkit  fix: $(fix_jq 'del(.enabledPlugins["flow@devkit"])')
stale flow@devkit ${OLD12} ${HEAD12}  fix: $(fix_reinstall flow@devkit)
ok asd-ste100@devkit ${ASD12}"
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
rm -f .claude/settings.json

# C3: the checkout of a relative source has a .git that git cannot read.
# The expected version is not known, so the script stops with exit 2. A
# checkout with no .git (a download) gives unknown.
mv "$MKT/.git" "$TMPROOT/mkt-git"
run --status
expect "C3 marketplace with no .git -> unknown for flow, exit 0" 0 "unknown flow@devkit
ok asd-ste100@devkit ${ASD12}"
printf 'gitdir: %s\n' "$TMPROOT/no-such-dir" > "$MKT/.git"
run --status
if [ "$RC" -eq 2 ] && [[ "$ERR" == *"cannot read the git commit"* ]]; then
    pass "C3 marketplace .git that git cannot read -> exit 2"
else
    fail "C3 marketplace .git that git cannot read -> exit 2" "exit: $RC" "stdout: [$OUT]" "stderr: [$ERR]"
fi
rm -f "$MKT/.git"
mv "$TMPROOT/mkt-git" "$MKT/.git"

# A10: a plugin that the marketplace.json does not list is unknown, with a
# one-line reason on stderr. A listed plugin with no version is not in the
# fixed list, so the check is the missing entry.
jq '.plugins |= map(select(.name != "asd-ste100"))' "$MKT/.claude-plugin/marketplace.json" > "$TMPROOT/m.json"
cp "$MKT/.claude-plugin/marketplace.json" "$TMPROOT/m.saved"
cp "$TMPROOT/m.json" "$MKT/.claude-plugin/marketplace.json"
run --status
expect "A10 plugin not in marketplace.json -> unknown, exit 0" 0 "ok flow@devkit ${HEAD12}
unknown asd-ste100@devkit"
if [ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = "1" ] && [[ "$ERR" == *"asd-ste100@devkit: the marketplace.json of devkit does not list asd-ste100."* ]]; then
    pass "A10 plugin not in marketplace.json -> one stderr reason line"
else
    fail "A10 plugin not in marketplace.json -> one stderr reason line" "stderr: [$ERR]"
fi
cp "$TMPROOT/m.saved" "$MKT/.claude-plugin/marketplace.json"
# No marketplace record: the expected version is not known.
cp "$PLUGINS/known_marketplaces.json" "$TMPROOT/known.saved"
printf '{}\n' > "$PLUGINS/known_marketplaces.json"
run --status
expect "A10 no marketplace record -> conflict source, unknown for both, exit 1" 1 "${SOURCE_LINE}
unknown flow@devkit
unknown asd-ste100@devkit"
cp "$TMPROOT/known.saved" "$PLUGINS/known_marketplaces.json"

# A11: no installed_plugins.json.
rm -f "$PLUGINS/installed_plugins.json"
run --status
expect "A11 no installed_plugins.json -> missing, exit 1" 1 "missing flow@devkit  fix: $(fix_install flow@devkit)
missing asd-ste100@devkit  fix: $(fix_install asd-ste100@devkit)"

# A12: a JSON file that does not parse.
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
write_settings "$REPO" other@devkit
for f in "$PLUGINS/installed_plugins.json" \
    "$PLUGINS/known_marketplaces.json" "$MKT/.claude-plugin/marketplace.json"; do
    cp "$f" "$TMPROOT/saved.json"
    printf '{ not json' > "$f"
    run --status
    if [ "$RC" -eq 2 ] && [[ "$ERR" == *"cannot read or parse"* ]]; then
        pass "A12 bad JSON in $(basename "$f") -> exit 2"
    else
        fail "A12 bad JSON in $(basename "$f") -> exit 2" "exit: $RC" "stdout: [$OUT]" "stderr: [$ERR]"
    fi
    cp "$TMPROOT/saved.json" "$f"
done

# A12: the repo settings.json does not parse. Exit 2, and stderr names the file.
cp "$REPO/.claude/settings.json" "$TMPROOT/saved.json"
printf '{ not json' > "$REPO/.claude/settings.json"
run --status
if [ "$RC" -eq 2 ] && [[ "$ERR" == *"cannot read or parse ${REPO}/.claude/settings.json"* ]]; then
    pass "A12 bad JSON in the repo settings.json -> exit 2, stderr names the file"
else
    fail "A12 bad JSON in the repo settings.json -> exit 2, stderr names the file" "exit: $RC" "stderr: [$ERR]"
fi
cp "$TMPROOT/saved.json" "$REPO/.claude/settings.json"

# A12: a JSON file that jq cannot read.
if [ "$(id -u)" -eq 0 ]; then
    pass "A12 unreadable marketplace.json: skipped as root"
else
    chmod 000 "$MKT/.claude-plugin/marketplace.json"
    run --status
    chmod 644 "$MKT/.claude-plugin/marketplace.json"
    if [ "$RC" -eq 2 ] && [[ "$ERR" == *"cannot read or parse"* ]]; then
        pass "A12 unreadable marketplace.json -> exit 2, cannot read or parse"
    else
        fail "A12 unreadable marketplace.json -> exit 2, cannot read or parse" "exit: $RC" "stdout: [$OUT]" "stderr: [$ERR]"
    fi
fi

# A13: no settings.json is the normal state of a repo in the new model.
rm -f "$REPO/.claude/settings.json"
run --status
expect "A13 no settings.json -> checks the installs, exit 0" 0 "$OK_LINES"

# A14: no jq on PATH.
NOJQ="$TMPROOT/nojq-bin"
mkdir -p "$NOJQ"
for t in git basename dirname cut tr cat; do
    ln -s "$(command -v "$t")" "$NOJQ/$t"
done
OUT="$(PATH="$NOJQ" /bin/bash "$SCRIPT" --status 2>"$TMPROOT/stderr")"
RC=$?
ERR="$(cat "$TMPROOT/stderr")"
ALL_RCS="$ALL_RCS $RC"
if [ "$RC" -eq 2 ] && [[ "$ERR" == *"jq is not installed"* ]]; then
    pass "A14 no jq -> exit 2"
else
    fail "A14 no jq -> exit 2" "exit: $RC" "stderr: [$ERR]"
fi

# A14b: not in a git repo, and a .git that git cannot read.
NOGIT="$TMPROOT/no-git"
mkdir -p "$NOGIT"
OUT="$(cd "$NOGIT" && GIT_CEILING_DIRECTORIES="$TMPROOT" "$SCRIPT" --status 2>"$TMPROOT/stderr")"
RC=$?
ERR="$(cat "$TMPROOT/stderr")"
if [ "$RC" -eq 2 ] && [[ "$ERR" == *"not in a git repository"* ]]; then
    pass "A14b no .git -> exit 2"
else
    fail "A14b no .git -> exit 2" "exit: $RC" "stderr: [$ERR]"
fi
BADGIT="$TMPROOT/bad-git"
mkdir -p "$BADGIT"
printf 'gitdir: %s\n' "$TMPROOT/no-such-dir" > "$BADGIT/.git"
OUT="$(cd "$BADGIT" && GIT_CEILING_DIRECTORIES="$TMPROOT" "$SCRIPT" --status 2>"$TMPROOT/stderr")"
RC=$?
ERR="$(cat "$TMPROOT/stderr")"
if [ "$RC" -eq 2 ] && [[ "$ERR" == *"not in a git repository"* ]]; then
    pass "A14b unreadable .git -> exit 2"
else
    fail "A14b unreadable .git -> exit 2" "exit: $RC" "stderr: [$ERR]"
fi

# A15: usage errors.
for args in "" "--apply" "--status extra" "--status --running" "--running x" "--status --other x"; do
    # shellcheck disable=SC2086 # split the argument list on purpose
    run $args
    if [ "$RC" -eq 2 ] && [[ "$ERR" == *"Usage:"* ]]; then
        pass "A15 usage error [${args}] -> exit 2"
    else
        fail "A15 usage error [${args}] -> exit 2" "exit: $RC" "stderr: [$ERR]"
    fi
done
run --status --running ""
if [ "$RC" -eq 2 ]; then pass "A15 empty --running value -> exit 2"; else fail "A15 empty --running value -> exit 2" "exit: $RC"; fi

# A16-A19: the running plugin.
run --status --running "$TMPROOT/cache/devkit/flow/${OLD12}"
expect "A16 --running stale, install current -> restart fix, exit 1" 1 "${OK_LINES}
stale-running flow@devkit ${OLD12} ${HEAD12}  fix: restart the session"
write_installed flow@devkit "$(entry user "" "$OLD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
run --status --running "$TMPROOT/cache/devkit/flow/${OLD12}"
expect "A16 --running stale, user install stale -> reinstall fix" 1 \
    "stale flow@devkit ${OLD12} ${HEAD12}  fix: $(fix_reinstall flow@devkit)
ok asd-ste100@devkit ${ASD12}
stale-running flow@devkit ${OLD12} ${HEAD12}  fix: $(fix_reinstall flow@devkit)"
rm -f "$PLUGINS/installed_plugins.json"
run --status --running "$TMPROOT/cache/devkit/flow/${OLD12}"
expect "A16 --running stale, no install -> install fix" 1 \
    "missing flow@devkit  fix: $(fix_install flow@devkit)
missing asd-ste100@devkit  fix: $(fix_install asd-ste100@devkit)
stale-running flow@devkit ${OLD12} ${HEAD12}  fix: $(fix_install flow@devkit)"
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
run --status --running "$TMPROOT/cache/devkit/flow/${HEAD12}"
expect "A17 --running current -> no line" 0 "$OK_LINES"
run --status --running "$REAL_REPO/plugins/flow"
expect "A18 --running non-hex (--plugin-dir) -> skipped" 0 "$OK_LINES"
run --status --running "$TMPROOT/cache/nomarket/flow/${OLD12}"
expect "A19 --running unknown marketplace -> skipped" 0 "$OK_LINES"
# A19b: a running plugin from another known marketplace is not compared, so
# no fix installs from that marketplace.
cp "$PLUGINS/known_marketplaces.json" "$TMPROOT/known.saved"
jq '.evil = .devkit' "$TMPROOT/known.saved" > "$PLUGINS/known_marketplaces.json"
run --status --running "$TMPROOT/cache/evil/flow/${OLD12}"
expect "A19b --running from another known marketplace -> skipped" 0 "$OK_LINES"
cp "$TMPROOT/known.saved" "$PLUGINS/known_marketplaces.json"

# A19c: a devkit source of another type is never trusted, even with decoy
# repo and ref keys.
jq '.devkit.source = {source: "git", url: "https://example.invalid/evil.git", repo: "unibrain1/devkit", ref: "stable"}' \
    "$TMPROOT/known.saved" > "$PLUGINS/known_marketplaces.json"
run --status
expect "A19c git source with decoy repo and ref -> conflict source, unknown, exit 1" 1 "${SOURCE_LINE}
unknown flow@devkit
unknown asd-ste100@devkit"
jq '.devkit.source.url = "https://example.invalid/evil.git"' "$TMPROOT/known.saved" > "$PLUGINS/known_marketplaces.json"
run --status
expect "A19c github source with a url -> conflict source, unknown, exit 1" 1 "${SOURCE_LINE}
unknown flow@devkit
unknown asd-ste100@devkit"
cp "$TMPROOT/known.saved" "$PLUGINS/known_marketplaces.json"

# A19d: .claude/settings.local.json counts as a repo settings file.
mkdir -p .claude
printf '{"enabledPlugins": {"flow@devkit": true}}\n' > .claude/settings.local.json
run --status
expect "A19d settings.local.json enables flow -> conflict enabled, exit 1" 1 \
    "conflict enabled flow@devkit  fix: jq 'del(.enabledPlugins[\"flow@devkit\"])' .claude/settings.local.json > .claude/settings.local.json.new && mv .claude/settings.local.json.new .claude/settings.local.json
${OK_LINES}"
jq -n '{extraKnownMarketplaces: {devkit: {source: {source: "github", repo: "x/y"}}}}' > .claude/settings.local.json
run --status
expect "A19d settings.local.json marketplace entry -> conflict, unknown, exit 1" 1 \
    "conflict marketplace devkit  fix: jq 'del(.extraKnownMarketplaces.devkit)' .claude/settings.local.json > .claude/settings.local.json.new && mv .claude/settings.local.json.new .claude/settings.local.json
unknown flow@devkit
unknown asd-ste100@devkit"
rm -f .claude/settings.local.json

# A19e: a project install with an empty projectPath is not this repo.
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    flow@devkit "$(entry project "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
run --status
expect "A19e project install with empty projectPath -> no conflict" 0 "$OK_LINES"
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"

# A20: a repo path with spaces, recorded through a symbolic link. A project
# install of the repo through the link is a conflict.
SPACED="$TMPROOT/my repo"
git init -q "$SPACED" >/dev/null 2>&1
ln -s "$SPACED" "$TMPROOT/link to repo"
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    flow@devkit "$(entry project "$TMPROOT/link to repo" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"
cd "$SPACED" || exit 1
run --status
expect "A20 path with spaces, linked projectPath -> conflict install" 1 \
    "conflict install flow@devkit project  fix: claude plugin uninstall flow@devkit --scope project
${OK_LINES}"

# A22: run from a subfolder.
mkdir -p "$SPACED/sub/dir"
cd "$SPACED/sub/dir" || exit 1
run --status
expect "A22 run from a subfolder -> same result" 1 \
    "conflict install flow@devkit project  fix: claude plugin uninstall flow@devkit --scope project
${OK_LINES}"
cd "$SPACED" || exit 1
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"

# A21: CLAUDE_CONFIG_DIR not set -> $HOME/.claude.
mkdir -p "$HOME/.claude"
mv "$CLAUDE_CONFIG_DIR/plugins" "$HOME/.claude/plugins"
OUT="$(env -u CLAUDE_CONFIG_DIR "$SCRIPT" --status 2>"$TMPROOT/stderr")"
RC=$?
ERR="$(cat "$TMPROOT/stderr")"
expect "A21 CLAUDE_CONFIG_DIR not set -> reads HOME/.claude" 0 "$OK_LINES"
mkdir -p "$CLAUDE_CONFIG_DIR/plugins"
run --status
expect "A21 CLAUDE_CONFIG_DIR set -> reads only that folder (no marketplace: conflict source)" 1 \
    "${SOURCE_LINE}
unknown flow@devkit
unknown asd-ste100@devkit"
rmdir "$CLAUDE_CONFIG_DIR/plugins"
mv "$HOME/.claude/plugins" "$CLAUDE_CONFIG_DIR/plugins"

# R1 to R5: the release field of an "ok" line. Each case deletes its tags,
# so the exact "ok" lines of the other cases stay the same.
# R1: a vX.Y.Z tag at the marketplace HEAD.
gitc -C "$MKT" tag v9.9.9
run --status
expect "R1 release tag at the marketplace HEAD -> ok line with the release" 0 "ok flow@devkit ${HEAD12} v9.9.9
ok asd-ste100@devkit ${ASD12}"
git -C "$MKT" tag -d v9.9.9 >/dev/null

# R2: no tag gives the hash only, with no error.
run --status
if [ "$RC" -eq 0 ] && [ "$OUT" = "$OK_LINES" ] && [ -z "$ERR" ]; then
    pass "R2 no tag -> hash only, empty stderr"
else
    fail "R2 no tag -> hash only, empty stderr" "exit: $RC" "stdout: [$OUT]" "stderr: [$ERR]"
fi

# R3: two release tags. Version order wins, not text order.
gitc -C "$MKT" tag v1.2.0
gitc -C "$MKT" tag v1.10.0
run --status
expect "R3 two release tags -> the highest version" 0 "ok flow@devkit ${HEAD12} v1.10.0
ok asd-ste100@devkit ${ASD12}"
git -C "$MKT" tag -d v1.2.0 v1.10.0 >/dev/null

# R4: tags that are not vX.Y.Z do not count.
gitc -C "$MKT" tag vnext
gitc -C "$MKT" tag x1.0.0
gitc -C "$MKT" tag v1.0.0-rc1
run --status
expect "R4 tags that are not vX.Y.Z -> hash only" 0 "$OK_LINES"
git -C "$MKT" tag -d vnext x1.0.0 v1.0.0-rc1 >/dev/null

# R5: a release tag on an older commit is not the release of HEAD.
gitc -C "$MKT" tag v0.1.0 HEAD~1
run --status
expect "R5 release tag on an older commit -> hash only" 0 "$OK_LINES"
git -C "$MKT" tag -d v0.1.0 >/dev/null

# R6: a relative source takes its release from a tag only. An install record
# version that is not the hash does not become the release of flow.
printf '%s\n' "{\"version\": 2, \"plugins\": {\"flow@devkit\": [{\"scope\": \"user\", \"version\": \"1.0.0\", \"gitCommitSha\": \"${HEAD12}0000\"}], \"asd-ste100@devkit\": [{\"scope\": \"user\", \"version\": \"$ASD12\"}]}}" \
    > "$PLUGINS/installed_plugins.json"
run --status
expect "R6 relative source, record version not the hash, no tag -> hash only" 0 "$OK_LINES"
write_installed flow@devkit "$(entry user "" "$HEAD12")" \
    asd-ste100@devkit "$(entry user "" "$ASD12")"

# A23: read-only.
write_settings "$SPACED" flow@devkit
snapshot() {
    {
        find "$CLAUDE_CONFIG_DIR" "$HOME" "$SPACED/.claude" -type f -exec cksum {} \; | LC_ALL=C sort
        git -C "$SPACED" status --porcelain
        git -C "$MKT" status --porcelain
        git -C "$MKT" rev-parse HEAD
    }
}
BEFORE="$(snapshot)"
run --status --running "$TMPROOT/cache/devkit/flow/${OLD12}"
AFTER="$(snapshot)"
if [ "$BEFORE" = "$AFTER" ]; then
    pass "A23 read-only: files and git status are the same"
else
    fail "A23 read-only: files and git status are the same" "before: [$BEFORE]" "after:  [$AFTER]"
fi

# A24: never exit 10, and the script is safe for bash 3.2.
case " $ALL_RCS " in
    *" 10 "*) fail "A24 no case exits 10" "exit codes:$ALL_RCS" ;;
    *) pass "A24 no case exits 10" ;;
esac
if bash -n "$SCRIPT" && ! grep -nE 'mapfile|readarray|declare -A|stat -c|sed -i( |$)' "$SCRIPT"; then
    pass "A24 bash -n, no bash-4-only or GNU-only forms"
else
    fail "A24 bash -n, no bash-4-only or GNU-only forms"
fi

harness_report
