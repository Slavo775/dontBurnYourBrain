# Checks

Decided: lint, build and tests run on the developer's Mac, and GitHub runs only releases.

The decision was made for cost: on a private repository, tests on GitHub's Mac runners use up the free minutes ten times faster than Linux jobs do. The repository is public now, and GitHub's own runners are free for public repositories, so cost no longer forces it. Checks stay local anyway, because the local run is faster and the receipt already proves which commit passed. A workflow can be added later without changing anything else.

## What runs where

| What | Where | When |
|---|---|---|
| Lint, format, build and unit tests | Locally, one check command | Before every push, through a git hook, and again by the Tester and the Release master |
| Proof on the pull request | A commit status that the check command posts when it passes | For the exact commit it ran on. A later commit has none until it is checked |
| Screen tests | Locally, run by the Tester | Tasks that change a screen |
| Release: build, sign, notarize, publish | GitHub Actions, started by a version tag | From phase 8, a few runs a month |
| Checks on pull requests from other people | The maintainer runs the check locally on the branch, or later a workflow on GitHub's own runners | When the first one arrives |

## The check command

One command, `./scripts/check`, runs everything in this order and stops at the first failure:

1. The conflict marker scan, described below
2. SwiftFormat in lint mode, with the rules in `.swiftformat`
3. SwiftLint, strict, with the rules in `.swiftlint.yml`
4. `xcodegen generate`
5. Build of the Mac app and the hook tool in Swift 6 mode, with warnings treated as errors. It always signs to run locally, whatever `Local.xcconfig` says, so it never needs a team, a provisioning profile or Apple. The app tests (step 11) do the same
6. The variant and commit of the built Dev app, described below
7. The signature of the built Dev app and hook tool, described below
8. The hook tool started once, described below
9. The string catalog against the strings the build extracted, described below
10. Unit tests of `DontBurnCore`, with code coverage
11. Unit tests of the Mac app, with code coverage, described below
12. The privacy scan, described below

It ends with one summary line:

```
check: PASS | markers 0s · format 0s · lint 0s · generate 0s · build 1s · variant 0s · signature 0s · hook 0s · catalog 0s · tests 4s · app tests 3s · privacy 0s | coverage core 98% · app 33% (16 tests) | total 9s
check: FAIL at app tests | markers 0s · format 0s · lint 0s · generate 0s · build 18s · variant 0s · signature 0s · hook 0s · catalog 1s · tests 23s · app tests failed
```

The coverage has two numbers. `core` is the share of lines in the package's sources, `DontBurnCore` and `DontBurnHook`, that its tests run. The target is 80%. It is printed but does not fail the check yet. `app` is the share of lines in the `Apps/Mac` files the app tests compile, without the test files. It has no target. The brackets hold the number of app tests that passed, and the number skipped when any were.

`./scripts/bootstrap` prepares a fresh clone. It points git at the hooks in `.githooks/`, names the tools that are missing, and says whether a private word list is set.

### The variant and commit

The step reads `DontBurnVariant`, `DontBurnCommit` and the scheme of the app's own address from the Info.plist of the Dev app the check just built, and writes nothing. It fails with one line, such as `The Dev build's Info.plist has DontBurnVariant 'none', not Dev.`, when the variant is not `Dev`, the commit is not the short hash of the checked-out commit, or the scheme is not `dontburn-dev`. Without it, a build that lost the keys would pass, because the app reads a missing variant as Release. With Release's scheme, the Dev build could answer an address that is meant for the daily copy. How the keys get there is in [releases.md](releases.md#how-the-build-knows-its-variant).

### The signature

The step reads the code signature of the Dev app, of the hook tool inside it (`Contents/Helpers/dontburn-hook`) and of the stand-alone hook tool in `DerivedData/Build/Products/Debug`, with `codesign`, and writes nothing. Each must carry `runtime` in its CodeDirectory flags, which means the hardened runtime is on. The entitlement keys must be exactly these, no more and no fewer:

- The app: `com.apple.security.automation.apple-events`, `com.apple.security.get-task-allow` and `com.apple.security.personal-information.calendars`.
- Each hook tool: `com.apple.application-identifier` and `com.apple.security.get-task-allow`.

The app must also hold no `.dylib`. An ad-hoc debug dylib passes every test above, and the app then dies at launch, because library validation refuses it. The step looks only inside `DontBurn.app`, and prints the file it found.

It fails with one line naming the file and what is wrong, such as a missing `runtime` flag or an extra key. It fails closed: a binary it cannot read fails the step. It needs no team, because ad-hoc signing carries the runtime too. `get-task-allow` is only in Debug. The Release build drops it, which this step does not check. Without the runtime, any program running as the user could load code into the app and read what it holds. Why the project turns it on, and what that costs, is in [dev-setup.md](../spec/dev-setup.md#the-hardened-runtime).

### The hook tool

The step runs `dontburn-hook --version`, the copy inside the Dev app, which sends nothing, and fails when it does not start or does not say the app's own version. It then reads the tool's symbols with `nm` and fails when one belongs to `DontBurnCore`: Claude Code starts the tool at every event of every session, so it links the package's small `DontBurnHook` module alone, without the data model and SwiftData. It prints the tool's size.

### The string catalog

A build in the Xcode app rewrites `Apps/Mac/Localizable.xcstrings`: it adds the strings the code uses and deletes the keys it believes are unused. A build with `xcodebuild` never rewrites the catalog.

The app target sets `SWIFT_EMIT_LOC_STRINGS: YES` in `project.yml`, so the compiler reports every interface string the code uses. The catalog step copies the catalog into a temporary folder and runs `xcrun xcstringstool sync` on the copy, fed the strings from the check's own build, as a build in the Xcode app would. If the copy differs from the tracked file, the check fails and prints `add key:` and `remove key:` lines, or a short diff when the keys are the same but the content differs. The tracked file is never written. The temporary folder is removed when the step ends, whether it passes, fails or is interrupted with Ctrl-C. The step takes about a tenth of a second.

It catches a key the code uses that is missing from the catalog, a key the code no longer uses, and a changed key. It does not catch a formatting change, such as a missing final newline, because `sync` keeps the file's formatting.

The step reads the strings only for the architectures of the binary the build just linked, found with `lipo -archs`. The build system keeps the folder of another architecture from an earlier build, and its old strings would hide a key removed from the code.

If the build extracted no strings, the step fails before `sync` with `The build extracted no strings, so string extraction is probably off.` and a line saying the app target needs `SWIFT_EMIT_LOC_STRINGS: YES` in `project.yml`. Without that check, every key would show as removed.

`xcstringstool` and `lipo` come with Xcode, and the step needs `jq` too. Without `xcstringstool`, the step says it was skipped and the rest of the check runs. Such a machine usually stops earlier anyway, because SwiftLint needs Xcode too.

After a build in the Xcode app, still look at `git status` before committing.

### The app tests

Tests of what has to stay in `Apps/Mac`, such as what Focus does to a session's row, live in `Apps/MacTests`. Who writes them and what they may touch is in [../../rules/testing.md](../../rules/testing.md) under "Where tests live". SwiftFormat and SwiftLint check them like any other Swift file.

They are the `DontBurnTests` target in `project.yml`, a unit test bundle with no host app. It compiles the `Apps/Mac` files under test, listed in its sources, into itself, so the app never starts during a test. The `DontBurn` scheme's test action runs only this target, and builds neither the app nor the hook tool.

The step runs in its own folder, `DerivedData/Tests`, which git ignores. A build with coverage compiles `DontBurnCore` with counters, and in the shared `DerivedData` the next plain build would link that copy into the Dev app and the hook tool. Run the app tests alone in the same folder:

```sh
xcodebuild -project DontBurn.xcodeproj -scheme DontBurn -configuration Debug \
  -derivedDataPath DerivedData/Tests test | xcbeautify
```

Coverage is not switched on in the scheme. With it, Xcode builds every action of the scheme with counters, the plain Dev build and the Release build of `./scripts/install-release` included. So the check asks for coverage on its own run, with `-enableCodeCoverage YES`.

When a test fails, the step prints each failed test from the result bundle, `DerivedData/Tests/AppTests.xcresult`, as `<test name>: <failure text>`, with the expectation and its values. Then the check stops at `app tests`. That list has one entry per failed test, so for a test with arguments it names neither the failing argument nor a second failed expectation. This prints both:

```sh
xcrun xcresulttool get test-results tests --path DerivedData/Tests/AppTests.xcresult
```

`Apps/MacTests` must exist. Without it, `xcodegen generate` fails with "missing source directory", so the check fails at `generate`.

The step adds 3 to 4 seconds to a warm check, and 14 to 15 seconds to the first check in a fresh worktree.

### The conflict marker scan

It runs first, because a file with leftover markers is not worth building. It reads the same files as the privacy scan: every file git tracks, plus new files that are not ignored, with binary files skipped. It needs only git.

A line counts as a marker when it starts in the first column with seven `<` or seven `>`, followed by a space or the end of the line. A line of `=======` alone does not count, because it is also a Markdown heading underline. These do not count either: a marker in the middle of a line or inside backticks, an indented marker, seven characters followed by a letter, and anything in an ignored path such as `DerivedData/`. For that reason, never start a line in a doc with a marker, not even in a code block. Write it inside backticks in a sentence, or indent the example.

On a match the step fails and prints `markers: conflict markers left in these files:`, then each `file:line:text`. If git itself fails, the step fails too, after git's own error, with `markers: git grep failed, so the files could not be read for markers.`

Two limits, neither of which applies here: markers of another length, set with `conflict-marker-size` in `.gitattributes`, and a bare marker in a file with CRLF line endings.

Why: on card #196, a merge commit with markers left in a spec file passed the check, got its receipt and was pushed. The pre-commit hook stays as it is. The check runs before every push, and only the check gives the receipt.

### The privacy scan

It reads every file git tracks, plus new files that are not ignored, and fails on any of these:

- a pattern from the private word list. It prints only the file and the line, never the word
- an email address, except GitHub's noreply addresses and `git@github.com`
- an absolute home path such as `/Users/<name>/`
- a commit on the branch, after `origin/main`, whose author or committer address is not a GitHub noreply address

The private word list is a file outside the repository, with one extended regular expression per line. The check finds it through the `DONTBURN_PRIVACY_WORDS` environment variable, or else through `git config dontburn.privacyWords <path>`. That setting lives in the clone's own `.git/config` and is never committed. Without a list, the word check is skipped and says so. The other three checks always run.

## The receipt

When the check passes on a clean working tree, it is proof about one commit. That proof is posted to GitHub as a commit status with the context `local/check`, and the pull request shows it next to the commit.

How it works:

1. `./scripts/check` passes on a clean working tree and records the pass in `.git/local-check/<sha>`. Worktrees share this folder, because it sits in the repository's common git folder.
2. `scripts/receipt <commit>` posts the status for a recorded commit, once GitHub has that commit. The check calls it at the end, so a check on a commit that is already pushed posts at once.
3. `./scripts/push` runs `git push` and then `scripts/receipt` for the pushed commit. A plain `git push` still runs the check through the hook but posts nothing, until `scripts/receipt` is run for that commit.

How agents push is in [../../rules/git.md](../../rules/git.md) under "Pushing".

What follows from this:

- A dirty working tree gets no receipt, because the pass would not describe the commit.
- GitHub accepts a status only for a commit it already has. That is why the hook only records the pass, and the status is posted after the push.
- A commit made after the check has no status until it is checked again.
- Anyone who can push can also post a status. The receipt is a record, not a lock. That is why the Tester and the Release master run the check again themselves.
- Without `gh`, or when it is not signed in, the pass is recorded and nothing is posted. The check still passes.

Reading the receipt:

```sh
gh api repos/{owner}/{repo}/commits/<sha>/status --jq '.statuses[] | select(.context=="local/check") | .state'
```

It prints `success` for a commit that passed, and nothing for a commit nobody checked.

## Git hooks

| Hook | What it does |
|---|---|
| `pre-commit` | SwiftFormat and SwiftLint on the staged Swift files. Fast |
| `commit-msg` | Conventional Commits: `feat:`, `fix:`, `test:`, `docs:`, `refactor:`, `chore:`, with an optional scope such as `fix(hook):`. Merge, revert, `fixup!` and `squash!` subjects pass |
| `pre-push` | The whole check command. A failure stops the push |

The pre-push hook refuses two things the check could not vouch for: a dirty working tree, and a push of a commit that is not the one checked out. A tag, annotated or lightweight, counts as the commit it points to, so a tag on the checked-out commit can be pushed with `git push origin <tag>`. A tag on any other commit is refused. A commit that already passed is not checked twice. A push that only deletes branches sends no commit, so it goes through without either guard or the check.

`git commit --no-verify` and `git push --no-verify` would skip these hooks. The rule about that, and what happens when a hook is wrong, are in [../../rules/git.md](../../rules/git.md) under "Commits". A test that fails on purpose is no reason to skip them either: how such a change still reaches the branch is in [../../rules/testing.md](../../rules/testing.md) under "Who writes tests".

## What GitHub enforces

The repository is public, so rulesets are available on the free plan. A ruleset named `main` protects the default branch:

- changes arrive only through a pull request. No approval is required, because the agents and the maintainer share one GitHub account, and an account cannot approve its own pull request
- the head commit must carry a successful `local/check` status. A pull request without it shows as blocked
- no force-push to `main`, and `main` cannot be deleted

Repository admins can bypass it. That is the maintainer's account, which the agents also use, so GitHub does not stop them. The bypass is closed by a rule instead, in [../../rules/git.md](../../rules/git.md) under "Never".

The flow checks it too: the Release master reads the status and runs the check again before asking for the owner's yes.

Pull requests from other people cannot get the `local/check` status from their own Mac. Until a workflow exists, the maintainer checks such a pull request out with `gh pr checkout <number>`, runs `./scripts/check`, and the check posts the receipt on its head commit, because GitHub already has it. A workflow on GitHub's own runners, free for public repositories, can take this over later.

## A runner of your own

Possible, and not used. A self-hosted runner would start workflows on the developer's Mac by itself. The check command with its receipt gives the same proof with nothing running in the background.

This repository is public, so a self-hosted runner is out: a stranger's pull request could run code on that Mac. If the repository ever turns private and one is set up, these rules apply: no job starts by itself for code nobody has read, actions are pinned by commit, secrets are removed after every run, and clean-up commands name fixed resources and never prune daemon-wide.
