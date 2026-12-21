# Don't Burn Your Brain

One menu bar for time, tasks and agent terminals.

A macOS app, with an iPhone companion later, for people who work across several organizations with many AI agent sessions open at once. You commit a block of time to one workspace, see which agent sessions belong to it and jump to the right terminal in one click, and end the day with hours ready to log to Jira.

**Status: early.** Version 0.5.4 counts a calendar entry titled "Nie som v práci" as Out of office, like "Out of office", and keeps a cut part of a planned block that Today shows as a full step. Version 0.5.3 adds your own tasks, for projects without a tracker: a Tasks page lists them, a block starts on one, reports and the CSV add up the time per task, and an agent's time without an issue is kept under a summary and offered in Proposed. Version 0.5.2 puts your meetings in the tracker: each calendar names the issue its meetings are logged to, "Add as meeting" opens a form with that issue and a required note, Proposed offers the meetings you have not added, and a meeting that lands on your plan makes room in it. Version 0.5.1 improved the day plan and the day view that 0.5.0, the first with your calendar and a day plan, brought. Each workspace can have its own working hours. You draw blocks and planned breaks on Today and can put one inside a planned block, and Today and its List show any day, with notes on blocks, breaks and entries. You can count a meeting for a workspace or mark "Not going" on any day. Planned blocks can start by themselves, behind a setting that stays on Ask until you change it. The menu bar shows the due block, the panel fits the screen, issue titles show in Proposed and Time review, and a day's hours can be logged from the day itself. Issue trackers, Jira and Trello, came with 0.4.0. It is built from source and not signed. The changes of each version are in [CHANGELOG.md](CHANGELOG.md). The plan is in [docs/spec/plan.md](docs/spec/plan.md).

## What it will do

- Time blocks per workspace, with a countdown in the menu bar, breaks and a history
- A live list of Claude Code sessions, with a button that brings the right terminal tab forward
- Jira worklogs from tracked time, after a review where every number can still be changed
- Meetings from the calendars the Mac already keeps, and a plan for the day around them
- The same data on the iPhone through iCloud

The full description is in [docs/spec](docs/spec), and the drawn screens are in [docs/design/prototype](docs/design/prototype).

## Build

You need a Mac on macOS 26 or later, Xcode 27 selected as the active developer directory, and the tools from Homebrew:

```sh
brew install swiftlint swiftformat xcbeautify xcodegen
```

After cloning, run `./scripts/bootstrap` once. It sets up the git hooks. `./scripts/check` then looks for leftover merge conflict markers, and runs format, lint, build, a check of the Dev build's variant and commit, a string catalog check, tests and a privacy scan in one go, and it also runs before every push.

The Xcode project is generated from `project.yml` and is not in git, so a pull never updates it. Run `xcodegen generate` again after every pull or branch switch that adds, removes or renames files, or the build misses them. From the repository root:

```sh
# Generate DontBurn.xcodeproj
xcodegen generate

# Build the app and the hook tool
xcodebuild -project DontBurn.xcodeproj -scheme DontBurn -configuration Debug \
  -derivedDataPath DerivedData build | xcbeautify

# Run the tests of the shared package
swift test --package-path Packages/DontBurnCore

# Start the development build. It shows the timer's state in the menu bar, with Settings and Quit items
open -g DerivedData/Build/Products/Debug/DontBurn.app
```

Launch arguments that freeze the clock, set light or dark, load sample data, put the timer into one state or give the Claude Code profiles a stand-in home folder for one launch are in [docs/spec/dev-setup.md](docs/spec/dev-setup.md#launch-arguments).

No Apple developer account is needed. The build is signed to run locally. A paid team is optional, for iCloud sync later: [docs/spec/dev-setup.md](docs/spec/dev-setup.md#signing-with-a-team).

The Debug build is a separate app, "Don't Burn Your Brain Dev", with its own bundle identifier (`io.github.slavo775.dontburn.dev`). Its data, settings and permissions stay apart from a Release build on the same Mac. It shows "DEV" in the menu bar and has an orange icon. The maintainer installs his daily Release copy with `./scripts/install-release`, described in [docs/process/releases.md](docs/process/releases.md#on-the-mac).

## How work is done here

Most of the code is written by AI agents and reviewed by a person. [docs/process](docs/process) describes the agent flow, the local checks, the tasks and the releases. The rules the agents follow, safety and privacy among them, are in [rules](rules). Work on a task starts with `/lead` in Claude Code, and `/release` merges it after the maintainer's yes.

## License

MIT. See [LICENSE](LICENSE).
