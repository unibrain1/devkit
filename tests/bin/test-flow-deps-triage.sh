#!/usr/bin/env bash
#
# Tests for plugins/flow/bin/flow-deps-triage: it lists the open Dependabot
# PRs and alerts of all repos of an owner, groups the PRs by unique bump,
# and sets a bucket for each PR, bump, and alert. It also lists the open PRs
# with the devkit-pin label from the account of the user.
#
# The shared gh stub (tests/lib/gh-stub.sh) goes first on PATH, so there is
# no network call and no real gh. Its STUB_EXTRA hook answers the calls that
# the shared stub does not know: gh search prs, gh repo list, the alert API,
# and gh pr view with a number. The hook reads fixture files in $FIX.
#
# Usage: bash tests/bin/test-flow-deps-triage.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"
# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/gh-stub.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-deps-triage"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1
STUBDIR="$TMPROOT/bin"
gh_stub_install "$STUBDIR" || exit 1
FIX="$TMPROOT/fix"
mkdir -p "$FIX"
STUB_LOG="$TMPROOT/gh.log"
STUB_EXTRA="$TMPROOT/extra.sh"
export STUB_LOG STUB_EXTRA FIX
# A value from the developer's own settings would change the result of the
# default-owner tests.
unset FLOW_DEPS_OWNERS

# The hook. A fixture file name is the call type and the owner, or the
# call type and the repo with "/" as "_" (pr- and alerts- files).
# Exit 3 hands a call that it does not know back to the shared stub.
cat > "$STUB_EXTRA" <<'EXTRA'
#!/bin/bash
filter=""
merged=0
label=""
owner=""
repo=""
pos=()
while [ $# -gt 0 ]; do
    case "$1" in
        --jq|-q) filter="$2"; shift ;;
        --owner) owner="$2"; shift ;;
        -R|--repo) repo="$2"; shift ;;
        --merged) merged=1 ;;
        --label) label="$2"; shift ;;
        --author|--state|--json|-L|--limit|--merged-at) shift ;;
        -*) ;;
        *) pos+=("$1") ;;
    esac
    shift
done
emit() {
    [ -f "$1" ] || { echo "stub: no fixture $1" >&2; exit 1; }
    if [ -n "$filter" ]; then jq -r "$filter" "$1"; else cat "$1"; fi
}
case "${pos[0]:-} ${pos[1]:-}" in
    "search prs")
        if [ "$merged" = 1 ]; then
            emit "$FIX/merged-$owner.json"
        elif [ -n "$label" ]; then
            [ "${STUB_FAIL_LABEL_SEARCH:-0}" = 1 ] && { echo "stub: label search failed" >&2; exit 1; }
            emit "$FIX/label-$owner.json"
        else
            [ "${STUB_FAIL_SEARCH:-0}" = 1 ] && { echo "stub: search failed" >&2; exit 1; }
            emit "$FIX/open-$owner.json"
        fi
        exit 0
        ;;
    "repo list") emit "$FIX/repos-${pos[2]}.json"; exit 0 ;;
    "pr view")
        [ "${STUB_FAIL_PR_VIEW:-0}" = 1 ] && { echo "stub: pr view failed" >&2; exit 1; }
        echo "hint: a gh hint on stderr" >&2
        [ "${STUB_BAD_PR_JSON:-0}" = 1 ] && { echo "not json"; exit 0; }
        emit "$FIX/pr-${repo//\//_}-${pos[2]}.json"
        exit 0
        ;;
esac
if [ "${pos[0]:-}" = api ]; then
    case "${pos[1]:-}" in
        repos/*/dependabot/alerts*)
            r="${pos[1]#repos/}"
            r="${r%/dependabot/alerts*}"
            if [ "${STUB_ALERT_AUTH_FAIL:-0}" = 1 ]; then
                echo "gh: Bad credentials (HTTP 401)" >&2
                exit 1
            fi
            if [ "${STUB_ALERT_RATE_LIMIT:-0}" = 1 ]; then
                echo "gh: API rate limit exceeded for user ID 1. (HTTP 403)" >&2
                exit 1
            fi
            if [ "$r" = example-org/delta ]; then
                echo "gh: Not Found (HTTP 404)" >&2
                exit 1
            fi
            if [ ! -f "$FIX/alerts-${r//\//_}.json" ]; then
                echo "gh: Dependabot alerts are disabled for this repository. (HTTP 403)" >&2
                exit 1
            fi
            emit "$FIX/alerts-${r//\//_}.json"
            exit 0
            ;;
    esac
fi
exit 3
EXTRA
chmod +x "$STUB_EXTRA"

# Fixtures. Owner example-org has four repos. gamma has no alert fixture,
# so its alert call fails with HTTP 403 (alerts off). delta gives HTTP 404.
cat > "$FIX/repos-example-org.json" <<'EOF'
[{"nameWithOwner":"example-org/alpha"},{"nameWithOwner":"example-org/beta"},{"nameWithOwner":"example-org/gamma"},{"nameWithOwner":"example-org/delta"}]
EOF
cat > "$FIX/open-example-org.json" <<'EOF'
[
 {"repository":{"nameWithOwner":"example-org/alpha"},"number":1,"title":"bump the actions group with 2 updates","url":"https://example.test/alpha/1"},
 {"repository":{"nameWithOwner":"example-org/beta"},"number":2,"title":"bump actions/setup-node from 7.1.0 to 7.2.0","url":"https://example.test/beta/2"},
 {"repository":{"nameWithOwner":"example-org/beta"},"number":3,"title":"bump lodash from 4.17.20 to 4.17.21 in /web","url":"https://example.test/beta/3"},
 {"repository":{"nameWithOwner":"example-org/alpha"},"number":4,"title":"bump the misc group","url":"https://example.test/alpha/4"},
 {"repository":{"nameWithOwner":"example-org/alpha"},"number":5,"title":"bump left-pad from 1.0.0 to 1.0.1","url":"https://example.test/alpha/5"}
]
EOF
cat > "$FIX/merged-example-org.json" <<'EOF'
[{"repository":{"nameWithOwner":"example-org/alpha"},"number":9,"title":"bump chalk from 5.0.0 to 5.0.1","url":"https://example.test/alpha/9"}]
EOF
# The label search: alpha#6 only has the label. alpha#5 is also in the
# Dependabot list, so it must show once.
cat > "$FIX/label-example-org.json" <<'EOF'
[
 {"repository":{"nameWithOwner":"example-org/alpha"},"number":5,"title":"bump left-pad from 1.0.0 to 1.0.1","url":"https://example.test/alpha/5"},
 {"repository":{"nameWithOwner":"example-org/alpha"},"number":6,"title":"chore(ci): bump devkit pin to v1.2.0","url":"https://example.test/alpha/6"}
]
EOF
# alpha#6: a pin bump PR from a person, with a passing check.
jq -n '{body: "Moves the devkit pin to v1.2.0.", headRefOid: "sha6", mergeable: "MERGEABLE",
  statusCheckRollup: [{__typename: "CheckRun", name: "lint", status: "COMPLETED", conclusion: "SUCCESS"}]}' \
    > "$FIX/pr-example-org_alpha-6.json"
# alpha#1: a grouped body, a passing check run.
jq -n '{body: "Bumps the actions group with 2 updates.\r\n\r\nUpdates `actions/setup-node` from 7.1.0 to 7.2.0\r\n- [Release notes](https://example.test)\r\n\r\nUpdates `anthropics/claude-code-action` from 1.0.290 to 1.0.296\r\n<details>\r\n<summary>Release notes</summary>\r\nBumps [evil-pkg](https://example.test/e) from 1.0.0 to 9.9.9.\r\nUpdates `other-pkg` from 1.0.0 to 2.0.0\r\n</details>\r\n",
  headRefOid: "sha1", mergeable: "MERGEABLE",
  statusCheckRollup: [{__typename: "CheckRun", name: "lint", status: "COMPLETED", conclusion: "SUCCESS"}]}' \
    > "$FIX/pr-example-org_alpha-1.json"
# beta#2: the same setup-node bump in a single-PR body, with a conflict.
jq -n '{body: "Bumps [actions/setup-node](https://example.test/setup-node) from 7.1.0 to 7.2.0.\n<details>",
  headRefOid: "sha2", mergeable: "CONFLICTING",
  statusCheckRollup: [{__typename: "CheckRun", name: "build", status: "IN_PROGRESS", conclusion: null}]}' \
    > "$FIX/pr-example-org_beta-2.json"
# beta#3: a failed check run. An alert in beta is on lodash.
jq -n '{body: "Bumps [lodash](https://example.test/lodash) from 4.17.20 to 4.17.21 in /web.\n",
  headRefOid: "sha3", mergeable: "MERGEABLE",
  statusCheckRollup: [{__typename: "CheckRun", name: "test", status: "COMPLETED", conclusion: "FAILURE"}]}' \
    > "$FIX/pr-example-org_beta-3.json"
# alpha#4: no bump line, a pending status context.
jq -n '{body: "Dependabot changed this PR.", headRefOid: "sha4", mergeable: "UNKNOWN",
  statusCheckRollup: [{__typename: "StatusContext", context: "ci/legacy", state: "PENDING"}]}' \
    > "$FIX/pr-example-org_alpha-4.json"
# alpha#5: a failed status context, no check run.
jq -n '{body: "Bumps [left-pad](https://example.test/lp) from 1.0.0 to 1.0.1.", headRefOid: "sha5", mergeable: "MERGEABLE",
  statusCheckRollup: [{__typename: "StatusContext", context: "ci/legacy", state: "ERROR"},
    {__typename: "StatusContext", context: "ci/deploy", state: "EXPECTED"}]}' \
    > "$FIX/pr-example-org_alpha-5.json"
cat > "$FIX/alerts-example-org_alpha.json" <<'EOF'
[{"dependency":{"package":{"name":"minimist"}},"security_advisory":{"severity":"high"},"security_vulnerability":{"first_patched_version":null},"html_url":"https://example.test/alpha/alert/1"},
 {"dependency":{"package":{"name":"qs"}},"security_advisory":{"severity":"medium"},"security_vulnerability":{"first_patched_version":{"identifier":"6.10.3"}},"html_url":"https://example.test/alpha/alert/2"}]
EOF
cat > "$FIX/alerts-example-org_beta.json" <<'EOF'
[{"dependency":{"package":{"name":"lodash"}},"security_advisory":{"severity":"critical"},"security_vulnerability":{"first_patched_version":{"identifier":"4.17.21"}},"html_url":"https://example.test/beta/alert/1"},
 {"dependency":{"package":{"name":"anthropics/claude-code-action"}},"security_advisory":{"severity":"low"},"security_vulnerability":{"first_patched_version":{"identifier":"1.0.296"}},"html_url":"https://example.test/beta/alert/2"}]
EOF
# A second owner with nothing open.
echo '[]' > "$FIX/repos-other-org.json"
echo '[]' > "$FIX/open-other-org.json"
echo '[]' > "$FIX/label-other-org.json"
echo '[]' > "$FIX/merged-other-org.json"

run() {
    PATH="$STUBDIR:$PATH" "$SCRIPT" "$@"
}

# check <label> <jq filter that must give true>
check() {
    local label="$1" filter="$2" got
    got="$(jq -r "$filter" "$TMPROOT/out.json" 2>&1)"
    if [ "$got" = "true" ]; then
        pass "$label"
    else
        fail "$label" "filter: $filter" "got: $got"
    fi
}

: > "$STUB_LOG"
run example-org > "$TMPROOT/out.json" 2> "$TMPROOT/err.txt"
status=$?
if [ "$status" -eq 0 ] && jq -e 'has("bumps") and has("prs") and has("alerts") and has("merged") and has("alerts_unavailable")' "$TMPROOT/out.json" >/dev/null; then
    pass "1: exit 0, one JSON object with bumps, prs, alerts, merged, alerts_unavailable"
else
    fail "1: exit 0, one JSON object with bumps, prs, alerts, merged, alerts_unavailable" "exit: $status" "stderr: $(cat "$TMPROOT/err.txt")"
fi
if grep -q 'hint' "$TMPROOT/err.txt"; then
    fail "the gh hint of a good pr view call does not reach stderr" "stderr: $(cat "$TMPROOT/err.txt")"
else
    pass "the gh hint of a good pr view call does not reach stderr"
fi

check "2: the same bump in two repos is one entry with two PRs" \
    '[.bumps[] | select(.key == "actions/setup-node 7.1.0→7.2.0")] | length == 1 and (.[0].prs == ["example-org/alpha#1", "example-org/beta#2"])'
check "3: a grouped body gives two bumps, and a bump line inside <details> is not one" \
    '[.prs[] | select(.number == 1) | .bumps[]] == ["actions/setup-node 7.1.0→7.2.0", "anthropics/claude-code-action 1.0.290→1.0.296"]'
check "4: a single body with a trailing period and a directory gives one bump" \
    '[.prs[] | select(.number == 3) | .bumps[]] == ["lodash 4.17.20→4.17.21"]'
check "5: a body with no bump line gives one bump keyed by repo#N and title" \
    '[.bumps[] | select(.key == "example-org/alpha#4: bump the misc group")] | length == 1 and .[0].from == null'
check "6: a merge conflict is blocked" \
    '.prs[] | select(.number == 2) | .bucket == "blocked" and .reason == "merge conflict"'
check "7a: a failed check run is blocked, with its name" \
    '.prs[] | select(.number == 3) | .bucket == "blocked" and .reason == "failed check: test"'
check "7b: a failed status context is blocked, with its context" \
    '.prs[] | select(.number == 5) | .bucket == "blocked" and .reason == "failed check: ci/legacy"'
check "8a: passing checks need a decision" \
    '.prs[] | select(.number == 1) | .bucket == "needs decision" and .reason == ""'
check "8b: a pending status needs a decision" \
    '.prs[] | select(.number == 4) | .bucket == "needs decision"'
check "8c: a bump takes the worst bucket of its PRs" \
    '(.bumps[] | select(.key == "actions/setup-node 7.1.0→7.2.0") | .bucket == "blocked")
     and (.bumps[] | select(.key == "anthropics/claude-code-action 1.0.290→1.0.296") | .bucket == "needs decision")'
check "8e: a pending check sets pending, a finished one does not" \
    '(.prs[] | select(.number == 4) | .pending == true) and (.prs[] | select(.number == 1) | .pending == false)'
check "8f: an in-progress check run and an EXPECTED status set pending" \
    '(.prs[] | select(.number == 2) | .pending == true) and (.prs[] | select(.number == 5) | .pending == true)'
check "8d: each PR keeps its head SHA and URL" \
    '.prs[] | select(.number == 2) | .head_sha == "sha2" and .url == "https://example.test/beta/2"'
check "9: a merged PR is in merged" \
    '.merged == [{"repo": "example-org/alpha", "number": 9, "url": "https://example.test/alpha/9", "title": "bump chalk from 5.0.0 to 5.0.1"}]'
check "10a: an alert with no patched version is blocked" \
    '.alerts[] | select(.package == "minimist") | .bucket == "blocked" and .severity == "high"'
check "10b: an alert with a patched version needs a decision" \
    '.alerts[] | select(.package == "qs") | .bucket == "needs decision" and .patched == "6.10.3"'
check "10c: an alert on a bumped package attaches to that bump, not to alerts" \
    '([.alerts[] | select(.package == "lodash")] | length == 0)
     and (.bumps[] | select(.key == "lodash 4.17.20→4.17.21") | .alerts[0].severity == "critical")'
check "10d: an alert does not attach to a bump of the same package in another repo" \
    '([.bumps[] | select(.name == "anthropics/claude-code-action") | .alerts[]] | length == 0)
     and ([.alerts[] | select(.package == "anthropics/claude-code-action" and .repo == "example-org/beta")] | length == 1)'
check "11: an alert call with HTTP 403 or 404 puts the repo in alerts_unavailable" \
    '.alerts_unavailable == ["example-org/gamma", "example-org/delta"]'

if grep -q '^search prs --author app/dependabot --state open --owner example-org' "$STUB_LOG" \
    && grep -qE '^search prs --author app/dependabot --merged --merged-at >=[0-9]{4}-[0-9]{2}-[0-9]{2} --owner example-org' "$STUB_LOG"; then
    pass "the open and merged searches use the owner and a date"
else
    fail "the open and merged searches use the owner and a date" "log: $(cat "$STUB_LOG")"
fi
if [ "$(grep -c -- '--archived=false' "$STUB_LOG")" -eq 3 ] && grep -q '^repo list example-org --no-archived' "$STUB_LOG"; then
    pass "archived repos are left out of both searches and the repo list"
else
    fail "archived repos are left out of both searches and the repo list" "log: $(cat "$STUB_LOG")"
fi
if grep -q '^search prs --label devkit-pin --author @me --state open --owner example-org' "$STUB_LOG" \
    && [ "$(grep -c '^search prs --label devkit-pin' "$STUB_LOG")" -eq 1 ]; then
    pass "18: one devkit-pin label search for each owner"
else
    fail "18: one devkit-pin label search for each owner" "log: $(cat "$STUB_LOG")"
fi
check "18b: a PR with only the label shows in prs" \
    '[.prs[] | select(.number == 6)] | length == 1 and .[0].bucket == "needs decision"'
check "18c: a PR in both lists shows once" \
    '[.prs[] | select(.number == 5)] | length == 1'
if [ "$(grep -c '^pr view' "$STUB_LOG")" -eq 6 ]; then
    pass "one pr view call for each open PR, a PR in both lists once"
else
    fail "one pr view call for each open PR, a PR in both lists once" "log: $(cat "$STUB_LOG")"
fi

# --since sets the merged date.
: > "$STUB_LOG"
want_date="$(jq -rn '(now - 3 * 86400) | strftime("%Y-%m-%d")')"
run --since 3 example-org > /dev/null 2>&1
if grep -qF -- "--merged-at >=$want_date" "$STUB_LOG"; then
    pass "--since 3 searches merged PRs from 3 days ago"
else
    fail "--since 3 searches merged PRs from 3 days ago" "want: >=$want_date" "log: $(grep merged "$STUB_LOG")"
fi

# 12: a failed search exits 1 and names the call.
err="$(STUB_FAIL_SEARCH=1 run example-org 2>&1 >/dev/null)"
status=$?
if [ "$status" -eq 1 ] && [[ "$err" == *"gh search prs (open) failed for owner example-org"* ]]; then
    pass "12: a failed search exits 1 and names the call"
else
    fail "12: a failed search exits 1 and names the call" "exit: $status" "stderr: $err"
fi
err="$(STUB_FAIL_LABEL_SEARCH=1 run example-org 2>&1 >/dev/null)"
status=$?
if [ "$status" -eq 1 ] && [[ "$err" == *"gh search prs (devkit-pin) failed for owner example-org"* ]]; then
    pass "18d: a failed label search exits 1 and names the call"
else
    fail "18d: a failed label search exits 1 and names the call" "exit: $status" "stderr: $err"
fi
err="$(STUB_FAIL_PR_VIEW=1 run example-org 2>&1 >/dev/null)"
status=$?
if [ "$status" -eq 1 ] && [[ "$err" == *"gh pr view failed for example-org/alpha#1"* ]] && [[ "$err" == *"stub: pr view failed"* ]]; then
    pass "12b: a failed pr view exits 1 and shows the gh error"
else
    fail "12b: a failed pr view exits 1 and shows the gh error" "exit: $status" "stderr: $err"
fi

# 18e: two devkit-pin PRs in two repos, with the body that flow-devkit-pins
# writes, are one bump with both PRs. Owner pin-org has its own fixtures.
echo '[{"nameWithOwner":"pin-org/one"},{"nameWithOwner":"pin-org/two"}]' > "$FIX/repos-pin-org.json"
echo '[]' > "$FIX/open-pin-org.json"
echo '[]' > "$FIX/merged-pin-org.json"
cat > "$FIX/label-pin-org.json" <<'EOF'
[
 {"repository":{"nameWithOwner":"pin-org/one"},"number":7,"title":"Bump the devkit pin to v1.10.0","url":"https://example.test/one/7"},
 {"repository":{"nameWithOwner":"pin-org/two"},"number":8,"title":"Bump the devkit pin to v1.10.0","url":"https://example.test/two/8"}
]
EOF
for r in one:7 two:8; do
    jq -n '{body: "Bumps [unibrain1/devkit](https://github.com/unibrain1/devkit) from v1.9.1 to v1.10.0.\n\nFiles:\n- `.github/workflows/review.yml`\n",
      headRefOid: "shapin", mergeable: "MERGEABLE",
      statusCheckRollup: [{__typename: "CheckRun", name: "lint", status: "COMPLETED", conclusion: "SUCCESS"}]}' \
        > "$FIX/pr-pin-org_${r%%:*}-${r##*:}.json"
done
run pin-org > "$TMPROOT/out.json" 2> "$TMPROOT/err.txt"
check "18e: two devkit-pin PRs with the written body are one bump with both PRs" \
    '[.bumps[] | select(.name == "unibrain1/devkit")] | length == 1 and (.[0].from == "v1.9.1") and (.[0].to == "v1.10.0") and (.[0].prs == ["pin-org/one#7", "pin-org/two#8"])'

# 11b: any other alert failure (here HTTP 401) stops the run.
err="$(STUB_ALERT_AUTH_FAIL=1 run example-org 2>&1 >/dev/null)"
status=$?
if [ "$status" -eq 1 ] && [[ "$err" == *"Bad credentials (HTTP 401)"* ]] && [[ "$err" == *"gh api failed for the alerts of example-org/alpha"* ]]; then
    pass "11b: an alert failure that is not 403 or 404 exits 1 with the gh error"
else
    fail "11b: an alert failure that is not 403 or 404 exits 1 with the gh error" "exit: $status" "stderr: $err"
fi

# 11c: a rate limit is also HTTP 403, but it stops the run.
err="$(STUB_ALERT_RATE_LIMIT=1 run example-org 2>&1 >/dev/null)"
status=$?
if [ "$status" -eq 1 ] && [[ "$err" == *"API rate limit exceeded"* ]]; then
    pass "11c: a rate-limit HTTP 403 exits 1, not alerts_unavailable"
else
    fail "11c: a rate-limit HTTP 403 exits 1, not alerts_unavailable" "exit: $status" "stderr: $err"
fi

# 12c: a jq failure exits 1, the documented code, with a message.
err="$(STUB_BAD_PR_JSON=1 run example-org 2>&1 >/dev/null)"
status=$?
if [ "$status" -eq 1 ] && [[ "$err" == *"a command failed at line"* ]]; then
    pass "12c: a jq failure exits 1 with a message"
else
    fail "12c: a jq failure exits 1 with a message" "exit: $status" "stderr: $err"
fi

# 13: usage errors.
for args in "--since" "--since x example-org" "--since -1" "--nope"; do
    # shellcheck disable=SC2086 # split on purpose
    run $args > /dev/null 2>&1
    status=$?
    if [ "$status" -eq 2 ]; then
        pass "13: '$args' exits 2"
    else
        fail "13: '$args' exits 2" "exit: $status"
    fi
done

# 14: no owner argument: the owner of the current repo.
: > "$STUB_LOG"
STUB_REPO="example-org/alpha" run > /dev/null 2>&1
if grep -q '^repo view' "$STUB_LOG" && grep -q -- '--owner example-org' "$STUB_LOG"; then
    pass "14: with no owner, the owner comes from flow-repo"
else
    fail "14: with no owner, the owner comes from flow-repo" "log: $(cat "$STUB_LOG")"
fi
STUB_GH_FAIL_REPO_VIEW=1 run > /dev/null 2>&1
status=$?
if [ "$status" -eq 1 ]; then
    pass "14b: flow-repo fails: exit 1"
else
    fail "14b: flow-repo fails: exit 1" "exit: $status"
fi

# 14c: an owner with nothing open: exit 0 and empty lists.
run other-org > "$TMPROOT/out.json" 2>/dev/null
status=$?
if [ "$status" -eq 0 ]; then
    pass "14c: an owner with nothing open exits 0"
else
    fail "14c: an owner with nothing open exits 0" "exit: $status"
fi
check "14d: an owner with nothing open gives empty lists" \
    '[.bumps, .prs, .alerts, .merged, .alerts_unavailable] == [[], [], [], [], []]'

# 15: two owners: both are searched.
: > "$STUB_LOG"
run example-org other-org > "$TMPROOT/out.json" 2>/dev/null
if grep -q -- '--state open --owner example-org' "$STUB_LOG" && grep -q -- '--state open --owner other-org' "$STUB_LOG" \
    && grep -q '^repo list other-org' "$STUB_LOG"; then
    pass "15: two owners: both are searched"
else
    fail "15: two owners: both are searched" "log: $(cat "$STUB_LOG")"
fi
check "15b: the PRs of both owners are in one output" '.prs | length == 6'

# 17: no owner argument, FLOW_DEPS_OWNERS set: each owner in the variable.
: > "$STUB_LOG"
FLOW_DEPS_OWNERS="example-org other-org" run > /dev/null 2>&1
status=$?
if [ "$status" -eq 0 ] && grep -q -- '--state open --owner example-org' "$STUB_LOG" \
    && grep -q -- '--state open --owner other-org' "$STUB_LOG" && ! grep -q '^repo view' "$STUB_LOG"; then
    pass "17: FLOW_DEPS_OWNERS: each owner is searched, and flow-repo is not used"
else
    fail "17: FLOW_DEPS_OWNERS: each owner is searched, and flow-repo is not used" "exit: $status" "log: $(cat "$STUB_LOG")"
fi
: > "$STUB_LOG"
FLOW_DEPS_OWNERS="other-org" run --since 3 > /dev/null 2>&1
if grep -q -- '--state open --owner other-org' "$STUB_LOG" && ! grep -q '^repo view' "$STUB_LOG"; then
    pass "17b: --since with no owner keeps FLOW_DEPS_OWNERS"
else
    fail "17b: --since with no owner keeps FLOW_DEPS_OWNERS" "log: $(cat "$STUB_LOG")"
fi
: > "$STUB_LOG"
FLOW_DEPS_OWNERS="example-org" run other-org > /dev/null 2>&1
if grep -q -- '--state open --owner other-org' "$STUB_LOG" && ! grep -q 'example-org' "$STUB_LOG"; then
    pass "17c: an owner argument replaces FLOW_DEPS_OWNERS"
else
    fail "17c: an owner argument replaces FLOW_DEPS_OWNERS" "log: $(cat "$STUB_LOG")"
fi
: > "$STUB_LOG"
FLOW_DEPS_OWNERS="  " STUB_REPO="other-org/alpha" run > /dev/null 2>&1
if grep -q '^repo view' "$STUB_LOG" && grep -q -- '--state open --owner other-org' "$STUB_LOG"; then
    pass "17d: FLOW_DEPS_OWNERS with only spaces: the owner comes from flow-repo"
else
    fail "17d: FLOW_DEPS_OWNERS with only spaces: the owner comes from flow-repo" "log: $(cat "$STUB_LOG")"
fi
header="$(awk '/^#/ { print; next } { exit }' "$SCRIPT")"
if [[ "$header" == *FLOW_DEPS_OWNERS* ]] && [[ "$header" == *'~/.claude/settings.json'* ]]; then
    pass "17e: the header says how to set FLOW_DEPS_OWNERS"
else
    fail "17e: the header says how to set FLOW_DEPS_OWNERS" "header: $header"
fi

# 16: every gh call went to the stub. The stub logs each call, and the
# script makes no call that the stub does not answer.
if ! grep -qvE '^(search prs|repo list|repo view|pr view|api --paginate repos/[^ ]+/dependabot/alerts)' "$STUB_LOG"; then
    pass "16: each gh call is one the stub answers, so no real gh runs"
else
    fail "16: each gh call is one the stub answers, so no real gh runs" "log: $(cat "$STUB_LOG")"
fi

harness_report
