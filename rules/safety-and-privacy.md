# Safety and privacy

Three sets of rules: what agents may do on the maintainer's Mac, what never enters this repository, and what the app itself may do on a user's Mac. The Reviewer reads this file in full for every task.

## On the maintainer's Mac

The Mac the agents work on is the one the maintainer uses every day, for more than one employer. Treat it that way.

**Processes**

- Stop only the processes you started, by the process ID you recorded. Never `pkill -f`, `killall` or another name pattern.
- Never `sudo`.

**Builds and data**

- Run only the Dev build. It has its own bundle identifier, its own data folder, its own settings and its own permissions. See [releases.md](releases.md).
- Never open, copy or change the data of the copy the maintainer uses daily.
- Another app's real data, such as a browser's profile folder, is touched only by the exact commands the maintainer approved in this session. A proof that code refuses such data uses a stand-in with made-up contents at another path, never a copy of the real data, and never the real path under any spelling.
- Anything that deletes or rewrites data runs against a throwaway store: in memory, or in a temporary folder that is removed afterwards.
- Look at a temporary folder before removing it, and remove it by its literal path. Claude Code refuses a recursive delete of a variable such as `rm -rf "$WORK"`.
- Screenshots come from the Dev build with the seeded sample data.

**Claude Code profiles and other tools**

- The maintainer's Claude Code profile folders are off limits. Do not list them, read them or write to them unless the task says so and he has said yes in this session.
- Hook experiments start in a scratch project, through that project's own settings file. A real profile is changed only after his yes, one profile at a time, with a backup of the settings file and an uninstall that has been tested.
- Before changing a profile's settings file, resolve its full path, for example with `realpath`. If the file or a folder on its path is a symlink, stop and name the real file. Several profiles can share one file, so the maintainer's yes must name the file that is really written.
- When a profile's settings file is changed: add only this app's own entries, keep every other key and its formatting, and prove that uninstalling leaves the file identical to the backup.
- Session transcripts hold other people's work. Read structure, never copy content, and never into this repository.
- Other repositories on the Mac are read-only.

**Permissions and the system**

- macOS permission prompts (Automation, Accessibility, Calendars, Notifications) are answered by the maintainer. Say that a prompt is coming and why.
- Never reset permissions, change System Settings or edit login items.
- Start another app through LaunchServices with `open`: `-g` keeps it in the background, and `-n` starts a second instance. Never run the executable inside its bundle as your own child, because macOS then charges that app's permission requests, such as Local Network, to your terminal.
- AppleScript that drives a terminal or an editor runs only in the tasks that are about it.
- Type by script only into a tab or window you opened yourself. In iTerm2, send the text with `write text … newline NO`, check the input line through iTerm2's AppleScript, then send Return on its own. Terminal's AppleScript cannot send text without Return, so use its `do script` only to start a command. To type into a running agent session in Terminal, stop and report it instead. Never use System Events keystrokes, which type into whatever window is in front. The one key a role posts to the whole Mac is a Mission Control shortcut that moves to another Space, only while that shortcut is on and keeps its default key, as "Running the Dev build" in [testing.md](testing.md) says. An unexpected menu or dialog gets Escape and a report, never a choice.
- An AppleScript call that fails with error −1712 (an Apple event timeout) usually means a dialog is open on screen. Retry once, then stop and report it.

**Git**

The rules about a dirty working tree, other sessions' worktrees, hooks and history are in [git.md](git.md).

## In the repository

The repository is public, and git keeps everything. Every push can be read by anyone at once. So nothing personal goes in.

**Never in code, docs, tests, fixtures, screenshots, task files, commit messages or pull requests:**

- names of the maintainer's employers or clients, their projects, repositories or issue keys
- account names, profile names and email addresses, except GitHub's noreply address in commit metadata
- absolute paths with a user name. Write `~` for the home folder
- anything read from a session transcript, a calendar or an issue tracker
- tokens, keys and passwords, in any form

Trello cards and their comments follow the same rules, because the board may be shared later.

**Sample data** is always the same neutral set: the workspaces Acme, Globex and Personal, issue keys such as `ACM-412` and `GLX-88`, folders such as `~/code/acme-web`. Previews, tests, screenshots and recordings use only this set, loaded by a launch argument. The one exception is the extra workspaces of `-DontBurnSampleWorkspaces`, loaded by that argument alone: Errands, Garden, Music, Writing, Cooking, Travel, Fitness, Photos and Home, in that order, generic everyday words that name no organisation, person or project.

**The privacy scan** is part of the check command. It reads a list of patterns from a file outside the repository and fails when any of them appears in a tracked file. It also fails on an email address, an absolute home path, and a new commit without a noreply address. On a machine without the list, the word check is skipped and says so.

**Dependencies.** A new dependency is named on the card with its license and the reason, and the Reviewer checks both. Sounds, icons and fonts need a license that fits an MIT project, recorded next to the file.

**A secret that was found** is never repeated. Name the file and the line, and say it must be rotated.

## What the app itself may do

These are product rules. A change that breaks one of them needs the owner's decision, not just a review.

- **Local first.** The app works fully offline. Its data stays on the user's devices and in the user's own iCloud. There is no server and no telemetry.
- **Network.** It talks only to the issue trackers the user connected and to iCloud. Nothing else, ever, without a decision recorded in `docs/spec/decisions.md`.
- **Secrets** live in the Keychain. Never in the database, the defaults, a file or a log.
- **It only asks.** The app never starts a timer by itself, never sends a worklog without showing it first, never changes another tool's settings by itself, and never installs a hook without consent. A command the user sends on purpose, through a door from outside that they switched on in Settings, counts as their own click. So does a planned block or break that starts at its time while the user's setting "Start planned blocks" is not Ask: it starts only what they planned, never starts a block while they are away, and a block can be undone for 5 minutes. So does time on tasks of the Tasks app, another app on the same Mac that only the user reads, while their switch "Write time by itself" is on: their time goes there as they work, they can change it or take it back, and nothing goes to any other tracker by itself. The same holds for the time of a project with another tracker or none, while that project's switch "Also write its time to the Tasks app" is on too.
- **Hooks are reversible.** Installing adds the app's own entries to a profile's settings and nothing else. Uninstalling removes exactly those.
- **Transcripts are read, not kept.** The app reads a session's title and last activity from disk. It does not copy transcript content into its own store, and nothing from a transcript is synced.
- **Input from outside is checked.** Every way into the app from outside (the hook's event channel, a URL scheme, a watched file) limits the size and checks the shape of what it reads before acting on it.
- **Permissions one at a time**, each asked when it is first needed, with the reason.
- **Logs** hold no issue titles, no meeting titles, no paths inside a user's projects and no tokens.
