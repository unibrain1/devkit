#!/usr/bin/env bash
#
# Tests the container release advice (issue #252). A published release builds
# the image, but the host pins an exact X.Y.Z. If the text says that `latest`
# deploys the fix, an agent reports a hotfix that the host does not run.
#
# Usage: bash tests/commands/test-container-hotfix-text.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The patterns quote Markdown code spans, so the backticks are literal text.
# shellcheck disable=SC2016

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

SKILLS="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}/plugins/flow/skills"
WORK="$(mktemp -d)" || exit 1
trap 'rm -rf "$WORK"' EXIT

# has_text <file> <text>: joins the lines, because the text wraps.
has_text() {
    tr '\n' ' ' < "$1" | tr -s ' ' | grep -qF -- "$2"
}

# check <name> <file> <text>: the file holds the text, and the check fails on
# a copy that does not hold it.
check() {
    if ! has_text "$2" "$3"; then
        fail "$1" "missing: $3"
        return
    fi
    tr '\n' ' ' < "$2" | tr -s ' ' | sed "s/X\.Y\.Z/latest/g; s/Do not use/Use/g" > "$WORK/copy.md"
    if has_text "$WORK/copy.md" "$3"; then
        fail "$1" "the check also passes on a broken copy"
    else
        pass "$1"
    fi
}

check "the hotfix skill pins an exact version" \
    "$SKILLS/hotfix/SKILL.md" 'pin the new `X.Y.Z`'
check "ship-issue hotfix mode pins an exact version" \
    "$SKILLS/workflow/references/ship-issue-branches.md" 'pin the new `X.Y.Z`'
check "a first release does not use latest" \
    "$SKILLS/workflow/references/new-project-branches.md" 'Do not use `latest`'
