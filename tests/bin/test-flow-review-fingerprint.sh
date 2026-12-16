#!/bin/bash
#
# Regression test for flow-review-fingerprint.
#
# HERMETIC: builds a throwaway repo (mktemp -d) and passes the base ref
# explicitly, so real repo refs are never read.
#
# Usage: bash tests/bin/test-flow-review-fingerprint.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY

export GIT_AUTHOR_NAME="test-review-fingerprint"
export GIT_AUTHOR_EMAIL="test-review-fingerprint@localhost"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SCRIPT="$REAL_REPO/plugins/flow/bin/flow-review-fingerprint"
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1

fp() { "$SCRIPT" base 2>/dev/null; }

REPO="$TMPROOT/repo"
git init -q "$REPO" >/dev/null 2>&1
cd "$REPO" || exit 1
git config user.name "$GIT_AUTHOR_NAME"
git config user.email "$GIT_AUTHOR_EMAIL"
git config commit.gpgsign false
git symbolic-ref HEAD refs/heads/base
echo base > README.md
echo 'ignored.txt' > .gitignore
git add README.md .gitignore
git commit -q -m base
git checkout -q -b feature

# 1. An empty diff gives a fingerprint.
empty="$(fp)"
if [[ "$empty" =~ ^[0-9a-f]{64}$ ]]; then
    pass "prints a 64-character hex fingerprint"
else
    fail "prints a 64-character hex fingerprint" "got: '$empty'"
fi

# 2. An uncommitted change changes the fingerprint.
echo change >> README.md
uncommitted="$(fp)"
if [ "$uncommitted" != "$empty" ]; then
    pass "an uncommitted change changes the fingerprint"
else
    fail "an uncommitted change changes the fingerprint"
fi

# 3. The real index is not changed.
if [ -z "$(git diff --cached --name-only)" ]; then
    pass "leaves the real index unchanged"
else
    fail "leaves the real index unchanged" "staged: $(git diff --cached --name-only | tr '\n' ' ')"
fi

# 4. Committing the same content keeps the fingerprint.
git commit -q -am change
committed="$(fp)"
if [ "$committed" = "$uncommitted" ]; then
    pass "same content gives the same fingerprint, committed or not"
else
    fail "same content gives the same fingerprint, committed or not" \
        "uncommitted=$uncommitted" "committed=$committed"
fi

# 5. An untracked file changes the fingerprint.
echo new > new.txt
with_untracked="$(fp)"
if [ "$with_untracked" != "$committed" ]; then
    pass "an untracked file changes the fingerprint"
else
    fail "an untracked file changes the fingerprint"
fi
rm -f new.txt

# 6. An ignored file does not change the fingerprint.
echo private > ignored.txt
with_ignored="$(fp)"
if [ "$with_ignored" = "$committed" ]; then
    pass "an ignored file does not change the fingerprint"
else
    fail "an ignored file does not change the fingerprint"
fi

# 7. An unknown base ref exits 1.
"$SCRIPT" no-such-ref >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 1 ]; then
    pass "an unknown base ref exits 1"
else
    fail "an unknown base ref exits 1" "exit=$rc"
fi

# 8. Too many arguments exit 1.
"$SCRIPT" base extra >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 1 ]; then
    pass "too many arguments exit 1"
else
    fail "too many arguments exit 1" "exit=$rc"
fi

# ---------------------------------------------------------------------------
# --size
# ---------------------------------------------------------------------------

# new_repo <name>: a fresh repo on branch feature, at the same commit as
# base. The base has a code file, a docs file, a test file, and src/note.php.
# A later case removes the password line of src/note.php.
new_repo() {
    local dir="$TMPROOT/$1"
    rm -rf "$dir"
    git init -q "$dir" >/dev/null 2>&1
    cd "$dir" || exit 1
    git config user.name "$GIT_AUTHOR_NAME"
    git config user.email "$GIT_AUTHOR_EMAIL"
    git config commit.gpgsign false
    git symbolic-ref HEAD refs/heads/base
    mkdir -p src docs tests
    echo 'x = 1' > src/app.php
    echo 'docs' > docs/guide.md
    echo 'test' > tests/app_test.php
    echo 'password note: in a comment' > src/note.php
    git add -A
    git commit -q -m base
    git checkout -q -b feature
}

# lines <count> <prefix>: <count> lines that match no security pattern.
lines() { seq 1 "$1" | sed "s/^/$2 /"; }

# run_size: sets OUT and RC for `--size base`.
run_size() {
    OUT="$("$SCRIPT" --size base 2>/dev/null)"
    RC=$?
}

# field <name>: the value of one output line of the last run_size.
field() { printf '%s\n' "$OUT" | sed -n "s/^$1: //p"; }

# expect <label> <name> <value>: the last run_size exited 0 and <name> is <value>.
expect() {
    local got
    got="$(field "$2")"
    if [ "$RC" -eq 0 ] && [ "$got" = "$3" ]; then
        pass "$1"
    else
        fail "$1" "exit=$RC $2: expected '$3', got '$got'"
    fi
}

# 9. The limit is 50 code lines: 49 is small, 50 is full.
new_repo s-limit
lines 49 y > src/a.php
run_size
expect "49 code lines count as 49" code-lines 49
expect "49 code lines are small" review small
expect "the limit line shows 50" limit 50
lines 50 y > src/a.php
run_size
expect "50 code lines are full" review full

# 10. The output has six lines in the order of the script header.
names="$(printf '%s\n' "$OUT" | sed 's/:.*//' | tr '\n' ' ')"
if [ "$names" = "fingerprint code-fingerprint code-lines limit review security " ]; then
    pass "--size prints the six lines in order"
else
    fail "--size prints the six lines in order" "got: $names"
fi

# 11. Docs and tests only: code-lines 0 and small.
new_repo s-docs
lines 200 d > docs/more.md
lines 200 t > tests/more_test.php
run_size
expect "docs and tests only count as 0 lines" code-lines 0
expect "docs and tests only are small" review small

# 12. 30 code lines with 200 test lines are small.
new_repo s-mixed
lines 30 c > src/b.php
lines 200 t > tests/more_test.php
run_size
expect "30 code lines with 200 test lines count as 30" code-lines 30
expect "30 code lines with 200 test lines are small" review small

# 13. Other test-file names do not count as code.
new_repo s-testnames
for f in src/a.test.js src/a.spec.js src/test_a.py src/a_test.go src/aTest.java \
    src/aTests.java spec/a.rb e2e/a.js __tests__/a.js test/a.php; do
    mkdir -p "$(dirname "$f")"
    lines 5 t > "$f"
done
lines 5 t > tests/helper.php
run_size
expect "all test-file forms count as 0 lines" code-lines 0

# 14. A text extension matches in any case.
new_repo s-case
lines 80 d > docs/BIG.MD
lines 80 d > docs/notes.Rst
lines 80 d > docs/a.rst
lines 80 d > docs/b.markdown
run_size
expect "text extensions match in any case" code-lines 0

# 15. A small diff with a login change is small and security yes.
new_repo s-login
printf 'function login() {}\n' > src/auth_form.php
run_size
expect "a small login change is small" review small
expect "a small login change is security yes" security yes

# 16. A small diff with no such change is security no.
new_repo s-plain
echo 'y = 2' >> src/app.php
run_size
expect "a plain small change is security no" security no

# 17. A large diff with a SQL query is full and security yes.
new_repo s-sql
{ lines 60 y; echo 'q = "SELECT id FROM users"'; } > src/q.php
run_size
expect "a large SQL change is full" review full
expect "a large SQL change is security yes" security yes

# 18. Each security pattern matches in a code file.
while IFS='|' read -r label text; do
    new_repo s-pat
    printf '%s\n' "$text" > src/p.php
    run_size
    expect "security pattern: $label" security yes
done <<'PATTERNS'
logout|doLogout()
logout page|showLogoutPage()
login form|renderLoginForm()
login failed|onLoginFailed()
database session|dbSession.start()
auth controller|class AuthController {}
use auth|const u = useAuth()
logged in|$user->isLoggedIn()
jwt|jwt.verify(t)
api key|api_key = x
encrypt|encrypt(data)
query call|$db->query($q)
execute call|cursor.execute(q)
inner html|el.innerHTML = x
mysqli query|mysqli_query($c, $q)
prepare call|$pdo->prepare($q)
delete call|$db->delete($t, $id)
eval call|eval($x)
authenticate|authenticate($u)
authorize|$this->authorize($u)
oauth|new OAuthClient()
session|$session->start()
cookie|setcookie('a', 'b')
password|$password = ''
csrf|$csrf_token = 1
permission|checkPermission($u)
role check|if ($user->hasRole('x'))
form tag|<form action="/x">
input tag|<INPUT type="text">
superglobal|$_POST['a']
select from|SELECT * FROM t
insert into|INSERT INTO t VALUES (1)
update set|UPDATE t SET a = 1
delete from|DELETE FROM t WHERE a = 1
PATTERNS

# 19. Common unrelated words give security no.
while IFS='|' read -r label text; do
    new_repo s-neg
    printf '%s\n' "$text" > src/p.php
    run_size
    expect "no security hit: $label" security no
done <<'NEGATIVES'
author|$author = 'a';
authority|$authority = 'a';
information|$information = 1;
logInfo|logInfo($x);
log_output|$log_output = 1;
format tag|<format>
NEGATIVES

# 20. A login word in a docs file or a test file gives security no.
new_repo s-docs-login
echo 'login password csrf SELECT * FROM t' > docs/login.md
echo 'login password csrf' > tests/login_test.php
run_size
expect "a login word in docs and tests is security no" security no
expect "a login word in docs and tests counts 0 lines" code-lines 0

# 21. A removed line counts for security. A context line does not.
new_repo s-removed
sed -i.bak '/password note/d' src/note.php && rm -f src/note.php.bak
run_size
expect "a removed security line is security yes" security yes
new_repo s-context
# shellcheck disable=SC2016 # the dollar sign is literal PHP
printf 'a\nb\n$password = 1;\nc\nd\n' > src/ctx.php
git add -A && git commit -q -m ctx
git checkout -q base && git merge -q --ff-only feature && git checkout -q -b feature2
sed -i.bak 's/^a$/a2/' src/ctx.php && rm -f src/ctx.php.bak
run_size
expect "a context line is not security" security no

# 22. A path that matches counts, also when only the old name of a rename does.
new_repo s-rename-sec
echo 'content one' > src/login.php
git add -A && git commit -q -m login
git checkout -q base && git merge -q --ff-only feature && git checkout -q -b feature2
git mv src/login.php src/renamed.php
run_size
expect "a rename away from a login path is security yes" security yes

# 23. A binary file counts as 0 lines.
new_repo s-binary
printf '\000\001\002\003' > src/blob.bin
lines 3 c > src/after.php
run_size
expect "a binary file counts as 0 lines" code-lines 3
bin_err="$("$SCRIPT" --size base 2>&1 >/dev/null)"
if [ -z "$bin_err" ]; then
    pass "a binary file prints nothing on stderr"
else
    fail "a binary file prints nothing on stderr" "stderr: $bin_err"
fi

# 24. A pure rename of a code file counts as 0. A rename with one edit counts 1.
new_repo s-rename
lines 100 r > src/big.php
git add -A && git commit -q -m big
git checkout -q base && git merge -q --ff-only feature && git checkout -q -b feature2
git mv src/big.php src/moved.php
run_size
expect "a pure rename counts as 0 lines" code-lines 0
echo 'one more' >> src/moved.php
run_size
expect "a rename with one added line counts as 1" code-lines 1

# 25. A rename from a text name to a code name does not hide the code file.
new_repo s-text-rename
lines 20 d > docs/moveme.md
git add -A && git commit -q -m moveme
git checkout -q base && git merge -q --ff-only feature && git checkout -q -b feature2
run_size
before_cf="$(field code-fingerprint)"
git mv docs/moveme.md src/moveme.php
run_size
expect "a text-to-code rename counts the code file" code-lines 20
after_cf="$(field code-fingerprint)"
if [ "$before_cf" != "$after_cf" ]; then
    pass "a text-to-code rename changes the code fingerprint"
else
    fail "a text-to-code rename changes the code fingerprint"
fi

# 26. A path with a space counts, and a space in a login path is found.
new_repo s-space
lines 10 s > "src/my file.php"
run_size
expect "a path with a space counts its lines" code-lines 10
new_repo s-space-login
echo 'z = 1' > "src/my login.php"
run_size
expect "a path with a space and a login word is security yes" security yes

# The path check ignores case.
new_repo s-upper-path
echo 'z = 1' > "src/Password.php"
run_size
expect "an upper-case security path is security yes" security yes

# A .txt file is code: a dependency list is not docs.
new_repo s-txt
lines 50 pkg > requirements.txt
run_size
expect "a .txt file counts as code" review full

# The user's git settings do not change the result.
new_repo s-config
lines 100 r > src/long.php
git add -A && git commit -q -m long
git branch -f base
git mv src/long.php src/moved.php
git config diff.renames false
run_size
expect "a pure rename counts 0 lines with diff.renames=false" code-lines 0
echo 'z = password' > src/top.php
echo '*.php diff=hide' > .gitattributes
git config diff.hide.textconv 'echo hidden #'
run_size
expect "a textconv does not hide a security line" security yes
git config diff.relative true
mkdir sub && cd sub || exit 1
run_size
expect "diff.relative does not hide a file outside the folder" security yes
cd .. || exit 1

# The security check reads a code file that git treats as binary.
new_repo s-nul
printf 'a\000password = 1\n' > src/nul.php
run_size
expect "a NUL byte does not hide a security line" security yes
new_repo s-nodiff
echo '*.php -diff' > .gitattributes
echo 'password = 1' > src/nodiff.php
run_size
expect "a -diff attribute does not hide a security line" security yes

# A submodule change is in the hash, also with diff.ignoreSubmodules=all.
new_repo s-sub
git update-index --add --cacheinfo "160000,$(git rev-parse HEAD),mod"
git commit -q -m mod
git branch -f base
git init -q mod
git -C mod -c user.name=t -c user.email=t@localhost -c commit.gpgsign=false \
    commit -q --allow-empty -m other
git config diff.ignoreSubmodules all
run_size
expect "a submodule change counts with diff.ignoreSubmodules=all" code-lines 2

# 27. Fingerprints: a docs edit changes only fingerprint. A code edit and a
# test edit change both.
new_repo s-fp
run_size
fp0="$(field fingerprint)"; cf0="$(field code-fingerprint)"
echo 'more docs' >> docs/guide.md
run_size
if [ "$(field fingerprint)" != "$fp0" ] && [ "$(field code-fingerprint)" = "$cf0" ]; then
    pass "a docs edit changes fingerprint and keeps code-fingerprint"
else
    fail "a docs edit changes fingerprint and keeps code-fingerprint"
fi
git checkout -q -- docs/guide.md
echo 'y = 2' >> src/app.php
run_size
if [ "$(field fingerprint)" != "$fp0" ] && [ "$(field code-fingerprint)" != "$cf0" ]; then
    pass "a code edit changes both fingerprints"
else
    fail "a code edit changes both fingerprints"
fi
git checkout -q -- src/app.php
echo 'more test' >> tests/app_test.php
run_size
if [ "$(field fingerprint)" != "$fp0" ] && [ "$(field code-fingerprint)" != "$cf0" ]; then
    pass "a test edit changes both fingerprints"
else
    fail "a test edit changes both fingerprints"
fi

# 28. fingerprint from --size is the same as the output with no flag.
plain="$("$SCRIPT" base 2>/dev/null)"
rc=$?
if [ "$rc" -eq 0 ] && [ "$(field fingerprint)" = "$plain" ]; then
    pass "--size fingerprint equals the no-flag output"
else
    fail "--size fingerprint equals the no-flag output" "plain=$plain"
fi

# 29. Uncommitted and untracked changes count, and the result is the same
# after a commit.
new_repo s-uncommitted
echo 'y = 2' >> src/app.php
lines 4 u > src/untracked.php
run_size
expect "an uncommitted change and an untracked file count" code-lines 5
before="$OUT"
git add -A && git commit -q -m finished
run_size
if [ "$RC" -eq 0 ] && [ "$OUT" = "$before" ]; then
    pass "committed and uncommitted content give the same --size output"
else
    fail "committed and uncommitted content give the same --size output"
fi

# 30. The script works from a subfolder.
new_repo s-subdir
lines 7 s > src/sub.php
cd src || exit 1
run_size
cd .. || exit 1
expect "--size run from a subfolder counts the whole repo" code-lines 7

# 31. Usage errors exit 1 with the usage line on stderr.
new_repo s-usage
"$SCRIPT" --bogus base >/dev/null 2>"$TMPROOT/err"
rc=$?
if [ "$rc" -eq 1 ] && grep -q '^Usage: ' "$TMPROOT/err"; then
    pass "an unknown flag exits 1 with the usage line"
else
    fail "an unknown flag exits 1 with the usage line" "exit=$rc"
fi
"$SCRIPT" --size base extra >/dev/null 2>"$TMPROOT/err"
rc=$?
if [ "$rc" -eq 1 ] && grep -q '^Usage: ' "$TMPROOT/err"; then
    pass "--size with two refs exits 1 with the usage line"
else
    fail "--size with two refs exits 1 with the usage line" "exit=$rc"
fi
"$SCRIPT" --size no-such-ref >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 1 ]; then
    pass "--size with an unknown base ref exits 1"
else
    fail "--size with an unknown base ref exits 1" "exit=$rc"
fi

# 32. A grep error stops the script. It must not print `security: no`.
new_repo s-grep-error
echo 'y = 2' >> src/app.php
mkdir -p "$TMPROOT/shim"
printf '#!/bin/sh\nexit 2\n' > "$TMPROOT/shim/grep"
chmod +x "$TMPROOT/shim/grep"
out="$(PATH="$TMPROOT/shim:$PATH" "$SCRIPT" --size base 2>/dev/null)"
rc=$?
if [ "$rc" -ne 0 ] && ! printf '%s\n' "$out" | grep -q '^security: no'; then
    pass "a grep error exits non-zero and prints no security line"
else
    fail "a grep error exits non-zero and prints no security line" "exit=$rc out=$out"
fi

harness_report
