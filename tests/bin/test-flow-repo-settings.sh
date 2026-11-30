#!/bin/bash
#
# Tests for plugins/flow/bin/flow-repo-settings: it reports the secret, the
# security settings, and the branch protection, and it applies only what is
# missing. It never shows the token.
#
# HERMETIC: a throwaway git repo, the shared gh stub, and a stub op. The
# STUB_EXTRA hook fakes the gh calls that the shared stub has no route for.
#
# Usage: bash tests/bin/test-flow-repo-settings.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"
# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/gh-stub.sh"

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-repo-settings"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1
gh_stub_install "$TMPROOT/bin"
export PATH="$TMPROOT/bin:$PATH"
export STUB_REPO="example-org/example-repo"
export STUB_LOG="$TMPROOT/gh.log"

REPO="$TMPROOT/repo"
git init -q "$REPO" >/dev/null 2>&1
cd "$REPO" || exit 1

# Fixtures that the extra hook reads. Each scenario sets them again.
export SECRETS_FILE="$TMPROOT/secrets.txt"   # secret names, one per line
export SEC_JSON="$TMPROOT/repo.json"         # gh api repos/<repo>
export PROT_JSON="$TMPROOT/protection.json"  # absent: HTTP 404
export WRITE_DIR="$TMPROOT/writes"           # PATCH/PUT/POST bodies
export SECRET_IN="$TMPROOT/secret-in.txt"    # stdin of gh secret set
export WRITE_RC=0

cat > "$TMPROOT/extra" <<'XTRA'
#!/bin/bash
# Run the --jq filter of the call on JSON from stdin, as real gh does.
filter=""
args=("$@")
i=0
while [ "$i" -lt "${#args[@]}" ]; do
    if [ "${args[$i]}" = "--jq" ]; then filter="${args[$((i + 1))]}"; fi
    i=$((i + 1))
done
emit() { if [ -n "$filter" ]; then jq -r "$filter"; else cat; fi; }

case "$1 $2" in
    "repo view")
        case "$*" in
            *defaultBranchRef*)
                jq -cn --arg b "${DEFAULT_BRANCH:-main}" '{defaultBranchRef: {name: $b}}' | emit
                exit 0
                ;;
        esac
        exit 3
        ;;
    "secret list")
        jq -R -s 'split("\n") | map(select(length > 0) | {name: .})' < "$SECRETS_FILE" | emit
        exit 0
        ;;
    "secret set")
        cat > "$SECRET_IN"
        exit "${SECRET_SET_RC:-0}"
        ;;
esac

[ "$1" = "api" ] || exit 3
case "$*" in
    *" -X "*)
        mkdir -p "$WRITE_DIR"
        n=1
        while [ -e "$WRITE_DIR/$n.json" ]; do n=$((n + 1)); done
        cat > "$WRITE_DIR/$n.json"
        exit "$WRITE_RC"
        ;;
    *"/protection"*)
        if [ "${PROT_FAIL:-0}" = "1" ]; then
            echo "gh: Server Error (HTTP 500)" >&2
            exit 1
        fi
        if [ ! -f "$PROT_JSON" ]; then
            printf '{"message":"Branch not protected","status":"404"}'
            echo "gh: Branch not protected (HTTP 404)" >&2
            exit 1
        fi
        emit < "$PROT_JSON"
        exit 0
        ;;
    "api repos/"*)
        emit < "$SEC_JSON"
        exit 0
        ;;
esac
exit 3
XTRA
chmod +x "$TMPROOT/extra"
export STUB_EXTRA="$TMPROOT/extra"

# The stub op logs each call and prints $FAKE_TOKEN for `op read`.
export OP_LOG="$TMPROOT/op.log"
export FAKE_TOKEN="sk-fake-token-7f3a9c"
cat > "$TMPROOT/bin/op" <<'OPSTUB'
#!/bin/bash
printf '%s\n' "$*" >> "$OP_LOG"
if [ "${OP_FAIL:-0}" = "1" ]; then
    echo "op: simulated failure (stub)" >&2
    exit 1
fi
[ "$1" = "read" ] || exit 1
printf '%s\n' "$FAKE_TOKEN"
OPSTUB
chmod +x "$TMPROOT/bin/op"

reset_state() {
    : > "$STUB_LOG"
    : > "$OP_LOG"
    rm -rf "$WRITE_DIR" "$SECRET_IN" "$PROT_JSON"
    : > "$SECRETS_FILE"
    echo '{"security_and_analysis": null}' > "$SEC_JSON"
    export STUB_VISIBILITY=PUBLIC
    export WRITE_RC=0
}

all_on_json() {
    cat > "$SEC_JSON" <<'JSON'
{"security_and_analysis": {
  "secret_scanning": {"status": "enabled"},
  "secret_scanning_push_protection": {"status": "enabled"}}}
JSON
}

write_count() {
    if [ -d "$WRITE_DIR" ]; then
        find "$WRITE_DIR" -name '*.json' | grep -c .
    else
        echo 0
    fi
}

# Case 1: public, all off, no protection.
reset_state
printf 'OTHER_SECRET\n' > "$SECRETS_FILE"
echo '{"security_and_analysis": {"secret_scanning": {"status": "disabled"}, "secret_scanning_push_protection": {"status": "disabled"}}}' > "$SEC_JSON"
OUT="$("$SCRIPT" --status lint test 2>&1)"
rc=$?
WANT="secret missing CLAUDE_CODE_OAUTH_TOKEN
secret-scanning off
push-protection off
protection none
check missing lint
check missing test"
if [ "$rc" -eq 1 ] && [ "$OUT" = "$WANT" ]; then
    pass "status public, all off, no protection -> off/missing/none lines, exit 1"
else
    fail "status public, all off, no protection" "rc: $rc (want 1)" "out: [$OUT]" "want: [$WANT]"
fi

# Case 2: public, all on, protection with all checks.
reset_state
printf 'CLAUDE_CODE_OAUTH_TOKEN\n' > "$SECRETS_FILE"
all_on_json
echo '{"required_status_checks": {"contexts": ["lint"], "checks": [{"context": "lint"}, {"context": "test", "app_id": 1}]}}' > "$PROT_JSON"
OUT="$("$SCRIPT" --status lint test 2>&1)"
rc=$?
WANT="secret present CLAUDE_CODE_OAUTH_TOKEN
secret-scanning on
push-protection on
protection present
check present lint
check present test"
if [ "$rc" -eq 0 ] && [ "$OUT" = "$WANT" ]; then
    pass "status public, all on, all checks -> present lines, exit 0"
else
    fail "status public, all on, all checks" "rc: $rc (want 0)" "out: [$OUT]" "want: [$WANT]"
fi

# Case 2b: all on, but one required check is missing -> exit 1.
reset_state
printf 'CLAUDE_CODE_OAUTH_TOKEN\n' > "$SECRETS_FILE"
all_on_json
echo '{"required_status_checks": {"contexts": ["lint"]}}' > "$PROT_JSON"
OUT="$("$SCRIPT" --status lint test 2>&1)"
rc=$?
if [ "$rc" -eq 1 ] && [ "$(printf '%s\n' "$OUT" | tail -2)" = "check present lint
check missing test" ]; then
    pass "status public, one check missing -> exit 1"
else
    fail "status public, one check missing" "rc: $rc (want 1)" "out: [$OUT]"
fi

# Case 3: private -> no scanning or protection call.
reset_state
export STUB_VISIBILITY=PRIVATE
printf 'CLAUDE_CODE_OAUTH_TOKEN\n' > "$SECRETS_FILE"
OUT="$("$SCRIPT" --status lint 2>&1)"
rc=$?
if [ "$rc" -eq 0 ] && [ "$OUT" = "secret present CLAUDE_CODE_OAUTH_TOKEN
private" ] && ! grep -qE '^api repos/|protection|defaultBranchRef' "$STUB_LOG"; then
    pass "status private -> private line, no scanning or protection call"
else
    fail "status private" "rc: $rc (want 0)" "out: [$OUT]" "log: [$(cat "$STUB_LOG")]"
fi

# Case 3b: a gh error other than 404 on protection -> exit 2.
reset_state
OUT="$(PROT_FAIL=1 "$SCRIPT" --status 2>&1)"
rc=$?
if [ "$rc" -eq 2 ]; then
    pass "status protection read fails (HTTP 500) -> exit 2"
else
    fail "status protection read fails" "rc: $rc (want 2)" "out: [$OUT]"
fi

# Case 4: apply-security on public -> one PATCH with both fields.
reset_state
OUT="$("$SCRIPT" --apply-security 2>&1)"
rc=$?
PATCHES="$(grep -c -- '-X PATCH repos/example-org/example-repo --input -' "$STUB_LOG")"
BODY="$(cat "$WRITE_DIR/1.json" 2>/dev/null)"
if [ "$rc" -eq 0 ] && [ "$PATCHES" -eq 1 ] && [ "$(write_count)" -eq 1 ] \
    && [ "$(printf '%s' "$BODY" | jq -r '.security_and_analysis.secret_scanning.status')" = "enabled" ] \
    && [ "$(printf '%s' "$BODY" | jq -r '.security_and_analysis.secret_scanning_push_protection.status')" = "enabled" ]; then
    pass "apply-security public -> one PATCH with both fields enabled"
else
    fail "apply-security public" "rc: $rc (want 0)" "patches: $PATCHES" "body: [$BODY]" "out: [$OUT]"
fi

# Case 5: apply-security on private -> exit 1, no PATCH.
reset_state
export STUB_VISIBILITY=PRIVATE
"$SCRIPT" --apply-security >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 1 ] && ! grep -q -- '-X' "$STUB_LOG" && [ "$(write_count)" -eq 0 ]; then
    pass "apply-security private -> exit 1, no PATCH"
else
    fail "apply-security private" "rc: $rc (want 1)" "log: [$(cat "$STUB_LOG")]"
fi

# Case 6: apply-checks with no protection -> one PUT with only the given
# checks and the other rules null.
reset_state
OUT="$("$SCRIPT" --apply-checks lint test 2>&1)"
rc=$?
BODY="$(cat "$WRITE_DIR/1.json" 2>/dev/null)"
if [ "$rc" -eq 0 ] && [ "$(write_count)" -eq 1 ] \
    && grep -qF -- '-X PUT repos/example-org/example-repo/branches/main/protection --input -' "$STUB_LOG" \
    && [ "$(printf '%s' "$BODY" | jq -c '.required_status_checks')" = '{"strict":false,"contexts":["lint","test"]}' ] \
    && [ "$(printf '%s' "$BODY" | jq -c '[.enforce_admins, .required_pull_request_reviews, .restrictions]')" = '[null,null,null]' ]; then
    pass "apply-checks no protection -> one PUT, contexts = given checks only"
else
    fail "apply-checks no protection" "rc: $rc (want 0)" "body: [$BODY]" "log: [$(cat "$STUB_LOG")]" "out: [$OUT]"
fi

# Case 7: protection with one check -> one POST with only the missing names.
reset_state
echo '{"required_status_checks": {"contexts": ["lint"], "checks": [{"context": "lint"}]}, "enforce_admins": {"enabled": true}}' > "$PROT_JSON"
OUT="$("$SCRIPT" --apply-checks lint test build 2>&1)"
rc=$?
BODY="$(cat "$WRITE_DIR/1.json" 2>/dev/null)"
if [ "$rc" -eq 0 ] && [ "$(write_count)" -eq 1 ] \
    && grep -qF -- '-X POST repos/example-org/example-repo/branches/main/protection/required_status_checks/contexts --input -' "$STUB_LOG" \
    && ! grep -q -- '-X PUT' "$STUB_LOG" \
    && [ "$(printf '%s' "$BODY" | jq -c '.contexts | sort')" = '["build","test"]' ]; then
    pass "apply-checks with protection -> one POST with only missing names, no PUT"
else
    fail "apply-checks with protection" "rc: $rc (want 0)" "body: [$BODY]" "log: [$(cat "$STUB_LOG")]" "out: [$OUT]"
fi

# Case 7b: all checks present -> no write.
reset_state
echo '{"required_status_checks": {"contexts": ["lint"]}}' > "$PROT_JSON"
"$SCRIPT" --apply-checks lint >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 0 ] && [ "$(write_count)" -eq 0 ] && ! grep -q -- '-X' "$STUB_LOG"; then
    pass "apply-checks with all checks present -> no write"
else
    fail "apply-checks with all checks present" "rc: $rc (want 0)" "log: [$(cat "$STUB_LOG")]"
fi

# Case 8: gh write fails -> exit 3.
reset_state
WRITE_RC=1 "$SCRIPT" --apply-checks lint >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 3 ]; then
    pass "apply-checks gh write fails -> exit 3"
else
    fail "apply-checks gh write fails" "rc: $rc (want 3)"
fi

# Case 9: set-secret sends the token on stdin only and never shows it.
reset_state
OUT="$("$SCRIPT" --set-secret 'op://Vault/Item/field' 2>&1)"
rc=$?
GOT="$(cat "$SECRET_IN" 2>/dev/null)"
if [ "$rc" -eq 0 ] && [ "$GOT" = "$FAKE_TOKEN" ] \
    && grep -qxF 'secret set CLAUDE_CODE_OAUTH_TOKEN -R example-org/example-repo' "$STUB_LOG" \
    && grep -qxF 'read op://Vault/Item/field' "$OP_LOG" \
    && [[ "$OUT" != *"$FAKE_TOKEN"* ]] && ! grep -qF "$FAKE_TOKEN" "$STUB_LOG"; then
    pass "set-secret -> token on stdin of gh secret set, not in output or arguments"
else
    fail "set-secret" "rc: $rc (want 0)" "stdin: [$GOT]" "out: [$OUT]" "log: [$(cat "$STUB_LOG")]"
fi

# Case 10: a path with no op:// -> exit 2, no op call.
reset_state
"$SCRIPT" --set-secret 'Vault/Item/field' >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 2 ] && [ ! -s "$OP_LOG" ] && [ ! -s "$STUB_LOG" ]; then
    pass "set-secret bad path -> exit 2, no op call"
else
    fail "set-secret bad path" "rc: $rc (want 2)" "op log: [$(cat "$OP_LOG")]"
fi

# Case 11: op read fails -> exit 3, no gh secret set call.
reset_state
OP_FAIL=1 "$SCRIPT" --set-secret 'op://Vault/Item/field' >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 3 ] && ! grep -q '^secret set' "$STUB_LOG" && [ ! -e "$SECRET_IN" ]; then
    pass "set-secret op read fails -> exit 3, no gh secret set call"
else
    fail "set-secret op read fails" "rc: $rc (want 3)" "log: [$(cat "$STUB_LOG")]"
fi

# Case 12: no mode -> usage error.
reset_state
"$SCRIPT" >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 2 ] && [ ! -s "$STUB_LOG" ]; then
    pass "no mode -> exit 2"
else
    fail "no mode -> exit 2" "rc: $rc (want 2)"
fi

harness_report
