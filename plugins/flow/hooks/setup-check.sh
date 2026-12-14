#!/usr/bin/env bash
#
# SessionStart hook. flow installs at user level, so this hook runs in every
# repo. It prints nothing where the repo has no .claude/project.md: such a
# repo does not use flow.
#
# In a flow repo it prints one line when:
#   - the CLAUDE.md flow block is old or missing: "Run /flow:setup";
#   - a flow plugin is old or missing: the one-line update, and a restart;
#   - only the running plugin is old and its install is current: a restart;
#   - the repo sets a project-level marketplace entry, pin, or plugin, or the
#     machine's devkit entry is not on `stable`: a conflict, with
#     "Run /flow:setup --check";
#   - flow-local-drift finds local config drift: counts only, and
#     "Run flow-local-drift to list them".
# When all are correct, it prints nothing, so a normal session gets no extra
# context.
#
# It never blocks a session: every path exits 0.

root="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

# Outside a git repo, flow has nothing to check.
git rev-parse --show-toplevel >/dev/null 2>&1 || exit 0

# No project.md: not a flow repo. Say nothing, also when CLAUDE.md is missing.
f="$("${root}/bin/flow-project-fact" --file 2>/dev/null)" && [ -f "$f" ] || exit 0

# shellcheck source=/dev/null
. "${root}/bin/lib/plugin-fix.sh" 2>/dev/null || exit 0

parts=()

if ! status="$("${root}/bin/flow-claude-block" --status 2>&1)"; then
    case "$status" in
        "no CLAUDE.md") parts+=("CLAUDE.md is missing. Run /flow:setup.") ;;
        *) parts+=("the CLAUDE.md flow block is ${status}. Run /flow:setup.") ;;
    esac
fi

# Exit 2 from flow-plugins (no jq, bad JSON) adds nothing. The hook only
# reports a plugin problem that it is sure of.
if [ -x "${root}/bin/flow-plugins" ]; then
    plugins="$("${root}/bin/flow-plugins" --status --running "$root" 2>/dev/null)"
    if [ "$?" -eq 1 ]; then
        plugin_collect "$plugins"
        if [ "${#PLUGIN_FIXES[@]}" -gt 0 ]; then
            parts+=("a flow plugin is old or missing. Run: $(plugin_update_line devkit "${PLUGIN_FIXES[@]}"). Then restart the session.")
        elif [ "$PLUGIN_RESTART" -eq 1 ]; then
            parts+=("the running flow plugin is old and its install is current. Restart the session.")
        fi
        if [ "${#PLUGIN_CONFLICTS[@]}" -gt 0 ]; then
            joined="$(printf '%s, ' "${PLUGIN_CONFLICTS[@]%% (fix:*}")"
            parts+=("the plugin install has conflicts (${joined%, }). Run /flow:setup --check.")
        fi
    fi
fi

# Only exit 1 from flow-local-drift is a finding. Exit 2 (no jq, only broken
# files) adds nothing, like flow-plugins above.
if [ -x "${root}/bin/flow-local-drift" ]; then
    drift="$("${root}/bin/flow-local-drift" 2>/dev/null)"
    if [ "$?" -eq 1 ]; then
        n_allow="$(printf '%s\n' "$drift" | grep -c '^allow ')"
        n_npx="$(printf '%s\n' "$drift" | grep -c '^npx ')"
        n_gone="$(printf '%s\n' "$drift" | grep -c '^gone-path ')"
        kinds=()
        if [ "$n_allow" -gt 0 ]; then
            if [ "$n_allow" -eq 1 ]; then w="file"; else w="files"; fi
            kinds+=("${n_allow} settings ${w} over 100 allow rules")
        fi
        if [ "$n_npx" -gt 0 ]; then
            if [ "$n_npx" -eq 1 ]; then w="package"; else w="packages"; fi
            kinds+=("${n_npx} unpinned npx MCP ${w}")
        fi
        if [ "$n_gone" -gt 0 ]; then
            if [ "$n_gone" -eq 1 ]; then w="path"; else w="paths"; fi
            kinds+=("${n_gone} gone project ${w} in .claude.json")
        fi
        if [ "${#kinds[@]}" -gt 0 ]; then
            joined="$(printf '%s, ' "${kinds[@]}")"
            parts+=("local config drift: ${joined%, }. Run flow-local-drift to list them.")
        else
            # A new finding kind has no count here yet. Say that drift exists.
            parts+=("local config drift found. Run flow-local-drift to list it.")
        fi
    fi
fi

if [ "${#parts[@]}" -gt 0 ]; then
    echo "flow: ${parts[*]}"
fi
exit 0
