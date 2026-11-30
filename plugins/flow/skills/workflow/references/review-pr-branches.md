# review-pr branches

Rare branches of `/flow:review-pr`. The command names the heading to read.

## review-pr Step 4.5: Fact-check procedure

`flow:comment-analyzer` reviews comment quality. It does not check that the factual claims of a comment are true. Examples of a factual claim are endpoint contracts, response shapes, "the only path that does X", field names, framework behavior, and required values.

When a changed or added comment makes a factual claim about the codebase, check it with a **fresh agent that has no prior context on this branch, this conversation, or this PR**. Launch it with the `Agent` tool and `subagent_type: "general-purpose"`. Do not use `fork`: a fork inherits this conversation. The prompt must:

- Name the files and the comments to audit, quoted verbatim.
- Tell the agent to treat every factual claim as **unverified and to be falsified**.
- Require the agent to re-derive each claim from source: grep the repo for code paths that the comment says do not exist, read the endpoint or function that the comment names, query a live DB if the claim is about data, and check framework defaults against the actual markup or library.
- Ask for one verdict per claim: VERIFIED (with the file:line or query result that proves it) or CONTRADICTED/UNVERIFIABLE (with what was found instead).

Put each CONTRADICTED/UNVERIFIABLE finding in the Step 5 Blocking table. Do not report VERIFIED findings.

## review-pr Step 4.6: Combine group

The plan has a line that starts `**Combine group:** combined with`. This branch also implements each issue in that line. List them:

```bash
grep -E '^\*\*Combine group:\*\* combined with' <plan-file> | grep -oE '#[0-9]+' | tr -d '#'
```

Read each listed issue with the same `gh issue view` command. The spec is every issue in the group.
