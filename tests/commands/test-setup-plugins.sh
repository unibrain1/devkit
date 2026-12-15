#!/bin/bash
#
# Tests the plugin text of /flow:setup (setup.md):
#   - Step 2 runs flow-plugins with --running, and says that the plugins
#     install at user level from the `stable` ref, with a fixed list.
#   - With --check, a `missing` or `stale` line marks the plugins result as
#     `failed`.
#   - Step 7 shows the one-line update, asks for approval before it runs,
#     reinstalls a stale plugin, and tells the user to restart for a
#     `stale-running` line with the fix `restart the session`.
#   - Step 7 runs flow-plugins --status again after the command, and records
#     the plugins as failed when that run exits 2.
#   - Step 7 reports each `conflict` line with its fix, and does not run the
#     fix.
#   - Step 6c copies a settings file that has no `enabledPlugins`.
#   - setup.md and new-project.md have no `--scope project`.
#
# Each check also runs on a copy of setup.md without the text. That copy
# must fail, so the check can find a removed rule.
#
# Usage: bash tests/commands/test-setup-plugins.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SETUP="$REAL_REPO/plugins/flow/commands/setup.md"
NEWPROJECT="$REAL_REPO/plugins/flow/commands/new-project.md"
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

STEP2='## Step 2: Read the current state'
STEP6C='## Step 6c: Add `.claude/settings.json`'
STEP7='## Step 7: Install or update the plugins, and report conflicts'

# The checks. Each one returns 0 when the rule is in the file.
has_running() {
    [[ "$(section "$1" "$STEP2")" == *'Run `flow-plugins --status --running "${CLAUDE_PLUGIN_ROOT}"`'* ]]
}
fixed_user_list() {
    [[ "$(section "$1" "$STEP2")" \
        == *'The plugins install once, at user level, from the `devkit` marketplace on the `stable` ref. The list is fixed: `flow@devkit` and `asd-ste100@devkit`.'* ]]
}
check_marks_failed() {
    [[ "$(section "$1" "$STEP2")" == *'has `--check`'*'A `missing` or `stale` line marks the plugins result as `failed`.'* ]]
}
shows_one_line_update() {
    [[ "$(section "$1" "$STEP7")" \
        == *'1. Show the one-line update. It refreshes the `devkit` marketplace checkout, then runs the `fix:` command of each `missing` and `stale` line'* ]]
}
reinstalls_stale() {
    [[ "$(section "$1" "$STEP7")" \
        == *'A `stale` plugin is removed and installed again, because `claude plugin update` misses a new SHA when the version label stays the same.'* ]]
}
restart_for_stale_running() {
    [[ "$(section "$1" "$STEP7")" \
        == *'For a `stale-running` line with the fix `restart the session`, tell the user to restart the session.'* ]]
}
approval_before_run() {
    [[ "$(section "$1" "$STEP7")" \
        == *'Ask for approval for the one-line update. Use AskUserQuestion'*'3. Run the approved command.'* ]]
}
conflict_only_skips() {
    [[ "$(section "$1" "$STEP7")" \
        == *'If a `conflict` line is the only line, skip items 1 to 4 and go to item 5.'* ]]
}
reruns_status() {
    [[ "$(section "$1" "$STEP7")" \
        == *'Run the approved command.'*'4. Run `flow-plugins --status` again.'* ]]
}
rerun_exit2_fails() {
    [[ "$(section "$1" "$STEP7")" \
        == *'Run `flow-plugins --status` again.'*'If this run exits 2, or with an exit code that is not 0 or 1, show its stderr. Record the plugins as failed.'* ]]
}
reports_conflict_without_fix() {
    [[ "$(section "$1" "$STEP7")" \
        == *'For each `conflict` line other than `conflict source`, tell the user:'*'For `conflict source`,'*'Show the `fix:` text of the line. Do not run it.'*'Add each conflict to the report.'* ]]
}
settings_has_no_enabled_plugins() {
    local text sentence='It has no marketplace entry and no `enabledPlugins`: the plugins install at user level (Step 7).'
    text="$(section "$1" "$STEP6C")"
    [[ "$text" == *"$sentence"* ]] &&
        text="${text/"$sentence"/}" &&
        [[ "$text" != *'enabledPlugins'* ]] &&
        [[ "$text" != *'extraKnownMarketplaces'* ]]
}
no_scope_project() {
    ! grep -qF -- '--scope project' "$1"
}

# run_check <label> <function> <sed-expression that removes the rule> [file]
run_check() {
    local file="${4:-$SETUP}" broken="$TMPROOT/broken.md"
    if "$2" "$file"; then
        pass "$1"
    else
        fail "$1" "$(basename "$file") does not have the text"
    fi
    sed -E "$3" "$file" > "$broken"
    if cmp -s "$file" "$broken"; then
        fail "$1 (control)" "the sed expression changed nothing"
    elif "$2" "$broken"; then
        fail "$1 (control)" "the check passes without the text"
    else
        pass "$1 (control: fails without the text)"
    fi
}

run_check "Step 2 runs flow-plugins with --running" has_running \
    's/--status --running "\$\{CLAUDE_PLUGIN_ROOT\}"/--status/'
run_check "Step 2 says user level, stable ref, fixed list" fixed_user_list \
    's/The list is fixed:/The list comes from the repo:/'
run_check "--check: missing or stale marks plugins as failed" check_marks_failed \
    's/or `stale` line marks the plugins result as `failed`\./or `stale` line is a note./'
run_check "Step 7 shows the one-line update" shows_one_line_update \
    's/^1\. Show the one-line update\./1. Show the update./'
run_check "Step 7 reinstalls a stale plugin" reinstalls_stale \
    's/removed and installed again,/updated,/'
run_check "Step 7 tells the user to restart for a stale-running line" restart_for_stale_running \
    's/tell the user to restart the session\./go on./'
run_check "Step 7 asks for approval before the run" approval_before_run \
    's/^2\. Ask for approval for the one-line update\./2. Show the update./'
run_check "Step 7 skips items 1 to 4 for a conflict alone" conflict_only_skips \
    's/is the only line, skip/is the only line, go on/'
run_check "Step 7 runs flow-plugins --status again after the command" reruns_status \
    's/^4\. Run `flow-plugins --status` again\./4. Report the command./'
run_check "Step 7 records the plugins as failed when the second run exits 2" rerun_exit2_fails \
    's/If this run exits 2, or with an exit/If this run ends with an exit/'
run_check "Step 7 reports each conflict with its fix and does not run it" reports_conflict_without_fix \
    's/Do not run it\./Run it./'
run_check "Step 6c copies a settings file with no enabledPlugins" settings_has_no_enabled_plugins \
    's/^2\. Tell the user that the file lists/2. Tell the user that enabledPlugins and the file lists/'
run_check "setup.md has no --scope project" no_scope_project \
    's/^## Step 8: Report$/## Step 8: Report --scope project/'
run_check "new-project.md has no --scope project" no_scope_project \
    's/^## Step 13: Check the plugins$/## Step 13: Check the plugins --scope project/' "$NEWPROJECT"

harness_report
