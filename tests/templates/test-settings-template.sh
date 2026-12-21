#!/bin/bash
#
# Tests for templates/settings.json: the starter settings that each project
# copies once (design section 5). /flow:setup later adds the missing allow
# entries with flow-settings, which writes the file, so it is a write script
# (WRITE_SCRIPTS below) and only its --status mode is allowed. The allowlist
# must name only flow scripts that exist and that change nothing, so a rename
# or a new write script cannot slip into every project.
#
# Usage: bash tests/templates/test-settings-template.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
TEMPLATE="$REAL_REPO/templates/settings.json"
BIN="$REAL_REPO/plugins/flow/bin"

if jq empty "$TEMPLATE" 2>/dev/null; then
    pass "template is valid JSON"
else
    fail "template is valid JSON" "$TEMPLATE"
    harness_report
fi

# Scripts that push, merge, write files, or start workflows. A person must
# approve each run, so they never go in the starter allowlist.
WRITE_SCRIPTS="flow-baseline flow-claude-block flow-commit-push-pr flow-release-hotfix flow-release-milestone flow-repo-settings flow-settings flow-template flow-verify-ci-review"

# A write script that has a read mode can have one rule for that mode
# only. The rule ends in ":*" after the mode, so the write mode stays out.
READ_MODE_RULES=("Bash(flow-baseline --status:*)" "Bash(flow-labels --missing:*)" "Bash(flow-repo-settings --status:*)" "Bash(flow-settings --status:*)")

# write_rules <allow-rule>...: print each rule that lets a write script run.
write_rules() {
    local rule name w r
    for rule in "$@"; do
        name="$(printf '%s' "$rule" | sed -nE 's/^Bash\((flow-[a-z-]+).*/\1/p')"
        [ -z "$name" ] && continue
        for r in "${READ_MODE_RULES[@]}"; do
            [ "$rule" = "$r" ] && continue 2
        done
        for w in $WRITE_SCRIPTS flow-labels; do
            [ "$name" = "$w" ] && echo "$rule"
        done
    done
}

# missing_scripts <allow-rule>...: print each flow script name that a rule
# names and that is not in plugins/flow/bin. A wildcard rule such as
# Bash(flow-*) names no script, so it counts as missing.
missing_scripts() {
    local rule name
    for rule in "$@"; do
        case "$rule" in
            "Bash(flow-"*) ;;
            *) continue ;;
        esac
        name="$(printf '%s' "$rule" | sed -nE 's/^Bash\((flow-[a-z-]+).*/\1/p')"
        if [ -z "$name" ] || [ ! -x "$BIN/$name" ]; then
            printf ' %s' "${name:-$rule}"
        fi
    done
}

allow_rules=()
while IFS= read -r rule; do
    allow_rules+=("$rule")
done < <(jq -r '.permissions.allow[]' "$TEMPLATE")
missing="$(missing_scripts "${allow_rules[@]}")"
writes="$(write_rules "${allow_rules[@]}")"

if [ -z "$missing" ]; then
    pass "each allowed flow script exists in plugins/flow/bin"
else
    fail "each allowed flow script exists" "missing:$missing"
fi

if [ -z "$writes" ]; then
    pass "no allowed flow script writes or pushes"
else
    fail "no allowed flow script writes or pushes" "found:$writes"
fi

# Negative control: the check must catch a write mode of a script that has
# an allowed read mode, and a write script with no mode.
for bad in "Bash(flow-baseline --apply:*)" "Bash(flow-baseline:*)" "Bash(flow-baseline --status --apply:*)" \
    "Bash(flow-labels --create:*)" "Bash(flow-labels:*)" "Bash(flow-claude-block:*)" \
    "Bash(flow-template:*)" "Bash(flow-template --apply:*)" \
    "Bash(flow-repo-settings:*)" "Bash(flow-repo-settings --set-secret:*)" "Bash(flow-repo-settings --apply-checks:*)" \
    "Bash(flow-settings --apply:*)" "Bash(flow-settings:*)"; do
    if [ -n "$(write_rules "Bash(flow-repo:*)" "$bad")" ]; then
        pass "control: the check finds $bad"
    else
        fail "control: the check finds $bad"
    fi
done

# Negative control: a wildcard rule would allow every write script, so the
# existence check must reject it.
for bad in "Bash(flow-*)" "Bash(flow-*:*)"; do
    if [ -n "$(missing_scripts "Bash(flow-repo:*)" "$bad")" ]; then
        pass "control: the existence check rejects $bad"
    else
        fail "control: the existence check rejects $bad"
    fi
done

if jq -e '.permissions.allow | index("Bash(flow-run-key:*)")' "$TEMPLATE" >/dev/null; then
    pass "allow has Bash(flow-run-key:*)"
else
    fail "allow has Bash(flow-run-key:*)"
fi

for rule in "${READ_MODE_RULES[@]}"; do
    if jq -e --arg r "$rule" '.permissions.allow | index($r)' "$TEMPLATE" >/dev/null; then
        pass "allow has $rule"
    else
        fail "allow has $rule"
    fi
done

if jq -e '.permissions.allow as $a | $a == ($a | sort)' "$TEMPLATE" >/dev/null; then
    pass "allow list is in alphabetical order"
else
    fail "allow list is in alphabetical order"
fi

if jq -e '.permissions.allow[] | select(test("^Bash\\(gh (api|pr (create|merge|edit|comment|close)|issue (create|edit|comment|close)|workflow run)"))' "$TEMPLATE" >/dev/null; then
    fail "no allowed gh command writes" "$(jq -r '.permissions.allow[] | select(startswith("Bash(gh"))' "$TEMPLATE")"
else
    pass "no allowed gh command writes"
fi

for rule in "Skill(commit-commands:commit-push-pr)" "Skill(commit-commands:commit-push-pr:*)"; do
    if jq -e --arg r "$rule" '.permissions.deny | index($r)' "$TEMPLATE" >/dev/null; then
        pass "deny has $rule"
    else
        fail "deny has $rule"
    fi
done

# The doc tells the reader which command replaces the denied one. An old
# name there sends the reader to a command that does not exist.
# names_replacement <file>: true when the deny row of <file> names
# /flow:ship-issue as the replacement.
names_replacement() {
    grep -F '| `permissions.deny` |' "$1" \
        | grep -F 'Skill(commit-commands:commit-push-pr)' \
        | grep -qF '`/flow:ship-issue` replaces it.'
}
DOC="$REAL_REPO/docs/settings-template.md"
if names_replacement "$DOC"; then
    pass "docs/settings-template.md: the deny row names /flow:ship-issue as the replacement"
else
    fail "docs/settings-template.md: the deny row names /flow:ship-issue as the replacement"
fi
CONTROL="$(mktemp)"
sed 's|`/flow:ship-issue` replaces it\.|`/flow:other` replaces it.|' "$DOC" > "$CONTROL"
if cmp -s "$DOC" "$CONTROL"; then
    fail "control: a deny row with another replacement fails" "the sed script changed nothing"
elif names_replacement "$CONTROL"; then
    fail "control: a deny row with another replacement fails" "the check passed"
else
    pass "control: a deny row with another replacement fails"
fi
rm -f "$CONTROL"

# The family "other" has no stack rules, so /flow:new-project gives it the
# starter settings. The two files must stay the same.
OTHER="$REAL_REPO/plugins/flow/templates/other/.claude/settings.json"
if cmp -s "$TEMPLATE" "$OTHER"; then
    pass "templates/other/.claude/settings.json is identical to templates/settings.json"
else
    fail "templates/other/.claude/settings.json is identical to templates/settings.json" \
        "$(diff "$TEMPLATE" "$OTHER" 2>&1 | head -5)"
fi
# Control: a copy with one rule changed must fail the compare.
CONTROL="$(mktemp)"
sed 's/flow-repo:\*/flow-repo-x:*/' "$OTHER" > "$CONTROL"
if ! cmp -s "$TEMPLATE" "$CONTROL"; then
    pass "control: a changed copy fails the compare"
else
    fail "control: a changed copy fails the compare"
fi
rm -f "$CONTROL"

# flow-plugins has one mode today, --status, which only reads. The starter
# allowlist names that mode only, in the template and in each family
# template. A bare Bash(flow-plugins:*) rule would also allow a mode that a
# later version adds.
SETTINGS_FILES=("$TEMPLATE" "$REAL_REPO"/plugins/flow/templates/*/.claude/settings.json)
if [ "${#SETTINGS_FILES[@]}" -eq 7 ]; then
    pass "found 7 settings files (the template and 6 family templates)"
else
    fail "found 7 settings files" "found ${#SETTINGS_FILES[@]}: ${SETTINGS_FILES[*]}"
fi
# allows_status_only <file>: true when the allowlist has the --status rule
# and no bare flow-plugins rule.
allows_status_only() {
    jq -e '.permissions.allow
        | (index("Bash(flow-plugins --status:*)") != null)
          and (index("Bash(flow-plugins:*)") == null)' "$1" >/dev/null
}
for f in "${SETTINGS_FILES[@]}"; do
    rel="${f#"$REAL_REPO"/}"
    if allows_status_only "$f"; then
        pass "$rel allows flow-plugins --status only"
    else
        fail "$rel allows flow-plugins --status only" "$(jq -c '[.permissions.allow[] | select(startswith("Bash(flow-plugins"))]' "$f")"
    fi
done
for f in "${SETTINGS_FILES[@]}"; do
    rel="${f#"$REAL_REPO"/}"
    if jq -e '.permissions.allow | index("Bash(flow-run-key:*)")' "$f" >/dev/null; then
        pass "$rel allows flow-run-key"
    else
        fail "$rel allows flow-run-key"
    fi
done
# The plugins install at user level (design section 5), so no settings file
# has a marketplace entry or enabledPlugins.
# has_no_plugin_keys <file>: true when neither key is in the file.
has_no_plugin_keys() {
    jq -e 'has("extraKnownMarketplaces") or has("enabledPlugins") | not' "$1" >/dev/null
}
for f in "${SETTINGS_FILES[@]}"; do
    rel="${f#"$REAL_REPO"/}"
    if has_no_plugin_keys "$f"; then
        pass "$rel has no extraKnownMarketplaces and no enabledPlugins"
    else
        fail "$rel has no extraKnownMarketplaces and no enabledPlugins" \
            "$(jq -c '{extraKnownMarketplaces, enabledPlugins}' "$f")"
    fi
done
CONTROL="$(mktemp)"
for edit in '.extraKnownMarketplaces = {devkit: {}}' '.enabledPlugins = {"flow@devkit": true}'; do
    jq "$edit" "$TEMPLATE" > "$CONTROL"
    if has_no_plugin_keys "$CONTROL"; then
        fail "control: $edit fails the check"
    else
        pass "control: $edit fails the check"
    fi
done
rm -f "$CONTROL"

# Control: a bare rule and a missing status rule must each fail the check.
CONTROL="$(mktemp)"
for edit in '.permissions.allow += ["Bash(flow-plugins:*)"]' \
    '.permissions.allow -= ["Bash(flow-plugins --status:*)"]'; do
    jq "$edit" "$TEMPLATE" > "$CONTROL"
    if allows_status_only "$CONTROL"; then
        fail "control: $edit fails the check"
    else
        pass "control: $edit fails the check"
    fi
done
rm -f "$CONTROL"

# A family template starts from the "other" template. A family allowlist must
# hold each allow rule of "other", or a new project misses a new rule that
# /flow:setup adds later to an old project.
OTHER_ALLOW="$(jq -c '.permissions.allow' "$OTHER")"
for f in "${SETTINGS_FILES[@]}"; do
    rel="${f#"$REAL_REPO"/}"
    lost="$(jq -r --argjson o "$OTHER_ALLOW" '$o - .permissions.allow | .[]' "$f")"
    if [ -z "$lost" ]; then
        pass "$rel holds each allow rule of the other template"
    else
        fail "$rel holds each allow rule of the other template" "missing: $lost"
    fi
done
CONTROL="$(mktemp)"
jq '.permissions.allow -= ["Bash(flow-repo:*)"]' "$OTHER" > "$CONTROL"
if [ -n "$(jq -r --argjson o "$OTHER_ALLOW" '$o - .permissions.allow | .[]' "$CONTROL")" ]; then
    pass "control: a family copy without one rule fails the check"
else
    fail "control: a family copy without one rule fails the check"
fi
rm -f "$CONTROL"

# The doc says how the merge works and why the template has no wildcard.
# doc_has <file> <text>: true when the file holds the text on one line.
doc_has() { grep -qF -- "$2" "$1"; }
for text in '## Update an existing file' 'flow-settings --apply' 'The template has no `flow-*` wildcard.'; do
    if doc_has "$DOC" "$text"; then
        pass "docs/settings-template.md has: $text"
    else
        fail "docs/settings-template.md has: $text"
    fi
done
if doc_has /dev/null 'flow-settings --apply'; then
    fail "control: an empty doc fails the check"
else
    pass "control: an empty doc fails the check"
fi

harness_report
