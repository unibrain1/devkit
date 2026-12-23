# new-project family branches

`/flow:new-project` reads one heading of this file for the family that the
user chose. Do each step of the heading, then go back to the command.

## new-project Step 4: Family questions

Ask the questions of the chosen family, with the round rules of Step 4.

For `web-app`:

1. Stack: `Node and npm`, `PHP and Composer`. The Dependabot ecosystem is
   `npm` or `composer`.
2. Host: `cloudflare-pages`, `a2-tag`. Ask this question only if the
   deploy target is not Cloudflare Pages or A2 Hosting. Otherwise, use
   `cloudflare-pages` for Cloudflare Pages and `a2-tag` for A2 Hosting.
3. Version form: `npm` (`package.json` holds the version), `VERSION file`
   (for another stack).
4. Type check: `Yes`, `No`.
5. Fast tests (a quick test command for each commit): `Yes`, `No`.

For `container-ghcr`:

1. Stack ecosystem for Dependabot: `npm`, `pip`, `gomod`. The user can
   type another ecosystem with `Other`.
2. Fast tests (a quick test command for each commit): `Yes`, `No`.

For `ios-app`:

1. Xcode file: `Project (.xcodeproj)`, `Workspace (.xcworkspace)`.
2. Swift package (the app uses a Swift package): `Yes`, `No`.
3. Simulator device. Before you ask, run
   `xcrun simctl list devices available`. Offer up to 4 iPhone names from
   its output. If the command fails, offer one iPhone name. The user can
   type a name with `Other`.

## new-project Step 5: iOS test value

Make the `test` value with this form:

```sh
xcodebuild test -project "<App>.xcodeproj" -scheme "<Scheme>" -destination "platform=iOS Simulator,name=<device>"
```

For a workspace, use `-workspace "<App>.xcworkspace"` in place of
`-project`. If the command pipes the output to a formatter, start it with
`set -o pipefail;`.

## new-project Step 7: Version form values

For `web-app`, the version form gives `milestone_setup` and `release_checks`.

For the npm form:

```text
milestone_setup: npm version "$(git branch --show-current | sed 's#^milestone/v##')" --no-git-tag-version --allow-same-version
release_checks: test "milestone/v$(jq -r .version package.json)" = "$(git branch --show-current)" || { echo "package.json version does not match the milestone branch" >&2; exit 1; }
```

For the VERSION file form:

```text
milestone_setup: git branch --show-current | sed 's#^milestone/v##' > VERSION
release_checks: test "milestone/v$(cat VERSION)" = "$(git branch --show-current)" || { echo "VERSION does not match the milestone branch" >&2; exit 1; }
```

## new-project Step 8: web-app edits

Show each edit as a diff. Ask for approval with AskUserQuestion, as Step 8 says.

1. If type check is `No`: remove the `typecheck` hook from
   `.pre-commit-config.yaml`. Remove the `{{typecheck}} &&` prefix and
   the space after it from the `lint` key in `.claude/project.md`. Remove
   the `{{typecheck}}` row from the command table in `CLAUDE.md`.
2. If type check is `Yes`: in `.github/workflows/ci.yml`, set the `Lint`
   step to `run: "<typecheck> && <lint>"`.
3. If fast tests is `No`: remove the `test-quick` hook from
   `.pre-commit-config.yaml`, the `test_quick` key from
   `.claude/project.md`, and the `{{test_quick}}` row from the command
   table in `CLAUDE.md`.
4. Add the stack entry to the end of `.github/dependabot.yml`. Use `npm`
   or `composer` for `<ecosystem>`:

   ```yaml
     - package-ecosystem: <ecosystem>
       directory: /
       schedule:
         interval: weekly
       commit-message:
         prefix: chore(deps)
       groups:
         <ecosystem>:
           patterns: ["*"]
   ```

## new-project Step 16: Family manual steps

For `static-site-cloudflare`:

1. Make a Cloudflare Pages project. Connect it to the GitHub repo through
   the Git integration. Set the production branch to `main`.
2. Set the build command to `npm run build` and the output folder to
   `_site`.
3. If the site has Pages Functions, set `pages_functions: true` in
   `.github/workflows/ci.yml`.

For `static-site-host`:

1. Check that the host has Node, npm, and rsync.
2. Add a webhook in the GitHub repo. It calls the deploy script on the
   host for each push to `main`.
3. Check that the deploy script gets `main`, runs `npm run build`, and
   copies `_site/` to the web folder with rsync.
4. Install the PHP CLI on each machine that commits.
5. If the site has no `composer.json`, remove the `composer` entry from
   `.github/dependabot.yml`.

For `web-app`:

1. Add the setup steps of the stack to the `App` job in
   `.github/workflows/ci.yml`. Use the commented examples.
2. Add the stack folders to `.gitignore`.
3. Public repo: turn on CodeQL default setup.
4. Cloudflare Pages: connect the Pages project to the repo, with `main`
   as the production branch. A2 Hosting: add the deploy remote. Check
   that its post-receive hook deploys the pushed commit.

For `container-ghcr`:

1. Add a Dockerfile at the root of the repo. Or set the `dockerfile` and
   `context` inputs in `.github/workflows/container-image.yml`.
2. Install Docker on each machine that commits. The `hadolint` hook needs
   it.
3. Add the setup steps of the stack to the `App` job in
   `.github/workflows/ci.yml`.
4. After the first push to `main`, open the GHCR package. Set its
   visibility, and link it to the repo.
5. After the first release, wait until `image / Build` passes. Then set
   the pull tag on the host to that exact `X.Y.Z`. Do not use `latest`.

For `ios-app`:

1. Install Xcode, then `brew install swiftlint pre-commit`, on each Mac
   that commits.
2. Open Xcode one time and accept the license.
3. Make the Xcode project in the repo.

## new-project Step 10: Install the packages

1. Show the command `npm install`. Tell the user that it makes
   `package-lock.json`. The first commit must hold that file, or `npm ci`
   in CI fails.
2. Ask for approval with AskUserQuestion. If the user approves, run
   `npm install`. If not, skip this step and add it to the skipped list.
3. If `npm install` fails, show the output. Add it to the skipped list.
