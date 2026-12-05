# Changelog

What changed in each version of Don't Burn Your Brain, written for the people who use it. Versions follow [docs/process/releases.md](docs/process/releases.md).

## 0.4.0

Your issue trackers in the app: connect Jira and Trello, see the issue each agent session works on, give blocks and entries an issue, and send a day's hours to Jira from the new Time review.

### Added

- **Trackers tab** in Settings, between Sessions and Shortcuts. + offers "New Jira account" and "New Trello account", and you can connect several. Jira asks for the site's address, your email and an API token, with a "Create an API token" link. Trello asks for an API key, from a Power-Up you register in Trello's admin portal, and a read-only token that never expires, from "Get a token". Nothing is saved before "Add account". Test asks the tracker once who the sign-in belongs to, and never runs by itself. The email, the token and the key are kept in the Keychain on this Mac, never in the app's data, and are not shown again. − removes an account after one confirmation: its sign-in is deleted from the Keychain, its projects lose their tracker, and linked issues keep their key and title.
- **A tracker for each project.** Once an account exists, a project in Settings, Workspaces, Projects has a Tracker row: the account, then "Issues from", which narrows it to one Jira project or one open Trello board, or leaves it at "Anywhere in the tracker".
- **A session's issue.** An agent tells the app which issue its session works on with the hook tool's `issue` command, and the session's row in the expanded panel shows it on a third line: a sparkle when the agent set it or a person when you did, then the key, and the title or "not found". A click on the row's text, or ⌥⌘1 to ⌥⌘9, opens a picker: open the issue, take it off, or choose another from the session's earlier issues, your assigned ones, a search in the tracker, or a key or address you type. The session switcher shows the key under each tile. The issue stays after `/compact`, goes after `/clear`, and comes back when you resume the same session within 7 days.
- **Issue reports** in Settings, Sessions, while a profile shows "hook installed": the text that teaches your agents to report their issue, and the `permissions.allow` entry that lets them do it without asking each time, each with Copy. You paste both yourself, as the notes below say.
- **Blocks and entries carry an issue.** While a block runs, the panel's header has a second line with its issue, or "Add an issue", and a click opens the picker, with the issues of the project's sessions first, then recent ones. The custom block form (⌘N) has an Issue row after Project, which opens on the issue of the project's one working or waiting session. Changing the issue mid-block ends the running work entry and starts a new one, or relabels it when it is less than a minute old. Today's entry sheet has the same Issue row.
- **Time per issue in History.** The tables of a day, a week and a month list each issue under its project, or under its workspace for an entry with no project.
- **The command bar reads a Jira key** after the length. `ac 2h ACM-412` starts Acme for 2 h on ACM-412, and on the project whose "Issues from" is the Jira project ACM. `ac 2h 412` does the same when that is Acme's only tracked Jira project. ⌘ Return starts it without the issue and without the project.
- **Time review**, in the window's sidebar, once a project's tracker keeps time, which so far only Jira does. It shows one day, opening on today, with previous, next and a date picker. Under each project, one row per issue: what the timer tracked, and what goes to the tracker, rounded to the workspace's step. Change the hours with − and + or by typing, write a comment, change the issue, or switch a row off. Your changes are kept for that day. The sidebar shows an amber count of today's rows that wait to be sent.
- **Send worklogs to Jira.** The review's button says what it will do, such as "Send 2 worklogs (5:00)" or "Send 2, update 1 and remove 1". The app first looks each key up and reads Jira, then a sheet lists every step and the site it goes to, and nothing goes out before you confirm. Afterwards, change a row's hours or comment and send again to update its worklog, or switch the row off and send to remove it. A worklog starts at the row's first entry that day. A row that failed says why, and the same button tries again. Sending twice never makes two worklogs. When a worklog was changed in Jira since, the sheet shows both, and your confirmation replaces it. A worklog deleted in Jira turns its row back to not sent once you change the row or switch it off and send. Until then the row still reads "in the tracker".
- **A project for a custom block.** The custom block form (⌘N) has a Project row under Workspace: None, then the workspace's tracked projects that are not archived. The block and its entries name the chosen project. A workspace with no such project shows no row.

### Changed

- **A day in Today and History** opens with the same table as Week and Month: each workspace with its projects under it, the columns Work, Breaks and Total, and a Total row. Before, it showed one total per workspace, with breaks inside it.
- **The CSV export** has two more columns, `issue` and `issue title`, after `project`.
- **The notification permission** is asked at a start of a block or a break made with the panel open, or after a hook install that worked. A start from the command bar or the right-click menu no longer asks, because both close before macOS shows the question. If you only ever start from those and never install the hook, you are never asked, and the sounds still play.
- **A moved or renamed app's hook shows as stale.** Settings, Sessions then reads "Installed for a copy of the app at another place. Install again to use this copy." Install again swaps the old command for this copy's in one step, and Uninstall after it still gives back the file from before the first install. A copy that macOS runs from a temporary place, as when it is opened where it was downloaded, offers no install and says to move it to Applications first.
- **A session inside tmux or GNU screen has no Focus**, because its tab can't be told. Before, Focus could reach the wrong tab.

### Fixed

- Settings opens on the display you clicked, also over a full-screen app, and takes the keyboard.
- A pause, a switch or an End right as an alert comes no longer takes its notification away.
- A workspace, project or preset named with only spaces reads "Unnamed", and the panel's break line says "then back to work" for a workspace without a name.
- VoiceOver offers Focus on a session only while Focus can run. Settings, Sessions reads a terminal that is not installed as "not installed", not "not running", and sends it nothing.
- The shortcut recorder in Settings, Shortcuts starts only while Settings is the front window, so a press from an accessibility tool while Settings is behind another app leaves the shortcut as it was.
- History's Week and Month count up every second only while they show the current week or month, and last week's totals in the sidebar no longer redraw every second. Both follow each change you save.
- In dark mode, the entry and split sheets show no seam under their buttons.

### Notes

- **The network.** This is the first version that uses the network, and only to reach the trackers you connect: each Jira site you add, and Trello's API. It reads them when you press Test or "Add account", open a project's "Issues from", use a picker, while the expanded panel shows a session's issue, and when you prepare and send worklogs. Nothing runs on a timer, and without an account nothing is sent. There is still no sync, no telemetry and no server of the app's own.
- **Your data moves over by itself.** On its first start, 0.4.0 migrates the store of 0.3.0 or 0.2.0. It adds tracker accounts, issue links, your review changes and what was sent, all empty, and every workspace, project, block and entry stays. Updating straight from 0.1.0 runs 0.2.0's migration first, then the same. `./scripts/install-release` copies the store aside before it puts the new app in place, and prints where, as the 0.2.0 notes say. Going back to 0.3.0 was not tried. Restoring the backup alone does not do it, because 0.4.0 migrates the restored store again at its next start. The app has to be 0.3.0 first, and `./scripts/install-release` can't put it back, because it builds only `main`, so a 0.3.0 app has to be built by hand from the tag `v0.3.0`. Quit the app and put the 0.3.0 app in its place. Before you start it, delete the `DontBurn.store*` and `Local.store*` files in the data folder, `~/Library/Application Support/io.github.slavo775.dontburn`, the `-wal` and `-shm` files included, and copy the backup's in. Everything recorded since the update is lost. The Keychain items and the worklogs sent to Jira stay, as "Before you delete the app" below says.
- **Your hook needs nothing.** 0.4.0 listens for the same events as 0.3.0, and `./scripts/install-release` puts the app in the same place, so a hook installed with 0.3.0 still reads "hook installed".
- **The Keychain may ask for your login password.** After an update of a copy signed to run locally, macOS may ask once for each account, the first time the app reads its sign-in, such as when you open the window, whose sidebar reads it to decide whether Time review shows, at Test, or when the expanded panel first shows a session's issue. Choose Always Allow. Settings, Trackers says so under each account's sign-in. This was not yet seen with an update of the Release build. After a refusal, the expanded panel stops looking that account's issues up until you open a session's picker or start the app again. The window does not stop: that account's projects drop out of Time review, which leaves the sidebar when it has no other project, and while the window is open, macOS may ask again each time it redraws, such as after a change is saved or when a block or a break ends, with nobody acting. That was read in the code, not seen.
- **Teaching your agents to report their issue.** The app writes nothing for this. Copy the text from "Issue reports" in Settings, Sessions into your own instructions, such as `CLAUDE.md` in your profile folder, and not into a project's shared `CLAUDE.md`, because it holds this Mac's path to the hook tool. Add the copied entry under `permissions.allow` in that profile's `settings.json`, or Claude Code asks at every report. After you move the app, copy both again. Without them, a session shows an issue only when you choose one, and nothing else changes.
- **Known limits.**
  - Jira Cloud only. A self-hosted Jira, Server or Data Center, signs in another way and is not supported. Tempo is not used: worklogs are Jira's own.
  - Sending needs time tracking switched on for the Jira site, and Jira's permission to log work on the issue. Changing or removing a sent worklog needs Jira's permissions to edit and to delete your own worklogs.
  - As with Jira's own Log work, adds and removals change the issue's remaining estimate, and Jira notifies the people it usually notifies.
  - Trello is read only and keeps no time, so a project on Trello never shows in Time review. A card is found by `#44` only when the project names its board. The key needs a Power-Up, which not every Trello workspace lets a member create.
  - Time review holds only time with a project, one whose time is tracked and whose tracker keeps time. A block gets a project only from the custom block form or a Jira key typed in the command bar: the quick start rows, Switch and the right-click menu start one with none, and the entry sheet can't set one. No earlier version gave a block or an entry a project, so time recorded before 0.4.0, also earlier on the day you update, never shows in Time review and can't be sent. A project's time without an issue is a "No issue" row, which is never sent.
  - Each row rounds to the nearest 15 minutes, so a row under 8 minutes goes as 0:00 and is not sent unless you raise it, and breaks taken in a block count toward its issue's time, because Settings can't change a workspace's rounding step or whether its breaks count yet.
  - Time review shows one day at a time, with no week at once, and the panel has no "Log time" button yet: open it from the window, ⌘O. The sidebar's count covers today only.
  - A row that holds a running block can't change its issue until the block ends. A row whose worklog is in Jira can't change its issue either: switch it off and send to remove the worklog first.
  - A key you type in a picker or the command bar, or one a session reports, goes on a block or an entry without asking the tracker, and is checked against Jira only before a worklog is sent.
  - The command bar reads Jira keys only, and only for a tracked project whose "Issues from" names the key's Jira project: a project left at "Anywhere in the tracker" takes no typed key there. Trello's `#31` is not read. After an hours length, a bare number under 60 stays minutes, so type `ac 1h ACM-30` for a low number.
  - A session shows an issue only with the hook installed and an agent that reports it, or one you choose. The app looks a session's issue up only while the expanded panel shows it. The issue is kept in `Sessions.json` on this Mac only.
  - A project with no tracker takes only keys you type. A project whose time is not tracked is offered no issue, and a stored one can only be opened or taken off.
  - In the issue-report text, a title goes in double quotes, so the shell may expand a `$` or a backtick in it, and a `*` in the app's folder name widens the permission entry.
  - Removing an account and adding it again makes a new account. A worklog sent through the old one reads "account gone" and can't be changed or removed from the app.
  - After an update of a copy signed to run locally, the first notification of each kind can come without a banner while Notification Center still holds one from the version before. Its sound still plays. That was seen between Dev builds.
  - The known limits of 0.3.0 still hold, except the one about tmux.
- **Before you delete the app:**
  1. Remove from Jira every worklog you no longer want: switch its row off in Time review and send, or delete it in Jira. Deleting the app leaves every sent worklog in Jira, like one you logged by hand, and once its account is gone the app can't reach it.
  2. Remove each account in Settings, Trackers, which deletes its sign-in from the Keychain. Deleting the app does not: the items stay in your login keychain under the service `io.github.slavo775.dontburn.trackers`, one per account, where Keychain Access can delete them. Neither removes the Jira API token or the Trello token themselves: revoke those at Atlassian and at Trello.
  3. Uninstall the hook in Settings, Sessions, from every profile that shows "hook installed", as the 0.3.0 notes say.
  4. Take the issue-report text out of your instructions, and its entry out of `permissions.allow`. Otherwise your agents keep running a command that is gone.
  5. Switch off Start at login in Settings, General, if it is on.

  The data folder, `~/Library/Application Support/io.github.slavo775.dontburn`, the backups beside it and the app's settings, which `defaults delete io.github.slavo775.dontburn` removes, can go after the app. 0.4.0 adds nothing to those settings.
- Without a Personal Team in `Local.xcconfig`, the app is signed to run locally, and macOS may ask for its permissions again after each update.

## 0.3.0

Your agent sessions in the menu bar: a list of them in a wider panel, Focus that brings a session's terminal forward, a badge and an alert when an agent waits for you, and a switcher to jump between sessions from the keyboard.

### Added

- **The expanded panel.** ⌘E, or the button in the panel's header, widens the panel with a second column, Sessions, and collapses it again. It stays wide when you close and reopen it, until the app quits. Its footer shows today's tracked time per workspace and "Open window ⌘O".
- **Your agent sessions**: every Claude Code session on this Mac that runs with the hook, also with no block running and for projects whose time is not tracked. A session belongs to the project whose folder it runs in, and through it to a workspace. Chips filter by workspace, with Other for a session in no project's folder. The sessions stand in three groups: Needs you, Working and Idle. A row shows the project, or the folder's name, with the profile and the terminal, such as "Claude (acme) in iTerm2", and an idle row shows how long it has been idle. With no sessions the column says so. Without the hook it says so too, with a button that opens Settings, Sessions.
- **Focus** on a session's row brings its terminal forward and closes the panel. In Terminal and iTerm2 it brings the session's own tab forward, also out of a minimized window or from another Space. In VS Code and Cursor it brings the session's window forward, or only the editor, as the notes below say. When the tab is gone, or the terminal doesn't answer, the row says so. An editor that is not running is never started, and the row says it is not running. A session in any other terminal, or a remote or container session in an editor, has no Focus, so ⌘1 to ⌘9, the switcher, the right-click menu and the notifications can't jump to it either.
- **⌘1 to ⌘9** in the expanded panel focus the sessions listed under the chosen chip, in order. Each row up to the ninth shows its key.
- **Session switcher.** ⌥ Tab, from any app, opens a strip with every session, those that need you first. Each further Tab steps on, and with ⇧ it steps back. Letting go of ⌥ jumps to the selected session with Focus. A quick tap jumps at once to the first session that has Focus. Escape or a click elsewhere closes the strip with no jump. It needs no permission.
- **When an agent waits for you**, the menu bar item shows an amber badge with the number of waiting sessions, in every state. The compact panel shows a strip on its main page, such as "acme-web needs you", with Focus. With several waiting it reads "3 sessions need you", and a click opens the expanded panel.
- **Session alerts.** When a session starts waiting for you, the app plays Tink and shows a notification. When a session's turn finishes, and it stays finished for 3 seconds, the app plays Pop and shows a notification. Both have a Focus button where the session's row has Focus, and name only the project, or the folder's name, and the profile and the terminal. Settings, General has a Notification and a Sound switch for each, under "When a session waits for you" and "When a session finishes", all on by default. They are not muted during a focus interval.
- **"Focus the waiting session"** in the right-click menu, while a session that has Focus waits for you. It focuses the first of them in Needs you.
- **Terminals** in Settings, Sessions: iTerm2 and Terminal, each with whether macOS lets the app control it, and an Allow button that opens System Settings when you refused. VS Code and Cursor show when they are installed, with whether they are running.
- **Session switcher** in Settings, Shortcuts: switch it off or change its keys. It never takes the command bar's keys.

### Changed

- **The hook listens for two more events**, `PostToolUse` and `PostToolUseFailure`, so a session leaves Needs you once you allowed its tool and the tool ran. A hook installed with 0.2.0 shows in Settings, Sessions as "Installed by an older version. Uninstall it, then install it again." Doing so adds the two events.
- **Installing the hook asks for the notification permission**, after an install that worked, while macOS has not asked yet, because the hook brings the session alerts. The sounds, the badge and the strip work without it.

### Notes

- **Sessions need the hook.** Install it from Settings, Sessions in the Release build, once for each profile, or once for profiles that share a settings file. The Dev build never writes into a real profile. Sessions that are already running pick up the hook with their next prompt. That was seen for a project's own settings file, and not yet for a profile's.
- **Give each project its folders** in Settings, Workspaces, Projects, so its sessions show under it. A project or folder you change counts the next time the expanded panel opens, or with the next event while it is open.
- **The hook names the app where it stood when you installed it.** `./scripts/install-release` puts each update in the same place in `/Applications`, so the hook keeps working. If you move or rename the app, sessions no longer reach it, while Settings, Sessions still reads "hook installed", and Claude Code may show a hook error in those sessions. Nothing is blocked. Then uninstall the hook there and install it again. **Before you delete the app, uninstall the hook** in Settings, Sessions, from every profile that still shows "hook installed". Otherwise the hook's lines stay in the settings file until you install the app again and uninstall the hook there, which works while the app's data folder is still in `~/Library/Application Support`, or until you take them out by hand.
- **macOS asks for Automation once for each terminal app**, at the first Focus in Terminal and at the first in iTerm2, never at launch, with the reason "Focus brings the tab that holds an agent session to the front." The Release build asks for itself, even when you allowed the Dev build. If you refuse, that terminal's rows have no Focus, and Settings, Sessions says how to allow it in System Settings → Privacy & Security → Automation. VS Code and Cursor need no permission.
- **VS Code and Cursor get the session's folder only when it is the top of a repository**: the folder where the session's `claude` started, holding a `.git` folder itself. Then the window that has exactly that folder open comes forward. Otherwise, as for a worktree, a submodule, a subfolder, a session that was already running when you installed the hook, or one that started while the app was not running, Focus only brings the editor forward, with its last active window, which may not be the session's. A repository that no window has open under exactly that path opens in a new window, as when a window has the folder above it or a multi-root workspace open. With the editor's `window.openFoldersInNewWindow` set to `"off"`, it takes the place of the folder in the last active window instead. An editor that quits in the instant between the check and the Focus is started again.
- **Nothing is focused while the screen is locked.** Focus sends nothing then, in any terminal or editor.
- **Known limits.**
  - After an Esc, Claude Code sends no event, so the session stays in Working until its next event.
  - After you deny a permission prompt, no event comes either, so the session stays in Needs you until your next instruction or its end.
  - After you allow one, the session leaves Needs you only once the tool has run, so a long command keeps the badge until it ends.
  - When two agents of one session ask at once, answering the first clears the wait until the second prompt raises it again. A subagent's own prompt may stay in Needs you until the main agent's next event. That was not tried with a real subagent.
  - In Terminal, with another Terminal window in full screen on another Space, the screen jumps twice: first to that window, then to the tab. Switching Spaces by hand during that second ends on the other window.
  - Focus on a session inside tmux may reach the wrong tab, or none. Nobody has tried it.
  - The switcher shows the sessions as they were when it opened. It still offers a terminal whose Automation you refused, until the app has read macOS's answer, which it does when the expanded panel or Settings, Sessions opens, or at a refused Focus.
  - ⌘1 to ⌘9 do nothing on a keyboard layout whose digits need ⇧.
  - A hook only in a project's own `.claude/settings.json` is not seen as installed. Its sessions show, but when none runs, the column can say that the hook is not installed.
  - A click on a session notification's banner does nothing. Use its Focus button. A finished notification stays in Notification Center until that session's next finish replaces it.
- **In the Release build, the session switcher's shortcut ⌥ Tab is on from the first start**, as ⌥ Space is for the command bar. While it is on, other apps don't get ⌥ Tab. Change it or switch it off in Settings, Shortcuts. The Dev build turns on neither by default.
- **Updating straight from 0.1.0** runs the same migration as 0.2.0, and every workspace and entry stays. `./scripts/install-release` backs up the store first, as the 0.2.0 notes say. 0.3.0 itself changes nothing in the store.
- Everything stays on your Mac. There is no sync, no network access and no telemetry yet.
- Without a Personal Team in `Local.xcconfig`, the app is signed to run locally, and macOS may ask for its permissions again after each update.

## 0.2.0

A rhythm of focus and breaks, a question about time away from the Mac, history by week and month, and a command bar.

### Added

- **Focus rhythm.** A block can follow a preset of focus intervals and breaks. The app comes with 25/5, with a 15-minute long break after 4 rounds, and 50/10. No workspace has one until you choose it, so blocks run as before.
- **Rhythm tab** in Settings: create, change and remove presets, with focus and break minutes, an optional long break after a number of rounds, and whether the block resumes by itself after a break or waits for you. A preset that a workspace uses can't be removed. Each workspace picks a default rhythm in Workspaces, and the custom block (⌘N) can choose another one, or none.
- **The rhythm in the panel.** The strip shows the breaks as gaps, and the line under the countdown says "break in 19 min". When a planned break is due, Break reads "Break now" and starts it at its planned length. Nothing starts by itself: a due break left alone for its length is skipped.
- **The focus-end alert**, a sound and a notification when a focus interval ends and a break is due. It has its own switches in Settings, General, on by default.
- **Choose a break's length.** Break opens "Break for", with 5, 15, 30 and 60 minutes on the keys 1 to 4. The length used last is preselected for Return. In the right-click menu, "Take a break" is a submenu with the same lengths.
- **A break with nothing running**, such as lunch, from "Take a break" in the panel or the right-click menu. It counts toward no total, and its end has the break-end alert.
- **End block in the panel**, a row under the four actions, also on the E key.
- **Time away from the Mac.** After 10 minutes without input, or a sleep, during a block, the app asks on your return what that time was: Work, Meeting, Break or Discard. The question waits at the top of the panel, and a notification says so when notifications are allowed. Nothing opens by itself, and no permission is needed. Settings, General switches it off or changes the minutes.
- **History by week and month.** A Day, Week and Month switch, a bar chart per day or week stacked by workspace, and a table of work, breaks and totals. A click on a bar opens that day or week. The sidebar shows last week's totals per workspace. Weeks start on the first weekday your Mac is set to.
- **Split an entry** at a whole minute, from its context menu on Today and in History. No minute is lost.
- **Export…** saves the shown day, week or month as a CSV file that spreadsheets open with accented letters intact.
- **Command bar**, opened from any app with ⌥ Space, or with "Open the command bar" in the right-click menu. Type a workspace and a length, such as `ac 2h`, or `pause`, `break 10`, `+15` or `end`, and press Return. With the field empty, 1 to 3 start your first three workspaces.
- **Shortcuts tab** in Settings: change the command bar's shortcut or switch it off. It says when macOS or another app already uses the keys.
- **Start at login**, a switch in Settings, General. It adds the app to the login items that System Settings, Login Items lists.
- **Projects** in Settings, Workspaces: a Workspace | Projects switch, and per project a name, a "Track time" switch and its folders on this Mac. Folder paths never leave this Mac. Nothing gives a block or an entry a project yet. Projects are there for the session list.
- **Sessions tab** in Settings: it lists your Claude Code profiles, installs the hook into a profile's settings file after showing the exact lines that change, and removes exactly its own lines again. When nothing else changed the file in between, it is byte for byte what it was. Otherwise the app says what differs and keeps the backup. With the hook installed, `dontburn-hook` reports each session's events to the running app.
- **VoiceOver opens the right-click menu** with the menu bar item's "Show menu" action.

### Changed

- **Break asks for the length first**, instead of starting 5 minutes at once, unless a planned break is due.
- **+15 minutes on a break** adds to the break too, so the work left after it stays the same.

### Fixed

- For people who build the app: an incremental Debug build could lose its variant and run as Release.

### Notes

- **Your data moves over by itself.** On its first start, 0.2.0 migrates the store of 0.1.0, and every workspace and entry stays. Before it puts the new app in place, `./scripts/install-release` now copies the store files aside, next to the data folder in `~/Library/Application Support`, into a new folder named after the bundle identifier with `.backup-`, the date and the time, such as `io.github.slavo775.dontburn.backup-2026-12-01-093000`. It prints where, and never removes a backup: delete one yourself once you no longer need it.
- **The session list is not in this version yet.** The hook can be installed and the app records the sessions, but the panel lists them only in a later version.
- **In the Release build, the command bar's shortcut ⌥ Space is on from the first start.** Change it or switch it off in Settings, Shortcuts. While it is on, other apps can't type the non-breaking space that ⌥ Space gives. **Start at login is off** until you switch it on. The Dev build turns on neither by default.
- Everything stays on your Mac. There is no sync, no network access and no telemetry yet.
- Without a Personal Team in `Local.xcconfig`, the app is signed to run locally, and macOS may ask for its permissions again after each update.

## 0.1.0

The first version for a whole working day: time blocks per workspace, run from the menu bar.

### Added

- **Menu bar countdown.** The item shows the running block's workspace dot, name and time left, "paused" while paused, a cup and the time left on a break, and an outline dot when nothing runs. After 15 minutes with nothing running it shows how long nothing has been tracked.
- **Compact panel.** A click on the item opens a panel with the running block, its countdown and four quick actions: Pause, Break, +15 minutes and Switch, also on the keys P, B, + and S. Escape closes it.
- **Quick start.** With nothing running, the panel lists your workspaces on the keys 1 to 9 and offers a custom block on ⌘N, with today's tracked total below.
- **Right-click menu** on the item: pause or resume, take a break, add 15 minutes, end the block, start one of your first three workspaces, open the window, Settings and Quit.
- **Workspaces** in Settings: create, rename, recolor, reorder by dragging, archive and restore, each with its default block length.
- **Today and history window**, opened with ⌘O: a day's entries with totals per workspace and for the day. Entries can be corrected, added and deleted by hand, and earlier days are under History.
- **Sounds and notifications** when a block or a break ends, and an optional warning five minutes before a block ends. Each has its own switches in Settings, General. The app asks for the permission when you first start a block, never at launch.
- **Settings, General shows what is running:** version, build and variant.
- **The Dev build and the daily copy live side by side.** They have separate data, settings and permissions. The Dev build has a tinted icon and "DEV" in its menu bar item.
- **`./scripts/install-release`** builds the daily copy from a clean `main` and installs it in `/Applications`.
- **`dontburn-hook`**, the command-line tool for agent hooks, prints its version and build. It does nothing else yet.

### Notes

- Everything stays on your Mac. There is no sync, no network access and no telemetry yet.
- Without a Personal Team in `Local.xcconfig`, the app is signed to run locally, and macOS may ask for its permissions again after each update.
