#!/bin/bash
#
# Tests the text of /flow:plan-milestone for the "next milestone only" rules.
# The test checks that:
#   - Step 0c calls flow-unreleased-milestones with a quoted version, after
#     the version check and before the first command that writes.
#   - Step 0c stops when the script prints a line, names "has no release
#     tag", and stops on exit 1.
#   - Step 0a1 asks for a missing version with AskUserQuestion and marks one
#     option "(Recommended)". No text exits 2 for a missing version.
#   - Step 2 asks no question.
#   - Step 4 asks one question (Accept or Change) with one AskUserQuestion,
#     shows the whole plan on one screen, and does not change GitHub before
#     Accept.
#   - "Add one issue to a sealed milestone" runs no new gate, sets
#     status:ready, names the WIP: release notes line, and closes no issue.
#   - the argument-hint, references/plan.md, and groom-backlog.md name the
#     new behavior.
# Each check also runs on a changed copy of the file, and must fail there.
#
# The checks are phrase checks on the command text. They cannot check what a
# model does at run time.
#
# COMMANDS_DIR points the test at a copy of plugins/flow/commands, and
# REFERENCES_DIR at a copy of plugins/flow/skills/workflow/references.
#
# Usage: bash tests/commands/test-plan-milestone-next.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

# shellcheck disable=SC2016 # the backticks are Markdown text, not commands
set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
COMMANDS_DIR="${COMMANDS_DIR:-$REAL_REPO/plugins/flow/commands}"
REFERENCES_DIR="${REFERENCES_DIR:-$REAL_REPO/plugins/flow/skills/workflow/references}"

PLAN="$COMMANDS_DIR/plan-milestone.md"
PLAN_REF="$REFERENCES_DIR/plan.md"
GROOM="$COMMANDS_DIR/groom-backlog.md"

# section <file> <heading>
# Prints the section that starts at the line <heading> and ends before the
# next heading of the same or a higher level. A "#" line in a code fence is
# a shell comment, not a heading.
section() {
    awk -v h="$2" '
        function level(s) { match(s, /^#+/); return RLENGTH }
        /^[[:space:]]*```/ { fence = !fence }
        !fence && $0 == h { on = 1; lv = level($0); print; next }
        on && !fence && /^#+ / && level($0) <= lv { exit }
        on { print }
    ' "$1"
}

# has <text> <fixed-string>
has() {
    case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac
}

# need <text> <label> <fixed-string>...
# Prints one line for each fixed string that <text> lacks.
need() {
    local text="$1" label="$2" s
    shift 2
    for s in "$@"; do
        has "$text" "$s" || echo "$label: no '$s'"
    done
}

# count_of <text> <fixed-string>
# Prints the number of lines of <text> that hold <fixed-string>.
count_of() {
    printf '%s\n' "$1" | grep -cF -- "$2" || true
}

# first_lines <file>
# Prints "<check> <unreleased> <write>": the first line of the first
# flow-check-version-newer command, of the first flow-unreleased-milestones
# command, and of the first command that changes GitHub or git, in a fenced
# code block. A value is 0 when the file has no such command. A line that
# ends in "\" joins the next line.
first_lines() {
    awk '
        /^[ \t]*(```|~~~)/ { in_code = !in_code; cmd = ""; next }
        !in_code { next }
        {
            line = $0
            if (cmd == "") start = NR
            cont = sub(/\\[ \t]*$/, "", line)
            sub(/(^|[ \t])#.*/, "", line)
            if (cont) { cmd = cmd line " "; next }
            cmd = cmd line
            if (!check && cmd ~ /flow-check-version-newer/) check = start
            if (!unrel && cmd ~ /flow-unreleased-milestones/) unrel = start
            if (!write && (cmd ~ /gh api/ && cmd ~ /(^|[ \t])(-f|-F|--field|--raw-field|-X|--method|--input)[ \t]/ ||
                           cmd ~ /gh issue (create|edit|comment|close)/ || cmd ~ /gh (label|pr|release)/ ||
                           cmd ~ /git (checkout|switch|branch|tag|commit|push|pull)/))
                write = start
            cmd = ""
        }
        END { print check + 0, unrel + 0, write + 0 }
    ' "$1"
}

# --- The checks. Each prints one line for each rule that the file breaks.

# chk_call <plan-file>
# A fenced code line is the quoted call.
chk_call() {
    awk '
        /^[ \t]*(```|~~~)/ { in_code = !in_code; next }
        in_code && $0 == "flow-unreleased-milestones \"<version>\"" { found = 1 }
        END { if (!found) print "no code line: flow-unreleased-milestones \"<version>\"" }
    ' "$1"
}

# chk_order <plan-file>
chk_order() {
    local check unrel write
    read -r check unrel write <<EOF
$(first_lines "$1")
EOF
    case "$check$unrel$write" in
        ''|*[!0-9\ ]*) echo "cannot read the line numbers: [$check] [$unrel] [$write]"; return ;;
    esac
    if [ "$unrel" -eq 0 ]; then
        echo "no flow-unreleased-milestones in a code block"
    elif [ "$check" -eq 0 ] || [ "$unrel" -lt "$check" ]; then
        echo "flow-unreleased-milestones (line $unrel) is not after flow-check-version-newer (line $check)"
    elif [ "$write" -ne 0 ] && [ "$unrel" -gt "$write" ]; then
        echo "flow-unreleased-milestones (line $unrel) comes after a write command (line $write)"
    fi
}

# chk_step0c <plan-file>
chk_step0c() {
    local text
    text=$(section "$1" '## Step 0c: Stop while an earlier milestone is unreleased')
    if [ -z "$text" ]; then
        echo 'no "## Step 0c: Stop while an earlier milestone is unreleased" section'
        return
    fi
    need "$text" "Step 0c" 'has no release tag'
    printf '%s\n' "$text" | grep -qE '^- \*\*Exit 0, one line or more\*\* — stop' ||
        echo "Step 0c: the output-lines bullet does not say stop"
    printf '%s\n' "$text" | grep -qE '^- \*\*Exit 1\*\*.*[Ss]top' ||
        echo "Step 0c: the Exit 1 bullet does not say stop"
}

# chk_step0a1 <plan-file>
chk_step0a1() {
    local text
    text=$(section "$1" '## Step 0a1: Ask the version')
    if [ -z "$text" ]; then
        echo 'no "## Step 0a1: Ask the version" section'
        return
    fi
    need "$text" "Step 0a1" 'AskUserQuestion' '(Recommended)'
}

# chk_no_exit2 <plan-file>
# No text of the Arguments section or of Step 0a1 exits 2 for a missing
# version. "Do not stop with an exit 2" is the allowed phrase.
chk_no_exit2() {
    local text
    # Join the lines first: the phrase wraps in the file.
    text=$({ section "$1" '## Arguments'; section "$1" '## Step 0a1: Ask the version'; } |
        tr '\n' ' ' | tr -s ' ' | sed 's/not stop with an exit 2//I')
    case "$text" in
        *[Ee]xit\ 2*) echo "a missing version exits 2" ;;
    esac
}

# chk_step2 <plan-file>
chk_step2() {
    local text
    text=$(section "$1" '## Step 2: Pick the theme')
    if [ -z "$text" ]; then
        echo 'no "## Step 2: Pick the theme" section'
        return
    fi
    has "$text" 'as plain text' && echo "Step 2: has 'as plain text'"
    has "$text" 'AskUserQuestion' && echo "Step 2: has AskUserQuestion"
    return 0
}

# chk_step4 <plan-file>
chk_step4() {
    local text n flat
    text=$(section "$1" '## Step 4: Seal the milestone')
    if [ -z "$text" ]; then
        echo 'no "## Step 4: Seal the milestone" section'
        return
    fi
    n=$(count_of "$text" 'AskUserQuestion')
    [ "$n" -eq 1 ] || echo "Step 4: $n AskUserQuestion lines, not 1"
    need "$text" "Step 4" 'Show one screen' '`Accept' '`Change`' 'retrospective' 'survive' 'cut' 'theme' 'pick' 'combine groups'
    flat=$(printf '%s\n' "$text" | tr '\n' ' ' | tr -s ' ')
    has "$flat" 'Do not change GitHub before the answer is `Accept`' ||
        echo "Step 4: does not say not to change GitHub before Accept"
}

# chk_add <plan-file>
chk_add() {
    local text
    text=$(section "$1" '## Add one issue to a sealed milestone')
    if [ -z "$text" ]; then
        echo 'no "## Add one issue to a sealed milestone" section'
        return
    fi
    need "$text" "Add section" '--add' 'no new gate' 'status:ready' 'milestone/<version>' 'WIP:'
    has "$text" 'gh issue close' && echo "Add section: has 'gh issue close'"
    has "$text" 'gh issue list' && echo "Add section: has 'gh issue list' (a gate query)"
    return 0
}

# chk_hint <plan-file>
chk_hint() {
    awk '
        NR == 1 && $0 != "---" { exit }
        NR > 1 && $0 == "---" { exit }
        $0 == "argument-hint: \"[<version>] [--add <N>]\"" { found = 1 }
        END { if (!found) print "no argument-hint: \"[<version>] [--add <N>]\" in the frontmatter" }
    ' "$1"
}

# chk_refs <plan-ref-file> <groom-file>
chk_refs() {
    local text
    if [ ! -r "$1" ]; then echo "cannot read $1"; return; fi
    if [ ! -r "$2" ]; then echo "cannot read $2"; return; fi
    text=$(cat "$1")
    need "$text" "references/plan.md" 'flow-unreleased-milestones' '--add' 'Accept' 'Change' 'AskUserQuestion'
    text=$(cat "$2")
    need "$text" "groom-backlog.md" '--add'
}

# --- The real files ---

for f in "$PLAN" "$PLAN_REF" "$GROOM"; do
    [ -r "$f" ] || fail "the test can read $f"
done

# run_real <label> <function> <args...>
run_real() {
    local label="$1" out
    shift
    out=$("$@")
    if [ -z "$out" ]; then pass "$label"; else fail "$label" "$out"; fi
}

run_real "plan-milestone.md has the quoted flow-unreleased-milestones call" chk_call "$PLAN"
run_real "the unreleased check is after the version check and before the first write" chk_order "$PLAN"
run_real "Step 0c stops while an earlier milestone is unreleased" chk_step0c "$PLAN"
run_real "Step 0a1 asks the version with a recommended option" chk_step0a1 "$PLAN"
run_real "no text exits 2 for a missing version" chk_no_exit2 "$PLAN"
run_real "Step 2 asks no question" chk_step2 "$PLAN"
run_real "Step 4 asks one question with Accept and Change" chk_step4 "$PLAN"
run_real "the add section runs no gate and closes no issue" chk_add "$PLAN"
run_real "the argument-hint names the version and --add" chk_hint "$PLAN"
run_real "plan.md and groom-backlog.md name the new behavior" chk_refs "$PLAN_REF" "$GROOM"

# --- Negative controls: each check must fail on a changed copy ---

# harness.sh removes $TMPROOT on exit.
TMPROOT=$(mktemp -d)

# mutate <name> <sed-script>
# Writes $TMPROOT/<name>.md, a copy of plan-milestone.md changed by
# <sed-script>. Prints the path.
mutate() {
    sed "$2" "$PLAN" > "$TMPROOT/$1.md"
    echo "$TMPROOT/$1.md"
}

# expect_fail <label> <pattern> <function> <args...>
# Passes when the check prints a line that matches <pattern>.
expect_fail() {
    local label="$1" pattern="$2" out
    shift 2
    out=$("$@")
    if printf '%s\n' "$out" | grep -qE "$pattern"; then
        pass "$label"
    else
        fail "$label" "check output: [$out]"
    fi
}

p=$(mutate no-call '/^flow-unreleased-milestones "<version>"$/d')
expect_fail "a missing Step 0c call fails the call check" 'no code line' chk_call "$p"
expect_fail "a missing Step 0c call fails the order check" 'no flow-unreleased-milestones' chk_order "$p"

p=$(mutate unquoted 's/^flow-unreleased-milestones "<version>"$/flow-unreleased-milestones <version>/')
expect_fail "an unquoted Step 0c call fails the call check" 'no code line' chk_call "$p"

p=$(mutate moved 's/^flow-unreleased-milestones "<version>"$/true/')
printf '\n```bash\nflow-unreleased-milestones "<version>"\n```\n' >> "$p"
expect_fail "a Step 0c call after the first write fails the order check" 'comes after a write command' chk_order "$p"

p=$(mutate before-check '/^## Step 0b/,/^## Step 0c/s/^flow-check-version-newer "<version>"$/true/')
expect_fail "a Step 0c call before the version check fails the order check" 'is not after flow-check-version-newer' chk_order "$p"

p=$(mutate no-tag-text 's/has no release tag/is open/')
expect_fail "Step 0c without 'has no release tag' fails" "no 'has no release tag'" chk_step0c "$p"

p=$(mutate go-on 's/^- \*\*Exit 0, one line or more\*\* — stop\./- **Exit 0, one line or more** — continue./')
expect_fail "Step 0c that continues on output lines fails" 'output-lines bullet does not say stop' chk_step0c "$p"

p=$(mutate exit1-go 's/^- \*\*Exit 1\*\* — a read failed\. Stop and/- **Exit 1** — a read failed. Go on and/')
expect_fail "Step 0c that continues on exit 1 fails" 'Exit 1 bullet does not say stop' chk_step0c "$p"

p=$(mutate no-ask-0a1 '/^## Step 0a1/,/^## Step 0b/s/AskUserQuestion/a question/g')
expect_fail "Step 0a1 with no AskUserQuestion fails" "Step 0a1: no 'AskUserQuestion'" chk_step0a1 "$p"

p=$(mutate no-rec '/^## Step 0a1/,/^## Step 0b/s/(Recommended)/(first)/')
expect_fail "Step 0a1 with no (Recommended) fails" "no '\(Recommended\)'" chk_step0a1 "$p"

p=$(mutate exit2 's/Do not stop with an$/Stop with an/')
expect_fail "Step 0a1 that exits 2 for a missing version fails" 'a missing version exits 2' chk_no_exit2 "$p"

p=$(mutate step2-ask '/^## Step 2/,/^## Step 3/s/^Draft the theme from the Step 1 signals\./Ask with AskUserQuestion for the theme. Draft the theme from the Step 1 signals./')
expect_fail "Step 2 with an AskUserQuestion fails" 'Step 2: has AskUserQuestion' chk_step2 "$p"

p=$(mutate step2-plain '/^## Step 2/,/^## Step 3/s/^Draft the theme from the Step 1 signals\./Ask for the theme as plain text. Draft the theme from the Step 1 signals./')
expect_fail "Step 2 with 'as plain text' fails" "Step 2: has 'as plain text'" chk_step2 "$p"

p=$(mutate step4-two '/^### Seal$/i\
Ask again with AskUserQuestion: "Close the cut issues?"
')
expect_fail "a second AskUserQuestion in Step 4 fails" 'Step 4: 2 AskUserQuestion lines' chk_step4 "$p"

p=$(mutate step4-no-accept 's/Do not change GitHub before the answer is `Accept`\./Change GitHub at once./')
expect_fail "Step 4 that changes GitHub before Accept fails" 'does not say not to change GitHub' chk_step4 "$p"

p=$(mutate step4-no-change '/^## Step 4/,/^## Step 5/s/`Change`/`Edit`/g')
expect_fail "Step 4 with no Change option fails" "Step 4: no '.Change.'" chk_step4 "$p"

p=$(mutate step4-no-combine '/^## Step 4/,/^## Step 5/s/combine groups/pairs/g')
expect_fail "Step 4 with no combine groups on the screen fails" "no 'combine groups'" chk_step4 "$p"

p=$(mutate add-close "\$a\\
gh issue close 1")
expect_fail "gh issue close in the add section fails" "has 'gh issue close'" chk_add "$p"

p=$(mutate add-gate 's/no new gate/a new gate/')
expect_fail "an add section with a new gate fails" "no 'no new gate'" chk_add "$p"

p=$(mutate hint 's/^argument-hint: .*/argument-hint: "<version>"/')
expect_fail "an old argument-hint fails" 'no argument-hint' chk_hint "$p"

# The reference checks run on changed copies of plan.md and groom-backlog.md.
sed 's/flow-unreleased-milestones/flow-other/g' "$PLAN_REF" > "$TMPROOT/plan-ref-changed.md"
expect_fail "plan.md with no flow-unreleased-milestones fails" "references/plan.md: no 'flow-unreleased-milestones'" \
    chk_refs "$TMPROOT/plan-ref-changed.md" "$GROOM"
sed 's/--add/--put/g' "$GROOM" > "$TMPROOT/groom-changed.md"
expect_fail "groom-backlog.md with no --add fails" "groom-backlog.md: no '--add'" \
    chk_refs "$PLAN_REF" "$TMPROOT/groom-changed.md"

harness_report
