# groom-backlog rare branches

`/flow:groom-backlog` reads one heading of this file when it takes a rare
branch. Do each step of the heading, then go back to the command.

## groom-backlog Step 3: New milestone number

Pick the version number by the existing scheme: the
highest major version in use, and the next minor after the highest minor of
that major, across all milestones, open or closed. This prints the highest
`<major> <minor>` pair. The new milestone is `v<major>.<minor + 1>.0`:

```bash
gh api "repos/$REPO/milestones?state=all&per_page=100" --paginate \
  --jq '.[].title' | sed -nE 's/^v([0-9]+)\.([0-9]+).*/\1 \2/p' \
  | sort -k1,1n -k2,2n | tail -1
```

Numbered milestones are not always chronological. A new theme takes the
next open minor, not a slot inside an existing sub-sequence.

Before you create the milestone, state the computed number. Check it
against the full title list that the command printed. Do not skip this
check.

## groom-backlog Step 3.5: Age-out

**Exempt issues.** Never age out an issue that has any of these:

- Any milestone.
- The label `signal:forced`, `component: security`, or `gate-critical`.

**Human comment.** A comment counts only when `user.type` is not `"Bot"`
and the body does not start with `Marked stale:` (the warning that this
step posts). Label, milestone, and title changes are events, not comments.
They do not count. To get the date of the newest human comment on issue
`<n>` (empty output means none):

```bash
gh api "repos/$REPO/issues/<n>/comments?per_page=100" --paginate \
  --jq '.[] | select(.user.type != "Bot") | select(.body | startswith("Marked stale:") | not) | .created_at' \
  | sort | tail -1
```

**A. Warn.** Find the open issues created more than 180 days ago that are
not exempt and not already `stale`:

```bash
CUTOFF=$(date -u -v-180d +%Y-%m-%d)
gh issue list --repo $REPO --state open --limit 1000 \
  --search "created:<$CUTOFF -label:signal:forced -label:\"component: security\" -label:gate-critical -label:stale" \
  --json number,title,createdAt,milestone \
  --jq '.[] | select(.milestone == null) | "#\(.number) \(.createdAt[:10]) \(.title)"'
```

For each result, get the newest human comment. Propose **Warn** when there
is none, or when it is older than `$CUTOFF`.

**B. Close.** Find the open issues that have the `stale` label:

```bash
gh issue list --repo $REPO --state open --label stale --limit 1000 \
  --json number,title,milestone,labels \
  --jq '.[] | "#\(.number) [\(.milestone.title // "no milestone")] [\([.labels[].name] | join(", "))] \(.title)"'
```

For each result, find when the `stale` label was added. The newest
`labeled` event for `stale` gives the date:

```bash
gh api "repos/$REPO/issues/<n>/events?per_page=100" --paginate \
  --jq '.[] | select(.event == "labeled" and .label.name == "stale") | .created_at' \
  | sort | tail -1
```

Then get the newest human comment. Propose one action:

- **Remove stale** — the issue is now exempt, or it has a human comment
  after the label date.
- **Close** — the label date is 14 or more days ago
  (`date -u -v-14d +%Y-%m-%dT%H:%M:%SZ` prints that limit), and no human
  comment came after it.
- Otherwise — no action. The 14 days have not passed.
