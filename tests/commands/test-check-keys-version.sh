#!/bin/bash
#
# Tests that the commands replace {version} in the milestone_checks and
# release_checks values before they run them. Without the version, a
# project check that needs it, for example a deploy-sheet check, gets no
# argument and can fail.
#
# The test reads the step that runs each key. The replace sentence must name
# the version source and come before the text "as a shell command". The step
# must run the result. The raw value still holds "{version}".
# Lines wrap in the Markdown, so the test joins each step into one line
# first.
#
# The test also checks that ship.md does not say that a flow command checks
# a deploy sheet, and that docs/project-md.md documents {version} for the
# two keys.
#
# COMMANDS_DIR, SHIP_MD and PROJECT_MD point the test at copies.
#
# Usage: bash tests/commands/test-check-keys-version.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
SHIP_MD="${SHIP_MD:-$REAL_REPO/plugins/flow/skills/workflow/references/ship.md}"
PROJECT_MD="${PROJECT_MD:-$REAL_REPO/docs/project-md.md}"
TMPROOT="$(mktemp -d)"

# step_text <file> <heading-prefix>
# Prints the section that starts with the "### " heading that begins with
# <heading-prefix>, up to the next heading of level 1 to 3. A "#" line in a
# code fence is not a heading. The text is lower case, on one line, with
# each run of white space as one space.
step_text() {
    awk -v h="### $2" '
        /^[ \t]*(```|~~~)/ { fence = !fence }
        index($0, h) == 1 { on = 1; print; next }
        on && !fence && /^#{1,3} / { exit }
        on { print }
    ' "$1" | tr '\n\t' '  ' | tr -s ' ' | tr '[:upper:]' '[:lower:]'
}

# bad_step <file> <heading-prefix> <key> <source>
# Prints a reason line for the problems it finds. It stops at a missing
# replace sentence or missing run text. Prints nothing when the step
# replaces {version} in the <key> value with <source> (lower case), and then
# runs the result.
bad_step() {
    local text replace run
    text="$(step_text "$1" "$2")"
    if [ -z "$text" ]; then
        echo "no step that starts with '### $2'"
        return
    fi
    replace="replace \`{version}\` in the \`$3\` value"
    case "$text" in
        *"$replace"*) ;;
        *) echo "no '$replace' sentence"; return ;;
    esac
    case "$text" in
        *"$replace with $4"*) ;;
        *) echo "the replace sentence does not use '$4'" ;;
    esac
    case "$text" in
        *"as a shell command"*) ;;
        *) echo "no 'as a shell command' text"; return ;;
    esac
    # The text before the first run text must hold the replace sentence.
    run="${text%%as a shell command*}"
    case "$run" in
        *"$replace"*) ;;
        *) echo "the step runs the command before it replaces {version}" ;;
    esac
    # The first run text must run the result, not the raw value.
    case "$run" in
        *"run the result ") ;;
        *) echo "the step does not run the result of the replace" ;;
    esac
}

# check_step <label> <file> <heading-prefix> <key> <source>
check_step() {
    local bad
    bad="$(bad_step "$2" "$3" "$4" "$5")"
    if [ -z "$bad" ]; then
        pass "$1"
    else
        fail "$1" "$bad"
    fi
}

# bad_ship <file>
# Prints one reason line for each deploy-sheet claim that no command does,
# and when no line points a project to the check keys.
bad_ship() {
    tr '\n' ' ' < "$1" | tr -s ' ' \
        | grep -Eio 'deploy sheet is (missing|fresh)|fresh deploy sheet' \
        | sed 's/^/says: /'
    if ! grep -i 'deploy sheet' "$1" | grep -q '`milestone_checks` or `release_checks`'; then
        echo "no line names a deploy sheet with \`milestone_checks\` or \`release_checks\`"
    fi
}

# bad_project_md <file>
# Prints one reason line for each key row or example line without {version}.
bad_project_md() {
    local key
    for key in milestone_checks release_checks; do
        grep "^| \`$key\` |" "$1" | grep -qF '{version}' \
            || echo "the $key table row does not name {version}"
        grep "^- $key: " "$1" | grep -qF '{version}' \
            || echo "the $key example does not use {version}"
    done
}

# check_none <label> <output>: pass when <output> is empty.
check_none() {
    if [ -z "$2" ]; then pass "$1"; else fail "$1" "$2"; fi
}

# check_some <label> <output> <want>: pass when <output> has <want>.
check_some() {
    if printf '%s' "$2" | grep -qF "$3"; then pass "$1"; else fail "$1" "want: $3" "got: $2"; fi
}

# --- The real files ---

check_step "finish-milestone Step 3.5 replaces {version} before it runs milestone_checks" \
    "$COMMANDS_DIR/finish-milestone.md" "Step 3.5:" milestone_checks '`$arguments`'
check_step "ship-milestone Step 2 replaces {version} before it runs milestone_checks" \
    "$COMMANDS_DIR/ship-milestone.md" "Step 2:" milestone_checks '`$arguments`'
check_step "ship-milestone Step 6 replaces {version} before it runs release_checks" \
    "$COMMANDS_DIR/ship-milestone.md" "Step 6:" release_checks 'the version'
check_none "ship.md names no flow deploy-sheet check and points to the keys" \
    "$(bad_ship "$SHIP_MD")"
check_none "project-md.md documents {version} for both check keys" \
    "$(bad_project_md "$PROJECT_MD")"

# --- Mutation controls: each check must fail on a broken copy ---

# A step with no replace sentence fails. Each sed pattern names one key,
# because BSD sed has no \| in a basic regex.
# ship-milestone holds both keys, so each fixture file name has the key.
for pair in finish-milestone:milestone_checks ship-milestone:milestone_checks \
    ship-milestone:release_checks; do
    f="${pair%%:*}" key="${pair#*:}"
    sed "s/[Rr]eplace \`{version}\` in the \`$key\` value/Read the \`$key\` value/" \
        "$COMMANDS_DIR/$f.md" > "$TMPROOT/$f-$key.md"
done

check_some "control: finish-milestone without the sentence fails" \
    "$(bad_step "$TMPROOT/finish-milestone-milestone_checks.md" "Step 3.5:" milestone_checks '`$arguments`')" "no 'replace"
check_some "control: ship-milestone Step 2 without the sentence fails" \
    "$(bad_step "$TMPROOT/ship-milestone-milestone_checks.md" "Step 2:" milestone_checks '`$arguments`')" "no 'replace"
check_some "control: ship-milestone Step 6 without the sentence fails" \
    "$(bad_step "$TMPROOT/ship-milestone-release_checks.md" "Step 6:" release_checks 'the version')" "no 'replace"

# A replace sentence with the wrong version source fails.
sed 's/value with `$ARGUMENTS`/value with the hotfix tag/' \
    "$COMMANDS_DIR/finish-milestone.md" > "$TMPROOT/wrong-source.md"
check_some "control: a replace sentence with the wrong source fails" \
    "$(bad_step "$TMPROOT/wrong-source.md" "Step 3.5:" milestone_checks '`$arguments`')" "does not use"

# A step that runs the raw value after the replace fails.
# The sentence wraps after "Run the", so change the next line.
sed 's/^result as a shell command/raw value as a shell command/' \
    "$COMMANDS_DIR/ship-milestone.md" > "$TMPROOT/raw-value.md"
check_some "control: a step that runs the raw value fails" \
    "$(bad_step "$TMPROOT/raw-value.md" "Step 6:" release_checks 'the version')" "does not run the result"

# A step that runs the command first fails.
cat > "$TMPROOT/order.md" <<'EOF'
# Fixture

### Step 4: Run the release checks

Run the value of `release_checks` as a shell command from the repo root.
Then replace `{version}` in the `release_checks` value with the version.

### Step 5: Next
EOF
check_some "control: a replace sentence after the run fails" \
    "$(bad_step "$TMPROOT/order.md" "Step 4:" release_checks 'the version')" "before it replaces"

# A replace sentence in the next step does not count.
cat > "$TMPROOT/next-step.md" <<'EOF'
# Fixture

### Step 4: Run the release checks

Run the value of `release_checks` as a shell command from the repo root.

### Step 5: Next

Replace `{version}` in the `release_checks` value with the version.
EOF
check_some "control: a replace sentence in the next step fails" \
    "$(bad_step "$TMPROOT/next-step.md" "Step 4:" release_checks 'the version')" "no 'replace"

# ship.md with an old deploy-sheet line fails.
{ cat "$SHIP_MD"; printf '%s\n' '- The deploy sheet is fresh.'; } > "$TMPROOT/ship-old.md"
check_some "control: ship.md with 'The deploy sheet is fresh.' fails" \
    "$(bad_ship "$TMPROOT/ship-old.md")" "deploy sheet is fresh"

# ship.md with no pointer to the check keys fails.
grep -iv 'deploy sheet' "$SHIP_MD" > "$TMPROOT/ship-nopointer.md"
check_some "control: ship.md with no deploy-sheet pointer fails" \
    "$(bad_ship "$TMPROOT/ship-nopointer.md")" "no line names a deploy sheet"

# project-md.md with the old example fails.
sed 's/^\(- release_checks: .*\) {version}`/\1`/' "$PROJECT_MD" > "$TMPROOT/project-old.md"
check_some "control: project-md.md with no {version} in the release_checks example fails" \
    "$(bad_project_md "$TMPROOT/project-old.md")" "release_checks example"

harness_report
