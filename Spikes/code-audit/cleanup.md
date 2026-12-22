# Code audit, part C: duplicates, dead code and clean-code hot spots

Card #252. Audited at commit `2f68d8f`. No product code changed.

**In plain words.** The code has little duplication. 1.9 % of the production lines sit in blocks copied word for word (8 lines or more), about 410 lines that a merge would remove. Counting copies whose names differ too, it is 8.5 % at most, and many of those matches are false. Dead code is next to none: one function that only the tests call. No launch argument, setting or catalog key is unused. Removing all of this would shrink the app by well under 1 %. The code that really costs bundle size is code the app carries twice: the hook tool links all of `DontBurnCore`, and the frozen schema snapshots take 23 % of the compiled core (29 % with the live schema). The three changes worth making first:

1. The hook tool links only its own code (C1).
2. The owner picks the oldest store version that can still be upgraded, and the frozen schemas older than that go (C2).
3. One HTTP layer for the tracker adapters, before a third tracker copies it again (C3).

## Method

Everything ran from the worktree root, read-only, with Python 3 and the tools macOS already has (`git`, `size`). The scripts were saved in a folder made with `OUT=$(mktemp -d)` and removed afterwards. They are not in the repository. They are in the appendix, so the Tester can repeat every number: save them as `$OUT/dup.py`, `$OUT/dead.py` and so on, then run the commands below from the worktree root.

**What counts as what.** The `.swift` files that git tracks are sorted into four sets:

| Set | Files | Raw lines | Lines after normalising |
|---|---:|---:|---:|
| Production: `Apps/Mac`, `Packages/DontBurnCore/Sources` without the schema files, `Tools/dontburn-hook` | 256 | 54,032 | 36,787 |
| Tests: `Apps/MacTests`, `Packages/DontBurnCore/Tests` | 335 | 67,624 | 52,469 |
| Schema snapshots: `SchemaV*.swift` and `LocalSchemaV*.swift` | 24 | 4,688 | 2,355 |
| Left out: `Spikes/` (not in the bundle) and `Package.swift` | 5 | | |

**Duplicates** (`dup.py <window> <groups to print> <exact|renamed>`). Each line is trimmed, and comments and blank lines are dropped. Every run of 8 such lines (the window) is hashed. A window found in two or more places is a clone. Windows that overlap inside one file are ignored, and consecutive matching windows are merged into one block, so a group is reported once at its full length. Groups are sorted by `lines × (copies − 1)`. Two figures for each set:

- *In clones*: lines that lie in any repeated window, every copy counted.
- *Redundant*: lines in the second and later copies only, the lines a perfect merge would delete, before the shared helper's own lines.

`exact` compares the lines as written. `renamed` also replaces every identifier with `x` and every string or number with `0`, keeping Swift's keywords, so it finds copies with different names. It also finds false matches, such as enum case lists and `import` headers. The production, test and schema sets are counted separately, so a production line never matches a test line.

```
python3 -I $OUT/dup.py 8 40 exact
python3 -I $OUT/dup.py 8 60 renamed
```

**Dead code** (`dead.py`). It removes comments and the text of string literals, keeping the code inside `\( )`. It lists every name that production code declares with `func`, `var`, `let`, `struct`, `class`, `enum`, `protocol`, `actor`, `typealias` or an enum `case`. Each name is then counted where the declaration can be seen: its own file for `private`, `Apps/Mac` for the app's declarations, the core's sources for the core's internal ones, and all production code for `public` ones. A name used nowhere but its declaration is a candidate. The script also prints how often production as a whole and the tests use it. Each candidate was then read by hand. A second pass (`types.py`) lists the types that no other file names. `git grep -w` confirmed each candidate that was kept.

**Launch arguments, settings keys and the string catalog.** Every `-DontBurn…` argument that code reads (`launchArgument`, `launchFolder`) was compared with every one that `docs/`, `rules/`, `scripts/`, `.claude/`, `CLAUDE.md`, `README.md` and `project.yml` name. Every `UserDefaults` key was checked for both a read and a write. `catalog.py` checks that each of the 999 keys in `Apps/Mac/Localizable.xcstrings` is spelled by some string literal in `Apps/Mac` or the core. It reads `\(…)` and `%@`, `%lld` and similar as one placeholder.

**Hot spots.** File lengths come from `wc -l`. `funcs.py` measures every `func`, `init`, `subscript` and computed `var` by its braces. It counts non-blank lines without comments, and the declaration and closing brace are included. `try?` sites were listed with the comment on their line or in the four lines above. Force unwraps were searched for on the comment-free, string-free code that `dead.py` makes. `TODO`, `FIXME`, `XXX`, `HACK`, `fatalError`, `try!`, `as!` and `precondition` were searched for with `git grep`.

**Sizes.** Part B owns the measurement of the bundle. To weigh my own findings, I read the object files of the Debug build that B made in this worktree (`DerivedData/Build/Intermediates.noindex`). I summed `__TEXT` and `__DATA` from `/usr/bin/size` for each file. These are unoptimised (`-Onone`) Debug objects, so only the proportions mean something, not the bytes.

## Numbers at a glance

| Window | Mode | Production in clones | Production redundant | Tests in clones | Tests redundant |
|---:|---|---:|---:|---:|---:|
| 8 | exact | 697 (1.9 %) | 408 | 822 (1.6 %) | 449 |
| 12 | exact | 315 (0.9 %) | 185 | 270 (0.5 %) | 135 |
| 16 | exact | 95 (0.3 %) | 56 | 142 (0.3 %) | 71 |
| 8 | renamed | 3,136 (8.5 %) | 1,651 | 2,418 (4.6 %) | 1,347 |
| 12 | renamed | 1,105 (3.0 %) | 527 | 1,078 (2.1 %) | 573 |
| 16 | renamed | 435 (1.2 %) | 207 | 714 (1.4 %) | 377 |

By area, with the exact 8-line run, production lines in clones: `Apps/Mac` 637 of 21,742 (2.9 %), `DontBurnCore` 60 of 14,873 (0.4 %), the hook tool 0 of 172. With the renamed run: `Apps/Mac` 2,096 (9.6 %), `DontBurnCore` 1,014 (6.8 %).

The schema snapshots, which are left out above: 24 files, 4,688 lines, of which 1,923 normalised lines (81.7 %) lie in exact 8-line clones of each other. That is expected: they are frozen copies on purpose.

Dead code and leftovers: 90 hits from `dead.py`, each read. One is real (C14). Launch arguments: 24 read and 24 documented, the same set. Settings keys: every key is both read and written. Catalog: 999 keys, and none is spelled by no literal.

## Findings

Most valuable first. No finding here is a bug, so none is CRITICAL.

### C1. The hook tool carries all of DontBurnCore — MEDIUM

**Where.** `project.yml:108-114` (the `dontburn-hook` target depends on the whole `DontBurnCore` package). `Tools/dontburn-hook/main.swift:2` (`import DontBurnCore`).

**Evidence.** The tool is 231 lines. It uses types from six core files: `GitBranch.swift`, `HookEvent.swift`, `HookChannel.swift`, `IssueReport.swift`, `OutsideCommand.swift` and `FocusHandle.swift` (for `TerminalDevice`). Their Debug objects come to 0.26 MB of the core's 7.1 MB, or 0.3 MB with `JSONText.o`, which they may need. But it links the whole core, with every SwiftData model and every frozen schema. In B's Debug build, `DontBurn.app/Contents/Helpers/dontburn-hook` is 13.2 MB, next to a `DontBurn.debug.dylib` of 39,057,840 bytes (37M in `du -h`). The release linker strips unused functions, but Swift keeps type metadata and protocol conformances, so much of the core probably stays. How much a Release build keeps is for B's measurement. On the code side, this is the only copy that can move the bundle by megabytes.

**Proposed fix card.** *"The hook tool links only the hook's own code."* Move the hook-channel files, and what they need, into a small library target in the package, such as `DontBurnHook`. The core depends on that target and re-exports it, and the tool depends on it alone. No behaviour changes. Covered today by `HookChannelTests`, `HookEventTests`, `OutsideCommandTests`, `OutsideCommandLineTests`, `OutsideAnswerTests`, `IssueReportTests` and `GitBranchTests` in the core, and `HookSocketRequestTests` in `Apps/MacTests`. Nothing tests the tool binary itself: the card should add a check that runs `dontburn-hook --version`.

### C2. Frozen schema snapshots are the largest repeated code — MEDIUM, needs the owner's decision

**Where.** `Packages/DontBurnCore/Sources/DontBurnCore/SchemaV1.swift` to `SchemaV15+Models.swift`, and `LocalSchemaV1.swift` to `LocalSchemaV3.swift`. The migration plans are in `ModelStore.swift:11` and `ModelStore.swift:56`.

**Evidence.** 24 files and 4,688 lines. 81.7 % of their 2,355 normalised lines lie in exact 8-line clones of each other. The largest group is one 102-line model block repeated in 7 versions (`SchemaV6.swift:174-362`, `SchemaV9.swift:185-373`, `SchemaV10.swift:189-377`, `SchemaV12+Models.swift:12-200`, `SchemaV14+Models.swift:12-200`, `SchemaV15+Models.swift:12-201`, `SchemaV16+Models.swift:12-201`). In the Debug objects, the schema files are 2,048 KB of the core's 7,130 KB (28.7 %). `@Model` expands every stored property into accessors and metadata. The live ones are `SchemaV16`, `SchemaV16+Models` and `LocalSchemaV4` (276 KB). Some older files are also live, because a few classes are still used through a typealias: `SchemaV4`, `V5`, `V7`, `V8`, `LocalSchemaV1` and `LocalSchemaV3`, 141 KB together. The frozen copies alone are about 1,630 KB, 8 % of all compiled app and core code. They are there so an old store can still be upgraded, so they are no mistake. Only the owner can say how far back an upgrade must reach.

**Proposed fix card.** *"The app upgrades stores from version N on, and the older frozen schemas are gone."* The owner names the oldest release whose store must still open. The migration plans start at that schema version, and the older snapshot files and their stages are deleted. A store older than that gets a clear message instead of a failed open. The data model does not change, so this is not a schema change. Covered today by `MigrationTests`, `MigrationFromV2Tests`, `MigrationFrom050Tests`, `MigrationFrom051Tests`, `MigrationFrom052Tests` and `MigrationFixture`, which the Tester would change to match.

### C3. Jira and Trello each have their own copy of the HTTP layer — MEDIUM

**Where.** `Packages/DontBurnCore/Sources/DontBurnCore/JiraTracker.swift:284-353` (`data`, `request`, `exchange` and `send`). `TrelloTracker.swift:209-266` (`fetch`, `request` and `send`). `TrelloTracker.swift:229` calls `JiraTracker.retryDelay`.

**Evidence.** In both adapters, a request is built the same way: the plus sign is encoded as `%2B`, `Accept: application/json` is set, and there is a timeout. Both have a 429 retry loop on the clock with `Retry-After`, a size limit on the answer, and the same `URLError` mapping (exact 8-line clone `JiraTracker.swift:338-346` and `TrelloTracker.swift:255-263`). Status codes map to `IssueTrackerError` in both. The copies have already drifted: only Jira turns a lost non-GET request into `.noAnswer` (`JiraTracker.swift:347`), and Trello borrows Jira's retry rule instead of sharing it. Trello sends only GETs today, so nothing is wrong yet. A third tracker would copy all this a third time, and a Trello write would need the "maybe written" rule from `rules/code-style.md`.

**Proposed fix card.** *"Every tracker adapter sends its requests through one HTTP layer."* Add a small `TrackerHTTP` struct to the core. It holds the transport, the clock, the limit and the timeout, and does `exchange(request)` with the 429 loop, the `URLError` mapping and the non-GET rule. The two adapters keep only their own sign-in header and status cases. That is about 40 lines fewer, with no behaviour change. Covered today by `JiraTrackerTests`, `JiraWorklogTests`, `JiraRulesTests`, `TrelloTrackerTests`, `TrelloLookupTests`, `TrelloAccountTests`, `TrelloSignInTests` and `IssueTrackerTests`.

### C4. AlertCenter checks the notification permission and posts by hand ten times — MEDIUM

**Where.** `Apps/Mac/AlertCenter.swift:145`, `:167`, `:216`, `:279`. `Apps/Mac/AlertCenter+Plan.swift:29`, `:47`, `:130`. `Apps/Mac/AlertCenter+Start.swift:76`, `:105`, `:125`.

**Evidence.** Each place reads `notificationSettings().authorizationStatus`, guards on `.authorized || .provisional`, builds a `UNMutableNotificationContent`, adds the request and logs a failure. Each copy is about 10 to 12 lines. `notifyPlanNotStarted` and `notifyNothingUndone` (`AlertCenter+Plan.swift:44-59`, `AlertCenter+Start.swift:102-117`) differ only in their title, identifier and log line: a 16-line renamed clone. The rule "show only when allowed" therefore lives in ten places. A change to it, such as taking `.ephemeral` too, must be made ten times.

**Proposed fix card.** *"AlertCenter posts every notification through one helper."* Add `isAllowed()` and `postNow(content:identifier:failure:)`, plus a scheduled form for the planned-block alerts. That removes about 60 lines, and no text changes. Covered today by `CountdownPermissionTests` and the other `Countdown*Tests` and `PlanStarts*Tests` in `Apps/MacTests` (the test target compiles all three `AlertCenter` files), and by the core's `AlertTests`, `AlertPendingTests`, `AlertRhythmTests`, `DueAlertTests` and `SessionAlertTests`.

### C5. The four Settings list panes copy one scaffold, and a failed save there is only logged — LOW

**Where.** `Apps/Mac/WorkspacesPane.swift:42-53`, `:85-119`, `:182`. `Apps/Mac/ProjectsPane.swift:141-175`, `:235`. `Apps/Mac/RhythmPane.swift:38-49`, `:68-101`, `:152`. `Apps/Mac/TrackersPane.swift:46-57`, `:93-145`. The "data could not be opened" fallback is in `Apps/Mac/SettingsView.swift:79`, `:91`, `:107`, `:120`, `Apps/Mac/MainWindow.swift:256` and `Apps/Mac/ShortcutsPane.swift:25`.

**Evidence.** This is the largest exact group in production: 17 lines × 3, plus 21 × 2, 13 × 3, 12 × 3, 9 × 3 and 8 × 4. All are one layout: a 220 pt list beside a divider and the detail, `.listStyle(.sidebar)`, a bottom inset with the + and − bar (`.frame(width: 30, height: 26)`, `.padding(.horizontal, 10)`), and selecting the first row on appear. Three panes also copy `perform(_:_:)`, which only logs a failed save, archive or restore (13 calls). The user sees nothing. The copies already differ: the `WorkspacesPane` one takes `String`, the others `StaticString`. The "data could not be opened" fallback appears 6 times.

**Proposed fix card.** *"Settings lists share one list-and-bar view, and a failed change says so."* One `SettingsList` view (list, bar and detail) and one `ListBar(add:remove:)` view serve all four panes. `perform` becomes one helper that also shows the failure under the form. About 90 lines fewer. The look stays the same, so the Designer checks it. Nothing covers these views today. `WorkspaceRosterTests`, `ProjectRosterTests`, `PresetRosterTests` and `TrackerAccountRosterTests` cover the actions behind them.

### C6. Sheets under grouped forms copy the same Cancel and confirm bar — LOW

**Where.** `Apps/Mac/EntryForm.swift:150-168`, `Apps/Mac/MeetingForm.swift:68-86`, `Apps/Mac/SplitForm.swift:70-84` and `Apps/Mac/TaskForm.swift:78-92`. The error label is in `Apps/Mac/TrackerAccountForms.swift:77-90`, `:202-215` and `:291-298`.

**Evidence.** These are exact clones of 10 lines × 4 and 13 lines × 3: `.formStyle(.grouped)`, the explaining comment, `.safeAreaInset(edge: .bottom)` with a spacer, Cancel (`.cancelAction`), the confirm button (`.defaultAction`) and `.padding()`. In the tracker forms, the warning label, `.controlSize(.large)` and the padding repeat three times (14 × 2 and 8 × 3).

**Proposed fix card.** *"Form sheets share one button bar."* Add a `SheetButtons(confirm:isDisabled:action:)` view, or a `.sheetButtons(…)` modifier, used by the four forms, and an `ErrorLine` for the tracker forms. About 45 lines fewer, and the look does not change. No test covers these views. The Designer checks them.

### C7. `KeyPanel.floating()` exists, but two panels copy its body — LOW

**Where.** The helper is at `Apps/Mac/PanelParts.swift:220-232` and used once, at `Apps/Mac/StatusItemController.swift:34`. The copies are at `Apps/Mac/CommandBar.swift:25-38` and `Apps/Mac/SessionSwitcherPanel.swift:54-67`.

**Evidence.** These are exact clones of 11 lines × 3 and 14 lines × 2. The two copies set the same nine panel properties by hand, so a change to the floating behaviour (level, Spaces, full screen) would reach the status-item panel but not the command bar or the switcher.

**Proposed fix card.** *"Every floating panel is made by `KeyPanel.floating()`."* The command bar and the switcher call the helper and then set only their content, delegate and key handler. That removes 20 lines and changes no behaviour. `CommandBarModelTests` covers the model, but no test covers the panel itself, so the Tester checks both panels by hand.

### C8. Six views each turn an issue-picker row into an action — LOW

**Where.** `Apps/Mac/EntryForm.swift:236`, `Apps/Mac/PlannedBlockForm.swift:208`, `Apps/Mac/MeetingsIssueSheet.swift:139`, `Apps/Mac/PanelNavigation.swift:305`, `Apps/Mac/SessionColumn.swift:285` and `Apps/Mac/TimeReviewView.swift:262`.

**Evidence.** Each is a `switch` over `IssuePicker.Row`: `.open` opens the address, `.takeOff` takes `nil`, `.use` and `.issue` take the issue, and seven cases do nothing. The first two copies are an exact 18-line clone. What a row means is a rule, and `rules/code-style.md` puts rules in the core.

**Proposed fix card.** *"An issue-picker row says what it does."* Add `IssuePicker.Row.choice` to the core, returning `.open(URL)`, `.take(Issue?)` or `nil`. Each view keeps only its own one or two lines for each outcome. About 35 lines fewer, and the rule gets a test. Covered today by `IssuePickerTests`, `IssuePickerKeyTests`, `IssuePickerSearchTests` and `IssuePickerTaskTests` for the rows themselves, but not for the mapping.

### C9. The entry-editing sheets and dialogs, and optional-to-bool bindings, repeat in views — LOW

**Where.** `Apps/Mac/DayView.swift:96-133` and `:305-315`, and `Apps/Mac/TaskDetailView.swift:110-160` and `:270-280`. These are the entry form sheet, the split sheet, "Delete this entry/interval?", "The entry was not deleted" and the `delete` that fills it, in exact clones of 14, 8 and 8 lines, with a near copy in `Apps/Mac/MeetingActions.swift:201-221`. The hand-written `Binding(get: { x != nil }, set: { if !$0 { x = nil } })` is at `DayView.swift:104`, `:124`, `MeetingActions.swift:203`, `:221`, `ProjectsPane.swift:114`, `RhythmPane.swift:55`, `TaskDetailView.swift:119`, `:150`, `TasksView.swift:77`, `TrackersPane.swift:63`, `:76` and `WorkspacesPane.swift:59`.

**Evidence.** The 12 bindings take 4 to 5 lines each. The project has no `Binding` helper.

**Proposed fix card.** *"Day and task views share one entry-editing modifier."* Add an `EntryEditing` view modifier that holds the form, split, delete and error state for both views, and a `Binding(isPresent:)` helper for the 12 dialogs. About 70 lines fewer. Covered by `EntryEditorTests` in the core, for the actions behind them.

### C10. The core writes "entries that overlap a time" and "save or roll back" several times — LOW

**Where.** The overlap fetch is an identical `#Predicate` in `Packages/DontBurnCore/Sources/DontBurnCore/DayLog.swift:73-83`, `EntryEditor.swift:363-373` and `MeetingEntries.swift:191-201`, with filtered variants in `DayPlan+Summary.swift:166`, `PlannedLength.swift:67` and `TimeAway.swift:193`. Save or roll back is in `DayPlanner+Room.swift:86`, `DayPlanner+RoomUndo.swift:57` and `MeetingSkips.swift:101`, next to an existing `saveOrRollBack()` at `CalendarConnection.swift:377` that only its own type uses.

**Evidence.** The renamed run finds a 10 lines × 3 clone for the fetch, and an exact 8 lines × 2 clone for the rollback. Each `#Predicate` expands into its own expression tree, so one shared descriptor is also a little less code.

**Proposed fix card.** *"One overlap query and one save-or-roll-back in the core."* Add a static `TimeEntry.overlapping(from:to:)` that returns the `FetchDescriptor`, and a `ModelContext.saveOrRollBack()` used by all four places. About 30 lines fewer. Covered by `DayLogTests`, `EntryEditorTests`, `MeetingEntryStoreTests`, `MeetingEntryTakeTests`, `DayPlanSummaryTests`, `PlannedLengthTests`, `TimeAwayRuleTests`, `PlanRoomTests`, `PlanRoomUndoTests` and `MeetingSkipPlanTests`.

### C11. History views copy Today's layout pieces, and three previews copy one fixture — LOW

**Where.** The plan rail placement is at `Apps/Mac/HistoryPlan.swift:89-99` and `Apps/Mac/TodayPlan.swift:148-160`. The "done / plan" table head is at `Apps/Mac/HistoryPlan.swift:144-161` and `Apps/Mac/PlanSummaryRail.swift:73-90`. The past strip's text style is at `Apps/Mac/HistoryPlan.swift:210-221` and `Apps/Mac/TodayTimeline+Meetings.swift:99-110`. The column heads are at `Apps/Mac/ProposedView.swift:262-269`, `Apps/Mac/ReviewColumns.swift:57-64` and `Apps/Mac/TaskRows.swift:93-100`. The preview fixture is at `Apps/Mac/DayListRow.swift:258-271`, `Apps/Mac/DayListView.swift:361-377` and `Apps/Mac/TodayPlan.swift:371-387`.

**Evidence.** These are exact clones of 12 × 2, 12 × 2 and 10 × 3 lines, and renamed clones of 18 × 2 and 19 × 2. The previews build the same sample day: counted calendars, `DayLog`, `PlanningDay` and `DayTimeline`.

**Proposed fix card.** *"Today and History share their plan pieces."* Add a `.planRailPlacement(isNarrow:)` modifier, a `PlanTableHead` view, a `.columnHeadStyle()` modifier, and one `SampleDay.preview(at:)` for the previews. About 70 lines fewer. This is the Designer's area. No test covers these views.

### C12. Small repeats — LOW

| Where | What | About |
|---|---|---|
| `Packages/DontBurnCore/Sources/DontBurnCore/HookChannel.swift:154-165`, `OutsideCommand.swift:171-181` | The same `--target` argument loop, exact 9 × 2 | 9 lines |
| `Apps/Mac/CommandBarModel.swift:117-131`, `Packages/DontBurnCore/Sources/DontBurnCore/IssuePicker+Keys.swift:35-46` | The same list keys (Escape, ↑, ↓, Return), by key code, exact 10 × 2 | 10 lines |
| `Apps/Mac/AwayWatcher.swift:88-97`, `Apps/Mac/Presence.swift:52-61` | Two sleep and wake observers, exact 10 × 2 | 10 lines |
| `Packages/DontBurnCore/Sources/DontBurnCore/CompactPanel.swift:174`, `MenuBarLabel.swift:190` | Two private `twoDigits`. `PlanSummaryRail.swift:131` only passes on to `MenuBarLabel.hoursAndMinutes` | 5 lines |
| 48 files | 83 inline `Logger(subsystem: Bundle.main.bundleIdentifier ?? "", category: …)` | one line each |

**Proposed fix card.** *"Small shared helpers in the core and the app."* Add `HookTarget.split(arguments)` for both command lines, `PressedKey.listMove` for both lists, one sleep and wake observer that both watchers subscribe to, one `twoDigits`, and `Logger.app(_ category:)`. About 40 lines fewer. Covered by `HookChannelTests`, `OutsideCommandLineTests`, `CommandBarModelTests`, `IssuePickerKeyTests`, `PresenceTests`, `CompactPanelTests` and `MenuBarLabelTests`.

### C13. Code that only Dev can run is compiled into Release — LOW

**Where.** `Packages/DontBurnCore/Sources/DontBurnCore/SampleCalendar.swift`, `SampleData.swift`, `SampleData+OwnTasks.swift`, `SampleData+Worklogs.swift`, `SampleIssueTracker.swift`, `SamplePlan.swift`, `SampleWorkspaces.swift`, `SessionScenario.swift` and `TimerScenario.swift` (1,808 lines). The stand-ins in `Apps/Mac` include `TrackerConnections.swift:229` (`StalledSampleTracker`) and those in `AwayWatcher.swift`, `LoginItem.swift` and `PanelFitting.swift`. The gate is `Apps/Mac/DontBurnApp.swift:228-234`: `launchArgument` is always `nil` outside `DEBUG`.

**Evidence.** No `#if DEBUG` wraps this code, so Release compiles it even though it can never run there. In the Debug objects, the core's sample and scenario files are about 290 KB of 7,130 KB (4.1 %). How much the Release optimiser and linker remove is not measured.

**Proposed fix card.** *"Release carries no sample data or Dev stand-ins."* Wrap the sample, scenario and stand-in code, and the `#Preview` code that uses it, in `#if DEBUG`, or move it into a Debug-only target. Release then cannot reach it at all, which also matters for part A. Covered by `SampleDataTests`, `SampleCalendarTests`, `SampleHistoryTests`, `SamplePlanTests`, `SampleTimeOffTests` and the other `Sample*Tests`, which build in Debug. A Release compile has to be checked once, by the owner or the Release master, because agents build Debug only.

### C14. Dead code: one function that only the tests call — LOW

**Where.** `Packages/DontBurnCore/Sources/DontBurnCore/TimerEngine.swift:180` `switchTo(_:project:at:)`.

**Evidence.** It is `public`, and no production code calls it: the only other mention is a doc comment at `CompactPanel.swift:181`. The tests call it 17 times in 10 files. Of the 90 hits from `dead.py`, every other one was read and is a false positive (see "False positives read" below). `types.py` finds no type that is declared and never used.

**Proposed fix card.** *"TimerEngine has no switch that only tests use."* Remove `switchTo`, and fix the doc comment in `CompactPanel.swift`. The Tester moves the 17 calls to the path the panel really uses. 3 lines fewer. Tests that call it today: `TimerEngineOperationTests`, `TimerEngineRuleTests`, `QuickActionTests`, `AutoStartUndoTests`, `FocusRhythmWaitAndNoneTests`, `IssueLinkingTests`, `MenuBarLabelTests`, `NoteKeepingTests`, `PastPlanTests` and `SplitNoteTests`.

### C15. Long view bodies, and files pressed against the 400-line limit — LOW

**Where and evidence.** No `func` or `init` is longer than 63 lines with its signature, because SwiftLint in strict mode keeps function bodies to 50 and files to 400 lines. Computed view properties are not checked, and ten of them have more than 80 code lines:

| Code lines (raw) | Where |
|---:|---|
| 124 (131) | `Apps/Mac/MainWindow.swift:159` `split` |
| 114 (126) | `Apps/Mac/WorkspaceForm.swift:27` `body` |
| 111 (124) | `Apps/Mac/CompactPanelView.swift:113` `body` |
| 109 (117) | `Apps/Mac/TaskDetailView.swift:48` `body` |
| 88 (94) | `Apps/Mac/RhythmPane.swift:172` `body` |
| 86 (88) | `Apps/Mac/SessionsPane.swift:19` `body` |
| 84 (87) | `Apps/Mac/QuickStartViews.swift:217` `rows` |
| 82 (86) | `Apps/Mac/RangeChart.swift:57` `chart` |
| 81 (88) | `Apps/Mac/TrackerAccountForms.swift:149` `body` |
| 81 (86) | `Apps/Mac/TrackerAccountForms.swift:24` `body` |

After those come `Apps/Mac/TimeReviewView.swift:66` (74), `Apps/Mac/ProjectsPane.swift:270` (73), `Apps/Mac/StatusItemMenu.swift:17` (69), `Apps/Mac/SettingsView.swift:64` (68) and `Apps/Mac/EntryForm.swift:99` (68). The longest `func` and `init` are `Apps/Mac/MenuBarItem.swift:149` `init` (63), `Packages/DontBurnCore/Sources/DontBurnCore/DayTimeline.swift:115` `init` (53), `SampleData.swift:109` `seed` (52), `DayPlan+Summary.swift:83` `summary` (52), `Apps/Mac/TimeReviewView.swift:170` `content` (52) and `Tools/dontburn-hook/main.swift:97` `ask` (52). No production file is over 400 lines, so none is over 800. But 34 of the 256 have 380 lines or more, and 23 have 390 or more. Types are split into `+Extension` files to stay under the limit (`AlertCenter`, `AlertCenter+Plan`, `AlertCenter+Start`).

**Proposed fix card.** *"No view body over 80 lines."* Pull the named parts out of the ten bodies above, as `rules/code-style.md` asks ("pull a part out when it has a name of its own"). C5, C6, C9 and C11 already shorten four of them. The look does not change, and the Designer checks it. No test covers these views.

### C16. Tests copy their setup — LOW, for the Tester

**Where.** The partial migration plans repeat in `Packages/DontBurnCore/Tests/DontBurnCoreTests/AcceptedProposalStoreTests.swift:15-23`, `KeptPlanStoreTests.swift:16-24`, `MigrationFrom050Tests.swift:22-30`, `MigrationFrom051Tests.swift:20-28`, `OwnWorkingHoursOffTests.swift:111-119`, `PlannedBreakStoreTests.swift:19-27` and `TimeOffStoreTests.swift:15-23` (8 lines × 7). Empty `IssueTracking` fakes repeat in `Apps/MacTests/IssueFakes.swift:65-81`, `IssuePickerFixture.swift:112-128`, `IssueTitlesFixture.swift:94-110` and `SessionIssuesTests.swift:25-37`. `MigrationFixture.swift` repeats itself at `:44-55`/`:166-177` and `:84-100`/`:206-222`.

**Evidence.** 822 test lines (1.6 %) are in exact clones, and 449 are redundant.

**Proposed fix card.** *"Store tests share one migration-plan fixture and one empty tracker fake."* For the Tester: one `StorePlan.upTo(SchemaV7.self)` and one `EmptyTracker` that the fakes extend. About 100 test lines fewer. This touches only tests.

## Checked and found clean

- **Keychain and secrets.** Every `SecItem…` call is in one file, `Packages/DontBurnCore/Sources/DontBurnCore/SecretStore.swift:45-78`, behind `SecretStore`. No secret handling is copied.
- **Date and duration formatting.** `MenuBarLabel.hoursAndMinutes` is used in about 30 places, and `timeOfDay` and `timeRange` are in `Apps/Mac/EntryForm.swift:376-382`. The only `DateFormatter` is Jira's worklog time (`JiraTracker+Worklogs.swift:104`). `AlertCenter+Plan.swift:156-157` and `AlertCenter+Start.swift:30` format a time inline because the Mac test target does not compile `EntryForm.swift`, which is fine.
- **Tracker adapters outside HTTP.** Each adapter's decoding and issue mapping are its own. Only the HTTP layer is copied (C3).
- **Crash paths.** No `fatalError`, `try!`, `as!`, `precondition` or force unwrap in production code.
- **`TODO`, `FIXME`, `XXX`, `HACK`.** None in any Swift file or script.
- **`try?` on writes.** 136 `try?` in production. Those on a write are `HookInstaller.swift:265-266` and `:303-305` (removing this app's own temporary files) and `TrackerAccountRoster.swift:117` (a Keychain item left behind belongs to no account). Each has a comment that says why. The 19 without a comment nearby are reads in `#Preview` code, or false matches on `TimeEntry?`.
- **Launch arguments.** 24 read in code and 24 documented, the same set.
- **Settings keys.** Every `UserDefaults` key is both read and written.
- **String catalog.** All 999 keys are spelled by a literal. The catalog has English only.

## Does it lower the bundle?

Honestly, not much, unless C1 or C2 is done.

- **Duplicates.** All merges in C3 to C12 together remove about 450 to 500 source lines. That is 1.2 to 1.4 % of the 36,787 production lines, and less of the binary, because many of them are view modifiers that compile small. Expect tens of kilobytes in Release. They are worth doing for clean code, not for size.
- **Dead code.** 3 lines (C14), nothing measurable.
- **C13, Dev-only code in Release.** Up to 4 % of the core's compiled size in Debug. In Release, probably less, because the optimiser may already drop unreachable paths. It is not measured.
- **C2, frozen schemas.** About 1.6 MB of the 20.3 MB of Debug objects (8 %) for the app and core. This is the largest code item, and it depends on the owner's decision.
- **C1, the hook tool's copy of the core.** 13.2 MB in the Debug bundle, for a tool that needs about 0.3 MB of the core. This is the only duplicate that can move the bundle by megabytes. B's measurement of the built app decides how much of it stays in Release.
- **Assets and the catalog** are part B's measurement. The catalog is 71 KB of JSON with English only.

## False positives read

Of the 90 hits from `dead.py`, 89 were read and are in use. 34 have no use in production as a whole, and 56 are used outside the scope the script gave them:

- **Protocol requirements and system callbacks, 31 of the 34:** `makeBody` (6, `ButtonStyle` and `LabelStyle`), `placeSubviews` (2, `Layout`), `makeNSView` and `updateNSView`, `canBecomeKey`, `windowDidResignKey` (3) and `windowDidResize` (2), `userNotificationCenter` (2), `urlSession` (4, `HTTPFetching.swift:100-130`), `errorDescription` (2), `debugDescription` (2), `callAsFunction` (called as `value()`), and `schemas` and `stages` (2 each, the `SchemaMigrationPlan` requirements).
- **A raw value read from outside:** `SampleTrackerState.failing` (`LaunchArguments.swift:205`), read through `rawValue` from a launch argument.
- **A reference that keeps a watcher alive:** `frontHandBack` (`DontBurnApp.swift:37`).
- **Used outside the script's scope, 56:** 46 core declarations that the app uses, public through a `public extension`, such as `seedHistory`, `relink`, `changeIssue` and `timeAway`. 9 app conformances to core protocols, such as the tracker methods of `StalledSampleTracker` (`TrackerConnections.swift:241-269`) and `EventKitCalendar.requestAccess`. And `AgentSession.tool` (`SessionStore.swift:19`), which is `public private(set)` and which the script read as private.
- The 34th with no use, and the one real hit, is `switchTo` (C14).
- **In the renamed duplicate run:** the `#Preview` lists in `CompactPanelView.swift:319-371`, enum case lists (`HookSettings.swift:10-50`, `PlanChoice.swift:57-81`), `import` and type headers, and the Settings tabs in `SettingsView.swift:76-126`, apart from their fallback, which is in C5.

## Appendix: the scripts

Run each from the worktree root as `python3 -I $OUT/<script>`. `funcs.py` and `types.py` reuse `dead.py`'s helpers, so keep all of them in one folder.

`dup.py`, the duplicate finder. Arguments: window, groups to print, `exact` or `renamed`.

```python
import re, sys, subprocess, collections as C
W, TOP, MODE = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]  # window, classes to print, exact|renamed
KW = set('let var func if else guard return for in while switch case default struct class enum protocol extension init self try await async throws catch do nil true false where as is some any static private public'.split())
def cat(p):
    if re.search(r'/(Local)?SchemaV\d+', p): return 'schema'
    if p.startswith(('Apps/MacTests/', 'Packages/DontBurnCore/Tests/')): return 'test'
    return 'other' if p.startswith('Spikes/') or p.endswith('Package.swift') else 'prod'
def norm(p):  # (original line number, trimmed text), comments and blank lines dropped
    out, block = [], False
    for n, s in enumerate(open(p, encoding='utf-8'), 1):
        s = s.strip()
        if block or s.startswith('/*'): block = '*/' not in s; continue
        s = re.sub(r'\s+//[^"]*$', '', s)
        if MODE == 'renamed': s = re.sub(r'[A-Za-z_]\w*', lambda m: m[0] if m[0] in KW else 'x', re.sub(r'"(?:[^"\\]|\\.)*"|\b\d[\d.]*\b', '0', s))
        if s and not s.startswith('//'): out.append((n, s))
    return out
paths = subprocess.run(['git', 'ls-files', '*.swift'], capture_output=True, text=True).stdout.split()
for c in ('prod', 'test', 'schema'):
    F = {p: norm(p) for p in sorted(paths) if cat(p) == c}
    idx = C.defaultdict(list)
    for p, L in F.items():
        for i in range(len(L) - W + 1): idx['\n'.join(s for _, s in L[i:i + W])].append((p, i))
    dup = [v for v in idx.values() if len(v) > 1]
    cov = {(p, i + k) for v in dup for p, i in v for k in range(W)}
    extra = {(p, i + k) for v in dup for p, i in v[1:] for k in range(W)} - {(p, i + k) for v in dup for p, i in v[:1] for k in range(W)}
    tot = sum(len(L) for L in F.values())
    print(f'== {c}: {len(F)} files, {tot} normalised lines, {len(cov)} in clones ({100*len(cov)/max(tot,1):.1f}%), {len(extra)} redundant copies')
    runs = C.defaultdict(set)  # pair of files and offset -> matching window starts
    for v in dup:
        for a in range(len(v)):
            for b in range(a + 1, len(v)):
                (pa, ia), (pb, ib) = v[a], v[b]
                if pa != pb or abs(ia - ib) >= W: runs[(pa, pb, ia - ib)].add(ia)
    cls = C.defaultdict(set)
    for (pa, pb, d), starts in runs.items():
        s = sorted(starts); i0 = s[0]
        for x, y in zip(s, s[1:] + [None]):
            if y != x + 1:
                n = x - i0 + W; key = '\n'.join(t for _, t in F[pa][i0:i0 + n])
                cls[key] |= {(pa, F[pa][i0][0], F[pa][i0 + n - 1][0]), (pb, F[pb][i0 - d][0], F[pb][i0 - d + n - 1][0])}
                i0 = y
    for k, locs in sorted(cls.items(), key=lambda kv: -(kv[0].count('\n') + 1) * (len(kv[1]) - 1))[:TOP]:
        print(f'{k.count(chr(10)) + 1} lines x {len(locs)}: ' + ', '.join(f'{p}:{a}-{b}' for p, a, b in sorted(locs)))
```

`dead.py`, the dead-code candidates. Run it with no arguments. It prints one line per declaration that its scope never uses.

```python
import re, subprocess, collections as C
CORE, APP = 'Packages/DontBurnCore/Sources/', 'Apps/Mac/'
def cat(p):
    if re.search(r'/(Local)?SchemaV\d+', p): return 'schema'
    if p.startswith(('Apps/MacTests/', 'Packages/DontBurnCore/Tests/')): return 'test'
    return 'other' if p.startswith('Spikes/') or p.endswith('Package.swift') else 'prod'
def code(p):  # the file's lines without comments, each string literal reduced to the code of its interpolations
    s, out, i = open(p, encoding='utf-8').read(), [], 0
    n = len(s)
    while i < n:
        if s.startswith('//', i): j = s.find('\n', i); i = n if j < 0 else j; continue
        if s.startswith('/*', i): j = s.find('*/', i) + 2; out.append('\n' * s.count('\n', i, j)); i = j; continue
        if s[i] != '"': out.append(s[i]); i += 1; continue
        end = '"""' if s.startswith('"""', i) else '"'; i += len(end)
        while i < n and not s.startswith(end, i):
            if s.startswith('\\(', i):  # keep the interpolated code, balanced by its parentheses
                depth, j = 1, i + 2
                while j < n and depth: depth += {'(': 1, ')': -1}.get(s[j], 0); j += 1
                out.append(' ' + s[i + 2:j - 1] + ' '); i = j
            elif s[i] == '\\': out.append('\n' if s[i + 1:i + 2] == '\n' else ''); i += 2
            else:
                if s[i] == '\n': out.append('\n')
                i += 1
        i += len(end)
    return ''.join(out).split('\n')
DECL = re.compile(r'\b(func|var|let|struct|class|enum|protocol|actor|typealias)\s+([A-Za-z_]\w*)')
CASE = re.compile(r'^\s*(?:indirect\s+)?case\s+([a-z]\w*[^:]*)$')
paths = subprocess.run(['git', 'ls-files', '*.swift'], capture_output=True, text=True).stdout.split()
uses, decls = {}, []  # uses: path -> Counter of identifiers; decls: (name, path, line, kind, scope)
for p in paths:
    lines = code(p)
    uses[p] = C.Counter(t for s in lines for t in re.findall(r'[A-Za-z_]\w*', s))
    if cat(p) != 'prod': continue
    for n, s in enumerate(lines, 1):
        scope = 'file' if re.search(r'\b(private|fileprivate)\b', s) else 'prod' if re.search(r'\b(public|open)\b', s) or not p.startswith((CORE, APP)) else CORE if p.startswith(CORE) else APP
        found = [(name, kind) for kind, name in DECL.findall(s) if not re.search(r'\b(let|var)\s*\(', s)]
        m = CASE.match(s)
        found += [(re.match(r'\w+', part).group(), 'case') for part in re.split(r',\s*(?![^(]*\))', m.group(1))] if m else []
        decls += [(name, p, n, kind, scope) for name, kind in found]
count = C.Counter((name, p) for name, p, *_ in decls)
def seen(name, files): return sum(uses[f][name] - count[(name, f)] for f in files)
prod = [p for p in paths if cat(p) == 'prod']
tests = [p for p in paths if cat(p) == 'test']
for name, p, n, kind, scope in sorted(decls, key=lambda d: (d[1], d[2])):
    files = [p] if scope == 'file' else [f for f in prod if scope == 'prod' or f.startswith(scope)]
    if seen(name, files) <= 0:
        print(f'{p}:{n}\t{kind} {name}\tscope={scope}\tprod-wide={seen(name, prod)}\ttests={seen(name, tests)}')
```

`types.py`, the types that no other production file names. Run it as `python3 $OUT/types.py`, without `-I`, so it finds `dead.py` next to it. Keep the lines that say `own-file=0`. There were none.

```python
import re, sys
sys.argv = ['x']; exec(open(sys.path[0] + '/dead.py').read().split('count = C.Counter')[0])
prod = [p for p in paths if cat(p) == 'prod']
for name, p, n, kind, scope in decls:
    if kind not in ('struct', 'class', 'enum', 'protocol', 'actor', 'typealias'): continue
    other = sum(uses[f][name] for f in prod if f != p)
    own = uses[p][name] - 1
    if other == 0: print(f'{p}:{n}\t{kind} {name}\town-file={own}\ttests={sum(uses[f][name] for f in paths if cat(f) == "test")}')
```

`funcs.py`, the longest bodies: `python3 -I $OUT/funcs.py $OUT/dead.py 20`.

```python
import re, sys
exec(open(sys.argv[1]).read().split('DECL = ')[0])  # cat() and code() from dead.py
HEAD = re.compile(r'\b(func\s+[A-Za-z_]\w*|init[?!]?\s*[(<]|(?:var|subscript)\s+[A-Za-z_]\w*\s*:[^=]*\{\s*$)')
paths = subprocess.run(['git', 'ls-files', '*.swift'], capture_output=True, text=True).stdout.split()
rows = []
for p in (p for p in paths if cat(p) == 'prod'):
    lines = code(p)
    for n, s in enumerate(lines):
        m = HEAD.search(s)
        if not m: continue
        depth, started, k = 0, False, n  # walk to the end of the body: the brace that closes the first one opened
        while k < len(lines):
            for ch in lines[k]:
                if ch == '{': depth += 1; started = True
                elif ch == '}': depth -= 1
            if started and depth <= 0: break
            if not started and k > n + 12: break  # a protocol requirement, with no body
            k += 1
        if started:
            body = [l for l in lines[n:k + 1] if l.strip()]
            rows.append((len(body), k - n + 1, p, n + 1, m.group(1).split('(')[0].strip()))
rows.sort(reverse=True)
print(len([r for r in rows if r[0] > 80]), 'over 80 code lines;', len([r for r in rows if r[0] > 50]), 'over 50')
for r in rows[:int(sys.argv[2]) if len(sys.argv) > 2 else 20]: print(f'{r[0]} code lines ({r[1]} raw)\t{r[2]}:{r[3]}\t{r[4]}')
```

`catalog.py`, the catalog keys that no literal spells.

```python
import json, re, subprocess, sys
def literals(src):  # every string literal, interpolations replaced by {}
    out, i, n = [], 0, len(src)
    while i < n:
        if src.startswith('//', i):
            i = src.find('\n', i); i = n if i < 0 else i; continue
        if src[i] != '"': i += 1; continue
        multi = src.startswith('"""', i); end = '"""' if multi else '"'; i += len(end); buf = []
        while i < n and not src.startswith(end, i):
            if src.startswith('\\(', i):
                depth, i = 1, i + 2
                while i < n and depth:
                    depth += {'(': 1, ')': -1}.get(src[i], 0); i += 1
                buf.append('{}')
            elif src.startswith('\\\n', i):  # a line continuation drops the break and the next line's indentation
                i += 2
                while i < n and src[i] == ' ': i += 1
            elif src[i] == '\\' and i + 1 < n:
                buf.append({'n': '\n', 't': '\t'}.get(src[i + 1], src[i + 1])); i += 2
            else: buf.append(src[i]); i += 1
        i += len(end); text = ''.join(buf)
        if multi:  # drop the indentation of the closing delimiter and the first and last line breaks
            lines = text.split('\n'); indent = len(lines[-1])
            text = '\n'.join(l[indent:] for l in lines[1:-1])
        out.append(text)
    return out
spec = re.compile(r'%(\d+\$)?(lld|ld|llu|lu|d|u|@|lf|f|\.\d+f)')
paths = subprocess.run(['git', 'ls-files', 'Apps/Mac/*.swift', 'Packages/DontBurnCore/Sources/*.swift'],
                       capture_output=True, text=True).stdout.split()
seen = {s for p in paths for s in literals(open(p, encoding='utf-8').read())}
keys = json.load(open('Apps/Mac/Localizable.xcstrings'))['strings']
unused = [k for k in keys if spec.sub('{}', k).replace('%%', '%') not in seen]
print(f'{len(keys)} keys, {len(unused)} spelled by no literal')
for k in sorted(unused): print(repr(k))
```

The shell steps, from the worktree root:

```sh
# Launch arguments read in code, against those named anywhere else
git grep -ohE '(launchArgument|launchFolder)\("-?DontBurn[A-Za-z]+"' -- Apps/Mac Packages/DontBurnCore/Sources Tools \
  | sed -E 's/.*"(-?)(DontBurn[A-Za-z]+)"/\2/' | sort -u > "$OUT/args-code.txt"
git grep -ohE '\-DontBurn[A-Za-z]+' -- docs rules scripts .claude CLAUDE.md README.md project.yml \
  | tr -d '-' | sort -u > "$OUT/args-docs.txt"
diff "$OUT/args-code.txt" "$OUT/args-docs.txt"   # no output: the same 24
# Settings keys: each forKey:/@AppStorage key is read and written
git grep -nE '@AppStorage\(|forKey:' -- Apps/Mac Packages/DontBurnCore/Sources Tools | grep -v forHTTPHeaderField
# Crash paths and notes
git grep -nE 'fatalError\(|try!|as! |precondition(Failure)?\(' -- Apps/Mac Packages/DontBurnCore/Sources Tools
git grep -nwE 'TODO|FIXME|XXX|HACK' -- '*.swift' scripts   # -w, so mktemp's XXXXXX templates do not match
# File lengths, schema snapshots left out
git ls-files 'Apps/Mac/*.swift' 'Packages/DontBurnCore/Sources/*.swift' 'Tools/*.swift' \
  | grep -vE '/(Local)?SchemaV' | xargs wc -l | sort -rn | head -20
# Object sizes of the Debug build (needs the Debug build in DerivedData)
cd DerivedData/Build/Intermediates.noindex/DontBurnCore.build/Debug/DontBurnCore-t.build/Objects-normal/arm64
/usr/bin/size *.o | awk 'NR>1 { t+=$1+$2; n=$NF; sub(/.*\//,"",n); if (n ~ /^(Local)?SchemaV[0-9]/) s+=$1+$2;
  if (n ~ /^Sample|Scenario\.o$/) m+=$1+$2 } END { printf "core %d KB, schema %d KB, sample %d KB\n", t/1024, s/1024, m/1024 }'
```
