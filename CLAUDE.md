# Don't Burn Your Brain

A macOS menu bar app, with an iPhone companion later, for time blocks, tasks and agent terminal sessions across several workspaces. Swift 6, SwiftUI, SwiftData. Free and open source under the MIT license. Not sandboxed, and never on the App Store.

## Where things are

| Path | What it holds |
|---|---|
| `docs/spec/` | What to build: overview, features, feasibility, tech stack, design, plan, dev setup, decisions |
| `docs/design/prototype/index.html` | The drawn screens. Open it in a browser |
| `docs/process/` | How work is done here: agent flow, checks, tasks, releases and build variants |
| `Packages/DontBurnCore` | Shared logic and models, with tests |
| `Apps/Mac` | The menu bar app and Mac-only services |
| `Tools/dontburn-hook` | The hook CLI |
| `project.yml` | The XcodeGen definition. The Xcode project is generated and stays out of git |
| `rules/` | Rules for agents: `README.md` first, then the general rules (code style, testing, git, safety and privacy, releases, definition of done, lessons) and one file per role in `roles/` |
| `.claude/` | The agent flow: subagents in `agents/`, the owner's commands in `skills/` |
| `.worktrees/` | One git worktree per card while it is worked on. Ignored by git |
| `.mcp.json` | The Trello MCP server. Only its address, never a token |

## Commands

Run from the repository root. Details in `docs/process/checks.md`.

- Prepare a fresh clone (git hooks): `./scripts/bootstrap`
- Check everything: `./scripts/check`. Passing on a clean tree records the `local/check` receipt
- Push: `./scripts/push`, which posts the receipt after the push. Never `--no-verify`
- Post a receipt by hand: `scripts/receipt <commit>`
- Generate the project: `xcodegen generate`. Run it again after every pull or branch switch that adds, removes or renames files, because the project is not in git
- Build the app and the hook tool: `xcodebuild -project DontBurn.xcodeproj -scheme DontBurn -configuration Debug -derivedDataPath DerivedData build | xcbeautify`
- Test the shared package: `swift test --package-path Packages/DontBurnCore`
- Start the development build: `open -g DerivedData/Build/Products/Debug/DontBurn.app`. Note its process ID with `/bin/ps -axww -o pid=,comm= | awk -v exe="$(pwd -P)/DerivedData/Build/Products/Debug/DontBurn.app/Contents/MacOS/DontBurn" '{ pid = $1; sub(/^ *[0-9]+ /, "") } $0 == exe { print pid }'`, which matches the executable alone, and stop only that one
- The hook tool: `DerivedData/Build/Products/Debug/dontburn-hook --version`. Without `--version` it waits for an event on stdin and sends it to the Release app. Only exactly `--target dev`, or `DONTBURN_TARGET=dev` with no arguments, sends it to Dev. See `docs/process/releases.md`. Its `issue` command, `dontburn-hook issue --key "<key>" --target dev`, tells the app which issue a session works on. Its `topic "<sentence>"` command, `dontburn-hook topic "<sentence>" --target dev`, tells it in one sentence what a session without an issue is solving. Its `run "<command>"` and `status` commands, which take `--target dev` too, act for an assistant, such as `dontburn-hook run "acme 2h" --target dev`, while "Commands from outside" is on in Settings, General, and print the app's answer
- Install the Release build in /Applications: `./scripts/install-release`. The maintainer runs it, or an agent with his yes in this session. See `docs/process/releases.md`
- Next card: `/next`. Start work on it: `/lead [card]`. Merge: `/release`. A review alone: `/review <PR>`. Design alone: `/design <card and screen>`

## Rules that always apply

1. **Tasks are Trello cards.** The board is https://trello.com/b/nTimgmK2/dont-burn-your-brain, and Trello tools take its ARI, `ari:cloud:trello::board/workspace/685d0a651bb8296970e319da/6afaca20d4af4e982eae89f1`, as `boardId`. Its lists are the statuses, and every step leaves a comment on the card. One card, one branch, one pull request. Read the card's `Blocked by` line before starting. Without access to the board, take the task from the chat. See `docs/process/tasks.md`.
2. **Nothing is done without proof.** The check command passes on the exact commit, and the commit carries its `local/check` status. A skipped test is not a pass.
3. **The owner merges by saying yes.** No agent merges, force-pushes or rewrites history on its own.
4. **Nothing personal in the repository.** No real employer, client, project or account names, no email addresses, no absolute home paths. Sample data is always Acme, Globex and Personal. The one exception is the extra workspaces of `-DontBurnSampleWorkspaces`, loaded by that argument alone: Errands, Garden, Music, Writing, Cooking, Travel, Fitness, Photos and Home, in that order. See `rules/safety-and-privacy.md`.
5. **Be careful on the maintainer's Mac.** Stop only what you started, by process ID. Run only the development build, which keeps its data in its own folder. Never touch a Claude Code profile without the owner's yes.
6. **No GitHub Actions for tests.** Checks run locally. Workflows arrive with releases in phase 8.
7. **Every part works without the others.** Sessions, terminal focus, issue trackers, calendar, sync, the insight-flow integration and each terminal, agent or tracker adapter are optional layers on top of the timer. Sessions need no running timer: they are listed with no block running, and for projects whose time is not tracked. A part that is not set up, not installed or not permitted is left out of the interface, and nothing else breaks or nags. Every feature task says what the app does when its part is missing, and the Tester checks that case. The same holds for building and for the agent flow: a clone without Trello, the private notes or a signing team still builds, passes the check and runs the flow.
8. **Only the Dev build is yours.** Build, run and test the Debug variant only. Never touch the installed Release app or its data, never change the version or build number, never tag. Anything named outside the app derives from the bundle identifier. See `rules/releases.md`.
9. **Everything is written in English.** Code, comments, commits, pull requests, docs and Trello cards.
10. **The app only asks.** It never starts a timer, sends a worklog or changes another tool's settings by itself. For a project whose time is not tracked, it does not even ask. A command the user sends on purpose, through a door from outside that they switched on in Settings, counts as their own click. So does a planned block or break that starts at its time while the user's setting "Start planned blocks" is not Ask: it starts only what they planned, never starts a block while they are away, and a block can be undone for 5 minutes. So does time on tasks of the Tasks app, another app on the same Mac that only the user reads, while their switch "Write time by itself" is on: their time goes there as they work, they can change it or take it back, and nothing goes to any other tracker by itself. The same holds for the time of a project with another tracker or none, while that project's switch "Also write its time to the Tasks app" is on too.

## Architecture rules

- Logic and models live in `DontBurnCore`, pure Swift, covered by tests. Views hold no business rules.
- Mac-only services (sessions, terminal focus, calendar) stay in `Apps/Mac`, each behind a small protocol, one adapter per agent tool and per terminal.
- Issue trackers sit behind one protocol in `DontBurnCore`, with one adapter per tracker. Each adapter declares what it can do, such as keeping time. Views ask for a capability, never for a tracker by name.
- Time is always passed in. Nothing in `DontBurnCore` reads the system clock directly, so tests never sleep.
- Secrets go to the Keychain. Never into the database, the defaults or a file.
- Interface text lives in the string catalog.
- Few dependencies. A new one is named in the task with its license and the reason.

## Data model rules, because of CloudKit

Sync arrives in phase 6, and the model has to be ready for it from the first version:

- Every property has a default value or is optional.
- Every relationship is optional and has an inverse.
- No unique constraints.
- After sync goes live, fields and models are only ever added.
- The store has an explicit path inside a folder named after the bundle identifier. Never the default location. On the iPhone that folder sits in the variant's App Group container.

## Machine-specific notes

The maintainer keeps notes about his own Mac and accounts outside the repository, in a folder named `dont-burn-your-brain-handoff` next to this one. If it does not exist, you are not on his Mac and can ignore this. Nothing from that folder is ever copied here.
