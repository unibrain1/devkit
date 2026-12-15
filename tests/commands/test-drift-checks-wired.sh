#!/bin/bash
#
# Tests that both drift layers of #209 are wired and documented. A lint
# script that no CI step runs, or a hook check that no doc names, finds
# drift that nobody sees.
#
# The test checks that:
#   - the lint job of self-test.yml runs .github/scripts/lint-flow-text.sh.
#   - the lint key in .claude/project.md runs it.
#   - README.md and docs/command-conventions.md name it.
#   - docs/install.md names flow-local-drift.
#
# Usage: bash tests/commands/test-drift-checks-wired.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LINT=".github/scripts/lint-flow-text.sh"

# The lint job ends where the test job starts, so only that block counts.
lint_job="$(sed -n '/^  lint:/,/^  test:/p' "$ROOT/.github/workflows/self-test.yml")"
if printf '%s\n' "$lint_job" | grep -qE "^[[:space:]]+run: ${LINT}\$"; then
    pass "the lint job of self-test.yml runs $LINT"
else
    fail "the lint job of self-test.yml runs $LINT" "no 'run: $LINT' line in the lint job"
fi

if grep -E '^- lint:' "$ROOT/.claude/project.md" | grep -qF "$LINT"; then
    pass "the lint key runs $LINT"
else
    fail "the lint key runs $LINT" "$(grep -E '^- lint:' "$ROOT/.claude/project.md")"
fi

for doc in README.md docs/command-conventions.md; do
    if grep -qF "$LINT" "$ROOT/$doc"; then
        pass "$doc names $LINT"
    else
        fail "$doc names $LINT" "no match in $ROOT/$doc"
    fi
done

if grep -qF 'flow-local-drift' "$ROOT/docs/install.md"; then
    pass "docs/install.md names flow-local-drift"
else
    fail "docs/install.md names flow-local-drift" "no match in $ROOT/docs/install.md"
fi

harness_report
