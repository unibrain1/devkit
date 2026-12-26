#!/usr/bin/env bash
#
# Tests for flow-devkit-pins: --templates (one PR that moves the template
# pins), --list (the devkit pin of each repo), and --bump (the caller PRs,
# with the permissions that the new reusable workflow asks for).
#
# HERMETIC: real git against a bare "origin" and a work clone under a temp
# dir. gh is the shared stub (tests/lib/gh-stub.sh) plus a STUB_EXTRA script
# that answers the calls of the script: repo list, the contents API, refs,
# createCommitOnBranch, label create, pr list, and pr create. No network
# calls.
#
# Usage: bash tests/bin/test-flow-devkit-pins.sh
# Exit code: 0 if all scenarios pass, 1 otherwise.

set -u

# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/harness.sh"
# shellcheck source=/dev/null
. "$(dirname "$0")/../lib/gh-stub.sh"

REAL_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
# PINS_SCRIPT_UNDER_TEST lets a mutation run use a changed copy of the
# script. The copy must keep its lib/ folder next to it.
SCRIPT="${PINS_SCRIPT_UNDER_TEST:-$REAL_REPO/plugins/flow/bin/flow-devkit-pins}"
if [ -n "${PINS_SCRIPT_UNDER_TEST:-}" ]; then
    echo "NOTE: PINS_SCRIPT_UNDER_TEST is set. The test runs $SCRIPT." >&2
fi
if [ ! -x "$SCRIPT" ]; then
    echo "FAIL: $SCRIPT not found or not executable" >&2
    exit 1
fi

TMPROOT="$(mktemp -d)" || exit 1

unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
export GIT_AUTHOR_NAME="test-devkit-pins"
export GIT_AUTHOR_EMAIL="test-devkit-pins@localhost"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
unset FLOW_DEPS_OWNERS

BIN="$TMPROOT/bin"
gh_stub_install "$BIN" || exit 1

OLD_SHA="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
FOREIGN_SHA="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

# --- STUB_EXTRA: the gh calls of the script ----------------------------
# Fixtures, under $FX:
#   repos/<owner>            the non-archived repos, one for each line
#   repos/<owner>.archived   archived repos, listed unless --no-archived
#   r/<owner>/<name>/wf/<file>   a workflow file of a repo (no wf: HTTP 404)
#   r/<owner>/<name>/wf/<file>.head.sha  the blob SHA at the head commit,
#                       when it differs from <file>.sha
#   r/<owner>/<name>/branch  the default branch (default main)
# Flags, as environment variables:
#   X_PR_EXISTS=<url>   pr list finds an open PR
#   X_BRANCH_EXISTS=1   matching-refs finds the branch
#   X_FAIL_REF=1        git/ref/heads/<b> fails
#   X_FAIL_COMMIT=<repo>  the commit in this repo fails ("all" for each repo)
#   X_FAIL_PRCREATE=1   pr create fails
#   X_LABEL_EXISTS=1    label create says the label exists, exit 1
#   X_FAIL_LABEL=1      label create fails (not "already exists")
#   X_FAIL_DELETE=1     a DELETE of a branch ref fails
# Output, under $OUT: commit-<repo with _>.json (the request), prcreate.args,
# prcreate.body, labels.log, refs.log (branch POST), and deletes.log.
cat > "$TMPROOT/extra" <<'EXTRA'
#!/usr/bin/env bash
FX="${FX:?}"
OUT="${OUT:?}"
mkdir -p "$OUT"
jqf=""
input=""
repo_flag=""
bodyf=""
pos=()
args=("$@")
i=0
while [ "$i" -lt "${#args[@]}" ]; do
    a="${args[$i]}"
    case "$a" in
        --jq) jqf="${args[$((i + 1))]}"; i=$((i + 1)) ;;
        --input) input="${args[$((i + 1))]}"; i=$((i + 1)) ;;
        -R) repo_flag="${args[$((i + 1))]}"; i=$((i + 1)) ;;
        --body-file) bodyf="${args[$((i + 1))]}"; i=$((i + 1)) ;;
        --json|--head|--state|--color|--description|--base|--label|--title|-f|-X|-L)
            i=$((i + 1)) ;;
        -*) ;;
        *) pos+=("$a") ;;
    esac
    i=$((i + 1))
done
emit() { # emit <json>: through the --jq filter, as gh does
    if [ -n "$jqf" ]; then printf '%s' "$1" | jq -r "$jqf"; else printf '%s\n' "$1"; fi
}
method=GET
case " $* " in *" -X PUT "*) method=PUT ;; *" -X POST "*) method=POST ;; *" -X DELETE "*) method=DELETE ;; esac

case "${pos[0]:-}" in
    repo)
        [ "${pos[1]:-}" = list ] || exit 3
        owner="${pos[2]}"
        list=""
        [ -f "$FX/repos/$owner" ] && list="$(cat "$FX/repos/$owner")"
        case " $* " in
            *" --no-archived "*) ;;
            *) [ -f "$FX/repos/$owner.archived" ] && list="$list
$(cat "$FX/repos/$owner.archived")" ;;
        esac
        printf '%s\n' "$list" | sed '/^$/d'
        exit 0
        ;;
    label)
        printf '%s\n' "$*" >> "$OUT/labels.log"
        if [ "${X_FAIL_LABEL:-0}" = 1 ]; then
            echo "gh: label create failed (extra)" >&2
            exit 1
        fi
        if [ "${X_LABEL_EXISTS:-0}" = 1 ]; then
            echo 'label with name "devkit-pin" already exists' >&2
            exit 1
        fi
        exit 0
        ;;
    pr)
        case "${pos[1]:-}" in
            list)
                [ -n "${X_PR_EXISTS:-}" ] && printf '%s\n' "$X_PR_EXISTS"
                exit 0
                ;;
            create)
                if [ "${X_FAIL_PRCREATE:-0}" = 1 ]; then
                    echo "gh: pr create failed (extra)" >&2
                    exit 1
                fi
                printf '%s\n' "$@" > "$OUT/prcreate.args"
                [ -n "$bodyf" ] && cp "$bodyf" "$OUT/prcreate.body"
                echo "https://github.com/${repo_flag:-unibrain1/devkit}/pull/7"
                exit 0
                ;;
        esac
        ;;
    api)
        ep="${pos[1]:-}"
        case "$ep" in
            graphql)
                r="$(jq -r .variables.input.branch.repositoryNameWithOwner "$input")" || exit 1
                if [ "${X_FAIL_COMMIT:-}" = all ] || [ "${X_FAIL_COMMIT:-}" = "$r" ]; then
                    echo "gh: commit failed (extra)" >&2
                    exit 1
                fi
                cp "$input" "$OUT/commit-${r//\//_}.json"
                emit '{"data":{"createCommitOnBranch":{"commit":{"oid":"dddddddddddddddddddddddddddddddddddddddd"}}}}'
                exit 0
                ;;
            repos/*/contents/.github/workflows)
                r="${ep#repos/}"; r="${r%/contents/*}"
                if [ ! -d "$FX/r/$r/wf" ]; then
                    echo "gh: Not Found (HTTP 404)" >&2
                    exit 1
                fi
                for f in "$FX/r/$r/wf/"*; do
                    case "$f" in *.sha) continue ;; esac
                    printf '%s\n' "$(basename "$f")"
                done | jq -R '{name: ., type: "file"}' | jq -s .
                exit 0
                ;;
            repos/*/contents/.github/workflows/*)
                r="${ep#repos/}"; r="${r%/contents/*}"
                name="${ep##*/}"
                ref=""
                case "$name" in *\?ref=*) ref="${name#*\?ref=}"; name="${name%%\?*}" ;; esac
                f="$FX/r/$r/wf/$name"
                [ -f "$f" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
                shaf="$f.sha"
                if [ "$ref" = cccccccccccccccccccccccccccccccccccccccc ] && [ -f "$f.head.sha" ]; then
                    shaf="$f.head.sha"
                fi
                emit "$(jq -n --rawfile c <(jq -Rsj '@base64' "$f" | fold -w 60) \
                    --rawfile s "$shaf" \
                    '{encoding: "base64", content: $c, sha: ($s | rtrimstr("\n"))}')"
                exit 0
                ;;
            repos/*/git/matching-refs/heads/*)
                b="${ep#*/matching-refs/heads/}"
                if [ "${X_BRANCH_EXISTS:-0}" = 1 ]; then
                    emit "$(jq -cn --arg r "refs/heads/$b" '[{ref: $r}]')"
                else
                    emit '[]'
                fi
                exit 0
                ;;
            repos/*/git/ref/heads/*)
                [ "${X_FAIL_REF:-0}" = 1 ] && { echo "gh: ref failed (extra)" >&2; exit 1; }
                emit '{"object":{"sha":"cccccccccccccccccccccccccccccccccccccccc"}}'
                exit 0
                ;;
            repos/*/git/refs/heads/*)
                if [ "$method" = DELETE ]; then
                    [ "${X_FAIL_DELETE:-0}" = 1 ] && { echo "gh: delete failed (extra)" >&2; exit 1; }
                    printf '%s\n' "$ep" >> "$OUT/deletes.log"
                    exit 0
                fi
                ;;
            repos/*/git/refs)
                printf '%s\n' "$*" >> "$OUT/refs.log"
                exit 0
                ;;
            repos/*)
                r="${ep#repos/}"
                br=main
                [ -f "$FX/r/$r/branch" ] && br="$(cat "$FX/r/$r/branch")"
                emit "$(jq -cn --arg b "$br" '{default_branch: $b}')"
                exit 0
                ;;
        esac
        ;;
esac
exit 3
EXTRA
chmod +x "$TMPROOT/extra"

# --- devkit repo builder -----------------------------------------------

write_templates() { # write_templates <with-pins|no-pins|ws|link|none>
    mkdir -p plugins/flow/templates/site/.github/workflows
    if [ "$1" = none ]; then
        rm -rf plugins/flow/templates/site
        mkdir -p plugins/flow/templates
        echo x > plugins/flow/templates/README.md
    elif [ "$1" = ws ]; then
        {
            printf '%s\n' 'jobs:' '  a:'
            printf '%s\n' "    uses: unibrain1/devkit/.github/workflows/claude-review.yml@$OLD_SHA # v1.0.0   "
            printf '%s\n' '  b:'
            printf '%s\t\n' "    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@main"
        } > plugins/flow/templates/site/.github/workflows/ci.yml
        {
            printf 'jobs:\r\n  a:\r\n'
            printf '%s\r\n' "    uses: unibrain1/devkit/.github/workflows/claude-review.yml@$OLD_SHA # v1.0.0"
            printf '  b:\r\n'
            printf '%s\r\n' "    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@$OLD_SHA"
        } > plugins/flow/templates/site/.github/workflows/crlf.yml
    elif [ "$1" = with-pins ] || [ "$1" = link ]; then
        [ "$1" != link ] || ln -s ci.yml plugins/flow/templates/site/.github/workflows/a-link.yml
        {
            printf '%s\n' 'name: CI'
            printf '%s\n' 'jobs:'
            printf '%s\n' '  review:'
            printf '%s\n' '    permissions:'
            printf '%s\n' '      contents: read'
            printf '%s\n' "    uses: unibrain1/devkit/.github/workflows/claude-review.yml@$OLD_SHA # v1.0.0"
            printf '%s\n' '  scan:'
            printf '%s\n' "    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@main"
            printf '%s\n' '  pinned-tag:'
            printf '%s\n' '    uses: unibrain1/devkit/.github/workflows/docker.yml@v1.0.0'
            printf '%s\n' '  steps:'
            printf '%s\n' "    - uses: unibrain1/devkit/.github/workflows/x.yml@$OLD_SHA"
            printf '%s\n' "      uses: actions/checkout@$FOREIGN_SHA # v4"
            printf '%s\n' "      uses: other/devkit/.github/workflows/y.yml@$FOREIGN_SHA "
        } > plugins/flow/templates/site/.github/workflows/ci.yml
    else
        {
            printf '%s\n' 'name: CI'
            printf '%s\n' 'jobs:'
            printf '%s\n' '  pinned-tag:'
            printf '%s\n' '    uses: unibrain1/devkit/.github/workflows/docker.yml@v1.0.0'
        } > plugins/flow/templates/site/.github/workflows/ci.yml
    fi
}

# write_reusable_v1: the reusable workflow at v1.0.0.
write_reusable_v1() {
    mkdir -p .github/workflows
    cat > .github/workflows/claude-review.yml <<'YML'
name: Claude review
on:
  workflow_call:
permissions:
  contents: read
jobs:
  review:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      pull-requests: write
    steps:
      - run: echo one
YML
    printf '%s\n' 'name: CI' 'on: push' 'jobs: {}' > .github/workflows/ci.yml
}

# reusable_v2_<kind>: the reusable workflow at v1.1.0.
reusable_v2_checks() {
    cat > .github/workflows/claude-review.yml <<'YML'
name: Claude review
on:
  workflow_call:
permissions:
  contents: read
jobs:
  review:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      checks: read
      pull-requests: write
    steps:
      - run: echo two
YML
}
reusable_v2_write() { # contents: write
    cat > .github/workflows/claude-review.yml <<'YML'
name: Claude review
on:
  workflow_call:
jobs:
  review:
    runs-on: ubuntu-latest
    permissions:
      contents: write
      pull-requests: write
    steps:
      - run: echo two
YML
}
reusable_v2_read() { # only read scopes
    cat > .github/workflows/claude-review.yml <<'YML'
name: Claude review
on:
  workflow_call:
jobs:
  review:
    runs-on: ubuntu-latest
    permissions:
      contents: read
    steps:
      - run: echo two
YML
}
reusable_v2_top() { # a scope that only the top-level block asks for
    cat > .github/workflows/claude-review.yml <<'YML'
name: Claude review
on:
  workflow_call:
permissions:
  issues: write
jobs:
  review:
    runs-on: ubuntu-latest
    steps:
      - run: echo two
YML
}
reusable_v2_empty() { # permissions: {} asks for nothing
    cat > .github/workflows/claude-review.yml <<'YML'
name: Claude review
on:
  workflow_call:
permissions: {}
jobs:
  review:
    runs-on: ubuntu-latest
    permissions: {}
    steps:
      - run: echo two
YML
}
reusable_v2_same() { :; }

# mkdevkit <name> <reusable fn> [with-pins|no-pins] [nomarket|othermarket|badmarket] [notag1]
# Sets ORIGIN and WORK. WORK has C1 (tag v1.0.0, unless notag1) and C2 (tag
# v1.1.0) on main, pushed. C2 has the reusable workflow of the function. C2
# changes a README as well, so that no diff is empty.
mkdevkit() {
    local name="$1" fn="$2" tpl="${3:-with-pins}" market="${4:-}" notag1="${5:-}"
    local dir="$TMPROOT/$name"
    ORIGIN="$dir/origin.git"
    WORK="$dir/work"
    mkdir -p "$dir"
    git init -q --bare "$ORIGIN"
    git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
    git clone -q "$ORIGIN" "$WORK" 2>/dev/null
    (
        cd "$WORK" || exit 1
        git checkout -q -b main
        case "$market" in
            nomarket) ;;
            othermarket) mkdir -p .claude-plugin; echo '{"name": "other"}' > .claude-plugin/marketplace.json ;;
            badmarket) mkdir -p .claude-plugin; echo '{ not json' > .claude-plugin/marketplace.json ;;
            *) mkdir -p .claude-plugin; echo '{"name": "devkit"}' > .claude-plugin/marketplace.json ;;
        esac
        write_templates "$tpl"
        write_reusable_v1
        echo one > README.md
        git add -A
        git commit -q -m one
        [ "$notag1" = notag1 ] || git tag v1.0.0
        "$fn"
        echo two >> README.md
        git add -A
        git commit -q -m two
        git tag v1.1.0
        git push -q origin main --tags
    ) || exit 1
    TAG_SHA="$(git -C "$WORK" rev-parse v1.1.0)"
}

# release <tag> [fn]: a new commit on main (README change, and fn if given),
# the tag, and a push of both. Sets TAG_SHA.
release() {
    (
        cd "$WORK" || exit 1
        [ -z "${2:-}" ] || "$2"
        echo "$1" >> README.md
        git add -A
        git commit -q -m "$1"
        git tag "$1"
        git push -q origin main "refs/tags/$1"
    ) || exit 1
    TAG_SHA="$(git -C "$WORK" rev-parse "$1^{commit}")"
}

# --- run helpers -------------------------------------------------------

# run_pins <args...>: runs the script in WORK. Sets OUT_TXT and STATUS.
# STUB_LOG holds each gh call. $OUT holds what the extra script saved.
run_pins() {
    : > "$LOG"
    OUT_TXT="$(cd "$WORK" && PATH="$BIN:$PATH" STUB_LOG="$LOG" STUB_EXTRA="$TMPROOT/extra" \
        FX="$FX" OUT="$OUT" STUB_REPO="${STUB_REPO-unibrain1/devkit}" "$SCRIPT" "$@" 2>"$TMPROOT/stderr")"
    STATUS=$?
    ERR_TXT="$(cat "$TMPROOT/stderr")"
}

# newcase <name>: a fresh gh fixture dir, output dir, and log.
newcase() {
    FX="$TMPROOT/fx-$1"
    OUT="$TMPROOT/out-$1"
    LOG="$TMPROOT/log-$1"
    rm -rf "$FX" "$OUT"
    mkdir -p "$FX/repos" "$FX/r" "$OUT"
    : > "$LOG"
    unset X_PR_EXISTS X_BRANCH_EXISTS X_FAIL_REF X_FAIL_COMMIT X_FAIL_PRCREATE X_LABEL_EXISTS X_FAIL_LABEL X_FAIL_DELETE
}

# addrepo <owner/name> [branch]: a repo with a workflows folder.
addrepo() {
    local r="$1"
    mkdir -p "$FX/r/$r/wf"
    printf '%s\n' "$r" >> "$FX/repos/${r%%/*}"
    [ -z "${2:-}" ] || printf '%s\n' "$2" > "$FX/r/$r/branch"
}

# addwf <owner/name> <file> [nonl]: read the file content from stdin. @@OLD@@
# and @@NEW@@ become the old SHA and the SHA of tag v1.1.0.
addwf() {
    local f="$FX/r/$1/wf/$2"
    mkdir -p "$FX/r/$1/wf"
    sed -e "s/@@OLD@@/$OLD_SHA/g" -e "s/@@NEW@@/$TAG_SHA/g" > "$f"
    if [ "${3:-}" = nonl ]; then
        printf '%s' "$(cat "$f")" > "$f"
    fi
    git hash-object "$f" > "$f.sha"
}

# expect_file <path>: stdin, with the same substitutions as addwf.
expect_file() {
    sed -e "s/@@OLD@@/$OLD_SHA/g" -e "s/@@NEW@@/$TAG_SHA/g" > "$1"
}

# put_content <repo> <file>: the decoded content of the file in the commit.
put_content() {
    jq -j --arg p ".github/workflows/$2" \
        '.variables.input.fileChanges.additions[] | select(.path == $p) | .contents | @base64d' \
        "$OUT/commit-${1//\//_}.json"
}
# put_count: the number of files in all the commits.
put_count() {
    cat "$OUT"/commit-*.json 2>/dev/null | jq -s '[.[].variables.input.fileChanges.additions[]] | length'
}
log_has() { grep -qE -- "$1" "$LOG"; }

assert_status() { # assert_status <label> <want>
    if [ "$STATUS" = "$2" ]; then
        pass "$1: exit $2"
    else
        fail "$1: exit $2" "got $STATUS" "stdout: $OUT_TXT" "stderr: $ERR_TXT"
    fi
}
assert_out() { # assert_out <label> <want-text>
    if [ "$OUT_TXT" = "$2" ]; then
        pass "$1"
    else
        fail "$1" "want: $2" "got:  $OUT_TXT" "stderr: $ERR_TXT"
    fi
}
assert_same() { # assert_same <label> <expected-file> <got-file>
    if cmp -s "$2" "$3"; then
        pass "$1"
    else
        fail "$1" "$(diff "$2" "$3" | head -12)"
    fi
}

# perm_gaps <caller-json> <reusable-json>: a copy of the oracle in
# tests/templates/test-baseline.sh. It prints each scope that a job of the
# reusable workflow asks for at a higher level than the caller job grants.
perm_gaps() {
    jq -nr --argjson c "$1" --argjson r "$2" '
        def rank: if . == "write" then 2 elif . == "read" then 1 else 0 end;
        ([$c.jobs[]][0].permissions // {}) as $have
        | [$r.permissions, ($r.jobs[] | .permissions)]
        | map(select(type == "object") | to_entries[]
              | select((.value | rank) > ($have[.key] // "none" | rank)) | .key)
        | unique | join(",")'
}
cat > "$TMPROOT/y2j.rb" <<'RUBY'
require "yaml"
require "json"
def fix(o)
  case o
  when Hash then o.each_with_object({}) { |(k, v), h| h[k == true ? "on" : k.to_s] = fix(v) }
  when Array then o.map { |v| fix(v) }
  else o
  end
end
puts JSON.generate(fix(YAML.safe_load(File.read(ARGV[0]), aliases: false)))
RUBY
y2j() { ruby "$TMPROOT/y2j.rb" "$1"; }

if [ -n "$(perm_gaps '{"jobs":{"a":{"permissions":{"contents":"read"}}}}' \
    '{"jobs":{"b":{"permissions":{"contents":"write"}}}}')" ] \
    && [ -z "$(perm_gaps '{"jobs":{"a":{"permissions":{"contents":"write"}}}}' \
    '{"permissions":{"contents":"read"},"jobs":{"b":{}}}')" ]; then
    pass "control: perm_gaps finds read < write and accepts write >= read"
else
    fail "control: perm_gaps finds read < write and accepts write >= read"
fi

# =======================================================================
# Templates
# =======================================================================

mkdevkit tpl reusable_v2_checks
newcase tpl
run_pins --templates v1.1.0
assert_status "templates: moves the pins" 0
case "$OUT_TXT" in
    "opened https://github.com/unibrain1/devkit/pull/7") pass "templates: prints the PR url" ;;
    *) fail "templates: prints the PR url" "got: $OUT_TXT" "stderr: $ERR_TXT" ;;
esac
BR="devkit-pin/v1.1.0"
CIPATH="plugins/flow/templates/site/.github/workflows/ci.yml"
git -C "$ORIGIN" show "$BR:$CIPATH" > "$TMPROOT/tpl-got.yml" 2>/dev/null
{
    printf '%s\n' 'name: CI'
    printf '%s\n' 'jobs:'
    printf '%s\n' '  review:'
    printf '%s\n' '    permissions:'
    printf '%s\n' '      contents: read'
    printf '%s\n' "    uses: unibrain1/devkit/.github/workflows/claude-review.yml@$TAG_SHA # v1.1.0"
    printf '%s\n' '  scan:'
    printf '%s\n' "    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@$TAG_SHA # v1.1.0"
    printf '%s\n' '  pinned-tag:'
    printf '%s\n' '    uses: unibrain1/devkit/.github/workflows/docker.yml@v1.0.0'
    printf '%s\n' '  steps:'
    printf '%s\n' "    - uses: unibrain1/devkit/.github/workflows/x.yml@$TAG_SHA # v1.1.0"
    printf '%s\n' "      uses: actions/checkout@$FOREIGN_SHA # v4"
    printf '%s\n' "      uses: other/devkit/.github/workflows/y.yml@$FOREIGN_SHA "
} > "$TMPROOT/tpl-want.yml"
assert_same "templates: the pushed file has the new pins (a @main pin moves too), and a tag ref, and a foreign line (with a trailing space) are the same" \
    "$TMPROOT/tpl-want.yml" "$TMPROOT/tpl-got.yml"
changed_lines="$(git -C "$ORIGIN" diff --numstat "$TAG_SHA" "$BR" 2>/dev/null | awk '{ a += $1; d += $2 } END { print a "/" d }')"
files_changed="$(git -C "$ORIGIN" diff --name-only "$TAG_SHA" "$BR" 2>/dev/null | tr '\n' ' ')"
if [ "$changed_lines" = "3/3" ] && [ "$files_changed" = "$CIPATH " ]; then
    pass "templates: the commit changes three lines (the pins) in one file"
else
    fail "templates: the commit changes three lines (the pins) in one file" "lines +/-: $changed_lines" "files: $files_changed"
fi
if [ "$(git -C "$ORIGIN" rev-parse "$BR~1" 2>/dev/null)" = "$TAG_SHA" ]; then
    pass "templates: the commit is on top of the tag commit"
else
    fail "templates: the commit is on top of the tag commit"
fi
if [ -z "$(git -C "$WORK" status --porcelain)" ] && [ "$(git -C "$WORK" rev-parse HEAD)" = "$TAG_SHA" ] \
    && [ -z "$(git -C "$WORK" branch --list "$BR")" ] && [ "$(git -C "$WORK" worktree list | wc -l | tr -d ' ')" = 1 ]; then
    pass "templates: the checkout, its branches, and its work trees do not change"
else
    fail "templates: the checkout, its branches, and its work trees do not change" "$(git -C "$WORK" status --porcelain)"
fi
args="$(tr '\n' ' ' < "$OUT/prcreate.args" 2>/dev/null)"
case "$args" in
    *"--base main "*"--head $BR "*"--label devkit-pin "*) pass "templates: PR has --base main, --head, and --label devkit-pin" ;;
    *) fail "templates: PR has --base main, --head, and --label devkit-pin" "args: $args" ;;
esac
if grep -qxF 'Bumps [unibrain1/devkit](https://github.com/unibrain1/devkit) from v1.0.0 to v1.1.0.' "$OUT/prcreate.body" 2>/dev/null; then
    pass "templates: PR body has the Bumps line from v1.0.0 to v1.1.0"
else
    fail "templates: PR body has the Bumps line from v1.0.0 to v1.1.0" "$(head -3 "$OUT/prcreate.body" 2>&1)"
fi
if [ -s "$OUT/labels.log" ] && ! log_has 'label create .*-R'; then
    pass "templates: makes the label in this repo before the PR"
else
    fail "templates: makes the label in this repo before the PR"
fi

# nothing to change
mkdevkit tpl-nochange reusable_v2_checks no-pins
newcase tpl-nochange
run_pins --templates v1.1.0
assert_status "templates: no pin line changes" 0
assert_out "templates: no pin line changes prints the message" "The template pins are at v1.1.0."
if [ ! -f "$OUT/prcreate.args" ] && [ -z "$(git -C "$ORIGIN" branch --list "$BR")" ] && ! log_has 'pr create'; then
    pass "templates: no pin line changes means no push and no PR"
else
    fail "templates: no pin line changes means no push and no PR"
fi

# the branch exists
mkdevkit tpl-branch reusable_v2_checks
git -C "$WORK" push -q origin "main:refs/heads/devkit-pin/v1.1.0"
newcase tpl-branch
run_pins --templates v1.1.0
assert_status "templates: the branch exists with no open PR" 1
assert_out "templates: the branch exists with no open PR prints that the branch can be partial" \
    "exists devkit-pin/v1.1.0 (no open PR, the branch can be partial: delete it, then run again)"
if [ ! -f "$OUT/prcreate.args" ]; then pass "templates: the branch exists means no PR"; else fail "templates: the branch exists means no PR"; fi

# an open PR exists
mkdevkit tpl-pr reusable_v2_checks
newcase tpl-pr
X_PR_EXISTS="https://github.com/unibrain1/devkit/pull/99" run_pins --templates v1.1.0
assert_status "templates: an open PR exists" 0
assert_out "templates: an open PR exists prints its url" "exists https://github.com/unibrain1/devkit/pull/99"
if [ -z "$(git -C "$ORIGIN" branch --list "$BR")" ] && [ ! -f "$OUT/prcreate.args" ]; then
    pass "templates: an open PR exists means no push and no PR"
else
    fail "templates: an open PR exists means no push and no PR"
fi

# not devkit
for m in nomarket othermarket badmarket; do
    mkdevkit "tpl-$m" reusable_v2_checks with-pins "$m"
    newcase "tpl-$m"
    run_pins --templates v1.1.0
    assert_status "templates: not devkit ($m) is a skip" 0
    if printf '%s' "$OUT_TXT" | grep -q 'Skip' && [ ! -s "$LOG" ] && [ -z "$(git -C "$ORIGIN" branch --list "$BR")" ]; then
        pass "templates: not devkit ($m) prints the skip line and makes no call"
    else
        fail "templates: not devkit ($m) prints the skip line and makes no call" "out: $OUT_TXT" "log: $(cat "$LOG")"
    fi
done

# bad tags
mkdevkit tpl-tag reusable_v2_checks
newcase tpl-tag
run_pins --templates v9.9.9
assert_status "templates: a tag that is not in the repo" 2
run_pins --templates main
assert_status "templates: a ref that is not vX.Y.Z" 2
run_pins --templates
assert_status "templates: no tag argument" 2

# push fails
mkdevkit tpl-push reusable_v2_checks
git -C "$WORK" remote set-url --push origin "$TMPROOT/nonexistent.git"
newcase tpl-push
run_pins --templates v1.1.0
assert_status "templates: the push fails" 1
if [ ! -f "$OUT/prcreate.args" ]; then pass "templates: the push fails means no PR"; else fail "templates: the push fails means no PR"; fi

# pr create fails
mkdevkit tpl-prfail reusable_v2_checks
newcase tpl-prfail
X_FAIL_PRCREATE=1 run_pins --templates v1.1.0
assert_status "templates: pr create fails" 1

# =======================================================================
# List
# =======================================================================

mkdevkit list reusable_v2_checks
newcase list
addrepo acme/a
addrepo acme/nowf-dir
rm -rf "$FX/r/acme/nowf-dir/wf"
addrepo acme/plain
printf '%s\n' 'acme/old' > "$FX/repos/acme.archived"
mkdir -p "$FX/r/acme/old/wf"
addwf acme/old old.yml <<'YML'
jobs:
  r:
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v0.9.0
YML
addwf acme/a review.yml <<'YML'
jobs:
  review:
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
  scan:
    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@main
  other:
    uses: actions/checkout@@@OLD@@ # v4
YML
addwf acme/a build.yaml <<'YML'
jobs:
  b:
    uses: unibrain1/devkit/.github/workflows/docker.yml@v1.0.0
  c:
    uses: unibrain1/devkit/.github/workflows/lint.yml@@@NEW@@
YML
addwf acme/a notes.txt <<'YML'
    uses: unibrain1/devkit/.github/workflows/x.yml@main
YML
addwf acme/plain ci.yml <<'YML'
jobs:
  t:
    uses: actions/checkout@v4
YML
run_pins --list acme
assert_status "list: prints the pins" 0
want="$(printf 'acme/a\t.github/workflows/build.yaml\tv1.0.0\t\nacme/a\t.github/workflows/build.yaml\t%s\t\nacme/a\t.github/workflows/review.yml\t%s\tv1.0.0\nacme/a\t.github/workflows/review.yml\tmain\t' "$TAG_SHA" "$OLD_SHA")"
assert_out "list: one row for each devkit uses line (repo, file, ref, tag); @main prints main; an archived repo, a foreign line, and a .txt file give none" "$want"
if log_has 'repo list acme .*--no-archived'; then pass "list: asks for the repos with --no-archived"; else fail "list: asks for the repos with --no-archived"; fi

: > "$LOG"
run_pins --list acme other
if grep -n 'repo list' "$LOG" | sed 's/^[0-9]*://' | awk '{ print $3 }' | tr '\n' ' ' | grep -q '^acme other $'; then
    pass "list: owners come from the arguments, in order"
else
    fail "list: owners come from the arguments, in order" "$(grep 'repo list' "$LOG")"
fi
FLOW_DEPS_OWNERS="own1 own2" run_pins --list
if grep 'repo list' "$LOG" | awk '{ print $3 }' | tr '\n' ' ' | grep -q '^own1 own2 $'; then
    pass "list: with no argument, owners come from FLOW_DEPS_OWNERS"
else
    fail "list: with no argument, owners come from FLOW_DEPS_OWNERS" "$(grep 'repo list' "$LOG")"
fi
FLOW_DEPS_OWNERS="own1" run_pins --list acme
if grep 'repo list' "$LOG" | awk '{ print $3 }' | tr '\n' ' ' | grep -q '^acme $'; then
    pass "list: an argument wins over FLOW_DEPS_OWNERS"
else
    fail "list: an argument wins over FLOW_DEPS_OWNERS" "$(grep 'repo list' "$LOG")"
fi
STUB_REPO="thirdowner/proj" run_pins --list
if grep 'repo list' "$LOG" | awk '{ print $3 }' | tr '\n' ' ' | grep -q '^thirdowner $'; then
    pass "list: with no argument and no variable, the owner is the owner of the current repo"
else
    fail "list: with no argument and no variable, the owner is the owner of the current repo" "$(grep 'repo list' "$LOG")"
fi
run_pins --list 'a;b'
assert_status "list: a bad owner name" 2
run_pins --list -x
assert_status "list: an owner that starts with a dash" 2

# no workflows folder: no row, exit 0
newcase list404
addrepo acme/none
rm -rf "$FX/r/acme/none/wf"
run_pins --list acme
assert_status "list: a repo with no .github/workflows (HTTP 404)" 0
assert_out "list: a repo with no .github/workflows gives no row" ""
case "$ERR_TXT" in
    *"acme/none: no access or no workflows folder (HTTP 404)"*) pass "list: an HTTP 404 prints one stderr line" ;;
    *) fail "list: an HTTP 404 prints one stderr line" "stderr: $ERR_TXT" ;;
esac

STUB_GH_FAIL=1 run_pins --list acme
assert_status "list: gh fails" 1

# =======================================================================
# Bump: skip
# =======================================================================

mkdevkit skip-none reusable_v2_same
newcase skip-none
addrepo acme/a
addwf acme/a r.yml <<'YML'
jobs:
  r:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
run_pins --bump v1.1.0 acme
assert_status "bump skip: no reusable file changed" 0
assert_out "bump skip: no reusable file changed prints the skip message" \
    "No reusable workflow changed since v1.0.0. No caller bump is needed."
if [ "$(put_count)" = 0 ] && ! log_has '(-X (PUT|POST)|api graphql|pr create|label create|repo list)'; then
    pass "bump skip: no reusable file changed means no write call and no repo list"
else
    fail "bump skip: no reusable file changed means no write call and no repo list" "$(cat "$LOG")"
fi

# only a file with no workflow_call changed
reusable_v2_cionly() { printf '%s\n' 'name: CI' 'on: pull_request' 'jobs: {}' > .github/workflows/ci.yml; }
mkdevkit skip-ci reusable_v2_cionly
newcase skip-ci
addrepo acme/a
addwf acme/a r.yml <<'YML'
jobs:
  r:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
run_pins --bump v1.1.0 acme
assert_status "bump skip: only a file with no workflow_call changed" 0
assert_out "bump skip: only a file with no workflow_call changed prints the skip message" \
    "No reusable workflow changed since v1.0.0. No caller bump is needed."
if [ "$(put_count)" = 0 ] && ! log_has '(-X (PUT|POST)|api graphql|pr create)'; then
    pass "bump skip: only a file with no workflow_call changed means no write call"
else
    fail "bump skip: only a file with no workflow_call changed means no write call"
fi

# no previous tag: the bump runs
mkdevkit skip-notag reusable_v2_checks with-pins "" notag1
newcase skip-notag
addrepo acme/a
addwf acme/a r.yml <<'YML'
jobs:
  r:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
run_pins --bump v1.1.0 acme
assert_status "bump skip: no previous tag" 0
if printf '%s\n' "$OUT_TXT" | grep -q '^acme/a: opened ' && [ "$(put_count)" = 1 ]; then
    pass "bump skip: no previous tag means the bump runs"
else
    fail "bump skip: no previous tag means the bump runs" "$OUT_TXT" "$ERR_TXT"
fi

# =======================================================================
# Bump: permissions
# =======================================================================

# P1: a missing scope is added, and each other line stays byte for byte.
mkdevkit perm reusable_v2_checks
newcase perm
addrepo acme/a trunk
addwf acme/a review.yml <<'YML'
# Caller of the devkit review.
name:   Review
on:
  pull_request:
jobs:
  review:
    # keep this comment
    permissions:
      contents: read   # why
      pull-requests: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
    secrets: inherit
  scan:
    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@main
YML
cp "$FX/r/acme/a/wf/review.yml" "$TMPROOT/perm-orig.yml"
expect_file "$TMPROOT/perm-want.yml" <<'YML'
# Caller of the devkit review.
name:   Review
on:
  pull_request:
jobs:
  review:
    # keep this comment
    permissions:
      contents: read   # why
      pull-requests: write
      checks: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
    secrets: inherit
  scan:
    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@main
YML
run_pins --bump v1.1.0 acme
assert_status "bump permissions: a missing scope" 0
assert_out "bump permissions: prints the opened line, after the changed-files line" \
    "Reusable workflows changed since v1.0.0: claude-review.yml.
acme/a: opened https://github.com/acme/a/pull/7"
put_content acme/a review.yml > "$TMPROOT/perm-got.yml"
assert_same "bump permissions: the commit adds checks: read and moves the pin, and each other line is the same" \
    "$TMPROOT/perm-want.yml" "$TMPROOT/perm-got.yml"
got="$(jq -r '.variables.input | [.branch.repositoryNameWithOwner, .branch.branchName, .expectedHeadOid, .message.headline] | join("|")' "$OUT/commit-acme_a.json")"
if [ "$got" = "acme/a|devkit-pin/v1.1.0|cccccccccccccccccccccccccccccccccccccccc|Bump the devkit pin to v1.1.0" ] \
    && jq -r .query "$OUT/commit-acme_a.json" | grep -q 'createCommitOnBranch(input:' && ! log_has '-X PUT'; then
    pass "bump commit: createCommitOnBranch gets the repo, the PR branch, the head, and the headline, with no contents PUT"
else
    fail "bump commit: createCommitOnBranch gets the repo, the PR branch, the head, and the headline, with no contents PUT" "got: $got" "$(cat "$LOG")"
fi
args="$(tr '\n' ' ' < "$OUT/prcreate.args" 2>/dev/null)"
case "$args" in
    *"-R acme/a "*"--base trunk "*"--head devkit-pin/v1.1.0 "*"--label devkit-pin "*) pass "bump permissions: PR goes to the default branch of the repo, with the label" ;;
    *) fail "bump permissions: PR goes to the default branch of the repo, with the label" "args: $args" ;;
esac
if grep -qxF 'Bumps [unibrain1/devkit](https://github.com/unibrain1/devkit) from v1.0.0 to v1.1.0.' "$OUT/prcreate.body" \
    && grep -qF 'checks: read' "$OUT/prcreate.body"; then
    pass "bump permissions: PR body has the Bumps line and the added permission"
else
    fail "bump permissions: PR body has the Bumps line and the added permission" "$(cat "$OUT/prcreate.body" 2>&1)"
fi
if grep -qE 'label create .*-R acme/a' "$OUT/labels.log"; then
    pass "bump permissions: makes the label in the caller repo"
else
    fail "bump permissions: makes the label in the caller repo"
fi
# order: branch, commit, then PR
n_post="$(grep -n 'git/refs' "$LOG" | head -1 | cut -d: -f1)"
n_put="$(grep -n 'api graphql' "$LOG" | head -1 | cut -d: -f1)"
n_pr="$(grep -n 'pr create' "$LOG" | head -1 | cut -d: -f1)"
if [ -n "$n_post" ] && [ -n "$n_put" ] && [ -n "$n_pr" ] && [ "$n_post" -lt "$n_put" ] && [ "$n_put" -lt "$n_pr" ]; then
    pass "bump permissions: the branch comes before the commit, and the commit before the PR"
else
    fail "bump permissions: the branch comes before the commit, and the commit before the PR" "$n_post $n_put $n_pr"
fi
# oracle
PERM_RJ="$(git -C "$WORK" show v1.1.0:.github/workflows/claude-review.yml > "$TMPROOT/perm-rw.yml"; y2j "$TMPROOT/perm-rw.yml")"
gaps_before="$(perm_gaps "$(y2j "$TMPROOT/perm-orig.yml")" "$PERM_RJ")"
gaps_after="$(perm_gaps "$(y2j "$TMPROOT/perm-got.yml")" "$PERM_RJ")"
if [ "$gaps_before" = "checks" ]; then
    pass "control: the oracle finds the gap (checks) in the caller before the bump"
else
    fail "control: the oracle finds the gap (checks) in the caller before the bump" "got: '$gaps_before'"
fi
if [ -z "$gaps_after" ]; then
    pass "bump permissions: the result has no gap by the perm_gaps oracle"
else
    fail "bump permissions: the result has no gap by the perm_gaps oracle" "gap: $gaps_after"
fi
grep -v 'checks: read' "$TMPROOT/perm-got.yml" > "$TMPROOT/perm-removed.yml"
if [ -n "$(perm_gaps "$(y2j "$TMPROOT/perm-removed.yml")" "$PERM_RJ")" ]; then
    pass "control: a result with the checks line removed fails the oracle"
else
    fail "control: a result with the checks line removed fails the oracle"
fi

# P2: read goes up to write, with a comment kept; no trailing newline kept.
mkdevkit perm-raise reusable_v2_write
newcase perm-raise
addrepo acme/a
addwf acme/a review.yml nonl <<'YML'
jobs:
  review:
    permissions:
      contents: read  # keep
      pull-requests: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@
YML
expect_file "$TMPROOT/raise-want.yml" <<'YML'
jobs:
  review:
    permissions:
      contents: write  # keep
      pull-requests: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
printf '%s' "$(cat "$TMPROOT/raise-want.yml")" > "$TMPROOT/raise-want.yml"
run_pins --bump v1.1.0 acme
assert_status "bump permissions: read goes up to write" 0
put_content acme/a review.yml > "$TMPROOT/raise-got.yml"
assert_same "bump permissions: read goes up to write in place, the comment stays, and a file with no last newline keeps none" \
    "$TMPROOT/raise-want.yml" "$TMPROOT/raise-got.yml"

# P3: write stays when the reusable asks for read.
mkdevkit perm-keep reusable_v2_read
newcase perm-keep
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
expect_file "$TMPROOT/keep-want.yml" <<'YML'
jobs:
  review:
    permissions:
      contents: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
run_pins --bump v1.1.0 acme
assert_status "bump permissions: write stays when the reusable asks for read" 0
put_content acme/a review.yml > "$TMPROOT/keep-got.yml"
assert_same "bump permissions: write stays when the reusable asks for read (only the pin moves)" \
    "$TMPROOT/keep-want.yml" "$TMPROOT/keep-got.yml"

# P4: a scope of the top-level reusable block counts.
mkdevkit perm-top reusable_v2_top
newcase perm-top
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
expect_file "$TMPROOT/top-want.yml" <<'YML'
jobs:
  review:
    permissions:
      contents: read
      issues: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
run_pins --bump v1.1.0 acme
assert_status "bump permissions: a top-level scope of the reusable" 0
put_content acme/a review.yml > "$TMPROOT/top-got.yml"
assert_same "bump permissions: a scope from the top-level block of the reusable is added" \
    "$TMPROOT/top-want.yml" "$TMPROOT/top-got.yml"

# P5: reusable permissions: {} adds nothing.
mkdevkit perm-empty reusable_v2_empty
newcase perm-empty
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
expect_file "$TMPROOT/empty-want.yml" <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
run_pins --bump v1.1.0 acme
assert_status "bump permissions: reusable permissions: {}" 0
put_content acme/a review.yml > "$TMPROOT/empty-got.yml"
assert_same "bump permissions: a reusable with permissions: {} adds nothing" \
    "$TMPROOT/empty-want.yml" "$TMPROOT/empty-got.yml"
if grep -q 'Permissions added' "$OUT/prcreate.body" && grep -q -- '- None.' "$OUT/prcreate.body"; then
    pass "bump permissions: PR body says that no permission was added"
else
    fail "bump permissions: PR body says that no permission was added"
fi

# =======================================================================
# Bump: edge cases
# =======================================================================

mkdevkit edge reusable_v2_checks

# manual forms: no block, read-all, a flow map with content, an anchor
manual_case() { # manual_case <label> <permissions lines (one string, may be empty)>
    newcase "edge-$1"
    addrepo acme/a
    {
        printf '%s\n' 'jobs:' '  review:'
        [ -z "$2" ] || printf '%s\n' "$2"
        printf '%s\n' "    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0"
    } | addwf acme/a review.yml
    run_pins --bump v1.1.0 acme
    assert_status "bump edge: $1 is manual" 0
    if printf '%s\n' "$OUT_TXT" | grep -q '^acme/a: manual ' && [ "$(put_count)" = 0 ] \
        && ! log_has '(-X (PUT|POST)|api graphql|pr create)'; then
        pass "bump edge: $1 prints manual, with no commit, no branch, and no PR"
    else
        fail "bump edge: $1 prints manual, with no commit, no branch, and no PR" "$OUT_TXT" "$ERR_TXT"
    fi
}
manual_case "a caller job with no permissions block" ""
manual_case "permissions: read-all" "    permissions: read-all"
manual_case "a flow map with content" "    permissions: { contents: read }"
manual_case "an anchor" "$(printf '    permissions: &p\n      contents: read')"

# a multi-job file with one manual job: the whole repo is manual
newcase edge-multi
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  good:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
  bad:
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
run_pins --bump v1.1.0 acme
if printf '%s\n' "$OUT_TXT" | grep -q '^acme/a: manual ' && [ "$(put_count)" = 0 ] && [ ! -f "$OUT/prcreate.args" ]; then
    pass "bump edge: one manual job makes the whole repo manual, with no commit"
else
    fail "bump edge: one manual job makes the whole repo manual, with no commit" "$OUT_TXT"
fi

# a job that calls a file with no workflow_call at the tag
newcase edge-nocall
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  r:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/ci.yml@@@OLD@@ # v1.0.0
YML
run_pins --bump v1.1.0 acme
if printf '%s\n' "$OUT_TXT" | grep -q '^acme/a: manual .*workflow_call' && [ "$(put_count)" = 0 ]; then
    pass "bump edge: a job that calls a file with no workflow_call is manual"
else
    fail "bump edge: a job that calls a file with no workflow_call is manual" "$OUT_TXT"
fi

# @main only, tag only, current
newcase edge-states
addrepo acme/main
addwf acme/main m.yml <<'YML'
jobs:
  r:
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@main
YML
addrepo acme/tagonly
addwf acme/tagonly t.yml <<'YML'
jobs:
  r:
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@v1.0.0
YML
addrepo acme/cur
addwf acme/cur c.yml <<'YML'
jobs:
  r:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
addrepo acme/nodevkit
addwf acme/nodevkit n.yml <<'YML'
jobs:
  r:
    uses: actions/checkout@v4
YML
run_pins --bump v1.1.0 acme
assert_status "bump edge: @main, tag ref, and current callers" 0
want="Reusable workflows changed since v1.0.0: claude-review.yml.
acme/main: skip main
acme/tagonly: skip tag
acme/cur: current"
assert_out "bump edge: @main is skip main, a tag ref is skip tag, a pin at the tag is current, and a repo with no devkit caller prints nothing" "$want"
if [ "$(put_count)" = 0 ] && ! log_has '(-X (PUT|POST)|api graphql|pr create)'; then
    pass "bump edge: skip main, skip tag, and current make no write call"
else
    fail "bump edge: skip main, skip tag, and current make no write call"
fi

# a pin and an @main line in one file: only the pin moves
newcase edge-mixed
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
  scan:
    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@main
YML
run_pins --bump v1.1.0 acme
if put_content acme/a review.yml | grep -qxF '    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@main'; then
    pass "bump edge: an @main line in a file with a moved pin stays @main"
else
    fail "bump edge: an @main line in a file with a moved pin stays @main"
fi

# a manual repo with an open PR for the branch prints manual, not exists
newcase edge-manual-prexists
addrepo acme/a
printf '%s\n' 'jobs:' '  review:' \
    "    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0" | addwf acme/a review.yml
X_PR_EXISTS="https://github.com/acme/a/pull/50" run_pins --bump v1.1.0 acme
if printf '%s\n' "$OUT_TXT" | grep -q '^acme/a: manual ' && ! printf '%s\n' "$OUT_TXT" | grep -q 'exists' \
    && [ "$(put_count)" = 0 ] && ! log_has '(-X (PUT|POST)|api graphql|pr create)'; then
    pass "bump edge: a manual repo with an open PR prints manual, not exists, with no commit"
else
    fail "bump edge: a manual repo with an open PR prints manual, not exists, with no commit" "$OUT_TXT" "$ERR_TXT"
fi

# a PR or the branch exists
newcase edge-prexists
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
X_PR_EXISTS="https://github.com/acme/a/pull/50" run_pins --bump v1.1.0 acme
if printf '%s\n' "$OUT_TXT" | grep -qxF 'acme/a: exists https://github.com/acme/a/pull/50' && [ "$(put_count)" = 0 ] \
    && ! log_has '(-X (PUT|POST)|api graphql|pr create)'; then
    pass "bump edge: an open PR means exists and no commit"
else
    fail "bump edge: an open PR means exists and no commit" "$OUT_TXT"
fi
X_BRANCH_EXISTS=1 run_pins --bump v1.1.0 acme
if printf '%s\n' "$OUT_TXT" | grep -qxF 'acme/a: exists devkit-pin/v1.1.0 (no open PR, the branch can be partial: delete it, then run again)' \
    && [ "$STATUS" = 1 ] && [ "$(put_count)" = 0 ] && ! log_has '(-X (PUT|POST)|api graphql|pr create)'; then
    pass "bump edge: an existing branch with no open PR is reported as partial, exit 1, and no commit"
else
    fail "bump edge: an existing branch with no open PR is reported as partial, exit 1, and no commit" "$OUT_TXT"
fi

# git/ref fails
X_FAIL_REF=1 run_pins --bump v1.1.0 acme
assert_status "bump edge: the head of the default branch cannot be read" 1
if [ "$(put_count)" = 0 ] && ! log_has '(-X (PUT|POST)|api graphql|pr create)'; then
    pass "bump edge: a git/ref failure means no branch, no commit, and no PR"
else
    fail "bump edge: a git/ref failure means no branch, no commit, and no PR"
fi

# the commit fails
rm -f "$OUT"/commit-*.json "$OUT/prcreate.args"
X_FAIL_COMMIT=all run_pins --bump v1.1.0 acme
assert_status "bump edge: the commit fails" 1
if [ ! -f "$OUT/prcreate.args" ]; then
    pass "bump edge: a commit failure means no PR"
else
    fail "bump edge: a commit failure means no PR"
fi

# a label that exists is not an error
rm -f "$OUT"/commit-*.json "$OUT/prcreate.args"
X_LABEL_EXISTS=1 run_pins --bump v1.1.0 acme
assert_status "bump edge: the label exists already" 0
if [ -f "$OUT/prcreate.args" ]; then pass "bump edge: the label exists already, and the PR opens"; else fail "bump edge: the label exists already, and the PR opens"; fi

# a failure in one repo does not stop the next
newcase edge-two
addrepo acme/a
addrepo acme/b
for r in acme/a acme/b; do
    addwf "$r" review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
done
X_FAIL_COMMIT=acme/a run_pins --bump v1.1.0 acme
assert_status "bump edge: one repo fails" 1
if printf '%s\n' "$OUT_TXT" | grep -qxF 'acme/b: opened https://github.com/acme/b/pull/7 (write: pull-requests)' \
    && [ -f "$OUT/commit-acme_b.json" ] && [ ! -f "$OUT/commit-acme_a.json" ]; then
    pass "bump edge: a failure in one repo does not stop the next repo"
else
    fail "bump edge: a failure in one repo does not stop the next repo" "$OUT_TXT"
fi

# two caller files: one commit with both
newcase edge-twofiles
addrepo acme/a
for f in one.yml two.yml; do
    addwf acme/a "$f" <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
done
run_pins --bump v1.1.0 acme
assert_status "bump commit: two caller files" 0
paths="$(jq -r '[.variables.input.fileChanges.additions[].path] | join(" ")' "$OUT/commit-acme_a.json")"
if [ "$(grep -c 'api graphql' "$LOG")" = 1 ] && [ "$paths" = ".github/workflows/one.yml .github/workflows/two.yml" ] \
    && put_content acme/a two.yml | grep -qF "claude-review.yml@$TAG_SHA # v1.1.0"; then
    pass "bump commit: two caller files go in one commit"
else
    fail "bump commit: two caller files go in one commit" "paths: $paths" "$(cat "$LOG")"
fi

# a file that changed between the read and the head
caller_blob() {
    newcase edge-blob
    addrepo acme/a
    addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
    echo "$FOREIGN_SHA" > "$FX/r/acme/a/wf/review.yml.head.sha"
}
caller_blob
run_pins --bump v1.1.0 acme
assert_status "bump commit: a file that changed after the read" 1
if printf '%s' "$ERR_TXT" | grep -q 'review.yml changed after the read' && ! log_has '(-X (PUT|POST)|api graphql|pr create|label create)'; then
    pass "bump commit: a blob SHA that differs at the head makes no branch, no commit, and no PR"
else
    fail "bump commit: a blob SHA that differs at the head makes no branch, no commit, and no PR" "stderr: $ERR_TXT" "$(cat "$LOG")"
fi

# bad arguments
newcase edge-args
for a in "--bump" "--bump nottag" "--bump v9.9.9" "--bump v1.1.0 a;b" "--bogus" ""; do
    # shellcheck disable=SC2086
    run_pins $a
    assert_status "bump edge: bad arguments '$a'" 2
done

# =======================================================================
# Review fixes: partial branch, trailing bytes, tags on origin, tag order,
# unreadable lines, links, write marks
# =======================================================================

caller_one() { # caller_one <case>: a repo acme/a with one good job
    newcase "$1"
    addrepo acme/a
    addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
}

# --- B1: a failed bump leaves no branch -----------------------------------
mkdevkit b1 reusable_v2_checks
BRANCH_REF="repos/acme/a/git/refs/heads/devkit-pin/v1.1.0"

caller_one b1-commit
X_FAIL_COMMIT=all run_pins --bump v1.1.0 acme
assert_status "partial branch: the commit fails" 1
if grep -qxF "$BRANCH_REF" "$OUT/deletes.log" 2>/dev/null && printf '%s' "$ERR_TXT" | grep -q 'deleted again'; then
    pass "partial branch: a commit failure deletes the branch again and says so"
else
    fail "partial branch: a commit failure deletes the branch again and says so" "stderr: $ERR_TXT"
fi

caller_one b1-commitdel
X_FAIL_COMMIT=all X_FAIL_DELETE=1 run_pins --bump v1.1.0 acme
assert_status "partial branch: the commit and the delete fail" 1
if printf '%s' "$ERR_TXT" | grep -q 'is still there, AND it can hold a part of the change. Delete it by hand' \
    && [ ! -f "$OUT/deletes.log" ]; then
    pass "partial branch: a failed delete is reported loudly, with the delete-it advice"
else
    fail "partial branch: a failed delete is reported loudly, with the delete-it advice" "stderr: $ERR_TXT"
fi

caller_one b1-pr
X_FAIL_PRCREATE=1 run_pins --bump v1.1.0 acme
assert_status "partial branch: pr create fails" 1
if grep -qxF "$BRANCH_REF" "$OUT/deletes.log" 2>/dev/null; then
    pass "partial branch: a pr create failure deletes the branch again"
else
    fail "partial branch: a pr create failure deletes the branch again" "stderr: $ERR_TXT"
fi

caller_one b1-label
X_FAIL_LABEL=1 run_pins --bump v1.1.0 acme
assert_status "partial branch: the label cannot be made" 1
if ! log_has '-X (PUT|POST)|api graphql' && [ "$(put_count)" = 0 ]; then
    pass "partial branch: the label is made before the branch, so a label failure makes no branch"
else
    fail "partial branch: the label is made before the branch, so a label failure makes no branch" "$(cat "$LOG")"
fi

# templates: pr create fails, the pushed branch is deleted again
mkdevkit b1-tpl reusable_v2_checks
newcase b1-tpl
X_FAIL_PRCREATE=1 run_pins --templates v1.1.0
assert_status "partial branch: templates pr create fails" 1
if [ -z "$(git -C "$ORIGIN" branch --list "$BR")" ] && printf '%s' "$ERR_TXT" | grep -q 'deleted from origin again'; then
    pass "partial branch: templates delete the pushed branch again when pr create fails"
else
    fail "partial branch: templates delete the pushed branch again when pr create fails" "stderr: $ERR_TXT"
fi
mkdevkit b1-tpl2 reusable_v2_checks
# shellcheck disable=SC2016 # hook text, not shell text here
printf '%s\n' '#!/bin/sh' 'while read -r old new ref; do' '  [ "$new" = 0000000000000000000000000000000000000000 ] && exit 1' 'done' 'exit 0' > "$ORIGIN/hooks/pre-receive"
chmod +x "$ORIGIN/hooks/pre-receive"
newcase b1-tpl2
X_FAIL_PRCREATE=1 run_pins --templates v1.1.0
assert_status "partial branch: templates pr create and the delete fail" 1
if [ -n "$(git -C "$ORIGIN" branch --list "$BR")" ] && printf '%s' "$ERR_TXT" | grep -q 'is still on origin. Delete it by hand'; then
    pass "partial branch: templates report loudly when the branch cannot be deleted"
else
    fail "partial branch: templates report loudly when the branch cannot be deleted" "stderr: $ERR_TXT"
fi

# --- templates: -R from the origin URL -------------------------------------
mkdevkit rflag reusable_v2_checks
git -C "$WORK" remote set-url origin "https://github.com/unibrain1/devkit.git"
git -C "$WORK" config "url.${ORIGIN}.insteadOf" "https://github.com/unibrain1/devkit.git"
newcase rflag
run_pins --templates v1.1.0
if [ "$STATUS" = 0 ] && log_has 'pr list -R unibrain1/devkit ' && log_has 'pr create -R unibrain1/devkit ' \
    && log_has 'label create .*-R unibrain1/devkit'; then
    pass "templates: gh runs with -R from the github.com URL of origin"
else
    fail "templates: gh runs with -R from the github.com URL of origin" "status $STATUS" "$(cat "$LOG")" "$ERR_TXT"
fi

# --- trailing bytes of a pin line -------------------------------------------
TRIAGE="$REAL_REPO/plugins/flow/bin/flow-deps-triage"
dependabot_match() { # dependabot_match <line>: print "from to" by the regex of flow-deps-triage
    local cap
    cap="$(grep -o 'capture("^Bumps[^"]*")' "$TRIAGE" | head -1)"
    [ -n "$cap" ] || return 1
    jq -ner --arg l "$1" "\$l | ${cap} | \"\\(.from) \\(.to)\"" 2>/dev/null
}
if [ -z "$(dependabot_match 'Bumps [unibrain1/devkit](https://x) from an older version to v1.1.0.')" ] \
    && [ "$(dependabot_match 'Bumps [unibrain1/devkit](https://x) from v1.0.0 to v1.1.0.')" = "v1.0.0 v1.1.0" ]; then
    pass "control: the Dependabot regex of flow-deps-triage rejects a multi-word old version and accepts a one-word one"
else
    fail "control: the Dependabot regex of flow-deps-triage rejects a multi-word old version and accepts a one-word one"
fi

mkdevkit ws reusable_v2_checks ws
newcase ws
run_pins --templates v1.1.0
assert_status "trailing bytes: templates with trailing spaces, a tab, and CRLF" 0
WSDIR="plugins/flow/templates/site/.github/workflows"
{
    printf '%s\n' 'jobs:' '  a:'
    printf '%s\n' "    uses: unibrain1/devkit/.github/workflows/claude-review.yml@$TAG_SHA # v1.1.0   "
    printf '%s\n' '  b:'
    printf '%s\t\n' "    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@$TAG_SHA # v1.1.0"
} > "$TMPROOT/ws-want-ci.yml"
{
    printf 'jobs:\r\n  a:\r\n'
    printf '%s\r\n' "    uses: unibrain1/devkit/.github/workflows/claude-review.yml@$TAG_SHA # v1.1.0"
    printf '  b:\r\n'
    printf '%s\r\n' "    uses: unibrain1/devkit/.github/workflows/secrets-scan.yml@$TAG_SHA # v1.1.0"
} > "$TMPROOT/ws-want-crlf.yml"
git -C "$ORIGIN" show "$BR:$WSDIR/ci.yml" > "$TMPROOT/ws-got-ci.yml" 2>/dev/null
git -C "$ORIGIN" show "$BR:$WSDIR/crlf.yml" > "$TMPROOT/ws-got-crlf.yml" 2>/dev/null
assert_same "trailing bytes: templates keep trailing spaces and a tab of a pin line byte for byte" "$TMPROOT/ws-want-ci.yml" "$TMPROOT/ws-got-ci.yml"
assert_same "trailing bytes: templates keep the CRLF of a pin line byte for byte" "$TMPROOT/ws-want-crlf.yml" "$TMPROOT/ws-got-crlf.yml"
bumps_line="$(head -1 "$OUT/prcreate.body")"
if [ "$(dependabot_match "$bumps_line")" = "v1.0.0 v1.1.0" ]; then
    pass "Bumps line: the templates PR body matches the Dependabot regex of flow-deps-triage"
else
    fail "Bumps line: the templates PR body matches the Dependabot regex of flow-deps-triage" "line: $bumps_line"
fi

# a caller with trailing spaces: kept byte for byte
mkdevkit wsb reusable_v2_checks
newcase wsb
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
expect_file "$TMPROOT/wsb-want.yml" <<'YML'
jobs:
  review:
    permissions:
      contents: read
      checks: read
      pull-requests: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
run_pins --bump v1.1.0 acme
put_content acme/a review.yml > "$TMPROOT/wsb-got.yml"
assert_same "trailing bytes: bump keeps the trailing spaces of a pin line byte for byte" "$TMPROOT/wsb-want.yml" "$TMPROOT/wsb-got.yml"

# a CRLF caller: the reader cannot read it, so the repo is manual, no write
newcase crlf
addrepo acme/a
printf 'jobs:\r\n  review:\r\n    permissions:\r\n      contents: read\r\n    uses: unibrain1/devkit/.github/workflows/claude-review.yml@%s # v1.0.0\r\n' "$OLD_SHA" > "$FX/r/acme/a/wf/review.yml"
git hash-object "$FX/r/acme/a/wf/review.yml" > "$FX/r/acme/a/wf/review.yml.sha"
run_pins --bump v1.1.0 acme
if printf '%s\n' "$OUT_TXT" | grep -q '^acme/a: manual ' && [ "$(put_count)" = 0 ] && ! log_has '(-X (PUT|POST)|api graphql|pr create)'; then
    pass "trailing bytes: a CRLF caller file is manual (the permission reader cannot read it), with no write"
else
    fail "trailing bytes: a CRLF caller file is manual (the permission reader cannot read it), with no write" "$OUT_TXT"
fi

# --- A1: the tag must be on origin, at the same commit ----------------------
run_mode() { # run_mode <--templates|--bump>
    if [ "$1" = --templates ]; then run_pins --templates v1.1.0; else run_pins --bump v1.1.0 acme; fi
}
mkdevkit tagmis reusable_v2_checks
git -C "$WORK" tag -f v1.1.0 v1.0.0 > /dev/null
newcase tagmis
addrepo acme/a
for m in --templates --bump; do
    run_mode "$m"
    if [ "$STATUS" = 2 ] && printf '%s' "$ERR_TXT" | grep -q 'on origin' && [ ! -s "$LOG" ]; then
        pass "origin tag: $m exits 2 with no gh call when the local tag is not the tag on origin"
    else
        fail "origin tag: $m exits 2 with no gh call when the local tag is not the tag on origin" "status $STATUS" "$ERR_TXT" "$(cat "$LOG")"
    fi
done
mkdevkit tagmiss reusable_v2_checks
git -C "$ORIGIN" tag -d v1.1.0 > /dev/null
newcase tagmiss
addrepo acme/a
for m in --templates --bump; do
    run_mode "$m"
    if [ "$STATUS" = 2 ] && printf '%s' "$ERR_TXT" | grep -q 'is not on origin' && [ ! -s "$LOG" ]; then
        pass "origin tag: $m exits 2 with no gh call when the tag is not on origin"
    else
        fail "origin tag: $m exits 2 with no gh call when the tag is not on origin" "status $STATUS" "$ERR_TXT" "$(cat "$LOG")"
    fi
done
mkdevkit tagann reusable_v2_checks
git -C "$WORK" tag -d v1.1.0 > /dev/null
git -C "$WORK" tag -a v1.1.0 -m annotated
git -C "$WORK" push -q -f origin refs/tags/v1.1.0
newcase tagann
run_pins --templates v1.1.0
if [ "$STATUS" = 0 ] && printf '%s' "$OUT_TXT" | grep -q '^opened '; then
    pass "origin tag: an annotated tag matches by its peeled commit"
else
    fail "origin tag: an annotated tag matches by its peeled commit" "status $STATUS" "$OUT_TXT" "$ERR_TXT"
fi
OUT_TXT="$(cd "$TMPROOT" && PATH="$BIN:$PATH" "$SCRIPT" --list 2>"$TMPROOT/stderr")"
STATUS=$?
ERR_TXT="$(cat "$TMPROOT/stderr")"
if [ "$STATUS" = 2 ] && printf '%s' "$ERR_TXT" | grep -q 'not in a git repository'; then
    pass "outside a git repository: exit 2"
else
    fail "outside a git repository: exit 2" "status $STATUS" "$ERR_TXT"
fi

# --- the previous tag is a milestone tag -------------------------------------
mkdevkit hotfix reusable_v2_same
release v1.1.1 reusable_v2_checks
release v1.2.0
newcase hotfix
run_pins --bump v1.2.0 acme
assert_out "previous tag: a hotfix that changed a reusable workflow does not hide the change" \
    "Reusable workflows changed since v1.1.0: claude-review.yml."

mkdevkit order reusable_v2_checks
git -C "$WORK" tag v1.0.1 v1.0.0
git -C "$WORK" push -q origin refs/tags/v1.0.1
release v1.2.0 reusable_v2_same
newcase order
run_pins --bump v1.2.0 acme
assert_out "previous tag: tags v1.0.0, v1.0.1, v1.1.0 and --bump v1.2.0 use v1.1.0" \
    "No reusable workflow changed since v1.1.0. No caller bump is needed."

mkdevkit vsort reusable_v2_checks
# A text sort puts v1.9.0 above v1.10.0. It then drops v1.9.0 and takes
# v1.1.0, so the message names the wrong tag.
git -C "$WORK" tag v1.9.0 v1.1.0
git -C "$WORK" push -q origin refs/tags/v1.9.0
release v1.10.0 reusable_v2_same
newcase vsort
run_pins --bump v1.10.0 acme
assert_out "previous tag: v1.9.0 is below v1.10.0 (a version sort, not a text sort)" \
    "No reusable workflow changed since v1.9.0. No caller bump is needed."

mkdevkit rc reusable_v2_checks
release v1.2.0-rc1 reusable_v2_write
release v1.2.0
newcase rc
run_pins --bump v1.2.0 acme
assert_out "previous tag: a pre-release tag is ignored" \
    "Reusable workflows changed since v1.1.0: claude-review.yml."

# --- files and folders that the script cannot read ---------------------------
mkdevkit unread reusable_v2_checks
unread_case() { # unread_case <label> <uses line, with @@OLD@@ if needed>
    newcase "unread-$1"
    addrepo acme/a
    {
        printf '%s\n' 'jobs:' '  r:' '    permissions:' '      contents: read'
        printf '%s\n' "$2"
    } | addwf acme/a review.yml
    run_pins --bump v1.1.0 acme
    if printf '%s\n' "$OUT_TXT" | grep -qxF 'acme/a: manual .github/workflows/review.yml has a devkit line the script cannot read' \
        && [ "$(put_count)" = 0 ]; then
        pass "unreadable line: $1 is manual, not skip tag"
    else
        fail "unreadable line: $1 is manual, not skip tag" "$OUT_TXT" "$ERR_TXT"
    fi
}
unread_case "a quoted uses value" '    uses: "unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@"'
unread_case "a uses value with no ref" '    uses: unibrain1/devkit/.github/workflows/claude-review.yml'
unread_case "a flow-style job map" '    x: { uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ }'
newcase unread-comment
addrepo acme/a
addwf acme/a review.yml <<'YML'
# uses: unibrain1/devkit/.github/workflows/old.yml@@@OLD@@
jobs:
  r:
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@v1.0.0
YML
run_pins --bump v1.1.0 acme
if printf '%s\n' "$OUT_TXT" | grep -qxF 'acme/a: skip tag'; then
    pass "unreadable line: a commented uses line is not a devkit line (skip tag)"
else
    fail "unreadable line: a commented uses line is not a devkit line (skip tag)" "$OUT_TXT"
fi

mkdevkit notpl reusable_v2_checks none
newcase notpl
run_pins --templates v1.1.0
if [ "$STATUS" = 1 ] && printf '%s' "$ERR_TXT" | grep -q 'no template workflow file' && ! log_has 'pr create' \
    && [ -z "$(git -C "$ORIGIN" branch --list "$BR")" ]; then
    pass "templates: no template workflow file at all exits 1 with a message, and pushes nothing"
else
    fail "templates: no template workflow file at all exits 1 with a message, and pushes nothing" "status $STATUS" "$OUT_TXT" "$ERR_TXT"
fi

mkdevkit e404 reusable_v2_checks
newcase e404
addrepo acme/none
rm -rf "$FX/r/acme/none/wf"
run_pins --bump v1.1.0 acme
assert_status "bump: an HTTP 404 does not fail the run" 0
case "$ERR_TXT" in
    *"acme/none: no access or no workflows folder (HTTP 404)"*) pass "bump: an HTTP 404 prints one stderr line" ;;
    *) fail "bump: an HTTP 404 prints one stderr line" "$ERR_TXT" ;;
esac

# --- links and control characters --------------------------------------------
mkdevkit link reusable_v2_checks link
newcase link
run_pins --templates v1.1.0
mode_of_link="$(git -C "$ORIGIN" ls-tree "$BR" "$WSDIR/a-link.yml" 2>/dev/null | cut -d' ' -f1)"
if [ "$STATUS" = 0 ] && printf '%s' "$ERR_TXT" | grep -q 'a-link.yml: it is a symlink' && [ "$mode_of_link" = 120000 ] \
    && ! grep -q 'a-link.yml' "$OUT/prcreate.body"; then
    pass "templates: a symlink is skipped with a stderr line, and stays a symlink in the PR"
else
    fail "templates: a symlink is skipped with a stderr line, and stays a symlink in the PR" "status $STATUS" "mode: $mode_of_link" "$ERR_TXT"
fi

newcase ctl
addrepo acme/a
touch "$FX/r/acme/a/wf/$(printf 'bad\001name.yml')"
printf 'acme/c\001d\n' >> "$FX/repos/acme"
run_pins --list acme
if ! printf '%s' "$ERR_TXT" | LC_ALL=C grep -q "$(printf '\001')" && printf '%s' "$ERR_TXT" | grep -q 'bad?name.yml' \
    && printf '%s' "$ERR_TXT" | grep -q 'acme/c?d'; then
    pass "skip messages print a control character of a repo or file name as ?"
else
    fail "skip messages print a control character of a repo or file name as ?" "$(printf '%s' "$ERR_TXT" | od -c | head -5)"
fi

# --- write marks in the PR -------------------------------------------------
mkdevkit wmark reusable_v2_write
newcase wmark
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
run_pins --bump v1.1.0 acme
if printf '%s\n' "$OUT_TXT" | grep -qxF 'acme/a: opened https://github.com/acme/a/pull/7 (write: contents, pull-requests)' \
    && grep -qxF 'WRITE: contents' "$OUT/prcreate.body" && grep -qxF 'WRITE: pull-requests' "$OUT/prcreate.body"; then
    pass "write marks: a raised and a new write scope are on the opened line and each on a WRITE line in the PR body"
else
    fail "write marks: a raised and a new write scope are on the opened line and each on a WRITE line in the PR body" "$OUT_TXT" "$(cat "$OUT/prcreate.body" 2>&1)"
fi
mkdevkit wnone reusable_v2_read
newcase wnone
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
run_pins --bump v1.1.0 acme
if printf '%s\n' "$OUT_TXT" | grep -qxF 'acme/a: opened https://github.com/acme/a/pull/7' && ! grep -q '^WRITE:' "$OUT/prcreate.body"; then
    pass "write marks: no scope rises to write, so the line has no write list and the body no WRITE line"
else
    fail "write marks: no scope rises to write, so the line has no write list and the body no WRITE line" "$OUT_TXT"
fi

# --- permission reader: edge forms ------------------------------------------
mkdevkit edgeforms reusable_v2_checks
edge_case() { # edge_case <label> <manual|file> <want-file or "">; the caller file is stdin
    newcase "form-$1"
    addrepo acme/a
    addwf acme/a review.yml
    run_pins --bump v1.1.0 acme
    if [ "$2" = manual ]; then
        if printf '%s\n' "$OUT_TXT" | grep -q '^acme/a: manual ' && [ "$(put_count)" = 0 ] && ! log_has '(-X (PUT|POST)|api graphql|pr create)'; then
            pass "permission reader: $1 is manual, with no write"
        else
            fail "permission reader: $1 is manual, with no write" "$OUT_TXT" "$ERR_TXT"
        fi
    else
        put_content acme/a review.yml > "$TMPROOT/form-got.yml"
        assert_same "permission reader: $1 changes the real block, and nothing else" "$3" "$TMPROOT/form-got.yml"
    fi
}
expect_file "$TMPROOT/form-comment-want.yml" <<'YML'
jobs:
  review:
    # permissions:
    #   contents: write
    permissions:
      contents: read
      checks: read
      pull-requests: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
edge_case "a permissions: line in a comment" file "$TMPROOT/form-comment-want.yml" <<'YML'
jobs:
  review:
    # permissions:
    #   contents: write
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
expect_file "$TMPROOT/form-with-want.yml" <<'YML'
jobs:
  review:
    permissions:
      contents: read
      checks: read
      pull-requests: write
    with:
      permissions: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
edge_case "a permissions key inside a with: block" file "$TMPROOT/form-with-want.yml" <<'YML'
jobs:
  review:
    permissions:
      contents: read
    with:
      permissions: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
edge_case "a quoted level" manual "" <<'YML'
jobs:
  review:
    permissions:
      contents: "read"
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
printf '%s\n' 'jobs:' '  review:' "$(printf '\tpermissions:')" "$(printf '\t  contents: read')" \
    "    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0" > "$TMPROOT/form-tab.yml"
edge_case "a tab indent" manual "" < "$TMPROOT/form-tab.yml"
expect_file "$TMPROOT/form-note-want.yml" <<'YML'
jobs:
  review:
    permissions: # note
      contents: read
      checks: read
      pull-requests: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
edge_case "permissions: with a comment after it" file "$TMPROOT/form-note-want.yml" <<'YML'
jobs:
  review:
    permissions: # note
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML

# two jobs raised in one file, and two scopes added to one job
expect_file "$TMPROOT/form-two-want.yml" <<'YML'
jobs:
  a:
    permissions:
      contents: read
      checks: read
      pull-requests: write
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
  b:
    permissions:
      checks: read
      pull-requests: write
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
YML
newcase form-two
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  a:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
  b:
    permissions:
      checks: none
      pull-requests: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
run_pins --bump v1.1.0 acme
put_content acme/a review.yml > "$TMPROOT/form-two-got.yml"
assert_status "permission reader: two jobs in one file" 0
assert_same "permission reader: two scopes added to one job and two jobs raised in one file" "$TMPROOT/form-two-want.yml" "$TMPROOT/form-two-got.yml"

# the block is the last in a file with no final newline
newcase form-last
addrepo acme/a
addwf acme/a review.yml nonl <<'YML'
jobs:
  review:
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
    permissions:
      contents: read
YML
expect_file "$TMPROOT/form-last-want.yml" <<'YML'
jobs:
  review:
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@NEW@@ # v1.1.0
    permissions:
      contents: read
      checks: read
      pull-requests: write
YML
printf '%s' "$(cat "$TMPROOT/form-last-want.yml")" > "$TMPROOT/form-last-want.yml"
run_pins --bump v1.1.0 acme
put_content acme/a review.yml > "$TMPROOT/form-last-got.yml"
assert_same "permission reader: a scope added to the last block of a file with no final newline keeps that form" \
    "$TMPROOT/form-last-want.yml" "$TMPROOT/form-last-got.yml"

# the jobs != pins guard
edge_case "a quoted job key (more pins than readable jobs)" manual "" <<'YML'
jobs:
  "review":
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@ # v1.0.0
YML
if printf '%s\n' "$OUT_TXT" | grep -q 'a job form that the script cannot read'; then
    pass "permission reader: a quoted job key is caught by the jobs-and-pins guard"
else
    fail "permission reader: a quoted job key is caught by the jobs-and-pins guard" "$OUT_TXT"
fi

# the Bumps line of a bump PR
newcase bumpline
addrepo acme/a
addwf acme/a review.yml <<'YML'
jobs:
  review:
    permissions:
      contents: read
    uses: unibrain1/devkit/.github/workflows/claude-review.yml@@@OLD@@
YML
run_pins --bump v1.1.0 acme
bumps_line="$(head -1 "$OUT/prcreate.body")"
if [ "$(dependabot_match "$bumps_line")" = "$OLD_SHA v1.1.0" ]; then
    pass "Bumps line: the bump PR body matches the Dependabot regex of flow-deps-triage (a pin with no comment)"
else
    fail "Bumps line: the bump PR body matches the Dependabot regex of flow-deps-triage (a pin with no comment)" "line: $bumps_line"
fi

# =======================================================================
# Docs
# =======================================================================

DOC="$REAL_REPO/docs/ci-workflows.md"
# The "Devkit pin rule" section only, up to the next "## " heading.
RULE_SECTION="$(awk '/^## Devkit pin rule/ { on = 1; next } /^## / { on = 0 } on' "$DOC")"
rule_check() { # rule_check <label> <pattern>: in the Devkit pin rule section
    if printf '%s\n' "$RULE_SECTION" | grep -qE -- "$2"; then pass "docs: $1"; else fail "docs: $1" "no match in the Devkit pin rule section for: $2"; fi
}
if [ -n "$RULE_SECTION" ]; then pass "control: the Devkit pin rule section is found"; else fail "control: the Devkit pin rule section is found"; fi
rule_check "the pin rule names flow-devkit-pins" 'flow-devkit-pins'
rule_check "the pin rule names the devkit-pin label" 'devkit-pin'
# shellcheck disable=SC2016 # a regex with backquotes, not shell text
rule_check "the pin rule says that @stable is rejected" '`@stable`.* is rejected'
rule_check "the pin rule says that the template pin lags one release" 'template pin lags one release'
rule_check "the pin rule says that /flow:deps merges the PRs at a milestone boundary (AC 6)" '/flow:deps. lists them and merges'
rule_check "the pin rule says that GitHub signs the bump commit (#352)" 'GitHub signs that commit'
# The permissions rule is above the pin rule section, so these two read the
# whole file, with the line breaks removed.
flat="$(tr '\n' ' ' < "$DOC")"
doc_check() { # doc_check <label> <pattern>: anywhere in the file
    if printf '%s\n' "$flat" | grep -qE -- "$2"; then pass "docs: $1"; else fail "docs: $1" "no match in $DOC for: $2"; fi
}
doc_check "a hotfix tag is never the previous tag (#330)" 'A hotfix tag is +never the previous tag: the bump to v1\.10\.0 compared with v1\.9\.0, not with +v1\.9\.1'
# shellcheck disable=SC2016 # a regex with backquotes, not shell text
doc_check "a job with no permissions block is manual (#330)" '`flow-devkit-pins --bump` also reports `manual` for a job with no block'
# shellcheck disable=SC2016 # a regex with backquotes, not shell text
doc_check "the node-site callers set contents: read (#330)" '`node-site.yml` and `secrets-scan.yml` callers need only read access, but they set `contents: read`'

harness_report
