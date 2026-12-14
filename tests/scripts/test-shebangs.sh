#!/bin/bash
#
# Tests that each shipped script starts with "#!/usr/bin/env bash". devkit
# needs bash 5 on the Mac (#183). A "#!/bin/bash" line runs bash 3.2 on
# macOS, so a test run under bash 5 would not test the script as it runs.
#
# Usage: bash tests/scripts/test-shebangs.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.
#
# SHEBANG_ROOT overrides the repo root. The proof-of-failure step uses it.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
TMPROOT="$(mktemp -d)" || exit 1

# shipped <root>: the shipped scripts under <root>, one on each line.
shipped() {
    (cd "$1" && for f in plugins/flow/bin/flow-* plugins/flow/bin/lib/*.sh \
        plugins/flow/hooks/*.sh plugins/flow/templates/*/.claude/hooks/*.sh \
        .github/scripts/*.sh; do
        [ -f "$f" ] && echo "$f"
    done)
}

# bad_shebangs <root>: each shipped script whose first line is wrong.
bad_shebangs() {
    local f
    shipped "$1" | while IFS= read -r f; do
        [ "$(head -n 1 "$1/$f")" = '#!/usr/bin/env bash' ] || echo "$f"
    done
}

# 1. The glob finds the scripts. An empty list would pass the next check.
count="$(shipped "$REAL_REPO" | wc -l | tr -d ' ')"
if [ "$count" -ge 30 ]; then
    pass "the glob finds the shipped scripts ($count)"
else
    fail "the glob finds the shipped scripts" "found: $count (want 30 or more)"
fi

# 2. Each shipped script has the env bash shebang.
bad="$(bad_shebangs "${SHEBANG_ROOT:-$REAL_REPO}")"
if [ -z "$bad" ]; then
    pass "each shipped script starts with #!/usr/bin/env bash"
else
    # shellcheck disable=SC2086 # one detail line for each file name
    fail "each shipped script starts with #!/usr/bin/env bash" $bad
fi

# 3. The check fails on a copy with one #!/bin/bash line.
copy="$TMPROOT/repo"
mkdir -p "$copy/plugins/flow/bin"
{ echo '#!/bin/bash'; tail -n +2 "$REAL_REPO/plugins/flow/bin/flow-repo"; } \
    > "$copy/plugins/flow/bin/flow-repo"
if [ "$(bad_shebangs "$copy")" = "plugins/flow/bin/flow-repo" ]; then
    pass "a #!/bin/bash copy fails the check"
else
    fail "a #!/bin/bash copy fails the check" "got: [$(bad_shebangs "$copy")]"
fi

harness_report
