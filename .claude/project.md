# Project facts for devkit commands

- test: `bash tests/run.sh`
- lint: `.github/scripts/lint-flow-text.sh && npx --no-install markdownlint-cli2 && yamllint --strict . && actionlint && shellcheck plugins/flow/bin/flow-* plugins/flow/bin/lib/*.sh plugins/flow/hooks/*.sh plugins/flow/templates/*/.claude/hooks/*.sh tests/*.sh tests/*/*.sh .github/scripts/*.sh`
- plans: `docs/plans`
- release_notes: `docs/releases/{version}.md`
- private_paths: `docs/plans`
- deploy: see docs/install.md
- family: `other`
