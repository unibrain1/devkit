#!/bin/bash
#
# Tests wrap-lite (issue #202). A wrap made 24 vault calls. The brain plugin
# and the new wrap.md bring it to 8 or fewer.
#
# The test checks that:
#   - the brain plugin exists, the marketplace lists it, and its 3 commands
#     read the skill files from ${CLAUDE_PLUGIN_ROOT}. No brain file has
#     `gh api` (AC 1).
#   - wrap never calls list_notes and uses references/ids.md, and ids.md has
#     a UUID for the vault and each fixed note (AC 2).
#   - wrap writes one daily line with an idempotency key, and a hub log line
#     only when the state changed. No daily section, no daily index (AC 3).
#   - the call budget table has 8 rows or fewer (AC 4, text part. The pilot
#     counts are in the PR body).
#   - wrap writes only the delta (AC 5).
#   - wrap skips Dependabot and metadata-only sessions, with an override
#     (AC 6).
#   - lock.md, pickup.md, tidy.md, SKILL.md and CLAUDE.md match (AC 7).
#   - wrap appends its line when another wrap made the daily note first
#     (issue #232).
#   - wrap, pickup, tidy and ids.md keep the Open questions note in one
#     `## <Hub>` section for each project (issue #301).
#
# ROOT points the test at a copy of the repo.
#
# Usage: bash tests/commands/test-vault-wrap-lite.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# The patterns quote Markdown code spans, so the backticks are literal text.
# shellcheck disable=SC2016

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

ROOT="${ROOT:-$(cd "$(dirname "$0")/../.." && pwd)}"
BRAIN="$ROOT/plugins/brain"
REF="$BRAIN/skills/baalda-vault/references"
WRAP="$REF/wrap.md"
IDS="$REF/ids.md"
UUID='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'

# has <label> <fixed-text> <file>
has() {
    if grep -qF -- "$2" "$3" 2>/dev/null; then
        pass "$1"
    else
        fail "$1" "not found in ${3#"$ROOT"/}: $2"
    fi
}

# hasnt <label> <fixed-text> <file>...
hasnt() {
    local label="$1" text="$2" hits
    shift 2
    hits=$(grep -nF -- "$text" "$@" 2>/dev/null)
    if [ -z "$hits" ]; then
        pass "$label"
    else
        fail "$label" "found: $hits"
    fi
}

# AC 1: the plugin and its local copies.
for f in wrap.md lock.md header.md ids.md; do
    if [ -f "$REF/$f" ]; then
        pass "references/$f exists"
    else
        fail "references/$f exists" "missing: $REF/$f"
    fi
done
manifest="$BRAIN/.claude-plugin/plugin.json"
if [ "$(jq -r '.name' "$manifest" 2>/dev/null)" = "brain" ] \
    && [ "$(jq -r 'has("version")' "$manifest" 2>/dev/null)" = "false" ]; then
    pass "plugin.json names brain and has no version"
else
    fail "plugin.json names brain and has no version" "bad or missing: $manifest"
fi
src=$(jq -r '.plugins[] | select(.name == "brain") | .source' \
    "$ROOT/.claude-plugin/marketplace.json" 2>/dev/null)
if [ "$src" = "./plugins/brain" ]; then
    pass "marketplace.json lists brain at ./plugins/brain"
else
    fail "marketplace.json lists brain at ./plugins/brain" "source: '$src'"
fi
for cmd in wrap pickup tidy; do
    has "commands/$cmd.md reads $cmd.md from the plugin" \
        "\${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/$cmd.md" "$BRAIN/commands/$cmd.md"
done
for f in lock.md header.md ids.md; do
    has "commands/wrap.md reads $f from the plugin" \
        "\${CLAUDE_PLUGIN_ROOT}/skills/baalda-vault/references/$f" "$BRAIN/commands/wrap.md"
done
hits=$(grep -rnF 'gh api' "$BRAIN" 2>/dev/null)
if [ -z "$hits" ]; then
    pass "no brain file has gh api"
else
    fail "no brain file has gh api" "$hits"
fi

# Each plugin-root path in the commands points to a file that exists.
paths=$(grep -ohE '\$\{CLAUDE_PLUGIN_ROOT\}/[A-Za-z0-9_./-]+' "$BRAIN"/commands/*.md 2>/dev/null | sort -u)
missing=
for p in $paths; do
    [ -f "$BRAIN/${p#\$\{CLAUDE_PLUGIN_ROOT\}/}" ] || missing="$missing $p"
done
if [ -n "$paths" ] && [ -z "$missing" ]; then
    pass "each CLAUDE_PLUGIN_ROOT path in the commands exists"
else
    fail "each CLAUDE_PLUGIN_ROOT path in the commands exists" "missing:${missing:- (no paths found)}"
fi

# AC 2: no list_notes, stored doc IDs.
hasnt "commands/wrap.md does not load list_notes" \
    'list_notes' "$BRAIN/commands/wrap.md"
n=$(grep -c 'list_notes' "$WRAP" 2>/dev/null)
if [ "${n:-0}" -eq 1 ]; then
    pass "wrap.md names list_notes once, in the rule that forbids it"
else
    fail "wrap.md names list_notes once, in the rule that forbids it" "found $n lines"
fi
has "wrap.md forbids list_notes" 'Never call `list_notes`.' "$WRAP"
has "wrap.md finds notes by ids.md" '`references/ids.md`, "Find a' "$WRAP"
for note in 'UniBrain (vaultId)' '`Projects/In progress.md`' \
    '`Inbox/Open questions.md`' '`Vault lock.md`' '`Daily/AGENTS.md`'; do
    if grep -F -- "| $note |" "$IDS" 2>/dev/null | grep -qE "\`$UUID\`"; then
        pass "ids.md has a UUID for $note"
    else
        fail "ids.md has a UUID for $note" "no row with a UUID in ids.md"
    fi
done

# AC 3: one daily line with a key, a hub line only on a state change.
has "wrap writes one daily line" '`- [[<Hub>]] <activity>: <outcome>. Next: <step>.`' "$WRAP"
has "wrap makes an idempotency key" '`wrap-<YYYY-MM-DD>-<activity-slug>-<id>`' "$WRAP"
has "each append has an idempotencyKey" 'Give each `append_note` an `idempotencyKey`.' "$WRAP"
has "the hub log line is only for a state change" \
    '| 7 | `append_note` hub log line | Only when the state changed |' "$WRAP"
has "step 6 runs only on a state change" 'Do this step only when the state changed.' "$WRAP"
hasnt "wrap has no daily section heading" '(session end)' "$WRAP"
has "wrap does not write the daily index" 'Do not write the daily index `Daily/AGENTS.md`.' "$WRAP"

# AC 4: the call budget.
has "wrap.md lists the calls outside the budget" \
    'These calls are outside the budget.' "$WRAP"
rows=$(awk '/^## Call budget/ {on = 1; next} /^## / {on = 0} on && /^\| [0-9]+ \|/' \
    "$WRAP" 2>/dev/null | wc -l | tr -d ' ')
if [ "$rows" -ge 1 ] && [ "$rows" -le 8 ]; then
    pass "the call budget has 8 calls or fewer ($rows)"
else
    fail "the call budget has 8 calls or fewer" "found $rows numbered rows"
fi
has "wrap does not read a note again to check a write" \
    'Do not read a note again to check a write.' "$WRAP"

# AC 5: only the delta.
has "wrap keeps only the new facts" 'Keep only the new facts.' "$WRAP"
has "wrap compares with earlier wraps of the session" \
    'earlier wrap of this session.' "$WRAP"
has "wrap writes nothing with no new facts" \
    'new facts, tell the user. Write nothing.' "$WRAP"
has "the prompt block holds only what changed" 'Write only what changed.' "$WRAP"

# AC 6: the skip.
has "wrap skips a Dependabot-only session" 'The session only merged or closed Dependabot PRs.' "$WRAP"
has "wrap skips a metadata-only session" 'The session changed only metadata' "$WRAP"
has "step 8 appends the hub line once" 'Append the hub log line once (step 6.5,' "$WRAP"
has "step 8 writes no state block for an ended activity" \
    'Do not append a state block (step 6.1) for an ended activity.' "$WRAP"
has "the append of an absent open-questions section has a key" '-questions`' "$WRAP"
has "commands/wrap.md stops without header.md" 'or `header.md` cannot be read, tell the user.' "$BRAIN/commands/wrap.md"
has "step 0 lists the skip cases" \
    'Write nothing, and tell the user why, when one of these is' "$WRAP"
has "wrap has the override" 'If the user says "wrap anyway", or gives the argument `force`' "$WRAP"
has "commands/wrap.md passes force" 'If they start with `force`' "$BRAIN/commands/wrap.md"

# AC 7: the other files match.
has "lock.md: wrap only reads the lock" '`wrap.md` reads the lock note once and never writes it.' "$REF/lock.md"
has "wrap.md: never takes the lock" 'Wrap reads the vault lock, but never takes it' "$WRAP"
has "pickup.md reads the newest state block" 'the newest block is the current state' "$REF/pickup.md"
has "pickup.md reads the newest daily line" 'Find the newest daily line for the hub' "$REF/pickup.md"
has "tidy.md adds missing daily index rows" 'Add a row for each daily note that has no row.' "$REF/tidy.md"
has "header.md: an append keeps generated" 'keeps the existing `generated`' "$REF/header.md"
has "SKILL.md names ids.md" '`references/ids.md`' "$BRAIN/skills/baalda-vault/SKILL.md"
hasnt "CLAUDE.md does not call brain 'not a plugin'" 'not a plugin' "$ROOT/CLAUDE.md"
hasnt "CLAUDE.md does not say the wrappers fetch" 'wrappers fetch' "$ROOT/CLAUDE.md"

# Issue #232: two wraps can create the daily note at once. The second create
# can return `adopted: true` with no error, and its line is then lost.
step54=$(awk '/^5\. \*\*Daily line/ {s = 1} /^6\. / {s = 0}
    s && /^   [0-9]+\. / {on = /^   4\. /} s && on' "$WRAP" 2>/dev/null | tr -s ' \n' ' ')
for text in '`adopted: true`' 'Do not treat the line as written.' \
    'Append the line to that note with `append_note` and the key of step 5.2.'; do
    if [[ "$step54" == *"$text"* ]]; then
        pass "step 5.4 has: $text"
    else
        fail "step 5.4 has: $text" "step 5.4 is: ${step54:-(not found)}"
    fi
done
has "rule 9 names the adopted exception" \
    'a `create_note` result with `adopted: true` is not done.' "$WRAP"
has "the append after an adopted create is outside the budget" \
    'the append after an adopted create (step 5.4)' "$WRAP"
has "a normal wrap still makes 8 calls or fewer" 'makes 8 vault calls or fewer' "$WRAP"

# Issue #301: Open questions has one `## <Hub>` section for each project.
# step <file> <top-level step number>: the text of one numbered step.
step() {
    awk -v n="$2" '/^## Steps/ {s = 1; next} /^## / {s = 0}
        s && $0 ~ "^" n "\\. " {on = 1; print; next}
        on && /^[0-9]+\. / {on = 0} s && on' "$1" 2>/dev/null | tr -s ' \n' ' '
}
# in_step <label> <text> <step text> <file:step>
in_step() {
    if [[ "$3" == *"$2"* ]]; then
        pass "$1"
    else
        fail "$1" "not in $4: $2"
    fi
}
wrap7=$(step "$WRAP" 7)
in_step "wrap 7.1 adds a line with edit_note insert_after" \
    'one `edit_note` call (call 8)' "$wrap7" "wrap.md step 7"
in_step "wrap 7.1 uses an insert_after edit" \
    'use an `insert_after` edit' "$wrap7" "wrap.md step 7"
in_step "wrap 7.1 stops a heading that is a prefix of another" \
    'The newline stops `## Elan Registry` from matching `## Elan Registry Monitoring`.' "$wrap7" "wrap.md step 7"
in_step "wrap 7.1 anchors on the hub heading and its blank line" \
    '(`"## <Hub>\n\n"`)' "$wrap7" "wrap.md step 7"
in_step "wrap 7 puts other questions under ## Life" \
    'goes under `## Life`' "$wrap7" "wrap.md step 7"
in_step "wrap 7.1 adds an absent section" \
    'Append `## <Hub>` and its lines with `append_note`' "$wrap7" "wrap.md step 7"
in_step "wrap 7.2 moves the line to the Archive note" \
    '`Archive/Open questions answered <YYYY>.md`' "$wrap7" "wrap.md step 7"
in_step "wrap 7.2 deletes the line from the Inbox note" \
    'Then delete the line from the Inbox note' "$wrap7" "wrap.md step 7"
in_step "wrap 7.2 marks a dropped line" 'or `Dropped <date>` at the end' "$wrap7" "wrap.md step 7"
in_step "wrap 7.2 deletes with a delete edit" '(`delete`, the line as the find text)' "$wrap7" "wrap.md step 7"
in_step "wrap 7.2 writes under the hub heading of the Archive note" \
    'under the `## <Hub>` heading, with `insert_after` as in step 7.1.' "$wrap7" "wrap.md step 7"
in_step "wrap 7.2 adds a new Archive note to its index" \
    'and add it to `Archive/AGENTS.md`' "$wrap7" "wrap.md step 7"
in_step "wrap 7.2 writes the Archive note first" \
    'Write the Archive note first' "$wrap7" "wrap.md step 7"
hasnt "wrap 7.2 does not check the line in the Inbox note" \
    'Then check the line and add' "$WRAP"
has "call 8 uses edit_note" \
    '| 8 | `edit_note` `Inbox/Open questions.md` |' "$WRAP"
hasnt "call 8 no longer appends" \
    '| 8 | `append_note` `Inbox/Open questions.md` |' "$WRAP"
has "the calls outside the budget name the answered case" \
    'the calls for an answered or dropped open question (step' "$WRAP"

pickup6=$(step "$REF/pickup.md" 6)
pickup9=$(step "$REF/pickup.md" 9)
in_step "pickup 6 reads the whole hub section" \
    'Read the whole `## <Hub>` section.' "$pickup6" "pickup.md step 6"
in_step "pickup 6 finds the 2 oldest open lines" \
    'Find the 2 oldest open lines' "$pickup6" "pickup.md step 6"
in_step "pickup 6 picks the oldest by the asked date" \
    'by the `(asked <date>)` text' "$pickup6" "pickup.md step 6"
in_step "pickup 9 asks about the 2 oldest lines in one question" \
    'ask about the 2 oldest open lines from step 6 in one question: answer, keep, or drop.' \
    "$pickup9" "pickup.md step 9"
in_step "pickup 9 uses AskUserQuestion" 'ask with AskUserQuestion' "$pickup9" "pickup.md step 9"
in_step "pickup 9 asks no more" 'Ask no more about open lines.' "$pickup9" "pickup.md step 9"

tidy2=$(step "$REF/tidy.md" 2)
in_step "tidy 2.1 moves each checked line at once" \
    'Move each checked line at once' "$tidy2" "tidy.md step 2"
in_step "tidy 2.1 moves the line under the heading of its project" \
    '`Archive/Open questions answered <YYYY>.md`, under the heading of its project.' \
    "$tidy2" "tidy.md step 2"
in_step "tidy 2.2 moves a dropped line under the heading of its project" \
    'with `Dropped <date>`, under the heading of its project.' "$tidy2" "tidy.md step 2"
hasnt "tidy 2.1 has no 14-day wait" 'more than 14 days old' "$REF/tidy.md"

has "ids.md has the hub Burgess" \
    '| Burgess | `Projects/Client Sites/Burgess.md` | `c733aea5-20c7-4c6f-a00b-10226d80bbbd` |' "$IDS"
has "ids.md has the hub Columbia Cascade" \
    '| Columbia Cascade | `Projects/Client Sites/Columbia Cascade.md` | `d8e8191d-bfa1-40b8-8114-45470849e852` |' "$IDS"

harness_report
