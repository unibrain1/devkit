#!/bin/bash
#
# Tests the To decide card in docs/board-contract.md (issue #279). The board
# shows To decide as one card for each repo, not one card for each issue.
# The contract text is the only source of this rule for the board, so the
# test pins each part of it.
#
# BOARD_CONTRACT names the file to test. It defaults to the file of this
# repo. A caller can set it to another file, for example a copy that has the
# old text.
#
# Usage: bash tests/commands/test-board-contract-to-decide.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The backticks in the patterns are Markdown text, not command substitution.
# shellcheck disable=SC2016
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
BOARD_CONTRACT="${BOARD_CONTRACT:-$REAL_REPO/docs/board-contract.md}"

ROW="$(grep -E '^\| To decide \|' "$BOARD_CONTRACT" || true)"
# The prose wraps, so the sentence checks read the file as one line.
JOINED="$(tr '\n' ' ' < "$BOARD_CONTRACT")"

if [ -z "$ROW" ]; then
    fail "find the To decide row" "no '| To decide |' row in $BOARD_CONTRACT"
    harness_report
fi

# row_has <name> <text>: the To decide row holds <text>.
row_has() {
    if [[ "$ROW" == *"$2"* ]]; then
        pass "$1"
    else
        fail "$1" "the To decide row lacks: $2"
    fi
}

# file_has <name> <text>: the contract holds <text>, line breaks read as spaces.
file_has() {
    if [[ "$JOINED" == *"$2"* ]]; then
        pass "$1"
    else
        fail "$1" "$BOARD_CONTRACT lacks: $2"
    fi
}

row_has "To decide is one card for each repo" 'One card for each repo'
row_has "the repo card counts open triage issues with no milestone" 'open `triage` issues with no milestone'
row_has "the card shows the triage count" 'the number of these issues'
row_has "the card shows the count 14 days old or less" '14 days old or less'
row_has "the card shows the age of the oldest issue" 'the age of the oldest issue'
row_has "the card links to the GitHub issues page" 'GitHub issues page'
row_has "the card shows the no-milestone count" 'The card also shows the count of open issues with no milestone.'
row_has "the no-milestone count includes triage and non-triage issues" 'issues with and without the `triage` label'

if [[ "$ROW" == *'Older issues show as one count'* ]]; then
    fail "the per-issue To decide text is gone" "the row still has 'Older issues show as one count'"
else
    pass "the per-issue To decide text is gone"
fi

file_has "a To decide card is one repo" 'In the To decide column, a Code or Ops card is one repo.'
file_has "a card in other columns is a milestone or one issue" 'In the other columns, a card is a milestone or one issue'
file_has "the contract names the paired board change" 'The paired board change for the To decide row is unibrain1/GitHubDashboard#184.'
file_has "the contract and board changes share a milestone" 'Make the two changes in the same milestone.'
file_has "groom-backlog still removes an issue from To decide" '`groom-backlog` removes an issue from To decide'

harness_report
