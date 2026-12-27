# Dev setup and quality

Tools, launch arguments, quality gates, the repository layout and the permissions the app asks for.

Part of the product spec. First written as draft 13 of the product spec, 15 November 2026.

## What you need to build and run it

### Machine and accounts

- A Mac on a current macOS, and Xcode from the Mac App Store (free, large download). The current line is Xcode 27. The app targets the two latest major versions of macOS and iOS, today 26 and 27.
- An Apple ID. Enough to build and run on your own Mac for phases 0 to 5.
- Apple Developer Program, 99 USD per year. Not joined yet. It is needed for CloudKit, TestFlight and notarized builds. Joining is the owner's own step, done under card #157, the first card of phase 6 to need it. The fee applies even though the app is free.
- An iPhone with Developer Mode switched on, for phase 6.
- Git repo on GitHub, public under the MIT license from the first commit.

### What the owner sets up once for phase 6

- Put the paid team's two lines into `Local.xcconfig`, as [Signing with a team](#signing-with-a-team) says.
- Make the App IDs for Mac and iPhone, Dev and Release, with these capabilities: iCloud (CloudKit), Push Notifications, App Groups and, on the iPhone, Time Sensitive Notifications. The first card that needs them prepares the exact list.
- Make one App Group for each variant, named `group.<bundle identifier>`, so Dev and Release never share a folder.
- Make one iCloud container for Mac and iPhone, such as `iCloud.<the Release bundle identifier>`. Dev and Release are kept apart by CloudKit's two environments ([../process/releases.md](../process/releases.md#icloud)).
- Make an app record in App Store Connect for TestFlight. TestFlight builds are uploaded by the maintainer from Xcode, never by agents.
- Deploy the schema to Production in the CloudKit Console before the first Release build, as [../process/releases.md](../process/releases.md#icloud) says.

A clone without a signing team still builds, passes the check and runs with sync off, as rule 7 of [CLAUDE.md](../../CLAUDE.md) says. Card #156 did this for signing, as "Signing with a team" below says. Cards #157 and #158 leave iCloud out of the Mac and the iPhone builds when there is no team, and the Tester checks it.

Agents build and test the iPhone app only in the Simulator. Sync between real devices is the owner's own check, with the Dev build on his iPhone, because it needs his iCloud.

### Command line tools

- `xcodebuild` comes with Xcode. Builds and runs tests from the terminal, so Claude Code can verify its own work.
- `brew install swiftlint swiftformat xcbeautify xcodegen`
- XcodeGen keeps the project definition in a small YAML file, which avoids merge pain in the generated Xcode project file and suits agent-written code.
- The generated project stays out of git, so a pull never updates it. Run `xcodegen generate` after every pull or branch switch that adds, removes or renames files, before you build in Xcode or with `xcodebuild`.

### Signing with a team

Phase 6 (iCloud sync) needs a build signed with a paid team. Everything else builds, passes the check and runs without one, with iCloud left out. What decides the signing is a team named in `Local.xcconfig`, any team, a free Personal Team included. A clone with no team there, or without `Local.xcconfig`, is signed to run locally.

The owner puts two lines, always together, in the git-ignored `Local.xcconfig` in the root of the main checkout:

```
DEVELOPMENT_TEAM = <team ID>
CODE_SIGN_IDENTITY = Apple Development
```

- Only builds in the main checkout take the team. A build in a worktree under `.worktrees/` never does, and `./scripts/check` always signs to run locally, whatever `Local.xcconfig` says.
- The first team-signed build needs Xcode's automatic signing allowed once, to register the identifiers. The owner does that once in Xcode, or with the Dev build command plus `-allowProvisioningUpdates`. Agents never pass `-allowProvisioningUpdates`.
- Team-signed builds from the main checkout and builds signed to run locally share one bundle identifier. When they take turns, macOS may ask for the Dev build's permissions again.
- `./scripts/install-release` reads the same file, as [releases.md](../process/releases.md#on-the-mac) says.

**Tracker sign-ins that never ask for the login password** (card #263). An ad-hoc signature changes with every build, so macOS asks for the login password before an updated app reads a sign-in in the login keychain. A team helps in two steps:

1. **The two lines above, with any team, a free one included.** The signature then names the same developer after each build, so an item in the login keychain should go on trusting the app. Expected from how the login keychain works, not tried here.
2. **A third line, with a paid team only:**

   ```
   DONTBURN_ENTITLEMENTS = Apps/Mac/DontBurn-Team.entitlements
   ```

   The app then has a keychain group of its own, one per bundle identifier. It keeps the sign-ins in the data protection keychain, readable only on this Mac while it is unlocked, moves each one there from the login keychain when it is first read, and holds none in memory.

What the third line needs, from Apple's [TN3137](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains): the data protection keychain is open only to an app whose signature names a keychain group, and a provisioning profile of the team has to allow that. So:

- **Never without a team.** macOS does not open an app that names a group no profile allows. `./scripts/check`, and `./scripts/install-release` without a team, always use the plain entitlements.
- **Not with a free Personal Team.** Its profiles end after 7 days, and the installed app would then no longer open. Its certificate lasts a year, so step 1 holds.
- **Going back** to a build without the line leaves the sign-ins in a keychain that build can't reach, so each account has to be removed and added again.

The app looks at its own signature at each launch and picks the keychain by that, never by a setting. No team is set on the maintainer's Mac today, so the data protection keychain was not tried with a real item, only the choice and the move, in tests.

### The hardened runtime

The app and the hook tool run with the hardened runtime in every build, Dev and Release, signed with a team or ad hoc. That way no other program can load code into them. `project.yml` sets `ENABLE_HARDENED_RUNTIME: YES` and `OTHER_CODE_SIGN_FLAGS: --options=runtime`. The flag is needed because Xcode turns the runtime off for ad-hoc Debug builds. The app's entitlements are in `Apps/Mac/DontBurn.entitlements`: Apple events and calendars, nothing else, unless a team's `Local.xcconfig` adds the keychain group [above](#signing-with-a-team). `get-task-allow` is in Debug only, so a debugger can attach. `./scripts/check` verifies all of it ([checks.md](../process/checks.md#the-signature)).

What it means for development:

- **Xcode Previews do not work for the app target.** The runtime rejects the preview libraries of an ad-hoc build, so the app's Debug sets `ENABLE_DEBUG_DYLIB: NO` in `project.yml`, and a Debug build no longer has a `DontBurn.debug.dylib`. The previews still compile. A view is checked by running the Dev build, with the launch arguments below.
- Never add `com.apple.security.cs.disable-library-validation` or `com.apple.security.cs.allow-dyld-environment-variables`. They undo the point of the runtime.
- The first build after this change may make macOS ask again for Automation and Calendars, because the signature changed.

### Launch arguments

The app reads these arguments from the command line, so a check or a screenshot looks the same on every run. A value saved with `defaults write` is never used. They work only in the Dev build. A Release build ignores all of them: it runs a live clock, follows the system's appearance, opens the store on disk and looks for Claude Code profiles in the home folder.

Since card #266 the sample data, its scenarios and the stand-ins are compiled into Debug only, inside `#if DEBUG`, so a Release build does not carry them. Every `#Preview` uses them, so a preview goes inside `#if DEBUG` too, at the end of its file. The app asks `DontBurnApp.sample`, which is `nil` in Release. A Debug build alone does not show a slip here: Release fails to compile when product code uses the sample.

| Argument | What it does |
| --- | --- |
| `-DontBurnFixedTime 2026-01-15T09:41:30+01:00` | Freezes the clock at that instant, shown in the Mac's time zone. The value needs seconds and an offset, `Z` or `±hh:mm`. A malformed value is ignored, and the clock runs live. |
| `-DontBurnAppearance light` or `dark` | Sets the app's appearance for that launch, the compact panel, the command bar and the session switcher's strip included. It does not reach the menu bar item or its menu, which follow the system. Any other value follows the system. |
| `-DontBurnStandInHome <folder>` | The folder that Settings, Sessions takes for the home folder. The Dev build finds Claude Code profiles at its top, and installs the hook only into settings files inside it, with `--target dev`. Without a valid one, the Dev build reads no profile at all and shows only the lines for a scratch project. The value must be an absolute path of at most 1024 bytes, with no control character. It is refused when it is the real home folder, lies inside it or holds it, such as `/`, also through a symlink. Use a new temporary folder of made-up profiles, made, checked and removed as "Running the Dev build" in [../../rules/testing.md](../../rules/testing.md) says. |
| `-DontBurnSampleData YES` | Runs on a store in memory, seeded with Acme, Globex and Personal: 3 workspaces, 5 projects (Reading under Personal is not time tracked), 3 blocks and 5 entries, and the two focus presets the app comes with, which no workspace names. "Break for" offers the break notes "Lunch" and "Walk" as quick picks, kept in memory. One of the entries, the manual "Release checklist", lies a day earlier. Finished entries on each of the 35 days before today give History full weeks and a month: Acme and Globex work on weekdays, with and without projects, an Acme break, a Globex meeting on Mondays and Wednesdays, Personal work and a Personal break that does not count on Tuesday and Thursday evenings, an empty Saturday and a little Personal work on Sunday. Three days back a Personal entry crosses midnight, and the latest weekday's first Acme entry has a note with a comma, quotes and a line break, for the export. The sample projects' folders, such as `code/acme-web`, are made in a temporary folder named after the bundle identifier and kept in a local store in memory. Reading has none, except `code/reading-notes` while there are sample sessions. `true` and `1` work too. Neither store on disk is opened. No hook channel is opened either, unless `-DontBurnOutsideCommands YES` comes with it, so no real session shows: the sample sessions of `-DontBurnSessionState` stand in, in memory, and `Sessions.json` is never written. The settings for time away and both global shortcuts stay in memory too. With `-DontBurnFixedTime`, the sample data is seeded around that time. |
| `-DontBurnOutsideCommands YES` | Debug only, and only together with `-DontBurnSampleData YES`: opens the hook channel in a sample-data launch, so `dontburn-hook run` and `status` can be tried with `--target dev` against the store in memory. Without it, a sample-data launch opens no channel. A launch without the sample data opens it while a hook can send to it or "Commands from outside" is on, and always without `-DontBurnStandInHome`, because the hook can then be in a scratch project. With the sample data, the switch "Commands from outside" lives in memory and is off at every launch, so it has to be switched on in Settings first. The sample sessions stay as they are, and no real session reaches them. `true` and `1` work too. |
| `-DontBurnTimerState running` | Puts the sample timer into one state, for the menu bar item. Works only with `-DontBurnSampleData`, with or without `-DontBurnFixedTime`. Values: `running` (Acme, 1:24 left), `ending` (Acme, 3:27 left), `paused`, `break` (4:12 left), `idle`, `untracked` (0:15 untracked), `idle-break` (nothing runs, Acme's block ended 2:30 ago, and a 15-minute break with nothing running has 12:30 left), `long-name` (Acme under a very long name), and `short` (a six-minute block from launch, to watch on the live clock). Five more put Acme on a focus preset, which becomes its default: `rhythm` (25/5, 1:24 of 2:00 left, the first break taken, the next one in 19 min), `rhythm-due` (25/5, the first break due for a minute, so on the live clock it is skipped four minutes later), `rhythm-break` (25/5, on the first planned break, 4:12 left), and `rhythm-short` and `rhythm-wait` (a six-minute block from launch with a new preset "1/1", one minute of focus and one of break, which in `rhythm-wait` waits for Resume). `meeting` is `running` with a meeting question waiting (Acme design review, with the fixed time at 11:40). `away` is `running` with a question about 25 minutes away waiting, from 32 to 7 minutes before launch. Add `-DontBurnFixedTime` for its screenshots. `away-idle` is the same question with nothing running: it asks about 35 to 10 minutes before now, so with the fixed time at 9:15 it reads 8:40 to 9:05. An unknown value, or one longer than 16 bytes, is ignored. |
| `-DontBurnPanelMaxHeight 600` | Debug only. Stands in for the visible height of the screen the panel opens on, so a small screen can be checked without changing displays. The panel is capped at the smaller of the two, less 12 pt, see [design.md](design.md#compact-panel). Only ASCII digits, from 400 to 9999. Anything else is ignored, and the screen's own height counts. Below a height of about 450 pt nothing more is promised. |
| `-DontBurnSampleWorkspaces 9` | Debug only, and only with `-DontBurnSampleData`: adds workspaces after Acme, Globex and Personal until the sample set has that many, so the panel can be seen with a long list. The names, in order, are Errands, Garden, Music, Writing, Cooking, Travel, Fitness, Photos and Home, in the colors in turn, each with the default length, no project and no hours of its own. Only ASCII digits, from 3 to 12. Anything else is ignored. |
| `-DontBurnSamplePlan soon` | With `-DontBurnSampleData`, in Debug only, changes the sample day's plan, so a planned block can be seen becoming due within a minute of launch. With "Start planned blocks" on, the same plan shows the starts. Values: `history` (for card #135, use it with `-DontBurnFixedTime 2026-01-15T09:41:30+01:00`: Thu 8 Jan is a planned day with a late start, a block that ran over, a missed block and unplanned time, Acme 2:00 against 1:30, Globex 2:30 against 1:30, Personal 0:00 against 0:45 and Unplanned 1:00; Wed 7 Jan is a day off and Tue 6 Jan has no plan; the sample data sets the kept plan fields too), `soon` (one more planned block, Acme on Web shop with `ACM-412` and the first preset, for 30 minutes, from 60 s after launch), `due` (the same block, from 10 minutes before launch, so it is due at once), `meeting` (the same block from 30 s after launch, inside an "Acme standup" meeting from launch to 90 s after it, so it is announced at +90 s) `none` (no planned block at all, so the panel looks as it did before card #134), `lunch` (the default day with one planned break, "Lunch", for an hour from 10 minutes before launch, so it is due at once) `room` (card #207: a 2-hour Acme block on Web shop at the first quarter hour that is clear of the day's items and the sample meetings and starts at least 15 minutes after launch, the "Acme sync" meeting added to the Acme team calendar 20 s after launch, from 30 to 60 minutes into the block, and removed 120 s after launch, on wall time, so it works with `-DontBurnFixedTime` too; late in the evening no clear 2 hours are left and nothing is seeded), `room-start` (card #207: use it with `-DontBurnStartPlanned atTheirTime -DontBurnAwayMinutes 60`, and with no `-DontBurnFixedTime` and no `-DontBurnTimerState`. It seeds the 30-minute block of `soon`, and the 2-hour block with the meeting from launch, so "Plan adjusted for a meeting" shows from launch and "Started by the plan" from about +60 s, both panel rows from about +60 s to +6 min. It seeds only for launches between 00:00 and 08:58, 13:59 and 14:28, and 15:59 and 17:44; at other times it adds nothing and logs why) and `evening` (the default day, and an Acme block on Web shop from 19:00 to 20:00, outside the working hours, with the note "Review the checkout PR", so after 19:00 it reads missed). `none` also removes planned breaks. Any other value, or one over 16 bytes, is ignored, and without the argument the sample plan is unchanged. The sample meetings fill 9:30 to 11:30, so `soon` launched then is announced at 11:30. Add `-DontBurnCalendarAccess refused` to see it at once, but not with `meeting`. `-DontBurnFixedTime` stops the clock and turns alerts off, so nothing else becomes due, and the panel still shows the plan. |
| `-DontBurnSessionState list` | Puts the sample sessions into one state, for the expanded panel. Works only with `-DontBurnSampleData`. Values: `list` (six sessions: one that needs you, two working and three idle, in all three sample workspaces, one of them in Reading, whose time is not tracked, and one in no project), `many` (those six five times over, and one more with a very long folder and profile name), `none` (no session, with the hook installed, so "No sessions on this Mac.") and `no-hook` (no session, and no profile has the hook, so "The hook is not installed…" with its link to Settings). Without it, with any other value or with one longer than 16 bytes, it is `list`. The sessions' events lie minutes to hours before launch, so add `-DontBurnFixedTime` for screenshots. Their process IDs lie above any that macOS gives out, and no process is checked. Those in iTerm2 and Terminal carry made-up tab handles, all-zero UUIDs and `ttys9NN`, so their rows show Focus. Those in VS Code and Cursor show Focus too. With the sample data Focus sends nothing and asks for no permission, and Settings, Sessions reads both terminals as allowed and both editors as running, except those `-DontBurnNotInstalled` names. A session that needs you also shows the menu bar item's badge and the compact panel's needs-you strip, with no sound and no notification. The panel reads no profile for `none` and `no-hook`, not even in a stand-in folder. |
| `-DontBurnAgentTimeFolder <folder>` | Debug only, and only with `-DontBurnSampleData`, for card #213: makes the sample sessions take hook messages and keep their agent time where a check can read it. The value is an absolute path to an existing folder, at most 1024 bytes. A relative path, a missing path, a file or a longer value is ignored, and then the sample sessions behave as without the argument. With a folder, the hook channel opens, as with `-DontBurnOutsideCommands YES`, and the sample sessions take only a message whose session ID and `claude_pid` (the hook tool's `CLAUDE_PID`) both match one of them. The sessions are `sample-0`, `sample-1` and so on, and the process ID of `sample-<n>` is 2147483647 minus n, so `sample-1` takes `CLAUDE_PID=2147483646`. Every other message is dropped, so no real session shows. The sample sessions are saved in `Sessions.json` and their agent time in `AgentTime.json` in that folder, so what `dontburn-hook --target dev` sent can be read there. Without the argument the sample sessions are in memory only, `Sessions.json` and `AgentTime.json` are never written, and every event the channel brings is dropped. |
| `-DontBurnShowSwitcher YES` | Shows the session switcher's strip at launch, as the shortcut would open it, with the sessions of `-DontBurnSessionState`, so it can be captured by its window ID. Works only with `-DontBurnSampleData`. `true` and `1` work too. The strip opens as the key window, so it takes the keys of the whole Mac. Escape closes it, and so does a click elsewhere, and it is not shown again until the next start. Nothing watches the modifiers on it, so it never jumps. |
| `-DontBurnSwitcherStep 2` | Steps the strip of `-DontBurnShowSwitcher` forward that many times, passing over sessions without Focus and wrapping around. At most three characters. Anything else, or a negative number, steps none. |
| `-DontBurnNotInstalled com.googlecode.iterm2` | Makes the terminals and editors it names read as not installed, so the "not installed" state can be checked on a Mac that has them all. The value is bundle identifiers separated by commas, with no spaces, at most 128 bytes: `com.apple.Terminal`, `com.googlecode.iterm2`, `com.microsoft.VSCode` and `com.todesktop.230313mzl4w4u92` (Cursor). Any other name is skipped, and a longer value names none. Settings, Sessions then reads a named terminal as "not installed" and leaves a named editor out. Since card #282 it also takes `io.github.slavo775.tasks` (Tasks and insight-flow) and `io.github.slavo775.ai-session-lab`, which are then not among [the owner's other tools](design.md#the-owners-other-tools). Works with or without `-DontBurnSampleData`. |
| `-DontBurnStartPlanned whenBlockEnds` | Debug only. Sets the setting "Start planned blocks" for that launch, and it is never stored. Values: `ask`, `whenBlockEnds` and `atTheirTime`, at most 16 bytes. Anything else is ignored. With `-DontBurnSamplePlan soon`, `-DontBurnTimerState short` and `-DontBurnCalendarAccess refused`, a start at a run-out can be seen. The sample meetings from 9:30 to 11:30 hold starts. See [design.md](design.md#start-planned-blocks) |
| `-DontBurnAwayMinutes 1` | The threshold for time away, in minutes, for that launch. It also decides when he is away for "Start planned blocks". It is not stored, and Settings shows it. Only ASCII digits, at most six of them, from 1 to 60. Anything else is ignored. |
| `-DontBurnSimulatedIdle 90` | Replaces the real idle reading: input comes once every that many seconds from launch, so each cycle is a time away that ends in a return. "Start planned blocks" reads the same stand-in as its presence. With `-DontBurnFixedTime` there is no presence: the plan takes him as present since the launch, and this argument and `-DontBurnAwayMinutes` change nothing for starts. It repeats, so a second cycle before the answer widens the question. Use a cycle longer than the threshold, such as 90 with `-DontBurnAwayMinutes 1`. Only ASCII digits, at most six of them, from 1 to 86400. Anything else is ignored. It cannot simulate a sleep. With `-DontBurnFixedTime` the clock stands still, and no time away is noticed at all. |
| `-DontBurnExportFolder <folder>` | The folder History's save panel opens in for Export…. The value must be an absolute path of at most 1024 bytes to a folder that exists, or it is ignored. It only sets where the panel opens: nothing is written until Save. |
| `-DontBurnTrelloAddress http://127.0.0.1:8099` | Points every Trello account's requests at a local stand-in instead of `api.trello.com`, whatever address is stored. Only plain http to a loopback address works, at most 64 characters. Anything else is ignored. See [Trello stand-in](#trello-stand-in). |
| `-DontBurnCalendarAccess allowed` | Stands in for the calendar permission, so no agent ever causes the real prompt. Works only with `-DontBurnSampleData`, in Debug. Values: `notAsked`, `allowed` (the default) and `refused`. With `-DontBurnSampleData` the app never touches EventKit, and Settings → Calendars shows the sample calendars "Acme team" and "Globex projects". The sample "Acme weekly" repeats every day (series key `sample-acme-weekly`), so "Not going to any" can be tried on it. |
| `-DontBurnSampleTimeOff globex` | With `-DontBurnSampleData`, in Debug only, adds an Out of office to the sample calendars on the sample day and on the day before, so each state of a day off can be looked at, in History too. Values: `globex` (Globex is out of office all day), `every` (Acme and Globex are out of office all day in their calendars, and Personal, which has none, has the day off by hand, so the whole day is off) and `half-day` (Globex is out of office from 9:00 to 13:00). Yesterday's Globex is marked worked anyway. Any other value, or one over 16 bytes, is ignored, and without the argument the sample day is unchanged. Time off by hand stays in memory with the sample store. |
| `-DontBurnJiraAddress http://127.0.0.1:8099` | With `-DontBurnSampleData`, points the sample Jira accounts at a local stand-in, each with a made-up sign-in kept in memory, so the sample review day can be sent. Read only in the Dev build, and only plain http to a loopback address works, at most 64 characters. Anything else is ignored. See [Jira stand-in](#jira-stand-in). |
| `-DontBurnTrackerState failing` | With `-DontBurnSampleData`, in Debug only, makes the sample accounts' trackers answer in one state: `failing` fails every request, `loading` never answers, and `refused` makes the tracker throw when it is made, as a denied Keychain read does. Any other value is ignored. |
| `-DontBurnTasksFolder <folder>` | The folder of made-up tasks that the Tasks app's program works with, handed to it as `TASKS_DIR`. Without it the Dev build behaves as if the Tasks app were not on this Mac, so it never reads or writes the owner's own tasks. Only [the owner's other tools](design.md#the-owners-other-tools) name it still, because bringing it to the front reads and writes nothing. The value follows the rules of `-DontBurnStandInHome`: an absolute path outside the home folder. With `-DontBurnSampleData` the Tasks app is a made-up one that starts no program, unless this argument names a folder. To make one: `TASKS_DIR=<folder> /bin/sh "<Tasks.app>/Contents/Resources/app/bin/tasks" add "Fix the footer" --project acme-web`. "Open in Tasks" always opens the owner's own app, where the number is another task, so a check reads the address and does not open it. |
| `-DontBurnLoginItem stand-in` | Shows the Start at login switch in Settings → General, which the Dev build otherwise leaves out. Dev never registers with the system either way. Values: `system` (the Dev app's own status, read from the system, with the switch disabled), `stand-in` (a login item in memory that starts off and follows the switch for the life of the app), `refuse` (in memory, and every registration fails with "macOS refused the change: The stand-in refuses every registration."), and `approval` (in memory, already switched off in System Settings, so the note and the Open button show). An unknown value, or one longer than 16 bytes, is ignored, and the section stays hidden. |

```sh
open -g DerivedData/Build/Products/Debug/DontBurn.app --args -DontBurnFixedTime 2026-01-15T09:41:30+01:00 -DontBurnAppearance dark -DontBurnSampleData YES
```

### Trello stand-in

`scripts/trello-stand-in/serve [port]` serves neutral Trello answers from `scripts/trello-stand-in/responses/` on 127.0.0.1 only, so macOS asks nothing about the local network. It prints its address and process ID, and runs until stopped by that ID. It ignores the query and the `Authorization` header, so any key and token work. Start the Dev build with `-DontBurnTrelloAddress` and the printed address. A Release build ignores the argument.

Since card #255 the argument applies to every Trello account in the Dev store outside the sample data, not only new ones. Without it, a Dev Trello account sends its made-up token to Trello's own API. With it, every Trello account in the Dev store sends its sign-in to the stand-in over plain http, a real one included.

### Jira stand-in

`scripts/jira-stand-in/serve [port]` serves Jira Cloud REST v3 answers on 127.0.0.1 only, with Acme issues and worklogs kept in memory. It prints its address, process ID and log file, and runs until stopped by that ID. Any email and token work. It starts with the two worklogs the sample data says were sent. Start the Dev build with `-DontBurnSampleData YES -DontBurnJiraAddress` and the printed address, then send the sample review day. The log has one line per request, never a comment or a header. Switches are environment variables, counting worklog writes from the start:

| Switch | Effect |
|---|---|
| `JIRA_STAND_IN_BUSY=<n>` | Answers 429 to the next n writes, with `Retry-After` from `JIRA_STAND_IN_RETRY_AFTER` (1 by default). |
| `JIRA_STAND_IN_CUT_AFTER=<n>` | After n writes, drops every request without an answer, as if the network were gone. |
| `JIRA_STAND_IN_LOSE=<n>` | Takes the next n writes, then drops their answers. |
| `JIRA_STAND_IN_GARBLE=<n>` | Takes the next n adds and changes, then answers 2xx with a body the app cannot read. |

`kill -USR1 <process ID>` turns every switch off and keeps the worklogs, so a retry reaches the same stand-in.

Without `-DontBurnSampleData`, the Dev build keeps its data in `~/Library/Application Support/io.github.slavo775.dontburn.dev/DontBurn.store`, the projects' folders in `Local.store` next to it, and the agent sessions in `Sessions.json`. Its hook channel, `Hook.socket`, sits in the same folder, and is not opened with the sample data, unless `-DontBurnOutsideCommands YES` comes with it. The hook installer's records, in `HookInstalls/`, sit there too, with the sample data as well. The folder is named after the bundle identifier, so the Release app's data is never touched.

To start with an empty store on disk, such as for the "No workspaces yet" state, point the home folder at a new temporary folder: `open -g --env CFFIXED_USER_HOME=<temp folder> DerivedData/Build/Products/Debug/DontBurn.app`. Both stores are then created inside that folder. Remove the folder by its literal path when done. `CFFIXED_USER_HOME` does not isolate the Keychain: a tracker account added in such a run writes a real item into the login keychain under `<bundle id>.trackers`, so remove that account in the same run.

How light and dark are checked is in "Checking a screen" of [../../rules/testing.md](../../rules/testing.md).

## From web development to Apple development

| You know | Here it is | Notes |
| --- | --- | --- |
| npm, package.json | Swift Package Manager, `Package.swift` | Built into Xcode. We will need very few dependencies. |
| React components, hooks, state | SwiftUI views, `@State`, `@Observable` | Same declarative idea: UI is a function of state. |
| TypeScript strict mode | Swift 6 language mode | The compiler also checks for data races between threads. |
| ESLint | SwiftLint | Rules in `.swiftlint.yml`, runs on every build and in the local check. |
| Prettier | SwiftFormat | Runs in a pre-commit hook. |
| Jest, Vitest | Swift Testing (`@Test`) | Unit tests for the shared package: timer engine, rounding, issue tracker payloads. |
| Playwright | XCUITest | A few smoke tests only. UI tests are slow. |
| Hot reload | Xcode Previews | Live preview of a single view with sample data. Not for the app target, see [the hardened runtime](#the-hardened-runtime). |
| SQLite or Postgres with an ORM | SwiftData | Models are plain Swift classes marked `@Model`. |
| .env secrets | Keychain | Never in code, never in the database. |
| GitHub Actions on Linux | A check command on your Mac; GitHub Actions only for releases | Tests on GitHub's Mac runners use up a private repository's free minutes ten times faster, so they run locally. See [../process/checks.md](../process/checks.md). |
| Deploy to Vercel | Archive, sign, notarize; TestFlight for iPhone | For personal use on the Mac, running from Xcode is enough at first. |

### Quality gates

1.  Compiler in Swift 6 mode, warnings treated as errors
2.  SwiftFormat and SwiftLint in a pre-commit hook
3.  Unit tests in the local check before every push; target 80% coverage on DontBurnCore, no target on views
4.  No tests on GitHub: the check command runs on your Mac and leaves its result on the commit. GitHub Actions run only releases
5.  One pull request per feature, reviewed by you before merge, even when an agent wrote it
6.  A short `CLAUDE.md` with build commands, architecture rules and the CloudKit model rules
7.  Interface text lives in a string catalog from day one, so more languages can be added later

### Repository layout

- `Packages/DontBurnCore` shared logic and models, with tests
- `Apps/Mac` menu bar app and Mac-only services
- `Apps/iOS` iPhone app, its Live Activity extension (and the widget extension in phase 7) and its tests. In `project.yml` these are three targets, and the check runs the iPhone tests in the Simulator. SwiftLint already covers all of `Apps`, SwiftFormat runs in the pre-commit hook, and nothing new is installed
- `Tools/dontburn-hook` the hook CLI
- `project.yml` XcodeGen definition
- `docs/` the spec, the design prototype and the process notes
- `.claude/` the agent flow: subagents in `agents/`, the owner's commands in `skills/`
- `.mcp.json` the Trello MCP server
- `rules/` rules for agents: `README.md` first, then the general rules and one file per role in `roles/`
- `scripts/` and `.githooks/` the check command and the git hooks

### Permissions the Mac app will ask you for

- **Notifications**, for timer and agent alerts. Asked at a start of a block or a break made with the compact panel open, or after the first hook install in Settings, Sessions that works, never at launch and never at an alert
- **Automation**, once per terminal app, to select the right tab in Terminal and iTerm2. Asked at the first Focus for that terminal, never at launch, with the reason "Focus brings the tab that holds an agent session to the front.", which `project.yml` sets as `NSAppleEventsUsageDescription`. Denied, that terminal's sessions have no Focus button, and Settings, Sessions shows how to allow it. The permission belongs to the app that asks, so the Dev and the Release build each ask, because each is its own app. VS Code and Cursor need none, because the app reaches them through LaunchServices and sends them no Apple event
- **Calendars**, to read meetings (phase 5). Asks for full access to events, only when "Connect calendars" is pressed in Settings → Calendars, never at launch. The reason is `NSCalendarsFullAccessUsageDescription` in `project.yml`: "Shows the meetings of the calendars you choose in Settings, and how long you are free between them. Nothing is ever written to a calendar." Denied, restricted or "add events only" read as refused: the pane then says how to allow it, with "Open System Settings", and nothing asks again. The Dev and the Release build each ask, because each is its own app. The hardened runtime is on, so `Apps/Mac/DontBurn.entitlements` holds `com.apple.security.personal-information.calendars`, and `com.apple.security.automation.apple-events` for Focus. It holds nothing else
- **Start at login** asks nothing. It is a switch in Settings → General, off by default, and once it is on, System Settings → Login Items lists the app by its name

Noticing time away needs no permission: the app reads only how long the Mac has had no input, never the input itself, so no Input Monitoring prompt comes.

The app is not sandboxed, because it reads session files from other tools and scripts your terminals. It makes network calls only to the issue trackers you connect and to iCloud.

What agents may do on the Mac they work on, and what never enters the repository, is in [../../rules/safety-and-privacy.md](../../rules/safety-and-privacy.md).
