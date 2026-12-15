#!/bin/bash
#
# Tests docs/install.md, the one guide for the install steps:
#   - Each `flow-*` script that the guide names is in plugins/flow/bin/.
#   - Each repo path in a link of the guide exists.
#   - The guide names the plugins at user scope, `"ref": "stable"`, the
#     --plugin-dir line, /flow:setup, /reload-plugins, and claude
#     setup-token. It names the rollout order. It has a numbered list, and
#     the headings that setup.md links.
#   - The move section of install.md has the text of each repo step: the
#     worktree, /flow:setup, the caller pin, the exclude check, the
#     uninstall, and the baseline difference that can stay.
#   - install.md installs no plugin with `--scope project`. It can uninstall
#     one. setup.md holds no `--scope project`.
#   - README.md, settings-template.md, baseline.md, families.md,
#     design.html, setup.md, and new-project.md link to install.md.
#   - No copy: README.md and settings-template.md hold no
#     `claude plugin install`. baseline.md holds no numbered
#     "Run `pre-commit install`" step list. Step 8 of setup.md holds no
#     numbered list of manual steps.
#
# Each check also runs on a copy with one fact broken. The copy must fail,
# so the check can find a removed or added text.
#
# Usage: bash tests/commands/test-install-doc.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
DOCS="$REAL_REPO/docs"
INSTALL="$DOCS/install.md"
BIN="$REAL_REPO/plugins/flow/bin"
COMMANDS="$REAL_REPO/plugins/flow/commands"
TMPROOT="$(mktemp -d)" || exit 1

# BASE_DIR is the folder that relative links resolve against. NAME is the
# text that names_text looks for.
BASE_DIR="$DOCS"
NAME=''

# --- The checks. Each one returns 0 when the rule holds. ---

# Each `flow-*` name is a script in plugins/flow/bin/. At least one name.
flow_names_exist() {
    local names name n=0
    names=$(grep -oE 'flow-[a-z][a-z-]*[a-z]' "$1" | sort -u)
    for name in $names; do
        n=$((n + 1))
        [ -f "$BIN/$name" ] || return 1
    done
    [ "$n" -gt 0 ]
}

# Each relative link target exists. At least one target.
link_paths_exist() {
    local target n=0
    while IFS= read -r target; do
        target="${target%%#*}"
        [ -n "$target" ] || continue
        n=$((n + 1))
        [ -e "$BASE_DIR/$target" ] || return 1
    done <<EOF2
$(grep -oE '\]\([^)]+\)' "$1" | sed -e 's/^](//' -e 's/)$//' | grep -vE '^(https?:|mailto:)')
EOF2
    [ "$n" -gt 0 ]
}

names_text() {
    [[ "$(tr -s ' \n' '  ' < "$1")" == *"$NAME"* ]]
}

# Prints the "Move to the user-level model" section.
move_section() {
    awk '/^## Move to the user-level model$/{ on = 1; next } /^## /{ on = 0 } on' "$1"
}

# The same check as names_text, in that section only.
move_names_text() {
    local text
    text=$(move_section "$1" | tr -s ' \n' '  ')
    [[ "$text" == *"$NAME"* ]]
}

# "uninstall" does not match: the pattern needs "plugin install".
no_project_install() {
    ! grep -qE 'claude plugin install .*--scope project' "$1"
}

has_numbered_list() {
    grep -qE '^[0-9]+\. ' "$1"
}

has_heading() {
    grep -qxF "$NAME" "$1"
}

links_install() {
    grep -qF 'install.md' "$1"
}

no_text() {
    ! grep -qF -- "$NAME" "$1"
}

# baseline.md: no numbered item that starts with "Run `pre-commit install`".
no_numbered_hook_step() {
    ! grep -qE '^ *[0-9]+\. Run `pre-commit install`' "$1"
}

# setup.md: Step 8 has no numbered line.
step8_no_numbered() {
    local text
    text=$(awk '/^## /{ on = ($0 == "## Step 8: Report"); next } on' "$1")
    [ -n "$text" ] && ! printf '%s\n' "$text" | grep -qE '^ *[0-9]+\. '
}

# --- The runners ---

# expect_removed <label> <function> <file> <sed -E expression>
# The check passes on the file and fails on a copy where the sed
# expression removed the text.
expect_removed() {
    local broken="$TMPROOT/broken.copy"
    if "$2" "$3"; then
        pass "$1"
    else
        fail "$1" "$(basename "$3") does not have the text"
    fi
    sed -E "$4" "$3" > "$broken"
    if cmp -s "$3" "$broken"; then
        fail "$1 (control)" "the sed expression changed nothing"
    elif "$2" "$broken"; then
        fail "$1 (control)" "the check passes without the text"
    else
        pass "$1 (control: fails without the text)"
    fi
}

# expect_added <label> <function> <file> <line>
# The check passes on the file and fails on a copy with <line> added at the
# end.
expect_added() {
    local broken="$TMPROOT/broken.copy"
    if "$2" "$3"; then
        pass "$1"
    else
        fail "$1" "$(basename "$3") breaks the rule"
    fi
    { cat "$3"; printf '\n%s\n' "$4"; } > "$broken"
    if "$2" "$broken"; then
        fail "$1 (control)" "the check passes with the text added"
    else
        pass "$1 (control: fails with the text added)"
    fi
}

# esc <text>: the text as a sed -E pattern that matches it word for word.
esc() {
    printf '%s' "$1" | sed 's/[][\.*^$/(){}?+|]/\\&/g'
}

# --- The guide ---

expect_removed "install.md: each flow-* name is a script in plugins/flow/bin" \
    flow_names_exist "$INSTALL" 's/flow-machine-check/flow-machine-chek/g'
expect_removed "install.md: each repo path in a link exists" \
    link_paths_exist "$INSTALL" 's/\(project-md\.md\)/(project-mdx.md)/'

for name in 'claude plugin install flow@devkit --scope user' \
    'claude plugin install asd-ste100@devkit --scope user' \
    '"ref": "stable"' \
    'claude --plugin-dir ~/.claude/plugins/marketplaces/devkit/plugins/flow' \
    '/flow:setup' '/reload-plugins' 'claude setup-token'; do
    NAME="$name"
    expect_removed "install.md names $name" names_text "$INSTALL" \
        "s/$(esc "$name")/removed/g"
done

expect_removed "install.md has a numbered list" has_numbered_list "$INSTALL" \
    's/^[0-9]+\. /- /'

# The rollout order: the four names appear in this order after the heading.
rollout_in_order() {
    local text
    text=$(move_section "$1" |
        grep -E '^[0-9]+\. ' | head -4 | tr -d '`' | tr '\n' '|')
    [[ "$text" == '1. devkit-sandbox|2. devkit|3. One low-risk repo|4. The rest|' ]]
}
expect_removed "install.md names the rollout order" rollout_in_order "$INSTALL" \
    's/^2\. `devkit`$/2. `devkit-x`/'

# The steps for each repo.
for name in 'separate worktree' 'Do not switch the checkout' \
    'Run `/flow:setup`.' 'never changes a baseline file that exists' \
    '`claude-code-review.yml`, `claude.yml`, and `secrets-scan.yml`' \
    'gh api repos/unibrain1/devkit/commits/<tag> --jq .sha' \
    'Do not copy the pin from the installed plugin' '`flow-template --pin <sha> <tag>`' \
    '`dependabot-automerge.yml`' 'Remove the step' '`exclude:`' \
    'claude plugin uninstall flow@devkit --scope project' \
    'claude plugin uninstall asd-ste100@devkit --scope project' \
    'for a good reason can stay'; do
    NAME="$name"
    expect_removed "install.md move steps name $name" move_names_text "$INSTALL" \
        "s/$(esc "$name")/removed/g"
done

# setup.md Step 8 links these three anchors.
for name in '## Trust the project' '## Reload the plugins' '## GitHub Apps'; do
    NAME="$name"
    expect_removed "install.md has the heading '$name'" has_heading "$INSTALL" \
        "s/^$(esc "$name")\$/## Other heading/"
done

# --- The links to the guide ---

for rel in README.md docs/settings-template.md docs/baseline.md docs/families.md \
    docs/design.html plugins/flow/commands/setup.md plugins/flow/commands/new-project.md; do
    expect_removed "$rel links install.md" links_install "$REAL_REPO/$rel" \
        's/install\.md/instal.md/g'
done

# --- No project scope ---

NAME='--scope project'
expect_added "install.md installs no plugin with --scope project" no_project_install "$INSTALL" \
    'claude plugin install flow@devkit --scope project'
expect_added "setup.md holds no --scope project" no_text "$COMMANDS/setup.md" \
    'claude plugin install flow@devkit --scope project'

# --- No copy of the steps ---

NAME='claude plugin install'
expect_added "README.md holds no claude plugin install" no_text \
    "$REAL_REPO/README.md" 'Run claude plugin install flow@devkit.'
expect_added "settings-template.md holds no claude plugin install" no_text \
    "$DOCS/settings-template.md" 'Run claude plugin install flow@devkit.'
expect_added "baseline.md holds no numbered pre-commit install step" \
    no_numbered_hook_step "$DOCS/baseline.md" '1. Run `pre-commit install` in each clone.'
expect_removed "setup.md Step 8 holds no numbered list" step8_no_numbered \
    "$COMMANDS/setup.md" 's/^- Skipped steps: each step/1. Old step. - Skipped steps: each step/'

harness_report
