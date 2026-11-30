#!/bin/bash
#
# Tests that the prompts, templates, live docs and comments are generic.
# Other people install flow, so a prompt that names one person, or a
# comment that tells the story of a past session, reads as wrong to them.
#
# The test checks that:
#   - each path in the scope exists.
#   - no file under plugins/, docs/ (not docs/releases/ or docs/plans/),
#     CLAUDE.md, README.md or .github/scripts/ names "Jim". The fixtures in
#     tests/scripts/test-package-skills.sh are outside this scope.
#   - no file in the same scope refers to a past session or a past
#     conversation.
#   - no file under plugins/ holds a "History:" block or a "Registry #"
#     issue reference. The one sample of input text in
#     flow-check-milestone-scope-drift stays. docs/design.html and
#     docs/sources.md keep their Registry references as design provenance.
#
# ROOT points the test at a copy of the repo.
#
# Usage: bash tests/commands/test-generic-text.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
cd "$ROOT" || exit 1

SCOPE="plugins docs CLAUDE.md README.md .github/scripts"
# The input sample in this script quotes a real ledger line on purpose.
SAMPLE='flow-check-milestone-scope-drift:[0-9]*:# later in the same bullet ("deferred to Registry #'

# scan <pattern> <paths...>
# Prints each matching line, outside docs/releases and docs/plans.
scan() {
    pattern=$1
    shift
    # shellcheck disable=SC2086 # the paths are a word list on purpose
    grep -rnE --exclude-dir=releases --exclude-dir=plans "$pattern" "$@" 2>/dev/null
}

# scan hides grep errors, so a renamed path in SCOPE would pass with no hits.
for path in $SCOPE; do
    if [ -e "$path" ]; then
        pass "scope path $path exists"
    else
        fail "scope path $path exists" "missing: $ROOT/$path"
    fi
done

# shellcheck disable=SC2086
hits=$(scan '\bJim\b' $SCOPE)
if [ -z "$hits" ]; then
    pass "no prompt, doc or comment names Jim"
else
    fail "no prompt, doc or comment names Jim" "$hits"
fi

# shellcheck disable=SC2086
hits=$(scan 'past session|previous session|past conversation|previous conversation' $SCOPE)
if [ -z "$hits" ]; then
    pass "no text refers to a past session or a past conversation"
else
    fail "no text refers to a past session or a past conversation" "$hits"
fi

hits=$(scan 'History:|Registry #' plugins | grep -v "$SAMPLE")
if [ -z "$hits" ]; then
    pass "no History: block or Registry issue reference under plugins/"
else
    fail "no History: block or Registry issue reference under plugins/" "$hits"
fi

harness_report
