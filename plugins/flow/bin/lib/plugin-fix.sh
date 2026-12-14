#!/usr/bin/env bash
#
# Fix text for the flow and asd-ste100 plugins. Sourced by flow-plugins, the
# SessionStart hook, and flow-project-check, so each one prints the same line.
# The names come from the fixed plugin list, or from a plugin root name that
# flow-plugins checks against a name pattern. No repo file text goes into a
# fix.

# plugin_fix_cmd <missing|stale> <plugin@mkt>
# `claude plugin update` misses a new SHA when the version label stays the
# same, so a stale plugin is removed and installed again.
# A missing plugin has nothing to remove, and uninstall would fail.
plugin_fix_cmd() {
    case "$1" in
        missing) printf 'claude plugin install %s --scope user' "$2" ;;
        *) printf 'claude plugin uninstall %s --scope user && claude plugin install %s --scope user' "$2" "$2" ;;
    esac
}

# settings_fix <jq filter>: the command that removes keys from the repo's
# .claude/settings.json.
settings_fix() {
    printf "jq '%s' .claude/settings.json > .claude/settings.json.new && mv .claude/settings.json.new .claude/settings.json" "$1"
}

# plugin_update_line <marketplace> <fix>...: one line that refreshes the
# marketplace checkout and then runs each fix once, in order.
plugin_update_line() {
    local mkt="$1" line fix seen="|"
    shift
    line="claude plugin marketplace update ${mkt}"
    for fix in "$@"; do
        case "$seen" in *"|${fix}|"*) continue ;; esac
        seen="${seen}${fix}|"
        line="${line} && ${fix}"
    done
    printf '%s' "$line"
}

# plugin_collect <flow-plugins --status output>: split the output into the
# fixes to run, the running-copy case, and the conflicts. Set:
#   PLUGIN_FIXES     the fix of each missing, stale, or stale-running line
#   PLUGIN_RESTART   1 when a stale-running line needs only a restart
#   PLUGIN_CONFLICTS one text for each conflict line
# The callers read the variables, so shellcheck sees them as unused here.
# shellcheck disable=SC2034
plugin_collect() {
    local line kind fix
    PLUGIN_FIXES=()
    PLUGIN_RESTART=0
    PLUGIN_CONFLICTS=()
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        kind="${line%% *}"
        fix="${line#*  fix: }"
        case "$kind" in
            missing | stale | stale-running)
                if [ "$fix" = "restart the session" ]; then
                    PLUGIN_RESTART=1
                else
                    PLUGIN_FIXES+=("$fix")
                fi
                ;;
            conflict)
                PLUGIN_CONFLICTS+=("${line%%  fix: *} (fix: ${fix})")
                ;;
        esac
    done <<EOF
$1
EOF
}
