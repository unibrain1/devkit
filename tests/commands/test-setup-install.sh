#!/bin/bash
#
# Tests the install text of /flow:setup (setup.md):
#   - The text names the scripts and the template path that the install
#     steps use, and the template path exists in the plugin.
#   - Each write step has an AskUserQuestion approval before the run: the
#     hook, the settings file, the secret, the security settings, the
#     required checks, and the `required_checks` line of a private repo.
#   - The Step 8 "Manual steps" item has no old manual step, and it links to
#     docs/install.md.
#
# Each check also runs on a copy of setup.md without the text. That copy
# must fail, so the check can find a removed rule.
#
# Usage: bash tests/commands/test-setup-install.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SETUP="$REAL_REPO/plugins/flow/commands/setup.md"
TMPROOT="$(mktemp -d)" || exit 1

# section <file> <heading>: the text of one "## " section on one line, with
# each run of spaces made one space. Text wraps at any word, so the checks
# match words, not lines.
section() {
    awk -v h="$2" '
        /^## / { on = ($0 == h); next }
        on { printf "%s ", $0 }
    ' "$1" | tr -s ' \t' '  '
}

# manual_steps <file>: the "Manual steps" item of Step 8 on one line. It
# ends at the next item of the report.
manual_steps() {
    awk '
        /^## / { in8 = ($0 == "## Step 8: Report"); on = 0; next }
        in8 && /^- Manual steps/ { on = 1 }
        in8 && on && /^- Skipped steps/ { on = 0 }
        on { printf "%s ", $0 }
    ' "$1" | tr -s ' \t' '  '
}

# between <text> <start> <end>: the text after the first <start> and before
# the first <end> that follows it. It prints nothing if one is absent.
between() {
    local rest
    [[ "$1" == *"$2"* ]] || return 0
    rest="${1#*"$2"}"
    [[ "$rest" == *"$3"* ]] || return 0
    printf '%s' "${rest%%"$3"*}"
}

# The checks. Each one returns 0 when the rule is in the file.
names_text() {
    [[ "$(tr -s ' \n' '  ' < "$1")" == *"$NAME"* ]]
}
# approved_before <file> <heading> <start> <end>: AskUserQuestion is between
# <start> and <end> in the section, so the approval comes before the run.
approved_before() {
    [[ "$(between "$(section "$1" "$2")" "$3" "$4")" == *AskUserQuestion* ]]
}
manual_has_no() {
    local text
    text="$(manual_steps "$1")"
    [[ -n "$text" && "$text" != *"$NAME"* ]]
}
manual_links() {
    local text
    text="$(manual_steps "$1")"
    [[ "$text" == *'docs/install.md#trust-the-project'* ]] &&
        [[ "$text" == *'docs/install.md#reload-the-plugins'* ]] &&
        [[ "$text" == *'docs/install.md#github-apps'* ]]
}

# run_check <label> <function> <sed-expression that removes the rule>
run_check() {
    local broken="$TMPROOT/broken.md"
    if "$2" "$SETUP"; then
        pass "$1"
    else
        fail "$1" "setup.md does not have the text"
    fi
    sed -E "$3" "$SETUP" > "$broken"
    if cmp -s "$SETUP" "$broken"; then
        fail "$1 (control)" "the sed expression changed nothing"
    elif "$2" "$broken"; then
        fail "$1 (control)" "the check passes without the text"
    else
        pass "$1 (control: fails without the text)"
    fi
}

# name_check <label> <text>: setup.md names <text>.
name_check() {
    NAME="$2"
    run_check "setup.md names $2" names_text "s/$(printf '%s' "$2" | sed 's/[][\.*^$/]/\\&/g')/removed/g"
}
for name in 'flow-machine-check' 'flow-repo-settings --status' \
    '--apply-security' '--apply-checks' '--set-secret' 'pre-commit install' \
    'templates/other/.claude/settings.json' \
    'and no `enabledPlugins`: the plugins install at user level' \
    'flow-settings --status' 'flow-settings --apply'; do
    name_check "$name" "$name"
done

if [ -f "$REAL_REPO/plugins/flow/templates/other/.claude/settings.json" ]; then
    pass "the settings template path in setup.md exists in the plugin"
else
    fail "the settings template path in setup.md exists in the plugin" \
        "plugins/flow/templates/other/.claude/settings.json is absent"
fi

# The write steps.
S6B='## Step 6b: Install the pre-commit hook'
S6C='## Step 6c: Add `.claude/settings.json`'
S7B='## Step 7b: Set the repo secret and the repo settings'

hook_approval() {
    approved_before "$1" "$S6B" 'Show the command `pre-commit install`' 'If the user approves, run `pre-commit install`'
}
settings_approval() {
    approved_before "$1" "$S6C" 'Ask for approval' 'copy the file to `.claude/settings.json`'
}
secret_approval() {
    approved_before "$1" "$S7B" '`flow-repo-settings --set-secret <path>` with the path.' 'If the user approves, run it.'
}
security_approval() {
    approved_before "$1" "$S7B" 'show the command `flow-repo-settings --apply-security`' 'If the user approves, run it.'
}
checks_approval() {
    approved_before "$1" "$S7B" 'Ask for approval of the list' 'run `flow-repo-settings --apply-checks'
}
settings_merge_approval() {
    approved_before "$1" "$S6C" 'Show each `missing` line' 'run `flow-settings --apply`'
}
private_approval() {
    approved_before "$1" "$S7B" 'show the new line for `.claude/project.md`' 'edit `.claude/project.md`'
}

run_check "pre-commit install has an AskUserQuestion approval before the run" hook_approval \
    '/^## Step 6b/,/^## Step 6c/s/AskUserQuestion/the chat/'
run_check "the settings.json copy has an AskUserQuestion approval before the write" settings_approval \
    '/^## Step 6c/,/^## Step 7:/s/AskUserQuestion/the chat/'
run_check "flow-settings --apply has an AskUserQuestion approval before the run" settings_merge_approval \
    '/^## Step 6c/,/^## Step 7:/s/AskUserQuestion/the chat/'
run_check "--set-secret has an AskUserQuestion approval before the run" secret_approval \
    '/^2\. If Step 2 found `secret missing`/,/^3\. Run `flow-repo --visibility`/s/AskUserQuestion/the chat/'
run_check "--apply-security has an AskUserQuestion approval before the run" security_approval \
    '/^4\. If Step 2 found `secret-scanning off`/,/^5\. If Step 2 found `protection none`/s/AskUserQuestion/the chat/'
run_check "--apply-checks has an AskUserQuestion approval of the list before the run" checks_approval \
    '/^5\. If Step 2 found `protection none`/,/^6\. For a `PRIVATE`/s/AskUserQuestion/the chat/'
run_check "the required_checks edit has an AskUserQuestion approval before the write" private_approval \
    '/^6\. For a repo that is not `PUBLIC`/,/^7\. Run `flow-repo-settings --status`/s/AskUserQuestion/the chat/'

# Step 8 "Manual steps". A control adds the old text to the item.
add_to_manual() { printf '/^- Manual steps/s/$/ %s/' "$1"; }
for name in 'CLAUDE_CODE_OAUTH_TOKEN' 'push protection' 'pre-commit install' 'required_checks'; do
    NAME="$name"
    run_check "Step 8 Manual steps has no $name" manual_has_no "$(add_to_manual "$name")"
done
run_check "Step 8 Manual steps links the docs/install.md sections" manual_links \
    '/^## Step 8/,$s#docs/install\.md#docs/gone.md#g'

harness_report
