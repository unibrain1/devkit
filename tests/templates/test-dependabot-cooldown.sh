#!/bin/bash
#
# Tests for the supply-chain pins of issue #151: a Dependabot cooldown in
# each entry of devkit's own dependabot.yml and of each template
# dependabot.yml, a full Node version in each template .nvmrc and in
# self-test.yml, and the katex override in package.json.
#
# Env overrides, for the break-it checks on scratch copies:
#   COOLDOWN_REPO_ROOT    the repo folder to check
#   COOLDOWN_NO_CONTROLS  set to 1 to skip the break-it checks
#
# Usage: bash tests/templates/test-dependabot-cooldown.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
ROOT="${COOLDOWN_REPO_ROOT:-$REAL_REPO}"

TMPROOT="$(mktemp -d)" || exit 1

# The lowest Node versions with the fix for CVE-2026-111497 (issue #151).
NODE24_MIN="24.22.1"
NODE22_MIN="22.23.4"
KATEX_MIN="0.18.2"

if command -v ruby >/dev/null 2>&1 && ruby -ryaml -rjson -e 'exit 0' 2>/dev/null \
    && command -v jq >/dev/null 2>&1; then
    pass "ruby with yaml and json, and jq, are available"
else
    fail "ruby with yaml and json, and jq, are available" "install ruby and jq"
    harness_report
fi

# version_ge <a> <b>: exit 0 when the X.Y.Z version a is at or above b.
version_ge() {
    local a1 a2 a3 b1 b2 b3
    IFS=. read -r a1 a2 a3 <<EOF
$1
EOF
    IFS=. read -r b1 b2 b3 <<EOF
$2
EOF
    [ "$a1" -gt "$b1" ] && return 0
    [ "$a1" -lt "$b1" ] && return 1
    [ "$a2" -gt "$b2" ] && return 0
    [ "$a2" -lt "$b2" ] && return 1
    [ "$a3" -ge "$b3" ]
}

is_full_version() {
    printf '%s' "$1" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
}

# --- 1. cooldown in each Dependabot entry ------------------------------
L_COOLDOWN="each dependabot.yml entry has cooldown default-days 7, and github-actions excludes unibrain1/*"
bad=""
n=0
for f in "$ROOT/.github/dependabot.yml" "$ROOT"/plugins/flow/templates/*/.github/dependabot.yml; do
    [ -f "$f" ] || continue
    n=$((n + 1))
    # The container-ghcr stack entry is a quoted placeholder. It parses as
    # a plain string, so the file parses as it is.
    # A parse error must fail the check, so read the JSON before jq.
    if ! json="$(ruby -ryaml -rjson -e 'puts JSON.generate(YAML.safe_load(File.read(ARGV[0])))' "$f" 2>/dev/null)" \
        || ! got="$(printf '%s' "$json" | jq -er 'if (.updates | length) == 0 then error("no updates") else . end | [.updates[] | select(.cooldown != (if .["package-ecosystem"] == "github-actions" then {"default-days": 7, "exclude": ["unibrain1/*"]} else {"default-days": 7} end)) | .["package-ecosystem"]] | join(",")')"; then
        bad="$bad ${f#"$ROOT"/}:parse-error"
    elif [ -n "$got" ]; then
        bad="$bad ${f#"$ROOT"/}:$got"
    fi
done
# devkit and the 5 templates. A file with another name is not counted.
if [ "$n" -ge 6 ] && [ -z "$bad" ]; then
    pass "$L_COOLDOWN"
else
    fail "$L_COOLDOWN" "files: $n, entries with no cooldown:$bad"
fi

# --- 1b. no ignore of unibrain1/devkit, devkit reads the template folders
L_NOIGNORE="no dependabot.yml ignores unibrain1/devkit"
bad=""
for f in "$ROOT/.github/dependabot.yml" "$ROOT"/plugins/flow/templates/*/.github/dependabot.yml; do
    [ -f "$f" ] || continue
    if grep -qE 'dependency-name:[[:space:]]*"?unibrain1/devkit' "$f"; then
        bad="$bad ${f#"$ROOT"/}"
    fi
done
if [ -z "$bad" ]; then
    pass "$L_NOIGNORE"
else
    fail "$L_NOIGNORE" "files:$bad"
fi

# The devkit pin PR merges only at a milestone boundary, so each github-actions
# entry puts the devkit callers in a group of their own, before "actions".
L_DEVGROUP="each github-actions entry has a devkit group before the actions group"
bad=""
for f in "$ROOT/.github/dependabot.yml" "$ROOT"/plugins/flow/templates/*/.github/dependabot.yml; do
    [ -f "$f" ] || continue
    if ! ruby -ryaml -rjson -e 'puts JSON.generate(YAML.safe_load(File.read(ARGV[0])))' "$f" 2>/dev/null \
        | jq -e '[.updates[] | select(.["package-ecosystem"] == "github-actions") | (.groups | keys_unsorted) == ["devkit", "actions"] and .groups.devkit.patterns == ["unibrain1/devkit*"]] | length > 0 and all' >/dev/null; then
        bad="$bad ${f#"$ROOT"/}"
    fi
done
if [ -z "$bad" ]; then
    pass "$L_DEVGROUP"
else
    fail "$L_DEVGROUP" "files:$bad"
fi

L_DIRS="devkit dependabot.yml github-actions entry lists / and the 4 template workflow folders"
want_dirs='["/","/plugins/flow/templates/baseline/.github/workflows","/plugins/flow/templates/container-ghcr/.github/workflows","/plugins/flow/templates/static-site-cloudflare/.github/workflows","/plugins/flow/templates/static-site-host/.github/workflows"]'
if got="$(ruby -ryaml -rjson -e 'puts JSON.generate(YAML.safe_load(File.read(ARGV[0])))' "$ROOT/.github/dependabot.yml" 2>/dev/null \
    | jq -ce '[.updates[] | select(.["package-ecosystem"] == "github-actions") | .directories // [.directory]] | add | sort')" \
    && [ "$got" = "$(printf '%s' "$want_dirs" | jq -ce 'sort')" ]; then
    pass "$L_DIRS"
else
    fail "$L_DIRS" "got: ${got:-parse error}"
fi

# --- 2. full Node version in each template .nvmrc ----------------------
L_NVMRC="each template .nvmrc holds a full Node version at or above $NODE24_MIN"
bad=""
n=0
for f in "$ROOT"/plugins/flow/templates/*/.nvmrc; do
    [ -f "$f" ] || continue
    n=$((n + 1))
    v="$(cat "$f")"
    if ! is_full_version "$v" || ! version_ge "$v" "$NODE24_MIN"; then
        bad="$bad ${f#"$ROOT"/}:$v"
    fi
done
if [ "$n" -ge 2 ] && [ -z "$bad" ]; then
    pass "$L_NVMRC"
else
    fail "$L_NVMRC" "files: $n, bad:$bad"
fi

# --- 3. full Node version in self-test.yml -----------------------------
L_SELFTEST="self-test.yml node-version is a full version at or above $NODE22_MIN"
v="$(sed -n 's/^ *node-version: *\([^ #]*\).*$/\1/p' "$ROOT/.github/workflows/self-test.yml")"
if [ "$(printf '%s\n' "$v" | grep -c .)" -eq 1 ] && is_full_version "$v" && version_ge "$v" "$NODE22_MIN"; then
    pass "$L_SELFTEST"
else
    fail "$L_SELFTEST" "node-version: $v"
fi

# --- 4. katex override -------------------------------------------------
L_KATEX="package.json overrides katex for micromark-extension-math, lockfile katex at or above $KATEX_MIN"
ov="$(jq -r '.overrides["micromark-extension-math"].katex // empty' "$ROOT/package.json")"
# Each katex copy in the lockfile, also a nested one, must have the fix.
lks="$(jq -r '.packages | to_entries[] | select(.key | test("(^|/)node_modules/katex$")) | .value.version' "$ROOT/package-lock.json")"
lk_ok=0
if [ -n "$lks" ]; then
    lk_ok=1
    for lk in $lks; do
        if ! is_full_version "$lk" || ! version_ge "$lk" "$KATEX_MIN"; then lk_ok=0; fi
    done
fi
lk="$(printf '%s' "$lks" | tr '\n' ' ')"
if [ "$ov" = "^$KATEX_MIN" ] && [ "$lk_ok" -eq 1 ]; then
    pass "$L_KATEX"
else
    fail "$L_KATEX" "override: ${ov:-none}, lockfile: ${lk:-none}"
fi

# --- break-it checks ---------------------------------------------------
# Each check changes one file in a scratch copy and runs this test on it.
# The run must fail with the label of the changed rule.
control() {
    local name="$1" expect="$2" mutation="$3" C out rc
    C="$TMPROOT/copy-$name"
    mkdir -p "$C/.github/workflows" "$C/plugins/flow"
    cp "$ROOT/.github/dependabot.yml" "$C/.github/"
    cp "$ROOT/.github/workflows/self-test.yml" "$C/.github/workflows/"
    cp -R "$ROOT/plugins/flow/templates" "$C/plugins/flow/templates"
    cp "$ROOT/package.json" "$ROOT/package-lock.json" "$C/"
    (cd "$C" && eval "$mutation")
    out="$(COOLDOWN_REPO_ROOT="$C" COOLDOWN_NO_CONTROLS=1 bash "$SELF" 2>&1)"; rc=$?
    if [ "$rc" -ne 0 ] && printf '%s\n' "$out" | grep -qF -- "FAIL: $expect"; then
        pass "control $name: check failed as expected"
    else
        fail "control $name: check did not fail as expected" "expected: FAIL: $expect" \
            "$(printf '%s\n' "$out" | grep -E '^(FAIL|[0-9]+ scenario)' | head -3 | tr '\n' ' ')"
    fi
}

# sub <file> <sed-expr>: edit a file in place, on macOS and Linux.
sub() {
    sed -e "$2" "$1" > "$1.new" && mv "$1.new" "$1"
}

if [ "${COOLDOWN_NO_CONTROLS:-0}" != 1 ]; then
    control devkit-no-cooldown "$L_COOLDOWN" \
        'sub .github/dependabot.yml "/cooldown:/,/default-days/d"'
    control stack-no-cooldown "$L_COOLDOWN" \
        'sub plugins/flow/templates/container-ghcr/.github/dependabot.yml "/stack_ecosystem/,\$ {/cooldown:/d; /default-days/d;}"'
    control cooldown-1-day "$L_COOLDOWN" \
        'sub plugins/flow/templates/ios-app/.github/dependabot.yml "s/default-days: 7/default-days: 1/"'
    control actions-no-exclude "$L_COOLDOWN" \
        'sub plugins/flow/templates/baseline/.github/dependabot.yml "/exclude:/d"'
    control other-entry-has-exclude "$L_COOLDOWN" \
        'sub plugins/flow/templates/ios-app/.github/dependabot.yml "s/default-days: 7/default-days: 7, exclude: [\"x\"]/"'
    control devkit-ignore-back "$L_NOIGNORE" \
        'printf "    ignore:\n      - dependency-name: unibrain1/devkit\n" >> plugins/flow/templates/static-site-host/.github/dependabot.yml'
    control devkit-group-missing "$L_DEVGROUP" \
        'sub plugins/flow/templates/baseline/.github/dependabot.yml "/devkit:/,+1d"'
    control devkit-group-renamed "$L_DEVGROUP" \
        'sub .github/dependabot.yml "s/devkit:/zdevkit:/"'
    control devkit-folder-missing "$L_DIRS" \
        'sub .github/dependabot.yml "/templates\/static-site-host/d"'
    control dependabot-bad-yaml "$L_COOLDOWN" \
        'printf "updates: [\n" > plugins/flow/templates/baseline/.github/dependabot.yml'
    control dependabot-no-file "$L_COOLDOWN" \
        'rm plugins/flow/templates/ios-app/.github/dependabot.yml'
    control dependabot-empty-updates "$L_COOLDOWN" \
        'printf "version: 2\nupdates: []\n" > plugins/flow/templates/baseline/.github/dependabot.yml'
    control katex-nested-old "$L_KATEX" \
        'jq ".packages[\"node_modules/x/node_modules/katex\"] = {\"version\": \"0.16.47\"}" package-lock.json > l.new && mv l.new package-lock.json'
    control nvmrc-major-only "$L_NVMRC" \
        'printf "24\n" > plugins/flow/templates/static-site-host/.nvmrc'
    control nvmrc-old-patch "$L_NVMRC" \
        'printf "24.22.0\n" > plugins/flow/templates/static-site-cloudflare/.nvmrc'
    control selftest-major-only "$L_SELFTEST" \
        'sub .github/workflows/self-test.yml "s/node-version: .*/node-version: 22/"'
    control katex-no-override "$L_KATEX" \
        'jq "del(.overrides)" package.json > p.new && mv p.new package.json'
    control katex-old-lock "$L_KATEX" \
        'jq ".packages[\"node_modules/katex\"].version = \"0.16.47\"" package-lock.json > l.new && mv l.new package-lock.json'
fi

harness_report
