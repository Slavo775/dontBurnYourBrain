# Spike: a code audit of security, the lag after long use, and duplicate code

Card #252. The audit read the code at `2f68d8f` and ran the Dev build, with the sample data, on the maintainer's Mac. It changed no product code. The tools and the long working files are in [Spikes/code-audit/](../../Spikes/code-audit/README.md): [security.md](../../Spikes/code-audit/security.md), [performance.md](../../Spikes/code-audit/performance.md) and [cleanup.md](../../Spikes/code-audit/cleanup.md). This note holds the answers, every finding, and the numbers. Each finding now has its fix card.

## The plain answers

1. **The app cannot reach your Apple ID.** Its only Keychain items are its own tracker sign-ins: generic passwords under the service `<bundle id>.trackers`, holding the Jira email and API token and the Trello key and token you added. They sit in the login keychain and never sync to iCloud. The app has no Keychain entitlement and no access group, so it cannot read Apple ID, iCloud Keychain or another app's items, and macOS would show a prompt if it tried. The real risk is smaller and different: a program already running as you could get the tracker tokens *through* the app, with no prompt, in two ways (S1 and S2 below). Never approve a Keychain prompt you did not expect.
2. **The lag after long use is P1.** The main window is made once and kept, so closing it only hides it. The page it was on keeps redrawing every second, and each redraw reads the store again. In a 60-minute run the app used 0.04 s of CPU per minute before the window first opened, and 3.05 s per minute after it closed on Today. That is 71 times as much. Memory did not grow and `leaks` found nothing of the app's own.
3. **Removing duplicates would shrink the app by well under 1 %.** 1.9 % of the production lines are exact copies, about 410 lines a merge would remove. Dead code is one function. The code that really costs bundle size is code carried twice: the hook tool links all of `DontBurnCore` (C1), and old frozen schema snapshots (C2). Both are about size, not bugs.

## Findings at a glance

Severity, then the fix card. 6 security findings, 9 performance findings and 16 cleanup findings. None is CRITICAL. The Reviewer reads S2 as more urgent than S1: it needs no code inside the app, it stays after S1 is fixed, and once sync is on it reaches every device on the same iCloud account.

| # | Severity | Finding | Fix card |
|---|---|---|---|
| S1 | HIGH | The hardened runtime is off, so code loaded into the app reads the tracker tokens with no prompt. **Fixed by #254** | #254 |
| S2 | HIGH | A tracker account's address comes from the database and is not tied to its token. **Fixed by #255** | #255 |
| S3 | MEDIUM | The Keychain items trust an ad-hoc signature that changes with every build. **Fixed by #263 with a team**, open without one | #263 |
| S4 | LOW | "Commands from outside" is a defaults key any program running as the user can turn on. **Fixed by #259** | #259 |
| S5 | LOW | The hook channel is always open, with no rate limit, and queues every datagram on the main thread. **Fixed by #259** | #259 |
| S6 | LOW | A hook install keeps a full copy of the profile's settings file until uninstall. **Fixed by #259** | #259 |
| P1 | HIGH | Today, Time review and History redraw every second, and keep doing so after the window closes. **Fixed by #253** | #253 |
| P2 | MEDIUM | Every key typed in a Time review comment saves, and every save re-reads the window's sidebar. **Fixed by #256** | #256 |
| P3 | MEDIUM | Each issue picker reads every entry its project ever had. **Fixed by #257** | #257 |
| P4 | MEDIUM | Every hook event of a working session reads all projects and folders on the main thread. **Fixed by #258** | #258 |
| P5 to P8 | LOW | Defaults-change refresh, panel list replacement, day scan with no index, issue-title cache. **Fixed by #264** | #264 |
| P9 | LOW | The hook tool is 13 MB in Debug because it links all of `DontBurnCore`. **Fixed by #260** | #260 (with C1) |
| C1 | LOW until measured | The same issue as P9, seen from the code side. **Fixed by #260** | #260 |
| C2 | MEDIUM | Frozen schema snapshots, the largest repeated code. **Fixed by #261** | #261 |
| C3 | MEDIUM | Jira and Trello each have their own HTTP layer. **Fixed by #265** | #265 |
| C4 | MEDIUM | AlertCenter checks the notification permission and posts by hand ten times. **Fixed by #262** | #262 |
| C5 to C15 | LOW | Repeated view scaffolds and small repeats, Dev-only code in Release, one test-only function, long view bodies. **Fixed by #266** | #266 |
| C16 | LOW | Tests copy their setup. **Fixed by #267** | #267 |

Notes on this table:

- **One severity for the hook tool's size.** The two files first rated it differently, P9 LOW and C1 MEDIUM. It is LOW until the Release tool is measured, as P9's own condition says: the fix is "worth doing only if the Release tool is still several MB". Card #260 decides after that measurement.
- **P4 was read from code only.** Its cost per event was not measured, because the sample sessions send no hook events. The fix card should time it first. Card #258 made the fix without that figure, so the time of a burst is still to be measured on a Mac.
- **C2 needed the owner's answer:** the oldest store that must still open is 0.5.0's. An older one opens once with 0.5.4 and then with a newer app.

## How it was checked

- **Security:** code reading only. No Keychain item was read, no app was started for it, and the Release build and its data were not touched. `codesign` and `plutil` read the Dev build. `git grep` found every caller of the secret store and every network, process, pasteboard, file-read and log call. No exploit was written, so S1 is shown from the signature and settings, not demonstrated.
- **Performance:** two 60-minute runs of the Dev build, plus a benchmark of the repeated reads (see the appendix of [performance.md](../../Spikes/code-audit/performance.md)). The steps are in [Spikes/code-audit/README.md](../../Spikes/code-audit/README.md).
- **Cleanup:** read-only scripts in the appendix of [cleanup.md](../../Spikes/code-audit/cleanup.md), run from the worktree root. Each of 90 dead-code hits was read by hand.
- **Verdicts:** the Tester repeated the soak run and got the same numbers. The Reviewer read the cited lines and found the findings hold.

## The soak run

The Dev build with `-DontBurnSampleData YES`, five use cycles (compact panel, main window, Time review with typing, Today, close). [`soak.sh`](../../Spikes/code-audit/soak.sh) read it once a minute, driven through [`cycle.sh`](../../Spikes/code-audit/cycle.sh) and [`ax.swift`](../../Spikes/code-audit/ax.swift). The steps are in [Spikes/code-audit/README.md](../../Spikes/code-audit/README.md), part B. Nothing is open until minute 10. The window then closes on Today after cycles 1 to 4, and on Time review after cycle 5.

| What | Developer, 22 Dec 17:54 to 18:55 | Tester's repeat, 19:06 to 20:07 |
|---|---|---|
| CPU per minute, minutes 1 to 10, nothing opened | 0.043 s | 0.041 s |
| CPU per minute, closed on Today, minutes 12 to 50 without the cycle minutes | 3.05 s, from 2.78 to 3.28 | 3.06 s, from 2.91 to 3.29 |
| CPU per minute, closed on Time review, minutes 52 to 60 | 1.70 s, from 1.42 to 1.96 | 1.78 s, from 1.53 to 1.97 |
| The minute holding each cycle | 3.75 to 3.92 s, cycle 5 2.84 s | 3.71 to 3.87 s, cycle 5 2.94 s |
| CPU in the hour | 144 s | 144.8 s |
| What the first opening added to memory | about 75 MiB, 77 to 152 | 73 MiB, 95.4 to 168.4 |
| Memory right after cycles 1 to 4, MiB | 162.5, 160.0, 160.9, 162.7 | 168.4, 169.9, 168.1, 166.6 |
| Footprint at the end | 83.0 MB | 80.0 MB |
| `leaks`, start and end | the same single 48-byte AppKit object, nothing of the app's own | the same |
| Typing, key to field | 54 to 157 ms, every field empty again | 53 to 158 ms, 30 of 30 keys |

- **CPU:** idle all the way, the app would have used about 2.6 s in the hour. It used 144 s.
- **Memory:** it does not grow per cycle. The swings between cycles follow macOS reclaiming pages. The Tester's memory sat higher throughout for that reason.
- **`leaks`:** the one leak is an AppKit object that the accessibility read of the menu bar item leaves behind. It is not the app's.
- **Typing:** no lag with the sample set's two days. P2's cost grows with history.
- **Rising cost:** while the window stayed closed, the cost per minute rose a little (on Today from 2.9 to 3.2 s between two cycles). The run is too short to say whether it keeps rising. A run of a few hours would settle that.

### The three samples that settle P1

Each is a 5-second `sample` of the main thread. "Busy" counts samples not waiting in `mach_msg2_trap`. "Lines" counts call-graph lines naming `DayView`, `TimeReview`, `RangeView`, `DayLog` or `TimelineView`.

| The window | Developer | Tester |
|---|---|---|
| Never opened (minute 5) | 0 lines, busy 0 of 3,896 | 0 lines, busy 0 of 3,915 |
| Closed on Today (minute 15) | 72 lines, busy 235 of 2,191 (10.7 %) | 95 lines, busy 255 of 2,301 (11.1 %) |
| Closed on Today, second sample (minute 35 or 36) | 106 lines, busy 295 of 2,231 (13.2 %) | 100 lines, busy 217 of 2,066 (10.5 %) |
| Closed on Time review (minute 55) | 111 lines, busy 152 of 2,480 (6.1 %) | 98 lines, busy 157 of 2,302 (6.8 %) |

Developer, closed on Today, the heaviest frames, in samples (they nest, so they do not add up): `TimelineView` update 103, `DayView.content` 69, `DayView.plannedRead` 68, `DayView.dayReview` 18. Closed on Time review: `TimelineView` update 23, `TimeReviewView.review(at:)` 11. With the window never opened, every thread waited.

### The benchmark

A throwaway package outside the repository timed the model reads that the window repeats, with 0 to 365 days of made-up history (2,080 entries for a year). Median of 15 runs, Debug, on-disk store, milliseconds per call. It is the model code alone: SwiftUI's own redraw work comes on top.

| Days of history | Today tick (each second) | Window save | History's current month | Issue picker |
|---|---|---|---|---|
| 0 | 3.69 | 2.17 | 3.36 | 0.04 |
| 30 | 3.78 | 8.08 | 18.16 | 6.54 |
| 90 | 4.15 | 8.70 | 18.56 | 20.65 |
| 180 | 5.29 | 10.13 | 20.27 | 43.81 |
| 365 | 5.93 | 10.82 | 21.85 | 93.29 |

An earlier 40-minute idle run, with the screen locked before its first cycle, shows the app with no window opened: 0.04 s of CPU per minute and steady memory, matching the first ten minutes above.

## Security findings

### S1. HIGH: the hardened runtime is off

- **Where:** `project.yml:62-64` and `:14-16` (no `ENABLE_HARDENED_RUNTIME`, no entitlements file), `Signing.xcconfig:4-6`, `scripts/check:57-59`, `scripts/install-release:30-38` and `:68-69`.
- **Evidence:** `codesign -dvvv --entitlements -` on the Dev build prints `Identifier=io.github.slavo775.dontburn.dev`, `CodeDirectory … flags=0x2(adhoc)`, `Signature=adhoc`, `TeamIdentifier=not set` and `com.apple.security.get-task-allow`. The flags read `0x2(adhoc)`, not `0x10002(adhoc,runtime)`. `git ls-files '*.entitlements'` finds none. The hook tool reads the same.
- **What it means:** without the runtime flag, macOS honours code-injection settings for the app, loads a library of any signature into it and lets a debugger attach. Code inside the app counts as the app: the Keychain item trusts the app's identity (S3), so it answers with no prompt, and the app's Automation (Terminal, iTerm2) and Calendars permissions apply. The tokens are also in memory for the whole run (`SecretStore.swift:120-151`).
- **Precondition:** a program already running as the user that can start or attach to the app. The Release build's own signature was not read, by the rules. It uses the same settings, without `get-task-allow`.
- **When the part is not set up:** with no tracker account there is no token to take. With Automation not given, or no terminal installed, there is nothing to drive. With calendars not connected there is nothing to read. The weakness itself is always there.
- **Fixed by card #254:** the app and the hook tool now run with the hardened runtime and the entitlements file, and `./scripts/check` verifies it ([checks.md](../process/checks.md#the-signature)). The text below is the plan the card followed.
- **Fix, card #254:** turn on the hardened runtime for the app and the hook tool, with an entitlements file holding only Apple events (Focus) and calendars. Never add the entitlements that switch library validation or dyld environment variables off. `get-task-allow` stays in Debug. It works with ad-hoc signing, so a clone with no team still builds. Notarization in phase 8 needs it anyway.

### S2. HIGH: a tracker account's address is not tied to its token

- **Where:** `SchemaV16+Models.swift:139-140` (a plain stored field, which will sync), `TrackerAccountRoster.swift:104-109` (the item has no address) and `:160-180`, `JiraTracker.swift:21-36` and `:318-319`, `TrelloTracker.swift:79` and `:249-251`, `TrackerConnections.swift:309-311`.
- **Evidence:**

  ```swift
  // TrackerAccountRoster.swift:165-180
  guard let site = JiraSite.address(from: account.baseAddress) else { … }
  return try JiraTracker(site: site, signIn: jiraSignIn(for: account), …)
  // JiraTracker.swift:29
  scheme == "https" || (scheme == "http" && loopbackHosts.contains(host))
  ```

- **What it means:** the Jira site is checked only for its shape, and the token is never compared with the site it was given for. A program that can write the app's database can make the app send the `Authorization` header to another `https` host. For Jira that header holds the email and API token, which act with the user's Atlassian permissions. For Trello it holds the key and token. Requests go out without a click, such as a session's issue lookup. Release never lets the user type Trello's address, yet a kept account at any `https` host is used as it is.
- **Precondition:** a program running as the user that writes the app's database file (the app is not sandboxed). Once sync is on, any device on the same iCloud account can do the same, because the address syncs.
- **When the part is not set up:** with no tracker account there is nothing to redirect. Own tasks have no sign-in.
- **Fix, card #255:** Release always uses Trello's own address. A Jira sign-in saves the site's root inside its Keychain item, and making a tracker refuses an account whose stored address differs, and says so. Items saved before the change take the current address once, at the first read. A test covers the refusal.
- **Fixed by card #255.** Trello always goes to its own API, and a Jira sign-in carries its site in the Keychain item. A mismatch sends nothing and shows "This account's address isn't the one its sign-in was saved for, so nothing was sent." Remaining limit: an item saved before the fix takes the account's address at its first read, so an address changed before that read is trusted. Not proven: what macOS asks when an updated app reads and rewrites an old item, and an old item in the running app.

### S3. MEDIUM: the Keychain items trust an ad-hoc signature

- **Where:** `SecretStore.swift:25-28` and `:76-82`, `:112-151` (`RememberedSecrets`), `TrackerConnections.swift:70-82`, `Signing.xcconfig:4`.
- **Evidence:** `codesign -d -r-` prints `designated => cdhash H"…"`, which changes with every build, and there are no internal requirements that would survive an update. The query has class, service and account only, with no accessibility class. The code's own comment says a read "may ask the user for the login password each time, as it does after every update".
- **What it means:** nothing leaks by itself. But users learn to type the login password into Keychain prompts after each update, which is the habit a false prompt counts on. The workaround, keeping each token in memory for the whole run, widens S1.
- **Precondition:** a program running as the user that shows its own Keychain prompt.
- **When the part is not set up:** with no tracker account no item exists and nothing prompts. With the sample data the secrets stay in memory.
- **Fix, card #263:** when a team signs the app, save items in the data protection keychain, readable only when unlocked and never moved to another device, and move existing items once. A clone without a team keeps the login keychain. Once reads no longer prompt, drop or shorten the run-long cache.
- **Fixed by card #263 for a build signed with a paid team** whose `Local.xcconfig` asks for the keychain group: `AppSecrets` keeps the sign-ins in the data protection keychain, moves the old ones there once and holds none in memory. The maintainer's builds have no team today, so for them the finding stays as it was until they do. Any team, a free one too, should already end the prompts after updates, because the signature then names the same developer. What each needs is in [dev-setup.md](../spec/dev-setup.md#signing-with-a-team). Not proven: a real item in the data protection keychain, which needs a team.

### S4. LOW: "Commands from outside" is a defaults key

- **Where:** `Apps/Mac/OutsideCommands.swift:18-23` and `:31-35`.
- **Evidence:** `static let isOnKey = "outsideCommands.on"`, read at launch from the app's standard defaults domain, which any process of the user can write.
- **What it means:** the door starts, pauses and ends blocks and answers `status`. It touches no secret, sends nothing to a tracker and removes no data. But the switch that makes a command "the owner's own click" can be flipped outside Settings. The change applies from the next launch.
- **When the part is not set up:** the switch is off by default, and while it is off every request is refused. With the hook tool not installed, a program can still reach the socket directly.
- **Fix, card #259:** keep the switch in the app's Keychain item once S1 and S3 are fixed, or show "Commands from outside are on" in a notification at the first command of each launch.
- **Fixed by card #259,** in the second way. The switch stays a defaults key, so a program can still turn it on, but not unseen: the right-click menu says "Commands from outside are on" while they are, and the first request after a launch says so in its notification, when notifications are allowed. The Keychain was left for the day a team signs the app: with an ad-hoc signature it brings up the password prompt of S3 after each update, and a program from outside would decide when.

### S5. LOW: the hook channel is always open, has no rate limit, and queues every datagram on the main thread

- **Where:** `Apps/Mac/HookSocket.swift:161-185`, `SessionMonitor.swift:191-216`, `DontBurnApp+Sessions.swift:49-58`.
- **Evidence:** the reader posts each message to `DispatchQueue.main.async` with no bound. A message can be up to 64 KiB, and every event that changes a session writes `Sessions.json`.
- **What it means:** a program running as the user can slow the app and grow its memory without limit. It reads nothing this way. The socket is mode 0600 inside a folder only the user can enter, so other users cannot send.
- **When the part is not set up:** without the hook no real events come, but the socket is still open at every launch with real data.
- **Fix, card #259:** decode on the socket's queue, drop messages above a fixed rate and log the count, and open the channel only while a hook is installed or "Commands from outside" is on.
- **Fixed by card #259,** as said, with 200 messages a second for events and requests together. Two limits stay. A profile's hook added by hand, which no record tells of, is only found when the app next looks at the profiles, in Settings, Sessions or in the wide panel with no session. And a Dev build without a stand-in home always listens, because its hook can be in a scratch project it never looks into.

### S6. LOW: a hook install keeps a full copy of the profile's settings file

- **Where:** `HookInstaller.swift:247-249`, `:300-306` and `:311`.
- **Evidence:** the copy is written next to a comment that the settings can hold tokens in `env`, mode 0600. It is removed only when the uninstalled file is identical to it.
- **What it means:** a token the user removes or rotates in `settings.json` stays on disk, and in Time Machine, until the hook is uninstalled, and for good if the file differs. This goes against "Secrets … never in … a file" in `rules/safety-and-privacy.md`. The exposure equals the original file's: same user, same mode.
- **When the part is not set up:** with no hook installed there is no copy. Dev writes only inside a stand-in home.
- **Fix, card #259:** keep a SHA-256 of the original bytes for the "identical" check and the original `hooks` value only, and migrate existing copies at the next install or uninstall.
- **Fixed by card #259,** as said, with a SHA-256 of each top-level value too, so an uninstall can still name the keys that differ. A digest of a short value can be guessed by trying values, which a token is too long for. A copy an earlier version kept stays until the next install or uninstall in any profile.

### Checked and found sound

The Keychain service derives from the bundle identifier, so Dev never reads Release's items. The query matches exactly, and the database holds only the item's name. Sign-in descriptions are redacted, the token goes only in a header and never in a URL, token fields are secure fields, errors carry no value, and all 23 public log interpolations hold constants. There is one ephemeral HTTP session that follows no redirects, and only `https` is accepted (plain `http` only to a loopback host). The built `Info.plist` has no App Transport Security exception, URL scheme or Apple event handler. The app runs no external program, and AppleScript gets its argument as an Apple event parameter, never in the script text. The socket, its reads, answers, focus handles and settings-file handling are bounded and shape-checked. The full list, with lines, is in [security.md](../../Spikes/code-audit/security.md).

## Performance findings

### P1. HIGH: the window keeps redrawing after it closes

- **Where:** `Apps/Mac/MainWindow.swift:23-48` (a lazy window, kept, `isReleasedWhenClosed = false`), `DayView.swift:141-176` (a one-second redraw that reads the day's log, plan and review again), `TimeReviewView.swift:72` (a one-second `TimelineView` that rebuilds the whole review), `RangeView.swift:29` (History redraws every second while the range holds now).
- **Evidence:** the two runs above. CPU per minute went from 0.04 s to 3.05 s on Today and 1.70 s on Time review. The `sample` of the closed window shows the main thread busy in `TimelineView` updates, `DayView.content`, `DayView.plannedRead` and `DayView.dayReview`. Before the first opening, every thread waited. The benchmark gives a Today tick of 3.7 ms per second with no history and 5.9 ms with a year, and History's current month 18 to 22 ms per second. P1 rests on the two measured runs alone. History was not opened in the runs: its redraw is read in the code and sized by the benchmark.
- **Why it grows with use:** the cost starts at the first opening and lasts until the app quits, and the reads grow with history and with the day's entries.
- **When the part is not set up:** this is the timer's own window, so it is always there. Without trackers the review read returns nothing, and without calendars the plan's meetings are empty.
- **Fix, card #253:** tick only while the window is visible, read the day once per save and let the tick move only the running entry's end, and redraw History once a minute.
- **Status:** fixed by card #253 for the window's tick: Today and Time review redraw each second and History each whole minute, only while the window shows. Read-once-per-save for the day was not part of the fix. The figures above are the audit's own, from before the fix.

### P2. MEDIUM: every key typed in a Time review comment saves

- **Where:** `TimeReviewRow.swift:253-255`, `TimeReview.swift:378-385`, `MainWindow.swift:271-273` (every save from any context sets `savedAt`), `LastWeekTotals.swift:28` and `:54`, `TimeReviewView.swift:145-147`.
- **Evidence:** the benchmark's "window save" costs 2.2 ms with no history and 10.8 ms with a year, without the agent-time read that Proposed adds. Typing `abc` and clearing it is six saves. The run showed no lag with two days of data (every key reached the field in 54 to 157 ms). It matters on a busy main thread, such as alongside P1.
- **When the part is not set up:** without trackers the comment field does not show. Without the hook or calendars the counts return at once.
- **Fix, card #256:** save once when the field is left or after a pause, and read the sidebar's counts only on saves that touch what they count.
- **Fixed by card #256.** A comment is saved half a second after the last key, and at once when the field or the page is left, before anything is sent and when the app quits. A save of a comment alone counts only Time review's waiting rows again.

### P3. MEDIUM: each issue picker reads every entry its project ever had

- **Where:** `IssueChoices.swift:30-35`, reached from eight pickers (`BlockIssues.swift:25`, `EntryForm.swift:224`, `PlannedBlockRows.swift:106`, `MeetingsIssueSheet.swift:165`, `ProposalChoiceSheet.swift:195`, `TimeReviewView.swift:251`, and others).
- **Evidence:** benchmark, 0.04, 6.5, 20.7, 43.8 and 93.3 ms for 0, 30, 90, 180 and 365 days, about 45 µs per entry, on the main thread at each opening.
- **When the part is not set up:** a project whose time is not tracked offers no earlier issues, so it reads nothing. Without trackers the picker still reads.
- **Fix, card #257:** fetch the newest linked entries in pages with a limit, and find a titled issue by key with a predicate.
- **Fixed by card #257.** A list reads the project's newest 64 entries with an issue, and 512 when those name too few issues, so an issue used only before that is found by its key and no longer offered. The benchmark was not run again.

### P4. MEDIUM: every hook event of a working session reads all projects and folders

- **Where:** `SessionMonitor.swift:191-216` and `:254-270`, `AgentTimeLog.swift:147-163`, `DontBurnApp+Sessions.swift:110-123`, `ProjectFolders.swift:20-24` and `:97-101`, `HookEvent.swift:46-49`.
- **Evidence:** read in the code only. The cost per event was not measured, because the sample sessions send no hook events. Nothing grows without bound: sessions, stretches and files are pruned or capped. With S5 it makes a busy agent a steady load on the main thread. The card should time `record` and the project lookup first.
- **When the part is not set up:** without the hook installed no event comes and none of this runs.
- **Fix, card #258:** keep each session's project by session ID, run the expiry once a minute, and encode and save at most once a second.
- **Fixed by card #258,** as said. A session's project is looked up again after a save that changes projects or folders and when the session's folder changes. The cost of a burst before and after was not measured, because that needs a Mac.

### P5 to P9. LOW

All LOW, all read in the code, none measured in the run. The fix card is #264, except P9 (#260). **Both are fixed,** each in the way its line names, except that P7 has one fetch per range and no index, and P8 keeps the latest 500 answers.

- **P5.** `MenuBarItem.swift:209-216` refreshes the whole countdown on any change to any defaults key, and AppKit writes the window's frame there. Fix: observe only the keys it reads.
- **P6.** `MenuBarItem.swift:342-386`: while the panel is open, each second replaces the workspace and preset lists, so the panel redraws them. Fix: assign only when they differ.
- **P7.** `DayLog.swift:73-82`: a day's entries are found by scanning every entry, because no model has an index. A day's log went from 0.56 to 1.22 ms between 0 and 2,080 entries. Fix: one fetch per range, split by day. An index is a schema change and must be checked against CloudKit's rules first.
- **P8.** `IssueTitles.swift:45-47`: looked-up titles are kept for the run, a few bytes each, the one cache found that only grows. Fix only if a profile ever shows it.
- **P9.** `project.yml:108-114`: the hook tool links all of `DontBurnCore`. The Debug app is 50 MB, of which the hook tool is 13 MB and the debug dylib 37M. *Card #254 turned the debug dylib off in Debug, so a Debug build no longer makes it. The figure is history.* Release was not measured, and it is much smaller. **LOW until the Release tool is measured. Card #260 decides after that.** Without the hook installed the tool still ships inside the app.

## Cleanup findings

The code has little duplication. Production is 36,787 normalised lines. Exact 8-line copies cover 697 lines (1.9 %), of which 408 are redundant. Counting copies with different names, 8.5 % at most, with many false matches. Launch arguments (24 read, 24 documented), settings keys and the string catalog (999 keys) have nothing unused. There is no `fatalError`, `try!`, forced cast or force unwrap in production code. The schema snapshots, which are copies on purpose, are left out of these counts.

Every line of this table is fixed by the card it names. The lines and file names are those of the audit, before the fixes.

| # | Severity | Where, and the evidence | Fix card |
|---|---|---|---|
| C1 | LOW until measured | `project.yml:108-114`, `Tools/dontburn-hook/main.swift:2`. The tool is 231 lines and uses six core files (0.26 MB of the core's 7.1 MB in Debug), yet links the whole core. 13.2 MB in Debug. Fix: a small library target for the hook's types. Same issue as P9 | #260 |
| C2 | MEDIUM, needs the owner | `SchemaV1.swift` to `SchemaV15+Models.swift`, `LocalSchemaV1.swift` to `LocalSchemaV3.swift`, `ModelStore.swift:11` and `:56`. 24 files, 4,688 lines, 81.7 % in clones of each other. 28.7 % of the compiled core in Debug, the frozen copies alone about 1.6 MB. They exist so an old store can upgrade. Fix: the owner names the oldest version that must still open, and older snapshots go. Not a schema change | #261 |
| C3 | MEDIUM | `JiraTracker.swift:284-353`, `TrelloTracker.swift:209-266` and `:229`. The request building, the 429 retry, the size limit and the error mapping are copied, and have already drifted (only Jira turns a lost non-GET request into "no answer"). A third tracker would copy it again. Fix: one HTTP layer, about 40 lines fewer | #265 |
| C4 | MEDIUM | `AlertCenter.swift:145`, `:167`, `:216`, `:279`, `AlertCenter+Plan.swift:29`, `:47`, `:130`, `AlertCenter+Start.swift:76`, `:105`, `:125`. The "show only when allowed" rule lives in ten places, about 10 to 12 lines each. Fix: one helper, about 60 lines fewer | #262 |
| C5 | LOW | The four Settings list panes copy one scaffold (`WorkspacesPane.swift:42-53`, `ProjectsPane.swift:141-175`, `RhythmPane.swift:38-49`, `TrackersPane.swift:46-57`), and three copy a `perform` that only logs a failed save, so the user sees nothing. About 90 lines | #266 |
| C6 | LOW | Four form sheets copy the same Cancel and confirm bar (`EntryForm.swift:150-168`, `MeetingForm.swift:68-86`, `SplitForm.swift:70-84`, `TaskForm.swift:78-92`). About 45 lines | #266 |
| C7 | LOW | `KeyPanel.floating()` (`PanelParts.swift:220-232`) is used once, while `CommandBar.swift:25-38` and `SessionSwitcherPanel.swift:54-67` copy its body, so a change reaches only one panel. About 20 lines | #266 |
| C8 | LOW | Six views turn an issue-picker row into an action by the same `switch` (`EntryForm.swift:236`, `PlannedBlockForm.swift:208`, `MeetingsIssueSheet.swift:139`, `PanelNavigation.swift:305`, `SessionColumn.swift:285`, `TimeReviewView.swift:262`). The rule belongs in the core. About 35 lines | #266 |
| C9 | LOW | `DayView.swift:96-133` and `TaskDetailView.swift:110-160` repeat the entry sheets and dialogs, and 12 hand-written optional-to-bool bindings. About 70 lines | #266 |
| C10 | LOW | The same "entries that overlap a time" query in `DayLog.swift:73-83`, `EntryEditor.swift:363-373` and `MeetingEntries.swift:191-201`, and "save or roll back" in three more places. About 30 lines | #266 |
| C11 | LOW | History copies Today's layout pieces (`HistoryPlan.swift:89-99` and `TodayPlan.swift:148-160`, and more), and three previews copy one fixture. About 70 lines | #266 |
| C12 | LOW | Small repeats: the `--target` loop, list keys, two sleep and wake observers, two `twoDigits`, and 83 inline `Logger(…)`. About 40 lines | #266 |
| C13 | LOW | 1,808 lines of sample, scenario and stand-in code, such as `SampleData.swift` and `TrackerConnections.swift:229`, compile into Release though they can never run there. About 4.1 % of the core's compiled size in Debug. How much the Release build drops is not measured | #266 |
| C14 | LOW | `TimerEngine.swift:180` `switchTo(_:project:at:)` is public and only the tests call it (17 calls in 10 files). The one real dead-code hit of 90 | #266 |
| C15 | LOW | Ten computed view properties have over 80 code lines (`MainWindow.swift:159` `split` has 124), and 34 of 256 files are within 20 lines of the 400-line limit | #266 |
| C16 | LOW | Tests copy their setup: 822 test lines (1.6 %) are in exact clones. Touches tests only | #267 |

**Does it lower the bundle?** Not much, unless C1 or C2 is done. All merges in C3 to C12 together remove about 450 to 500 source lines, 1.2 to 1.4 % of the production lines and tens of kilobytes in Release. Dead code is 3 lines. C13 is up to 4 % of the core in Debug and probably less in Release. C2 is about 1.6 MB of 20.3 MB of Debug objects, the largest code item. C1 is the only duplicate that can move the bundle by megabytes, and the Release measurement decides how much of it stays.

Since then the hook tool links a small module of its own (#260), and the schemas before 0.5.0 are gone (#261). Neither saving was measured, because the fixes were written without a Mac. `./scripts/check` prints the tool's size.

## Repeating the run

Notes for whoever runs the README for a fix card:

- **Run each part from the worktree root, in its own shell.** Step 10 of part B removes `$OUT` before part C saves its scripts there, and part C's size step leaves the shell in an `arm64` object folder, so part A's relative paths fail. That step also fails on an Intel Mac.
- **Check the process ID before each cycle and before the final `kill`:** `/bin/ps -o comm= -p "$PID"` must still print the Dev executable that step 3 matched. If the app quit during the hour, macOS may have given its ID to another process.
- **Build `ax.swift` with the README's command**, which has `-swift-version 6`. The build line in the file's own header leaves it out.
- **Never copy raw `sample` or `leaks` output.** Their headers hold the app's path, which holds the user name. Copy only the summary lines, with `~` for the home folder.

## What stays open

- A run of a few hours with the window closed would show whether P1's cost per minute keeps rising.
- P4's cost per event was not measured, before the fix or after it (#258).
- The Release app and hook tool were not measured (P9, C1, C13), because agents build Debug only. The owner or the Release master measures once.
- Whether History's redraw costs what the benchmark says was not seen in a run.
- What the fixes save in size, for the hook tool (#260), the old schemas (#261) and the sample data in Release (#266).
- Whether a paid team ends the Keychain prompts, as S3 expects (#263).
