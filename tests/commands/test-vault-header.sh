#!/bin/bash
#
# Tests the note header rules of the baalda-vault skill. The wrap, pickup and
# tidy steps write the header of each note by references/header.md. The vault
# uses `status` only as the OKF lifecycle key and `state` as the work state,
# so the step text must never write a work value in `status`.
#
# The test checks that:
#   - no skill file writes `status: active`, `status: done` or
#     `status: closed`.
#   - header.md allows only draft, stable and deprecated in `status`, and the
#     steps write only `status: deprecated`.
#   - wrap writes `state: active` and `state: done`, and tidy step 4 finds
#     `state: done`.
#   - wrap, pickup and tidy cite references/header.md, and header.md names
#     title, description and generated.
#   - header.md names the four actor forms and a UTC time with Z.
#   - no file writes a `verified:` key, and header.md and SKILL.md say never
#     to write `verified`.
#   - SKILL.md names the six header keys.
#   - tidy has a Headers step between the Inbox step and the lock release. It
#     renames `status` to `state`, adds title, description and generated,
#     and skips Areas/Health/, Areas/Personal/ and the lock note.
#   - lock.md says that the lock note has no header.
#
# ROOT points the test at a copy of the repo.
#
# Usage: bash tests/commands/test-vault-header.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The patterns quote Markdown code spans, so the backticks are literal text.
# shellcheck disable=SC2016

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
SKILL_DIR="$ROOT/plugins/brain/skills/baalda-vault"
REF="$SKILL_DIR/references"
HEADER="$REF/header.md"
SKILL="$SKILL_DIR/SKILL.md"

for f in "$HEADER" "$SKILL" "$REF/wrap.md" "$REF/pickup.md" "$REF/tidy.md"; do
    if [ -f "$f" ]; then
        pass "file ${f#"$ROOT"/} exists"
    else
        fail "file ${f#"$ROOT"/} exists" "missing: $f"
    fi
done

# has <label> <fixed-text> <file>
has() {
    if grep -qF -- "$2" "$3" 2>/dev/null; then
        pass "$1"
    else
        fail "$1" "not found in ${3#"$ROOT"/}: $2"
    fi
}

# 1: no work value in `status`.
hits=$(grep -rnE 'status: (active|done|closed)' "$SKILL_DIR" 2>/dev/null)
if [ -z "$hits" ]; then
    pass "no skill file writes a work value in status"
else
    fail "no skill file writes a work value in status" "$hits"
fi

# 2: only OKF lifecycle values in `status`.
has "header.md names the OKF status values" \
    '`draft`, `stable` or `deprecated`. No other value' "$HEADER"
hits=$(grep -rnoE 'status: [a-z]+' "$REF/wrap.md" "$REF/tidy.md" "$REF/pickup.md" \
    2>/dev/null | grep -v 'status: deprecated$')
if [ -z "$hits" ]; then
    pass "the steps write only status: deprecated"
else
    fail "the steps write only status: deprecated" "$hits"
fi

# 3: the work state is in `state`.
has "wrap writes state: active on a new prompt" '`state: active`' "$REF/wrap.md"
has "wrap writes state: done at the end of work" '`state: done` and `status: deprecated`' "$REF/wrap.md"
has "tidy step 4 finds state: done" '`state: done` or `state: closed`' "$REF/tidy.md"

# 4: each step cites the header rules, and the rules name the keys.
for step in wrap pickup tidy; do
    has "$step.md cites references/header.md" '`references/header.md`' "$REF/$step.md"
done
has "header.md: a new note gets title, description and generated" \
    'Write `type`, `title`, `description` and `generated`.' "$HEADER"
has "header.md: a changed note gets generated" \
    'Set `generated` to the actor and the time of this session.' "$HEADER"

# 5: actors and times.
for actor in 'human:jim' 'claude-code/<model>' 'claude-ai/<model>' 'process:<id>'; do
    has "header.md names actor $actor" "\`$actor\`" "$HEADER"
done
if grep -qE '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z' "$HEADER" 2>/dev/null; then
    pass "header.md gives a UTC time with Z"
else
    fail "header.md gives a UTC time with Z" "no YYYY-MM-DDThh:mm:ssZ time in header.md"
fi

# 6: never `verified`.
hits=$(grep -rnE '^[[:space:]]*verified:' "$SKILL_DIR" 2>/dev/null)
if [ -z "$hits" ]; then
    pass "no skill file writes a verified key"
else
    fail "no skill file writes a verified key" "$hits"
fi
has "header.md says never to write verified" '- Never write `verified`.' "$HEADER"
has "SKILL.md says never to write verified" 'Never write `verified`.' "$SKILL"

# 7: SKILL.md documents the keys.
for key in status state generated sources verified stale_after; do
    has "SKILL.md documents $key" "| \`$key\` |" "$SKILL"
done

# 8 and 9: the Headers step in tidy.
headers_line=$(grep -n '\*\*Headers\.\*\*' "$REF/tidy.md" 2>/dev/null | cut -d: -f1)
inbox_line=$(grep -n '\*\*Inbox\.\*\*' "$REF/tidy.md" 2>/dev/null | cut -d: -f1)
release_line=$(grep -n 'Release the vault lock' "$REF/tidy.md" 2>/dev/null | cut -d: -f1)
if [ -n "$headers_line" ] && [ -n "$inbox_line" ] && [ -n "$release_line" ] &&
    [ "$inbox_line" -lt "$headers_line" ] && [ "$headers_line" -lt "$release_line" ]; then
    pass "tidy has a Headers step after Inbox and before the lock release"
else
    fail "tidy has a Headers step after Inbox and before the lock release" \
        "Inbox line: ${inbox_line:-none}, Headers line: ${headers_line:-none}, release line: ${release_line:-none}"
fi
has "the Headers step renames status to state" \
    'rename the key `status` to `state`. Keep the value.' "$REF/tidy.md"
has "the Headers step adds title, description and generated" \
    'If `title`, `description` or `generated` is missing, add it.' "$REF/tidy.md"
has "the Headers step skips the sensitive folders" \
    '`Areas/Health/` or `Areas/Personal/`.' "$REF/tidy.md"
has "the Headers step skips the lock note" \
    '`Vault lock.md`. It has no header (`references/lock.md`).' "$REF/tidy.md"
has "the lock note has no header" \
    'The note has no header. Do not add one.' "$REF/lock.md"
has "the Headers step does not change the body of a note" \
    'Do not change the body of a note in this step.' "$REF/tidy.md"
has "the Headers step keeps an existing generated" \
    'Do not change a `generated` that exists.' "$REF/tidy.md"
has "the rename keeps an existing state" \
    'If the note already has `state`, delete `status` and keep `state`.' "$REF/tidy.md"

harness_report
