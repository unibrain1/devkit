#!/usr/bin/env bash
#
# Lints the text of the flow plugin for drift: text that no longer matches
# the files of the plugin. It reads each *.md file under plugins/flow/commands,
# plugins/flow/agents and plugins/flow/skills of the root folder.
#
# Rules:
#   retired-command   /flow:<name> with no commands/<name>.md, or a bare
#                     /<name> where <name> is a flow command. The text
#                     "ready for /execute-plan" is allowed: the script
#                     flow-check-plan-state matches the plan status line with it.
#   old-path          The old path Documents/Developer.
#   emphasis-density  More than 5 of MUST, NEVER, ALWAYS, IMPORTANT, CRITICAL
#                     per 1000 words in one file, and more than 2 in the file.
#                     The minimum of 3 keeps a short file with 1 or 2 words
#                     from failing.
#   missing-script    A flow-<name> word with no plugins/flow/bin/flow-<name>.
#   missing-path      ${CLAUDE_PLUGIN_ROOT}/<path> with no plugins/flow/<path>,
#                     or references/<x>.md with no
#                     plugins/flow/skills/workflow/references/<x>.md.
#
# Each finding is one line on stderr: file:line: rule: text. File names are
# relative to the root folder.
#
# Usage: .github/scripts/lint-flow-text.sh [root]
#   root defaults to the current folder.
#
# Exit codes:
#   0  No finding.
#   1  One or more findings.
#   2  The root has no plugins/flow/commands, agents or skills folder, or a
#      file cannot be read.

set -euo pipefail

root="${1:-.}"

if [ ! -d "$root/plugins/flow/commands" ]; then
    echo "lint-flow-text: '${root}' has no plugins/flow/commands folder." >&2
    exit 2
fi

cd -- "$root" || exit 2

# find hides a missing folder, so a removed agents or skills folder would pass.
for d in plugins/flow/agents plugins/flow/skills; do
    if [ ! -d "$d" ]; then
        echo "lint-flow-text: '${root}' has no ${d} folder." >&2
        exit 2
    fi
done

bad=0

# report <file> <line> <rule> <text>
report() {
    echo "${1}:${2}: ${3}: ${4}" >&2
    bad=$((bad + 1))
}

# The grep calls below exit 1 when nothing matches. That is a pass, so each
# one runs inside a process substitution, where its exit code is not read.
# Unreadable files are caught before, with -r.

# A /<name> counts unless the character before the slash can be part of a
# longer path or URL (a letter, digit, slash, dot, colon, dash, underscore or
# "~"). So a quote, a star, a bracket or a table bar before it still counts.
check_commands() {
    local file="$1" m lineno name
    while IFS= read -r m; do
        lineno="${m%%:*}"
        name="${m#*:/flow:}"
        if [ ! -f "plugins/flow/commands/${name}.md" ]; then
            report "$file" "$lineno" retired-command "'/flow:${name}' has no plugins/flow/commands/${name}.md."
        fi
    done < <(sed 's#ready for /execute-plan#ready for execute-plan#' "$file" \
        | grep -anoE '(^|[^A-Za-z0-9_/.:~-])/flow:[a-z0-9-]+' \
        | sed -E 's/^([0-9]+):[^/]*/\1:/')

    while IFS= read -r m; do
        lineno="${m%%:*}"
        name="${m#*:/}"
        if [ -f "plugins/flow/commands/${name}.md" ]; then
            report "$file" "$lineno" retired-command "'/${name}' is a flow command. Write '/flow:${name}'."
        fi
    done < <(sed 's#ready for /execute-plan#ready for execute-plan#' "$file" \
        | grep -anoE '(^|[^A-Za-z0-9_/.:~-])/[a-z][a-z0-9-]*' \
        | sed -E 's/^([0-9]+):[^/]*/\1:/')
}

check_old_path() {
    local file="$1" m
    while IFS= read -r m; do
        report "$file" "${m%%:*}" old-path "'Documents/Developer' is an old path. Use '~/Developer'."
    done < <(grep -anoF 'Documents/Developer' "$file")
}

check_density() {
    local file="$1" words count
    words="$(wc -w < "$file" | tr -d '[:space:]')"
    count="$(tr -c 'A-Za-z0-9_' '\n' < "$file" | grep -acxE 'MUST|NEVER|ALWAYS|IMPORTANT|CRITICAL' || true)"
    if [ "$count" -gt 2 ] && [ $((count * 1000)) -gt $((words * 5)) ]; then
        report "$file" 1 emphasis-density "${count} of MUST, NEVER, ALWAYS, IMPORTANT, CRITICAL in ${words} words. The limit is 5 per 1000 words."
    fi
}

check_scripts() {
    local file="$1" m name
    while IFS= read -r m; do
        name="${m#*:}"
        if [ ! -e "plugins/flow/bin/${name}" ]; then
            report "$file" "${m%%:*}" missing-script "'${name}' is not in plugins/flow/bin."
        fi
    done < <(grep -anoE '(^|[^A-Za-z0-9_.:~-])flow-[a-z0-9-]+' "$file" \
        | sed -E 's/^([0-9]+):[^f]*/\1:/')
}

check_paths() {
    local file="$1" m path
    while IFS= read -r m; do
        path="${m#*:}"
        if [ ! -e "plugins/flow/${path}" ]; then
            report "$file" "${m%%:*}" missing-path "'\${CLAUDE_PLUGIN_ROOT}/${path}' is not in plugins/flow."
        fi
    done < <(grep -anoE '\$\{?CLAUDE_PLUGIN_ROOT\}?"?/[A-Za-z0-9_./-]*[A-Za-z0-9_/-]' "$file" \
        | sed -E 's/^([0-9]+):.*CLAUDE_PLUGIN_ROOT\}?"?\//\1:/')

    while IFS= read -r m; do
        path="${m#*:}"
        if [ ! -e "plugins/flow/skills/workflow/${path}" ]; then
            report "$file" "${m%%:*}" missing-path "'${path}' is not in plugins/flow/skills/workflow."
        fi
    done < <(grep -anoE '(^|[^A-Za-z0-9_/.-])references/[A-Za-z0-9_-]+\.md' "$file" \
        | sed -E 's/^([0-9]+):[^r]*/\1:/')
}

files=0
while IFS= read -r file; do
    files=$((files + 1))
    if [ ! -r "$file" ]; then
        echo "lint-flow-text: cannot read '${file}'." >&2
        exit 2
    fi
    check_commands "$file"
    check_old_path "$file"
    check_density "$file"
    check_scripts "$file"
    check_paths "$file"
done < <(find plugins/flow/commands plugins/flow/agents plugins/flow/skills \
    \( -type f -o -type l \) -name '*.md' | LC_ALL=C sort)

# A lint that checked no file must not pass.
if [ "$files" -eq 0 ]; then
    echo "lint-flow-text: no .md file found under plugins/flow." >&2
    exit 2
fi

if [ "$bad" -gt 0 ]; then
    exit 1
fi
