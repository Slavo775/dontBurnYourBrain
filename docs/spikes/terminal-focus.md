# Spike: bring the exact terminal tab forward

Card #6, phase 0. Whether a command can bring forward the exact terminal tab that holds a given session, in iTerm2 and in Terminal, reliably enough to build the Focus button on.

Tested on macOS 27.2 with three displays, iTerm2 3.7.7 and Terminal 2.15. Each app had one spike window with two plain shell tabs, A and B. The Developer and the Tester each ran the measured run in two rounds and got the same picture. The spike's code and the steps to repeat it are in [Spikes/terminal-focus/README.md](../../Spikes/terminal-focus/README.md).

## The answers

1. **Can a command bring the exact tab forward?** Yes, in both apps. The right tab came forward 120 times out of 120 in iTerm2 and 120 out of 120 in Terminal. The card asked for 9 out of 10.
2. **Which identifier.** iTerm2: the session's `unique ID`, the UUID after the colon in `ITERM_SESSION_ID`. Terminal: the tab's tty, trusted only while the session's `claude` process still holds it.
3. **How fast.** The focus command takes about 0.28 seconds. The tab was in front at the first check every time, about 0.45 seconds after the command started. A minimized window takes about 0.8 seconds, because of the Dock animation.
4. **Awkward cases.** A minimized or hidden window works. A window on another Space or in full screen works with a visible jump. A tab that no longer exists changes nothing.
5. **Permissions.** No Accessibility and no Screen Recording. macOS asks once per terminal app for permission to control it, and that permission belongs to whatever sends the commands. Here it was Terminal, so the app will have to ask again for itself in phase 3.

## The handle for each app

The handles come from card #5, [claude-hook.md](claude-hook.md), and this spike confirmed them.

**iTerm2: the session's `unique ID`.**

- It is the UUID after the colon in `ITERM_SESSION_ID`, which looks like `w<n>t<n>p<n>:<UUID>`.
- It kept matching for over two hours, through minimize, hide, a move to another Space and back, and full screen in and out.
- A UUID is never given to another session. A closed session simply stops matching.
- The `w<n>t<n>p<n>` prefix only says where the session was when it opened, so the command ignores it.
- Every right attempt compared the UUID taken from `ITERM_SESSION_ID` with iTerm2's `unique ID of current session`. So the 120 right attempts also confirm that the two are the same value.

**Terminal: the tab's tty.**

- It is the only per-tab id that both the hook and AppleScript can see. AppleScript doesn't show `TERM_SESSION_ID`.
- It is stable while the tab lives, but **reused at once** after the tab closes.
- So before it focuses, the app must confirm that the session's `claude` pid still holds that tty. The spike does it with `ps -o tty= -p <pid>`. The app can use one `sysctl` call (`KERN_PROC_PID`, then `e_tdev`). A pid that has exited means "don't focus".
- iTerm2 needs no such check.

## The focus commands

`focus-iterm2.applescript` takes a unique ID and `focus-terminal.applescript` takes a tty. Each one:

1. Finds the tab by its handle. It reads only the unique ID or the tty of other tabs, never a name, a title or what a tab shows.
2. Un-minimizes the window when needed.
3. iTerm2: selects the window, the tab and the session. Terminal: selects the tab and sets its window's `index` to 1.
4. Activates the app.

When no tab matches, it changes nothing and exits 1.

**How Terminal 2.15 sees tabs:**

- Each native tab is an AppleScript window of its own, with one tab in it. The tabs share a frame and a tab bar, and only the selected one is on screen.
- So focusing a Terminal tab means bringing that tab's own window to the front. `set selected of tab` alone isn't enough.
- Terminal can open a tab by script, with `do script in new tab … next to <tab>`.
- In both apps, the AppleScript window `id` equals the window server's window number.

## How an attempt was counted

The owner decided how to count: not by eye, with no screenshots, no Screen Recording and no Accessibility. An attempt counts as right only when three independent signals agree:

1. LaunchServices (`lsappinfo front`) says the terminal is the frontmost app.
2. The terminal's AppleScript says it is frontmost, and its front window's selected tab or current session holds the target handle.
3. The topmost normal window over the target window's spot, from `CGWindowListCopyWindowInfo`, belongs to the terminal and is AppleScript's front window.

In Terminal a tab is a window, so signal 3 checks the tab too. **In iTerm2, which tab shows inside the window rests on iTerm2's own `current session` alone.** The window server sees only the window.

Before each attempt, the other spike tab was selected and the other terminal app was put in front. That is how the Focus button will be used: the user clicks the menu bar while working elsewhere. From round 2 on, the helper checks that starting state and prints it on every line.

## Measured runs

Ten attempts to tab A and ten to tab B per pass.

| Pass | iTerm2 | Terminal |
|---|---|---|
| Developer, round 1, two passes | 20/20, 20/20 | 20/20, 20/20 |
| Tester, round 1, two passes | 20/20, 20/20 | 20/20, 20/20 |
| Developer, round 2 | 20/20 | 20/20 |
| Tester, round 2, the final code | 20/20 | 20/20 |
| **Total** | **120/120** | **120/120** |

All three signals agreed at the first reading every time.

**Timing, from the Tester's pass on the final code.** The other passes were in the same range.

| | Focus command, median / worst | Signals agree, median / worst |
|---|---|---|
| iTerm2 | 0.277 s / 0.286 s | 0.455 s / 0.467 s |
| Terminal | 0.273 s / 0.287 s | 0.449 s / 0.461 s |

- Across all runs the focus median was 0.20 to 0.28 seconds. Terminal's focus time sits at two levels, about 0.20 and about 0.265 seconds.
- The focus time is the wall time of `osascript`. Its start-up costs about 0.04 seconds, so most of the time is Apple Events.
- "Signals agree" includes one reading of the signals, which takes about 0.16 seconds.

## Awkward cases

| Case | iTerm2 | Terminal |
|---|---|---|
| Minimized, by script (`miniaturized`, in both dictionaries) | **Works**, 3 of 3 in each run. The Dock's restore animation makes it 0.81 to 0.88 s | **Works**, 3 of 3. 0.80 to 0.83 s |
| Hidden: the owner pressed Cmd-H, then the focus command ran | **Works.** iTerm2 came back with the tab | **Works.** Terminal came back after the 5-second delay with the tab, the owner's own Terminal windows included |
| Another Space, judged by the owner by eye | **Works with a visible jump.** The screen slid to the window's Desktop. The window was not pulled over | The same |
| Full screen, judged by the owner by eye | **Works with a visible jump.** The view slid to the window's full-screen space | The same |
| The tab no longer exists: a random UUID, or `/dev/ttys999` that no tab holds | **Changes nothing.** Exit 1 after about 0.20 s, 3 of 3 per run | The same |

- **The Space setting.** "When switching to an application, switch to a Space with open windows for the application" (`com.apple.dock workspaces-auto-swoosh`) was absent, which means on. The Space and full-screen results were taken with it on. It was read, never changed.
- **Hiding by script doesn't work.** `NSRunningApplication.hide()` returns false for another app when called from a command-line process, so hidden became a hand step.

## What `activate` brings forward

After each run, no other app's window covered any on-screen window of the terminal: 2 of 2 in iTerm2, and 3 of 3 in Terminal, the owner's own window included. This **suggests** that `activate` brings every window of the app forward, not only the chosen one. It **does not prove it.** It was counted only after the run, and with three displays a window can be uncovered without having been raised. The target window was always on top.

## Permissions

- No prompt appeared, and no Accessibility or Screen Recording permission was used.
- **macOS asks once per terminal app for permission to control it, and the permission belongs to the sender.** When the command runs from a script, that is whatever runs the script, not this app. Every Apple Event here came from `osascript` or the Swift helper started from Claude Code in Terminal, so macOS counted them as Terminal's. Terminal controlling Terminal needs no prompt, and Terminal controlling iTerm2 was granted in card #5.
- **In phase 3 the app sends the events itself.** So macOS asks once per terminal app for the app, and again for the Dev build, which is a separate app.
- `activate` worked when sent from a background process. It still has to be checked from the menu bar app.

## A locked screen

While the screen is locked, `activate` blocks for about 2.1 seconds, the login window stays in front, and nothing comes forward. Round 1 lost about an hour to this. The helper now refuses to run while the screen is locked. The app should not try to focus while the screen is locked.

## Several displays

The test Mac has three displays. Midway through, an app parked windows outside every display, and they topped the window server's global list. So "the tab is in front" has to mean "nothing covers the target window", not "the target is first in the global window list".

## Safety work from the review

- The first review rejected the helper. It trusted a recorded Terminal tty without checking the pid. With a stale folder, it could have raised or minimized a tab the spike didn't open.
- Round 2 fixed it. Before it touches any tab, the helper now refuses a stale handle, a starting state it didn't reach, and a window that holds more than the spike's two tabs.
- The lesson for the app is the tty point above: check the pid before every focus.
- The spike sets each tab's title by writing an escape sequence from inside that tab. The app has no reason to write to a tty, and it must not: a reused tty would send it to someone else's tab.
- `open-tabs.sh` types its start command, with Return, into the Terminal tabs it opens, through `do script`. In iTerm2 the start command is the new session's command, so nothing is typed.

## Other terminals: worth an adapter or not

Not tested, only read up on.

| Terminal | How to focus a tab | Verdict |
|---|---|---|
| Ghostty 1.3 and later | An AppleScript dictionary: `focus` a terminal by `id`, `select tab`. But no tty or environment variable ties a tab to that `id`, only `working directory` | An adapter once that mapping exists |
| WezTerm | `wezterm cli activate-pane --pane-id $WEZTERM_PANE`, then activate the app | Worth an adapter |
| kitty | `kitty @ focus-window --match id:$KITTY_WINDOW_ID`, only when remote control is enabled | Worth an adapter |
| tmux and zellij | `tmux select-window` or `select-pane -t $TMUX_PANE`, and `zellij action go-to-tab` | A layer on top of the outer terminal's adapter |
| Alacritty | No tabs and no focus interface | No |
| Warp | No AppleScript dictionary and no tab-selection API | No |

Sources: [Ghostty's AppleScript docs](https://ghostty.org/docs/features/applescript) and [Automating 4 macOS terminals for Claude Code](https://dev.to/thinkerjack/automating-4-macos-terminals-for-claude-code-applescript-ghosttys-e-trap-and-warps-missing-3nk1).

## Gaps and what went wrong

**Gaps the app has to live with:**

- A window on another Space or in full screen comes forward with a visible jump. That was seen with the Space setting above on. With it off, it was not tried.
- `activate` probably raises every window of the terminal, not only the target.
- A Terminal tty needs the pid check before every focus.

**What went wrong during the spike:**

1. A locked screen made `activate` do nothing, and round 1 lost about an hour to it.
2. The window server signal first took the topmost window of all. A window another app parked outside every display then made every attempt look wrong. The signal was changed to the topmost window over the target's spot.
3. Hiding another app by script failed, so hidden became a hand step.
4. The first review rejected the helper over the stale tty. Round 2 fixed it.

## What was not done

- Hidden, another Space and full screen by script. They need hands or a permission the card rules out.
- Another Space with the Space setting off.
- The focus sent from the real menu bar app, or from a signed or hardened build.
- A real Claude Code session in the tab. Plain shell tabs were used, because the handle belongs to the tab, and card #5 proved the hook's handle equals AppleScript's.
- A split pane in iTerm2. The command selects the session inside the tab, but no split tab was tried.
- Proof that `activate` raises every window.
- VS Code and Cursor, which are card #7, and other terminals, which are only listed above.

## For card #8

Card #8 writes `docs/spikes/phase-0.md` across all the spikes and corrects the spec. What this spike says about the spec:

**[docs/spec/feasibility.md](../spec/feasibility.md), "Focus Terminal and iTerm2":**

- Verdict "Yes". **Confirmed.** 120 of 120 per app.
- "The hook script runs inside the terminal, so it can read which app and which tab it is in (`TERM_PROGRAM`, `ITERM_SESSION_ID`, the tty)." **Confirmed**, with card #5's correction: the tty is the one of the `claude` process. iTerm2's handle is the UUID after the colon. Terminal's handle is the tty.
- "The app then selects that exact tab through AppleScript." **Confirmed, with a correction for Terminal.** In Terminal 2.15 each tab is its own AppleScript window. The app brings that window to the front with `index` 1, after checking that the `claude` pid still holds the tty. Then it activates the app.
- Caveat "macOS asks once for permission to control each terminal app." **Confirmed, and incomplete.** The permission belongs to the app that sends the events. The Dev build asks on its own. The caveat should also name the visible jump for another Space or full screen, and say that nothing comes forward while the screen is locked.

**"How a session gets linked to its terminal":**

- Step 5, "Focus button: the app tells that terminal app to select that tab." **Confirmed**, with the Terminal correction above and the pid check before it.
- "No screen scraping, no accessibility tricks." **Confirmed.** Neither Accessibility nor Screen Recording was needed.

**"Biggest technical risks", "Terminal focus reliability across four terminal hosts":** **Retired for Terminal and iTerm2.** What remains: the permission from the app itself, the focus from a signed and hardened build, and VS Code and Cursor, which are card #7.

**[docs/spec/plan.md](../spec/plan.md):**

- "Focus button reaches the right terminal at least 9 times out of 10." **Confirmed for the focus command.** 120 of 120 per app. **Not tested** from the menu bar app, with real sessions, or over a month of use, which is what the line measures.
- Phase 0, "Spike 1: … focuses its tab in iTerm2 and Terminal." **Confirmed.** The exit, "the focus trick is proven or its limits are known", holds for both apps. The limits are the jump, the locked screen and the pid check.

**[docs/spec/decisions.md](../spec/decisions.md):**

- Row "Release details", adapters built first for iTerm2 and Terminal. **Confirmed.** Both can be built.
- Row "Audience", adapters for more terminals follow. The table of other terminals above says which are worth one.
- Row "Every part works alone". A tab that no longer exists changes nothing. **Not tested:** what the app does when the user denies the Automation permission. Under this row, the Focus button should then be left out.
- The assumption "A hook can tell which terminal tab it runs in, on all four terminal hosts". Nothing new for VS Code and Cursor. For iTerm2, all 120 attempts confirmed again that the UUID equals the session's `unique ID`.

**[docs/spec/dev-setup.md](../spec/dev-setup.md), "Automation, once per terminal app, to select the right tab":** **Confirmed.** It should add that the Dev and the Release build each ask, because each is its own app.

**For phase 3's code:**

- Check what a hardened, signed app needs to send Apple Events: the `NSAppleEventsUsageDescription` text in its Info.plist, and the automation entitlement. **Not tested here.**
- Don't focus while the screen is locked.
- `focus-check.swift` runs in Swift 5 mode, through `swift file.swift`. In Swift 6 mode its top-level `let`s become main-actor isolated and it doesn't compile. Fine for a spike, but don't lift it into the app as it is.

**Still open:**

- The focus sent from the menu bar app, from a signed build, and with Automation denied. *30 Nov 2026:* card #51 answered all but the signed build, [below](#card-51-focus-from-the-menu-bar-app).
- Whether `activate` raises every window of the terminal.
- Another Space with the Space setting off.
- A split pane in iTerm2. *30 Nov 2026:* 10 of 10 on card #51, [below](#card-51-focus-from-the-menu-bar-app).

## Card #51: Focus from the menu bar app

*30 Nov 2026.* Card #51 built Focus into the app on this spike ([design.md](../spec/design.md#expanded-panel-on-the-mac)). The Tester checked it in the Dev build with live Claude Code sessions in a scratch project, whose hook used `--target dev`. Focus was pressed through the row's accessibility action. Each press was judged by the front app according to LaunchServices, the terminal's own AppleScript, the topmost window over the tab's window, and the Dock's log of Space changes. Round 1 checked the first code, and round 2 checked 6307362, which added Terminal's second run below. The owner set each window state by hand.

**How the app sends it:**

- The two commands are now handlers of fixed scripts, `focussession` for iTerm2 and `focustty` for Terminal, each with a 5-second timeout. The steps are the ones above. The handle goes in only as a parameter of the Apple event, never into the script's text.
- In Terminal the app checks that the session's `claude` process still holds the tty, with one `sysctl` call, before every script.
- The permission is read with `AEDeterminePermissionToAutomateTarget`. Only a Focus press lets macOS ask.

**Results:**

| Case | iTerm2 | Terminal |
|---|---|---|
| 20 tries, another app in front on the same Space | 20/20, median 0.324 s, worst 0.348 s | 20/20, median 0.353 s, worst 0.374 s. Round 2: 19/20. The miss was the owner swiping during the wait. The tab was in front within about 0.75 s, and the app reported it at about 1.1 s, after the full 1 s wait |
| Minimized | 3/3, about 0.82 s | 4/4 in round 1, about 0.84 to 0.90 s. 2/2 in round 2, about 1.3 to 1.5 s, through the other full-screen window's Space |
| Hidden | Right, 0.596 s | Right, 0.466 s, and 0.49 s in round 2. Hidden by script with the owner's yes, because ⌘H would also have hidden the window he works in |
| Another Space | Right, 0.599 s | With Terminal already in front: right, 0.551 s and 0.50 s. Not in front, with another Terminal window in full screen on another Space: 0/2 in round 1, which landed on that window's Space, then 5/5 in round 2, in two visible jumps, ending 0.73 to 0.81 s after the press |
| Full screen | 2/2. The Dock reached the right Space in 0.106 s | 0/2 in round 1, then 6/6 in round 2, in the same two jumps |
| A split pane | 10/10, about 0.32 s, with the right pane selected | No split panes |

**The two jumps in Terminal.** Activating Terminal brings forward the window that was key when Terminal was last active, and macOS moves to that window's Space. Nothing sent by Apple events before that move ends can stop it. So after the script the app waits up to 1 s for a Space change. When one comes, it checks the tty again and runs the script once more, which moves on to the tab's Space. The move ended about 0.25 s after the script answered when measured. iTerm2 needs none of this.

**The known failure, and its fix in card #90.** If the user switched Space during that 1 s wait, the switch counted as macOS's move. The second run then activated Terminal from a Space with none of its windows, and the screen ended on the other full-screen Terminal window. It happened 7 of 7 times. No other tab was selected, because the tty check runs again.

Card #90 runs the second script only when a Terminal window came on screen with the Space change, compared with the windows on screen before the first script. The list reads only number, owner process ID and layer. Otherwise the app logs "Focus in Terminal skips the second step: not its own Space change", and the Focus ends with the first script's outcome. The rule is `showsNewWindow(of:since:)` in `FocusHandle.swift`. Measured on the Dev build: a Space switch during the wait stayed where it went 6/6, with the skip line each time. Case (a) 10/10 and case (b) 12/12. A panel reopened during the wait stayed open 2/2. iTerm2 Focus 5/5.

Limits that remain, from the Reviewer, not tried by hand:

- A switch to a Space that shows a Terminal window that was not on screen before still runs the second script, the other full-screen Terminal window included. The screen then moves on to the tab's Space.
- A switch that comes before macOS's own move counts as that move. The second step is skipped, and the screen can end on the other full-screen window.

Terminal's and iTerm2's scripts also skip a window whose AppleScript id is `missing value`. iTerm2's loop takes each id by index, because inside iTerm2's tell block `contents of` is iTerm2's own term.

**The other cases:**

- The first Focus showed macOS's Automation prompt once. After that no prompt came.
- With Automation denied for Terminal, its rows had no Focus, iTerm2 still focused in 0.612 s, and Settings showed the hint and the Allow button. Turned back on, Focus came back.
- A closed tab, and a tty reused by a new window: the row said the tab is gone, and the other window did not come forward.
- Error −1712, with a dialog open: the row's note was read at about 5.3 s, after the script's 5-second timeout.
- With neither terminal in use, the sessions were listed without Focus.
- A locked screen was not tried by hand. The Reviewer read the guard in the code. Since card #90 the lock is read in `AppleEvents.call`, before every Apple event, so Terminal's second run, up to 1 s later, is checked too. It returns "not sent" while the screen is locked, although the first script may already have brought the tab forward, and a panel the Focus was pressed from then stays open. Not tried by hand, and the lock read cannot be injected, so no test covers it.
- A session inside tmux was not tried. The Reviewer reasoned from tmux's defaults that its handle is wrong: in Terminal the tab looks gone, and in iTerm2 Focus can bring forward the tab where the tmux server started. *1 Dec 2026:* card #89 tried it with GNU screen, and such a session now has no Focus, [below](#card-89-sessions-inside-tmux-or-screen).

**For whoever checks the next round:**

- iTerm2 in full screen adds its own tab-bar window on that Space, so the topmost window over the spot is not the session's window.
- In Terminal, AppleScript's `front window` can name another window in full screen even when the right one is key. Round 2 read Terminal's focused window through accessibility instead.

**Still open after card #51:** the focus from a signed, hardened build. The Dev build is signed to run locally, without the hardened runtime ([plan.md](../spec/plan.md), phase 6). Whether `activate` raises every window, and another Space with the Space setting off, stay open too.

## Card #89: sessions inside tmux or screen

*1 Dec 2026.* The Developer tried the unchanged code (e4d0421) in the Dev build, with a stand-in home and the session stand-in of [rules/testing.md](../../rules/testing.md): a shell in a window the Developer opened, which sent one `SessionStart` through `dontburn-hook --target dev`. screen was the real `/usr/bin/screen` 4.00.03. tmux is not installed, and by the owner's decision at intake nothing was installed, so tmux was the same stand-in with a made-up `TMUX`. Each Focus was pressed through the row's accessibility action.

| Case | What the hook sent | What Focus did |
|---|---|---|
| screen in Terminal | Terminal's bundle id, and screen's own pty as the tty, which no tab holds | Nothing came forward. The row read "Terminal could not be brought forward." (−1700), because Terminal had a window whose `id` is `missing value`. Card #90, in PR #81, fixes that error. Without that fix, the row would read "This session's tab is gone." and drop a live session |
| screen in iTerm2, started in window A, reattached from window B with `screen -d -r` | Window A's `ITERM_SESSION_ID` | Window A came forward, not B, which showed the session. This confirms the Reviewer's reasoning on card #51 |
| tmux stand-in, in Terminal and in iTerm2 | Its own tab's handle, and the flag | Only shows that the flag reaches the hook. No real tmux stood behind it |
| Outside a multiplexer, in Terminal and in iTerm2 | Its own tab's handle | Its own window came forward |

**What card #89 does.** The hook sends `inside_multiplexer`, `true` when `TMUX` or `STY` is set, even to an empty value. Their values are never read, stored, sent or logged. A session with the flag has no Focus handle, in Terminal, iTerm2, VS Code and Cursor, because its `__CFBundleIdentifier` and `ITERM_SESSION_ID` are the ones the multiplexer's server started with. They can name another tab, or even another app. An older `Sessions.json`, or an event from an older hook, has no flag and keeps Focus ([design.md](../spec/design.md#expanded-panel-on-the-mac)).

**Checked after the change.** The Tester saw no Focus for screen in Terminal and in iTerm2, and for the tmux stand-in in both. Sessions outside kept Focus and brought their own windows forward. The sample data's rows kept Focus.

**Still open:**

- Focusing the right tmux pane or window, a layer on top of the outer terminal's adapter, as the table of other terminals above says.
- A shell inside tmux that unsets `TMUX` reads as outside, and keeps the wrong handle.
- zellij, which sets `ZELLIJ`, is not covered.
- A row's terminal label also comes from the inherited `__CFBundleIdentifier`, so inside a multiplexer it can name the terminal where the server started.
