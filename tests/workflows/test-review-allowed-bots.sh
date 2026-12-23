#!/bin/bash
#
# Tests the allowed_bots value of the Claude steps in claude-review.yml
# (issue #91). upstream-sync opens its PR as github-actions[bot], and
# claude-code-action stops a run for a bot that allowed_bots does not list.
# The input also keeps the token of the action out of .git/config (issue #65).
#   - The Claude step of each review job lists github-actions[bot] and no
#     other bot.
#   - No allowed_bots value has '*'.
#   - The job if: of pr-to-milestone-review has the Dependabot condition.
#   - upstream-sync.yml opens its PR with github.token, so the actor is
#     github-actions[bot] (issue #127).
#   - docs/ci-workflows.md names the bot in its "Bot actors" section.
# Then each check except the step count runs on a changed copy, to prove
# that it can fail.
#
# The test cannot check how GitHub Actions runs the workflow. The run in
# unibrain1/devkit-sandbox checks that.
#
# WORKFLOW_DIR points the test at a copy of .github/workflows.
#
# Usage: bash tests/workflows/test-review-allowed-bots.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
WORKFLOW_DIR="${WORKFLOW_DIR:-$REAL_REPO/.github/workflows}"
REVIEW="$WORKFLOW_DIR/claude-review.yml"
SYNC="$WORKFLOW_DIR/upstream-sync.yml"
DOCS="$REAL_REPO/docs/ci-workflows.md"

TMPROOT="$(mktemp -d)"

for f_ in "$REVIEW" "$SYNC"; do
    if [ ! -f "$f_" ]; then
        fail "$(basename "$f_") exists" "missing: $f_"
        harness_report
    fi
done

# check_bots <review workflow> <sync workflow> <docs>: prints one "FAIL <label>" or "PASS <label>"
# line for each check. Ruby parses the YAML, so a comment or a string in a
# prompt cannot satisfy a check.
check_bots() {
    # shellcheck disable=SC2016 # Ruby code, not shell: nothing expands
    ruby -ryaml -e '
        wf = YAML.safe_load(File.read(ARGV[0]), aliases: true)
        sync = YAML.safe_load(File.read(ARGV[1]), aliases: true)
        docs = File.read(ARGV[2])
        jobs = wf["jobs"] || {}
        def claude_steps(job)
          (job && job["steps"] || []).select { |s| s["uses"].to_s.start_with?("anthropics/claude-code-action@") }
        end
        def say(ok, label) puts "#{ok ? "PASS" : "FAIL"} #{label}" end

        %w[pr-to-milestone-review milestone-review comment-deep-review].each do |name|
          steps = claude_steps(jobs[name])
          say(steps.size == 1, "#{name} has one Claude step")
          vals = steps.map { |s| (s["with"] || {})["allowed_bots"] }
          say(vals == ["github-actions[bot]"], "#{name}: allowed_bots is github-actions[bot] only (found: #{vals.inspect})")
        end

        all = jobs.values.flat_map { |j| claude_steps(j) }.map { |s| (s["with"] || {})["allowed_bots"].to_s }
        say(all.none? { |v| v.include?("*") }, "no allowed_bots value has *")

        cond = (jobs["pr-to-milestone-review"] || {})["if"].to_s
        say(cond.include?("github.actor != \x27dependabot[bot]\x27"), "pr-to-milestone-review: job if: has the Dependabot condition")

        opens = (sync["jobs"] || {}).values.flat_map { |j| j["steps"] || [] }.select { |st| st["run"].to_s.include?("gh pr create") }
        tokens = opens.map { |st| (st["env"] || {})["GH_TOKEN"] }
        say(!tokens.empty? && tokens.all? { |t| t == "${{ github.token }}" }, "upstream-sync.yml: gh pr create runs with github.token (found: #{tokens.inspect})")

        sect = docs[/^### Bot actors\n(.*?)(?=^#)/m, 1].to_s
        say(sect.include?("`github-actions[bot]`"), "docs/ci-workflows.md: Bot actors names github-actions[bot]")
    ' "$1" "$2" "$3"
}

# report_checks <prefix> <output>: turns check_bots lines into pass/fail.
report_checks() {
    local prefix="$1" line
    while IFS= read -r line; do
        case "$line" in
            "PASS "*) pass "$prefix${line#PASS }" ;;
            "FAIL "*) fail "$prefix${line#FAIL }" ;;
            *) fail "${prefix}unexpected output" "$line" ;;
        esac
    done <<EOF
$2
EOF
}

out=$(check_bots "$REVIEW" "$SYNC" "$DOCS" 2>&1)
report_checks "" "$out"

# must_fail <label> <review workflow> <sync workflow> <docs> <check text>:
# the named check must fail on the changed copy.
must_fail() {
    local o
    o=$(check_bots "$2" "$3" "$4" 2>&1)
    if printf '%s\n' "$o" | grep -F "FAIL $5" > /dev/null; then
        pass "can fail: $1"
    else
        fail "can fail: $1" "the check '$5' did not fail on the changed copy"
    fi
}

# change_bots <n> <value>: prints the review workflow with <value> in the
# n-th allowed_bots line. With no value, the line is removed.
change_bots() {
    awk -v want="$1" -v value="$2" '
        /^          allowed_bots:/ && ++n == want {
            if (value == "") next
            print "          allowed_bots: \"" value "\""
            next
        }
        { print }
    ' "$REVIEW"
}

# The jobs, in the order of the file.
n=0
for job in pr-to-milestone-review milestone-review comment-deep-review; do
    n=$((n + 1))
    want="$job: allowed_bots is github-actions[bot] only"
    change_bots "$n" "" > "$TMPROOT/none.yml"
    must_fail "no allowed_bots in $job" "$TMPROOT/none.yml" "$SYNC" "$DOCS" "$want"
    change_bots "$n" "github-actions[bot],renovate[bot]" > "$TMPROOT/two.yml"
    must_fail "a second bot in $job" "$TMPROOT/two.yml" "$SYNC" "$DOCS" "$want"
    change_bots "$n" "*" > "$TMPROOT/star.yml"
    must_fail "allowed_bots '*' in $job" "$TMPROOT/star.yml" "$SYNC" "$DOCS" "no allowed_bots value has *"
done

grep -v -F "github.actor != 'dependabot[bot]'" "$REVIEW" > "$TMPROOT/nodep.yml"
must_fail "no Dependabot skip" "$TMPROOT/nodep.yml" "$SYNC" "$DOCS" "pr-to-milestone-review: job if: has the Dependabot condition"

# shellcheck disable=SC2016 # the expression is literal workflow text
sed 's/GH_TOKEN: ${{ github.token }}/GH_TOKEN: ${{ secrets.SYNC_PAT }}/' "$SYNC" > "$TMPROOT/pat.yml"
must_fail "a PAT in upstream-sync" "$REVIEW" "$TMPROOT/pat.yml" "$DOCS" "upstream-sync.yml: gh pr create runs with github.token"

# shellcheck disable=SC2016 # the backticks are literal Markdown
sed 's/`github-actions\[bot\]`/`some-bot`/g' "$DOCS" > "$TMPROOT/docs.md"
must_fail "docs without the bot" "$REVIEW" "$SYNC" "$TMPROOT/docs.md" "docs/ci-workflows.md: Bot actors names github-actions[bot]"

harness_report
