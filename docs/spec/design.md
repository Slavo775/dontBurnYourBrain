# Design

How the app looks and behaves, surface by surface.

The drawn screens are in [../design/prototype/index.html](../design/prototype/index.html). Open it in a browser. Several of them are live: the compact panel, Jira review and the Workspaces settings. When this text and the prototype disagree, the prototype wins on looks and this text wins on behaviour. Tell the owner about the difference either way.

Where this text is ahead of the prototype: the prototype draws folders and a Jira link on each workspace, a Jira tab in Settings and a Jira review, and no projects. Here the projects of a workspace hold the folders and the issue tracker, the tab is Trackers, and the review is Time review. The prototype also does not draw the Live Activity during a break, "Keep the first" held open, a full iCloud, a planned break on the iPhone's Today, the End block row, "Break for", a break with nothing running, a planned break that is due or the content of the Rhythm tab. It draws the minutes in the Rhythm pop-up, where the app shows the preset's name, and in dark its gaps in the strip have another color (see [The rhythm in the panel](#the-rhythm-in-the-panel)). In the command bar and the list of shortcuts it still draws P, B and F as keys that act at once with the field empty. Since card 61 only 1 to 3 do, and the others are typed (see [Command bar](#command-bar)).

Acme, Globex, Personal and the issue keys are sample data. Users create their own workspaces.

## Principles

- Every surface has one job, and the rest sits one step deeper.
- One strong color per screen: the color of the workspace. Everything else stays neutral.
- Time left is the largest thing on screen. Seconds are small on purpose.
- Light and dark from the first screen.
- The app only asks. It never starts a timer, sends a worklog or changes another tool's settings by itself. For a project whose time is not tracked, it does not even ask. A command the user sends on purpose, through a door from outside that they switched on in Settings, counts as their own click. So does a planned block or break that starts at its time, once they chose that in Settings, see rule 10 in `CLAUDE.md` and [Start planned blocks](#start-planned-blocks).

## The four surfaces

| Surface | Opens with | Job |
|---|---|---|
| **Menu bar item** | Always visible | Whose time is running and how much is left |
| **Compact panel** | A click on the menu bar item | The running block and four actions |
| **Expanded panel** | ⌘E in the panel | Sessions, the plan for today, totals |
| **Window** | ⌘O | Day plan, history and time review |

Settings have their own window, opened with ⌘ and comma.

## Colors and type

The prototype draws the app at real macOS sizes in the system font. These values come from its CSS (`style.css` and `design.css`). In SwiftUI, use system materials, semantic colors and system text styles wherever they give the same look, and take the values below for what the system does not provide.

| Token | Light | Dark | Used for |
|---|---|---|---|
| surface | `#ffffff` | `#18201d` | Panels and windows |
| sunken | `#e9edeb` | `#0c110f` | Buttons, rows, the empty part of the progress strip |
| line | `#d3dad7` | `#2b3632` | Dividers and outlines |
| ink | `#16201d` | `#e6ece9` | Text |
| muted | `#5a6964` | `#96a59f` | Secondary text |
| ok | `#1f7a3d` | `#6bcf8a` | A working session, a sent worklog, a switch that is on |
| warn | `#9a5b00` | `#e2b25a` | A session that needs you, time not yet sent to a tracker |
| warn, soft | `#f6e7c8` | `#392b10` | The background of the needs-you strip |
| bad | `#a8322a` | `#ee8c83` | Errors |

Workspace colors come from a palette of six, each with a light and a dark value. Store the palette key, not the hex value, so dark mode works.

| Key | Light | Dark |
|---|---|---|
| a | `#0b6e5c` | `#4fc3a8` |
| b | `#c2571a` | `#e88b55` |
| c | `#4f5bb5` | `#8e99ea` |
| d | `#a8386a` | `#f08fb5` |
| e | `#86690a` | `#dcc056` |
| f | `#566670` | `#a9b7c0` |

Type: the system font at 13 pt in panels, 12 pt for secondary lines. The countdown is 54 pt, rounded, semibold, with the seconds at half that size and half the opacity. Every number that changes uses tabular figures, so nothing shifts as it ticks.

## Menu bar item

The prototype draws five states as tiles. Its live panel shows a sixth, paused.

| State | Shows |
|---|---|
| **Block running** | A dot in the workspace color, the workspace name, and hours and minutes left: `Acme 1:24`. In the last five minutes it shows minutes and seconds |
| **Paused** | The dot, the name and "paused": `Acme, paused` |
| **On a break** | A cup icon and the break time left: `4:12`. The same for [a break with nothing running](#a-break-with-nothing-running) |
| **Nothing running** | An outline dot. After 15 minutes it also shows how long nothing has been tracked: `0:15` |
| **Planned block due** | Since card #188, with nothing running and a planned block due: the workspace's dot as an outline in its color, then the name and "due", such as `Globex due`. A blank name shows "Block due". VoiceOver reads "Globex block is due", or "Planned block is due" for a blank name. See the points below |
| **Agent waiting** | Any state above plus an amber badge with the number of waiting sessions. The panel then opens with that session on top |
| **Day off** | An away icon and "Off", since card #131. Nothing runs and the whole day is off, see [Out of office](#out-of-office). Untracked time is not counted. VoiceOver reads "Day off, no reminders today" |

How the first five states behave today:

- Times left are rounded down. A block shows `h:mm` until less than five minutes are left, so the seconds start at `4:59`. A break always shows `m:ss`.
- Untracked time counts from the end of the latest entry that ended today, else from the app's start, but never from before the start of today. A break with nothing running is left out: when it ended later than that, untracked time counts from its real end. That is its planned end when it ran out, or the moment it was ended by hand or by a block start. It never counts from a moment in the future or before today, and this holds after a restart.
- A planned break shows as a break taken by hand, and a block that waits for Resume after a break shows as paused.
- The item redraws just after the shown digits change, and at least once a minute. While a block with a rhythm runs, it also redraws just after a planned break becomes due or is skipped. At `0:00` the block or break is closed on the next tick.
- **The "due" state** (card #188, `MenuBarLabel.due`, `MenuBarImage.swift`). It shows only with nothing running. A block, a pause or a break that runs shows its own state. It replaces the untracked count, and a day off ("Off") wins over it. It follows the same set of blocks as the reminders, see [A due block comes again](#the-plan-in-the-panel). It does not depend on the notification switches or the permission, so with notifications refused it still shows. "Start planned blocks" does not filter it: with "At their time" and the user away, `Acme due` shows until his return starts the block. A skipped block is not shown. It can change up to a minute late when a meeting or an Out of office starts or ends.
- A long workspace name is cut to 16 characters, "…" included, and never drawn wider than 116 pt.
- The Off state is drawn about 106 pt wide in the Debug build, inside that limit. It shows only with nothing running: a block, a break or a pause that was started anyway shows its own state, and the badge for waiting sessions still shows. It follows the calendar, so it changes when an entry is added or removed, and at midnight.
- Without a store the item shows the outline dot and never ticks.
- The Dev build draws a small "DEV" 4 pt after the label, or after the badge while one shows, 9 pt bold, in the secondary label color, and VoiceOver reads ", Dev build" last, such as "Acme 1:23, Dev build". The marker makes the item about 25 pt wider, so on a notched display it is hidden sooner. The 116 pt limit for the name is the same. Release shows no marker.
- **The amber badge**, since card 53, shows how many sessions wait for you, in every state, with no block running too. It sits 6 pt after the label: 16 pt high and at least as wide, with the digits in 10 pt bold, 4 pt from either side, in the `surface` color on the `warn` color, after the prototype's `m-badge`. VoiceOver reads the count after the label and before ", Dev build", such as "Nothing running, 1 session needs you, Dev build". The item redraws as soon as the count changes. The badge makes the item about 22 pt wider, from 206 to 228 pt with a long workspace name, and more with two digits. The 116 pt limit for the name is the same. A waiting session whose `claude` process is gone without a `SessionEnd` leaves the badge at the item's next redraw, at least once a minute. Without a store or with a fixed time the item does not redraw, so the badge stays until the app looks again, at the next event or when the panel or the menu opens. "The panel then opens with that session on top", from the table above, is not built. The badge was checked in the system's dark mode, where the owner approved it, and not in light mode. Which sessions count is under [Expanded panel on the Mac](#expanded-panel-on-the-mac), and the alerts under [Sounds and notifications](#what-card-53-builds).
- A click, or VoiceOver's press, opens and closes the compact panel. A right-click or a Control-click opens the menu, described under [Right-click menu on the menu bar item](#right-click-menu-on-the-menu-bar-item).
- The item also offers a "Show menu" accessibility action, which accessibility clients such as VoiceOver can perform. It closes the panel and opens the same menu, with no mouse. While the menu is open, it does nothing. It has been checked through the accessibility API, not yet with VoiceOver itself.

Phase 0 showed a plain clock here instead. Phase 1 replaced it.

### Limits

Found while building the phase 0 clock and the phase 1 states. They hold for every state above.

- The item is an AppKit `NSStatusItem`, not SwiftUI's `MenuBarExtra`, because `MenuBarExtra` offers either a menu or a window on a click, not a panel on the click and a menu on the right-click.
- The label is drawn as one image, so the dot, the name and the digits stay together, in tabular figures. (Under `MenuBarExtra`, a `Text` label lost its font, so an image was the only way.) The image's accessibility description, and the button's accessibility title, carry the same text, such as "On a break, 4:12 left", so VoiceOver reads it.
- The "Show menu" action sits on the button's cell, not on the button. On macOS 27, the element MenuBarAgent shows accessibility clients for the item reads the cell's actions. A standard `AXShowMenu` would need a subclass of AppKit's private status bar button cell, so the item offers a custom action instead. The action opens the menu on the run loop's next pass, so the client's request returns at once.
- The image is not a template image. A template image is drawn in one color and would lose the workspace's dot. Instead it is drawn each time the menu bar draws it, in the menu bar's own appearance: the text and outline in the label color, the dot in the workspace color.
- Because it is not a template image, the item does not get the menu bar's vibrancy, and it is not dimmed on an inactive display.
- The label is updated by a `Timer`, which sets the item's image only when the label or the number of waiting sessions changes. A `TimelineView` inside a `MenuBarExtra` label kept the main thread busy and hung the app.
- No screenshot by window ID reaches the item, because it is drawn in MenuBarAgent's window, not in one of the app's. Its accessibility title shows what it reads, the badge's count included.
- The item and its menu follow the menu bar's appearance, which follows the system. The app's own appearance does not reach them. It does reach the compact panel.
- On a notched built-in display, the item can sit behind the hidden-items chevron when the menu bar is full.
- Under `MenuBarExtra`, while the menu was open on one display, the item's copy on another display stopped updating until the menu closed. This has not been checked again with `NSStatusItem`.
- Updating every second, as the phase 0 clock did, cost about 5 % of one core in the Debug build, mostly macOS redrawing the item's copy for each display and Space. The item now does that only while it shows seconds. While the compact panel is open, the countdown ticks every second, but only the panel redraws.
- Under `MenuBarExtra`, on macOS 26, the console showed "It's not legal to call -layoutSubtreeIfNeeded on a view which is already being laid out" once per launch. It came from AppKit setting up the status item for each display (`-[NSSceneStatusItem _connectVariantViewScene:]` → `-[NSStatusItem _setDisplayIdentifier:]` → `-[NSWindow _setFrameCommon:display:fromServer:]` → `-[NSWindow _layoutViewTree]`), and it also appeared with a plain SF Symbol label. It is not ours and needs no fix. This has not been checked again with `NSStatusItem`.

## Compact panel

328 pt wide, 20 pt padding, corners rounded at 16 pt.

### The panel fits the screen

Card #186, the owner's decisions of 12 Dec. The rules are in `PanelFit` in `DontBurnCore`, and the views that use it in `Apps/Mac/PanelFitting.swift`. They hold for the compact and the expanded panel alike.

- **The cap.** A panel is at most as tall as the visible height of the screen it opens on, without the menu bar and the Dock, less 12 pt. Its top edge stays under the menu bar item, so a panel that changes height while it is open grows or shrinks downward. `-DontBurnPanelMaxHeight` stands in for the screen in the Dev build, see [dev-setup.md](dev-setup.md).
- **Always.** "Today" does not repeat the planned item that the plan line above it shows. While a block runs there is no plan line, and Today keeps every row.
- **Then, only while the panel would still pass the cap,** these steps are taken, in this order. A step that has been taken is never undone while the panel stays open.
  1. The four answers about time away sit two by two, as outlined tiles 44 pt tall.
  2. In the expanded panel only, the workspaces sit two by two, as sunken tiles 56 pt tall, each with its dot, name, length and key. The compact panel keeps one workspace per row.
  3. In the expanded panel only, "Today" keeps at least 2 rows, followed by a quiet "+N more" link that opens the window on Today.
- **What stays in place:** the "Started by the plan" row and the "Plan adjusted for a meeting" row while they show (one 128 pt block when both do), the question about time away or the meeting question, the plan line, the countdown or "Nothing running", the four actions with End block, and the footer. Below them the workspaces, "Custom block", "Take a break" and "Today" scroll together in one scroll area. Its scroll bar sits in the panel's padding, so it never covers a row.
- **The scroll cue.** While more waits below, the scrolling part fades out over its last 10 pt. The fade goes away at the end of the scroll and when nothing scrolls. VoiceOver skips it, and it takes no clicks.
- **When even the top does not fit (choice C).** Only while the parts that stay in place no longer fit under the cap on their own, the top scrolls together with the rest, and only the footer stays in place. Nothing is drawn over another part, the reading order is the same, and the scroll opens at its top. The cost the owner accepted: with the "Started by the plan" row, the question and a running block at a 600 pt height, the four actions can be cut at the bottom of the scroll area until he scrolls, with End block below them. Their keys still work. When this case begins or ends, the scroll position, the focus in a note field, Today's open "remove from tracked time" question and the hover reset. No data is lost.
- **The keys.** The main page has no arrow keys, and 1 to 9 start a block at once. So the selected row is the one Return acts on, and it is always in view: the plan line, which stays in place, the length that "Break for" preselects, which is scrolled into view, and the custom block form's Start, which stays in place.
- **With little in the panel,** both panels look as they did before, at the same height. With room to spare, "Today" still stops at 5 rows with no "+N more". The expanded panel's 500 pt minimum height gives way to the cap.
- **Known limits.** Below a height of about 450 pt nothing more is promised. The scroll area is always there for VoiceOver, even when nothing scrolls, and the reading order is unchanged. The first frame is laid out twice when the panel opens.

### A block is running

From top to bottom:

1. **Header.** The workspace dot and name, the issue below it (`ACM-412 Checkout redirect`), and a button that expands the panel.
2. **Countdown.** `1:24` large with `:10` small. Below it one line: "left of 2:00, break in 19 min".
3. **The block as a strip.** Filled up to now. Pale gaps mark the breaks, so the rhythm and the next break are visible.
4. **Four actions in fixed places:** Pause, Break, +15 min, Switch.
5. **End block,** one quieter row under the four.
6. **Needs-you strip,** amber, only when an agent is waiting: "acme-web needs you", "Claude (work) in iTerm2", and a Focus button. Working and idle sessions stay one step away.
7. **Footer.** The next meeting ("Next: Sprint sync at 11:30") and a link to the sessions ("3 sessions"). Since card 128 the meeting shows, in place of "Today: h:mm tracked", see [Meetings in the panel](#meetings-in-the-panel). Since card #134 it names whichever comes first, the next meeting or the next planned block, and since card #152 a planned break too, see [The plan in the panel](#the-plan-in-the-panel).

What the actions do:

| Action | Effect |
|---|---|
| **Pause** | The countdown stops and the running entry ends. The button becomes Resume, the digits dim, the menu bar says "paused". Resume starts a new entry, and the block ends later by the length of the pause. Pausing during a break ends the break, and Resume starts work |
| **Break** | Opens "Break for", where the length is chosen. While a planned break is due, it starts that break at once instead (see [The rhythm in the panel](#the-rhythm-in-the-panel)). A break entry then starts inside the block, with its own countdown. The button becomes End break. When the break is over, work continues, unless the block's rhythm waits for Resume (see [Rhythm](#rhythm)). The block still ends at its planned time, and a break that would run past it stops there, so for lunch the block is ended first. While the block is paused, Break is disabled in the button, the B key and the menu: resume first (the owner's decision) |
| **+15 min** | Adds 15 minutes to the block. On a break it adds them to the break too, so the work left after the break stays the same. This is the owner's decision on card 44 |
| **Switch** | Shows the quick start list under the title "Switch to", with a Back button. Choosing a workspace ends the current block and starts a new one for that workspace, at its default length |

In the prototype the block's countdown stands still during a break. That is a shortcut of the drawing. The rule in [features.md](features.md) holds: a break is part of the block.

End block is not among the four. It is a quieter row under them, and it also lives in the right-click menu and the command bar. It ends the running entry and the block now, with no confirmation, and starts nothing else. During a break the break entry ends and no work entry starts. While paused, nothing is reopened. The panel returns to "Nothing running". When the block's time is up, the same happens at its planned end. The row in the panel is the owner's decision on card 43. The prototype does not draw it.

How the panel behaves today, in phase 1:

- It is a borderless panel under the menu bar item. It takes the keys as soon as it opens, without bringing the app to the front.
- It shows the workspace dot and name, the countdown, one line ("left of 2:00", "Paused", or "On a break, then back to Acme"), the strip, the four actions, the End block row, and the footer "Today: 1:42 tracked". The line stays one line, so a long workspace name is cut off with "…". A block with a rhythm says more, see [The rhythm in the panel](#the-rhythm-in-the-panel). Since card 50 the header has the expand button, described under [Expanded panel on the Mac](#expanded-panel-on-the-mac), and since card 53 the needs-you strip shows, below. Since card 109 the header has a second line for the block's issue, described under [Issues on blocks and entries](#issues-on-blocks-and-entries). Since card 128 the footer shows the next meeting while a block runs, described under [Meetings in the panel](#meetings-in-the-panel). The sessions link comes in a later phase.
- The countdown shows `h:mm` large and `:ss` small from one hour left on, and `m` with `:ss` below that. During a break the strip is filled in the muted color.
- The End block row is drawn like the outlined "Custom block" row, 8 pt under the four actions: a small muted stop icon, "End block", and the key hint E on the right. It shows only while a block runs, is paused or is on a break, so not on a break with nothing running. VoiceOver reads it as one element, "End block".
- "Break for" opens from Break or B while working with no planned break due, and from "Take a break" with nothing running. Like Switch, it has a title, a Back button and rows: 5, 15, 30 and 60 min on the keys 1 to 4. There is no typed length. The last length used is preselected: its row has a 2 pt ink outline and the Return key ↵ beside its number, and Return or keypad Enter starts it. VoiceOver reads the rows as "5 minutes" to "60 minutes", the preselected one as selected. The length is remembered across launches. It is 5 min at first, and a stored value outside the list becomes 5.
- Keys: P pauses and resumes, B opens "Break for" while working, starts a planned break that is due and ends a break, + adds 15 minutes, S opens Switch, E ends the block, Escape closes the panel. On a break with nothing running, B ends it, + lengthens it and S opens Switch, and P and E do nothing. P, B, +, S and E act on the running block or break, and not in Switch or "Break for". With nothing running only B is taken, and it opens "Break for" when there is a store. 1 to 9 start a workspace in the "Nothing running" list and in Switch. In "Break for", 1 to 4 start a break of that length, Return or keypad Enter starts the preselected one, and Escape closes the panel, as in Switch. While its note field has the focus, the keys type instead and Escape leaves the field, see [A break with nothing running](#a-break-with-nothing-running). ⌘N opens the custom block form, but not from "Break for". In the form, Return or keypad Enter starts, and Escape goes back to the list instead of closing the panel. Each key acts once per press, and a held key does not repeat. While an input method composes text in a note field, as for an accent or a word in Japanese, every key goes to it, Return and Escape too. ⌘O closes the panel and opens [the window](#the-window). Since card 50, ⌘E widens and collapses the panel on every page ([Expanded panel on the Mac](#expanded-panel-on-the-mac)). ⌘N, ⌘O and ⌘E are the only keys with ⌘, ⌃ or ⌥ that are taken, each with ⌘ alone; the others are ignored.
- Switch uses the same rows as "Nothing running": every active workspace in the order from Settings, the running one included, with the dot, the name, the default length and the number key. Back returns to the running block.
- The panel closes on Escape, on a second click on the item, on a right-click, on the item's "Show menu" action, and when it loses focus, such as on a click elsewhere or when the [command bar](#command-bar) opens.
- The countdown ticks every second only while the panel is open.
- It follows the app's appearance, so `-DontBurnAppearance` reaches it. The item and its menu follow the system.
- Today's tracked total counts work and meetings always, and a break only when its workspace counts breaks. Entries are clipped to today and to now. It is the window's Today total: the sum of each entry's whole minutes, rounded down per entry.
- With nothing running, it shows the list described below. Without a store, it shows only "Nothing running", with no rows, no footer and no keys.
- While the app asks for the notification permission, one line under the actions of a running block or break says "Allow notifications for blocks, breaks and agents". It goes away when the system prompt is answered, and never shows after a refusal. When the question is asked is under [Sounds and notifications](#sounds-and-notifications).
- Since card 59, a question about time away can wait above the header. See [The question about time away](#the-question-about-time-away).
- **The needs-you strip**, since card 53, shows while an agent session waits for you, under the actions and above the footer, on the main page only: while a block or a break runs and in "Nothing running", not in Switch, "Break for" or the custom block form. The expanded panel shows none, because its column lists the sessions. The strip is the `warn, soft` color with 12 pt corners, after the prototype's `m-alert`. For one session it shows "acme-web needs you", with the project's name, or the folder's for a session in no project, then the row's line, such as "Claude (acme) in iTerm2", and Focus where the session's row has it. Focus does what the row's Focus does. VoiceOver reads the strip as one element, with Focus as its action only while no Focus runs. Several waiting sessions show "3 sessions need you" with a chevron, and a click opens the expanded panel, which lists them. The prototype does not draw this case. The strip takes no keys. Which sessions wait is under [Expanded panel on the Mac](#expanded-panel-on-the-mac).

### The rhythm in the panel

Built on card 58, for a block that follows a [preset](#rhythm). A block without one looks exactly as in phase 1.

**The line** under the countdown:

| Moment | Line |
|---|---|
| Working | "left of 2:00, break in 19 min", in whole minutes, rounded down. Below one: "left of 2:00, break in less than 1 min" |
| Working, and no planned break fits before the block's end | "left of 2:00" |
| Working, and a planned break is due | "left of 2:00, 5 min break due" |
| On a break, planned or taken by hand | "5 min break, then back to Acme". When the preset waits for Resume: "5 min break, then paused" |
| On a break that the block's end cuts off | Its shorter length, such as "3 min break, then back to Acme", also when the preset waits. Under a minute: "On a break, then back to Acme" |
| Paused, by hand or because the preset waits | "Paused" |

A workspace [without a name](#settings) reads "5 min break, then back to work", and "On a break, then back to work" where the line has no length.

**The gaps in the strip:**

- Up to now, a gap is a break that was really taken, planned or by hand. The running one reaches to its planned end. After now, the gaps are the planned breaks, the one that is due included. A skipped break leaves no gap.
- They are fractions of the block's planned length, and a pause does not count. So they follow a pause, a break by hand and +15.
- They lie over the filled and the empty part, at 62 % of the surface color in light and of the line color in dark (`breakGap` in the code). The prototype draws the surface color in both, which nearly hides the gaps on the empty part in dark.

**A break that is due** only tells, and the rhythm never starts it by itself. Only a planned item, a block or a planned break, can start by itself, and only while the setting [Start planned blocks](#start-planned-blocks) is not Ask:

- The Break button reads "Break now", with a filled cup, in the same place. Its label for VoiceOver is "Break now, 5 minutes".
- The button or B starts the break at once, at its planned length, without "Break for". It does not change the remembered last length.
- The right-click menu stays as it is. A break chosen there is the planned one too, whatever its length.
- Left alone for its planned length, it is skipped, with no entry and no gap, and the next focus interval starts.
- Paused while a break is due, the block says "Paused" and Break is disabled. After Resume the break is due again.

Which break comes when is in [features.md](features.md#rules-worth-fixing-early). The lines and the gaps live in `CompactPanel` and `FocusRhythm` in `DontBurnCore`.

### Meetings in the panel

What card 128 builds. All of it needs access to the calendars and at least one calendar that counts. Without them, every line below is left out, and the panel is as before. The permission is still asked only by "Connect calendars" in [Settings, Calendars](#calendars). The panel only tells, with one exception: since card #176 the expanded "Today" list has meeting actions, which are clicks the user makes on purpose (see below). A meeting marked "Not going" is left out of every line below (card #185, see [Not going to a meeting](#not-going-to-a-meeting)). Nothing else in it starts or changes anything. These are the owner's decisions on card 128, 7 Dec.

- **Nothing running.** Under the title, beside the expand button, "Free until 9:30" or "Free for the rest of the day". It looks ahead to midnight, not to the end of the working hours. It is left out during a meeting and after the day's last meeting has started. Meetings that touch are one, so with two back to back it names the first one's start and is not shown until both are over.
- **Custom block form.** A note "A meeting starts at 9:30" when the chosen length, counted from now, runs into a meeting that starts after now and before the block's planned end. A meeting already under way does not count, and it looks no further than midnight.
- **Footer while a block runs** (working, paused or on a break). "Next: Acme weekly at 9:30", with a long title cut in the middle by "…" so the time stays. With no meeting ahead, or nothing running, it shows "Today: h:mm tracked". A meeting marked "Not going" is never the next one. The rule is `MeetingDay.footerMeeting(at:while:)` in `DontBurnCore`. Since card #134 a planned block can take its place, see [The plan in the panel](#the-plan-in-the-panel).
- **Expanded panel, "Today" list.** Below the four actions, on the main page only. It shows what is not over: the running block and the meetings ahead, and since card #134 the planned blocks, at most 5 rows with room to spare, and fewer, with a "+N more" link, under the cap of [the panel fits the screen](#the-panel-fits-the-screen). A row has the start time, a bar in the workspace's color (grey for a meeting), a title over a muted line ("Acme calendar", "ACM-412, running", "paused", "on a break") and the length. With nothing left it says "No more meetings today". `DayTimeline.ahead(of:)` feeds it. The panel fits its height to the content after widening or collapsing.
- **Plan adjusted for a meeting (card #207).** A row at the top of the main page, like "Started by the plan": "Plan adjusted for a meeting" over "14:00–14:30", or one line, "Plan adjusted for 2 meetings", with an Undo button at the right. VoiceOver reads it as one button, ending ". Undo". It is the rule of [Today: plan the whole day](#today-plan-the-whole-day), and Undo is the user's own click. When "Started by the plan" shows too, the two rows are grouped 8 pt apart over one 1 pt line. With no meeting, no calendar or no adjustment, no row shows.
- **Meeting actions in that list (card #176).** A counted meeting reads "Counted for Acme" under its title. Each meeting row has a muted "⋯" button ("Meeting actions") before its length, and since card #185 it also shows on a row that offers only "Not going" and "Not going to any", such as a meeting under way. It opens the same menu as the row's context menu, because a labelled button would cut the title in the 320 pt column. The rows also have VoiceOver actions. The steps are the ones of [Meetings on any day](#meetings-on-any-day). "Remove from tracked time" asks inline, with the rows "Remove / not tracked any longer" and "Cancel / nothing changes", which replace the meeting rows while it asks. These actions are the user's own clicks, so they do not break the rule that the panel only tells.

### The plan in the panel

What card #134 builds, in `Apps/Mac/PanelPlan.swift`, `AlertCenter+Plan.swift` and `Countdown+Plan.swift`, with the rules in `DuePlan`, `DueBlockAlert`, `FooterNext`, `DayTimeline` and `BarCommand` in `DontBurnCore`. These are the owner's decisions on card #134, 8 Dec, see [decisions.md](decisions.md). The app only asks: a planned block never starts by itself, and one click, Return or a key from the notification starts it. Since card #187 the setting "Start planned blocks" can change that, see [Start planned blocks](#start-planned-blocks). Ask is the default, and this section describes it.

- **Due and missed.** A block is due from its planned start to its planned end, and missed after that. This is worked out from the times, never stored. The panel shows a due block whatever the alert switches say.
- **A due block comes again** (card #188, the owner's decisions of 12 Dec, see [decisions.md](decisions.md)). The notification of a planned block that is due comes again every 10 minutes, on a grid counted from its announcement, while the block is due and not started, until its planned end. The rules are `DuePlan.reminded`, `remindedBlock`, `reminders` and `nextReminder`, and `DueBlockAlert.reminderInterval` and `reminder(after:)`.
  - **One set.** The reminders and the menu bar's "due" follow the same blocks: those whose announcement has come, by the rules of this section (a day off, a workspace that is off at its moment or all day, an untracked project, a meeting that holds the start), minus a block whose workspace is off now, any block while a counted meeting runs now, a skipped block, and breaks.
  - **A meeting now.** The reminder it held comes at the meeting's end if the block is still due, silent, and the 10-minute grid from the announcement goes on. Example: announced 11:30, a meeting 11:45 to 12:15, reminders at 11:40, 12:15 and 12:20. Meetings that touch or overlap count as one stretch. A meeting marked "Not going" holds nothing.
  - **Only with nothing running.** While a block runs, is paused, or a break with nothing running runs, no reminder comes and the menu bar shows no "due".
  - **Skip.** Every notification of a planned block has **Start** and **Skip**. Skip is in the notification only. It adds the block to the list `planStarts.skipped` of [Start planned blocks](#start-planned-blocks), which stops the reminders, takes the block off the menu bar and keeps it from starting by itself. A block already on that list, after an Undo or an end by hand, is not reminded and not shown as due. A start by hand always works.
  - **Planned breaks** keep one notification, with no repeat and no menu bar state.
  - **With "At their time"** (card #187), no reminder comes for an item that will start by itself, nor while one is starting or waits for the user's return.
  - **Known limits.** No reminders come while the app is quit. After a sleep through one or more moments, a single reminder comes at the wake. A meeting that holds no moment on the grid, such as 11:41 to 11:49, gives no reminder at its end. No extra reminder comes when an Out of office ends, and the grid just picks up. A skipped block that is moved later the same day keeps its id on the list until the next skip or launch, so at its new time it still gets its first notification with Hero, but no reminders and no "due" in the menu bar, and it does not start by itself.
- **The plan line,** in "Nothing is running", above the quick start rows. It is drawn like a quick start row: the dot, the name and length, "ACM-412, due now" or "ACM-412, planned" under them, the start time at the right and then the Return key, with the outline of the row Return takes. It stays in place when the rows below it scroll, so Return always acts on a row in view. It shows the due block, or else today's next one. Since card #153 a planned break can be the due item: the line reads "Start Lunch, due now, since 12:00", and one click starts a break of the planned length, counted from now, and ends a running block first. A click, Return or keypad Enter starts it. Starting early is allowed, and the length counts from now. A block started late after a pause keeps its end, see [A late start](#a-late-start-after-a-pause). Return was free on that page. A shortened offer reads "Acme 0:20 of 0:30" over "ACM-412, until 16:20" (or "due now, until 16:20" with no issue key), with the start time and the Return key at the right. Names up to about Acme or Globex stay whole, and longer ones are cut with "…" first.
- **The footer while a block runs** (working, paused or on a break) names whichever comes first, the next meeting, the next planned block or the next planned break: "Next: Acme block at 13:00". A planned break is named by its note: "Next: Lunch at 12:00", "Due now: Lunch", or "Break" with no note. A meeting wins a tie, and a due item comes first. With none of them, it shows "Today: h:mm tracked". The rule is `FooterNext`.
- **Expanded panel, "Today".** Planned blocks that are not over appear among the meetings and the running block, in time order, at most 5 rows with room to spare. The item that the plan line shows is left out while the plan line shows, see [the panel fits the screen](#the-panel-fits-the-screen). A row follows the prototype's planned row: the start, a dashed bar in the workspace's color, the name over "ACM-412, planned" or "due now", and the length as `0:30`. A shortened offer reads "Acme" over "ACM-412, until 16:20", with "0:20 of 0:30" in the right column. A click starts one. With no calendar, the list shows only while a planned block is ahead.
- **Command bar.** See [Command bar](#command-bar): the empty field shows the due block as its selected row, and `next` offers the due or next one. Neither works from outside. A shortened offer reads "Start the planned Acme block until 16:20, 0:20 of 0:30" over "ACM-412, due now, since 15:50".
- **Today.** The planned block's form has a "Start now" button, see [Today: plan the whole day](#today-plan-the-whole-day). When the start would be shortened, a muted note under Length says "Start now runs until 16:20, 0:20 of 0:30."
- **A block that is due while another runs** is announced once, at its planned start, and then not again while anything runs (card #188). Its Start ends the running block and starts the planned one, as Switch does. Left alone, it is missed at its end. Once nothing runs and it is still due, the reminders pick up on their grid, see [A due block comes again](#the-plan-in-the-panel).
- **A meeting holds the alert.** A block that becomes due during a meeting is announced when the meeting ends, and only if it is still due then. Since card #188 a meeting that runs holds the reminders too. Meetings that touch or overlap count as one stretch. The panel shows the block as due meanwhile. A meeting of a workspace that is off does not count.
- **A workspace that is off** is quiet: no alert for its block, and the same holds for a workspace that is off all day. The panel still shows the block, and starting it, from the panel, the bar, the form or the notification's own check, asks "Start anyway" first, as card #131 does. See [Out of office](#out-of-office).
- **A project that is not time-tracked.** No alert for its block, because the app does not ask about time it does not track. The panel still shows the block, and a click starts it. It has no "due" in the menu bar either.
- **A day off** has no alert and no "due" in the menu bar, see [Out of office](#out-of-office).
- **A late start after a pause** (card #184, the owner's rule of 10 Dec, offer layout chosen 11 Dec). See the section below.
- **One start path.** Every start goes through `TimerEngine.start(planned:at:)`, the panel, the command bar, the form and the notification's Start alike. A refused start is said in words where it was made, and the panel's line stays until the page changes.
- **Without the plan,** with no planned block, a day off, or no store, none of the lines above show, and the panel is as it was. The alert is its own layer: with its switches off, the panel still shows the plan, and the menu bar still shows "due". Without the notification permission there are no reminders, and the menu bar still shows it.
- **Known limits.** A meeting removed or shortened after a block's start can move the announcement into the past, and the block then gets no first announcement with the sound Hero, though the panel shows it. Its silent reminders and the menu bar's "due" come (`DuePlan.remindable`). A block moved later is announced again at its new time. Editing a due block that overlaps the running block can be refused with "in the way" before the start.
- **Known limits of a late start.** The block can end up to 59 s after its planned end, because the length is rounded up to a whole minute. If the clock was moved back, the start is raised to the latest entry, the offer reads the plan's moment, and its length can differ from what the start gives, though both end at the planned end. A shortened offer can show up to a minute late when work ended exactly at the plan's moment.

#### Start planned blocks

What card #187 builds, the owner's decisions of 12 Dec 2026. The rule is `AutoStart` in `DontBurnCore`, with `DuePlan` and `DayPlan`. The app side is `Apps/Mac/PlanStarts.swift`, `Presence.swift`, `AlertCenter+Start.swift`, `PlanStartLine.swift`, `Countdown+Plan.swift` and `SettingsView.swift`. A start at the plan's time counts as one of the user's own clicks, see the exception in rule 10 of `CLAUDE.md`. Everything above this section about a plan that "only asks" is what Ask does, and Ask is the default.

- **The setting "Start planned blocks"** is in Settings, General, in the section "When a planned block or break is due", as a picker with three values.
  - **Ask**, the default. Everything is as card #134 made it.
  - **When the block before ends.** A planned block or break that is due when a block or a break runs out starts then. With nothing running, nothing starts. Ending a block by hand is not running out.
  - **At their time.** Every planned item starts at its time, also with nothing running.
  - The note under the picker reads "Starts only what you planned, and never a block while you're away. Undo lasts 5 minutes." VoiceOver reads the picker by its name.
- **When an item starts.**
  - A block, while he is present, at the plan's moment: the planned start, the moment the block or break before runs out, or the end of a counted meeting that held it. So blocks that touch also touch in the entries.
  - A block, after time away, at his first input. A wake with no input, such as a dark wake, starts nothing. The app's launch counts as a return.
  - The length follows card #184's rule ([A late start after a pause](#a-late-start-after-a-pause)) at the real start, so the block ends at its planned end.
  - A return after the item's planned end starts nothing.
- **Presence.** He is away when any of these holds: he has been idle for the time-away threshold of card #59, even with the question about time away switched off; the screen is locked; the Mac sleeps. Idle is the system's time since the last input. Presence reads no key and no screen.
- **Never interrupted.** A running, paused or breaking block, and a break with nothing running, is never ended to start an item.
- **What holds a start.** The item is then offered as in Ask.
  - A counted meeting. The start comes when the meeting ends, and until then the panel shows the item as due, without saying why.
  - A workspace that is off, and a day off.
  - A project whose time is not tracked, which is not even offered.
- **Ending by hand.** When he ends a block by hand while the next item is due, nothing starts, and that item never starts by itself again, not even after a relaunch.
  - A step taken at or right after a block's run-out, such as +15, Pause or End pressed at 0:00, counts as after the run-out. The due item still starts, at the refresh after the step, with Undo offered.
  - A switch to another block right after the run-out keeps his block.
- **Planned breaks** start at their time even while he is away, and have no Undo.
- **Late time away.** Time away after a start is counted from the block's start at the earliest (`TimeAway`).
- **Undo.**
  - It exists for a block only, while that block still runs, for 5 minutes from its start, in the panel and in the notification.
  - It deletes every entry of the block and restores every field the start changed. The block goes back to planned and due. It also drops a waiting question about time away for that block.
  - Undo is kept in memory, so quitting drops it. A notification's Undo for a block that no longer runs answers "Nothing undone".
  - A block whose start was undone never starts by itself again. Its id is kept in the defaults as `planStarts.skipped` until its planned end, at most 64 ids. The same holds for items skipped by an end by hand.
- **The row in the panel.** At the top of the main page, above the question about time away when one waits, a row of two lines: "Started by the plan" over "10:00 to 12:00", with an Undo button at the right and a 1 pt line under it. It is about 52 pt high, drawn like the question's rows, and takes no keys. VoiceOver reads it as one button, "Started by the plan, 10:00 to 12:00. Undo". It shows for 5 minutes, and without the notification permission it is how he learns what started. Since card #207 "Plan adjusted for a meeting" can sit under it, see [Meetings in the panel](#meetings-in-the-panel).
- **The notification.** One per start, with the words from [Sounds and notifications](#sounds-and-notifications). Never an issue title, a meeting title or a note, and it never asks for the permission. No "is due" notification as well for an item that starts by itself, and no reminder, see [A due block comes again](#the-plan-in-the-panel).
- **Storage.** No schema change. The setting is kept in the app's own defaults as `plan.startPlanned`, read back with a size and value check, and a value the app does not know reads as Ask. With `-DontBurnSampleData`, both `plan.startPlanned` and `planStarts.skipped` stay in memory.
- **Phase 6.** The setting is per device, and the iPhone keeps Ask. If both devices start the same block before they sync, the rule of [Conflicts between devices](decisions.md#conflicts-between-devices) resolves it. Only the device that started a running block starts the next one when it runs out. No code does this yet.
- **When a part is missing.** With no plan, the setting does nothing. With notifications refused, items still start, and the panel says what started. With no calendar, no meeting holds a start.
- **Dev arguments.** `-DontBurnStartPlanned`, and the existing `-DontBurnSimulatedIdle`, `-DontBurnAwayMinutes` and `-DontBurnSamplePlan`, see [dev-setup.md](dev-setup.md#launch-arguments). `-DontBurnFixedTime` freezes the clock and gives no presence: the plan takes him as present since the launch, so a simulated idle or time away changes nothing there.
- **Known limits.**
  - Card #184 rounds a shortened length up to a whole minute, so a start at a return can end up to 59 s after the planned end, and the next touching block starts that much later.
  - With a setting other than Ask, the block-end and "is due" notifications of an item that may start are not handed to the system ahead of time (`Countdown+Plan.swift`). If the app is quit at that moment, neither shows.
  - Undo does not survive a quit, while the skipped ids do.
  - A block on that list is not reminded and not shown as due in the menu bar (card #188). The panel still shows it.

#### A late start after a pause

What card #184 builds, with the rule in `PlannedLength` in `DontBurnCore`. The owner's rule, 10 Dec, with the defaults he accepted.

- **When it applies.** A planned block starts strictly after its planned start and strictly before its planned end, after a pause of strictly more than 30 minutes (`PlannedLength.pauseLimit`, one constant, no setting). It then runs from the real start to its planned end, rounded up to a whole minute.
- **The pause** is measured from the end of the latest work or meeting entry, of any source, workspace or day, that began before the start. An entry still running, or one that runs across the start, means no pause, so a switch from a running block keeps the full length. A break entry, a break with nothing running, a paused block and a calendar meeting never added as an entry count as pause. A 45-minute lunch break shortens the block after it.
- **Every other start keeps the planned length** from the real start: on time, early, a pause of 30 minutes or less, a switch. A missed block, started at or after its planned end, keeps its full length too, and Today's form still offers Start now for it. Planned breaks keep their full length when started late.
- **The plan is kept.** `keptPlannedStart` and `keptPlannedMinutes` keep the plan as it was, so History compares against the original plan. No schema change.
- **One rule for offers and starts.** `TimerEngine.start(planned:at:)` reads it at the real start. `DuePlan` reads the last work with the plan and gives each offer its length, and `DuePlan.nextChange(after:)` refreshes the offer when the pause passes 30 minutes while a block is due, and each minute while a shortened block is due, but not while work is still open.
- **After the start** only +15, End and the running block's own edit change the length. There is no "full length" choice.
- **Unchanged.** The due notification promises no length, and its Start follows the rule. Today's timeline item shows the plan, not an offer.
- **VoiceOver** reads the full offer, such as "Start the planned Acme block until 16:20, 20 minutes of 30 minutes, ACM-412, due now, since 15:50".

### Nothing is running

- Title "Nothing running", and below it "Free until 11:30" when the calendar knows. Since card 128 it shows, see [Meetings in the panel](#meetings-in-the-panel).
- Since card #134, above those rows, the plan line: the due block, or else today's next planned one. See [The plan in the panel](#the-plan-in-the-panel).
- One row per workspace, in the order from Settings: the dot, the name, the default block length, the last issue, and a number key. A click or the number starts the block.
- "Custom block", ⌘N, opens a short form: workspace, length, rhythm, issue, and since card #177 a note.
- The needs-you strip when an agent is waiting, as while a block runs. Sessions need no block.
- Footer: "Today: 0:10 tracked".
- Under the screen's cap the workspaces, "Custom block", "Take a break" scroll, and the plan line stays in place. See [the panel fits the screen](#the-panel-fits-the-screen).
- On a day off, since card #131, a workspace that is off has its row hatched and outlined, with "Out of office all day" in place of its length, and the whole day off has its own page. See [Out of office](#out-of-office).

When the block ends, a sound plays, a notification appears and the panel returns to this view.

What phase 1 builds:

- Title "Nothing running". "Free until" came with card 128, and the Custom block form's note about a meeting too, see [Meetings in the panel](#meetings-in-the-panel).
- One row per active workspace in the order from Settings: the dot, the name and the default length, without the last issue. The first nine get the keys 1 to 9. The list scrolls with the rest of the page under the cap, see [the panel fits the screen](#the-panel-fits-the-screen), however many there are.
- A click or a number key starts a block at the workspace's default length and, since phase 2, with its default rhythm. Switch and the right-click menu start it the same way.
- "Custom block", ⌘N, opens a form with a Workspace picker, a Length picker and Start. The lengths are the fixed list Settings offers, preselected to the workspace's default, and again when the workspace changes. There is no typed length. The Issue row came with card 109 ([below](#issues-on-blocks-and-entries)). ⌘N works only with nothing running and at least one workspace.
- The form's Rhythm row came in phase 2: "None" and every preset by its name, without its minutes. It is preselected to the workspace's default, and again when the workspace changes. With no preset there is no Rhythm row. A long name in the Workspace or the Rhythm pop-up is cut off.
- The form's Project row came with card 81, right under Workspace and drawn like the Rhythm row: a muted label and a borderless pop-up as wide as its name. It offers "None" first, then the workspace's tracked projects that are not archived, in the order from Settings. It opens on None, and goes back to None when the workspace changes. A workspace with no such project has no Project row, and the form looks as before. A long name is cut off, so the panel never grows wider. The block names the chosen project, and so do its entries, including the work after a break in it. A project archived or untracked after it was chosen is dropped at Start, and the block starts with none. Only sync in phase 6 can do that while the form is open, and until Start the pop-up then shows a blank title, a known limit. The quick start rows, Switch and the right-click menu still start a block with no project. The command bar gets one from a typed issue key, since card #118 (see [Command bar](#command-bar)). This is the owner's decision on card 81. The list comes from `ProjectRoster.offered(in:)` in `DontBurnCore`.
- "Take a break", on the key B, under "Custom block" and drawn like it, outlined. It opens "Break for" and starts [a break with nothing running](#a-break-with-nothing-running). It shows only with a store.
- Footer "Today: h:mm tracked".
- No workspaces: the note "No workspaces yet", the "Take a break" row, because a break needs no workspace, and a "Settings…" button that opens Settings.
- When a block ends by itself, the panel returns to the list, and the sound and the notification from [Sounds and notifications](#sounds-and-notifications) announce it.

### Issues on blocks and entries

What card 109 builds: a block can start on an issue, and its entries carry it. The links sit on `IssueLink` in `SchemaV3`, so no schema changed. The rules live in `TimerEngine+Issue`, `IssueLinking`, `IssueChoices` and `Project.earlierIssues` in `DontBurnCore`, and the views in `Apps/Mac/BlockIssues.swift`.

- **The panel's second line.** While a block runs, the header has a second line at a fixed 36 pt. It shows the issue's key and its title, cut with "…", or a muted "Add an issue". It is one VoiceOver button, "Issue <key>, <title>", with the hint "Changes the block's issue". A click opens the picker. For a project whose time is not tracked the line shows only while an issue is stored. The buttons never move, and the panel stays 328 pt wide.
- **The picker** lists the issues of the project's sessions first, then the recent issues, each key once. Nothing appears in the panel by itself, and the app asks nothing about a session's issue. A session issue the tracker marked not found is never offered or preselected. Without a tracker and without a session issue it offers a typed key, "Type a key or paste an address", and the recent issues, or "No issues yet.".
- **The custom block form** has an Issue row after Project. It opens on the issue of the project's one waiting or working session. ⌘N does nothing while its issue page shows.
- **Changing the issue mid-block.** While working, the running work entry ends at now and a new one starts with the new issue. An entry under 60 s old is relabelled instead (`TimerEngine.relabelSeconds`). While paused or on a break, only the block changes, and the next work entry takes the new issue. A running break keeps its issue. Taking the issue off follows the same rule. A break takes the block's issue when it begins.
- **A project whose time is not tracked** is never offered an issue (`Issue.isOffered`, `Issue.linkable`, `IssueLinkError.notTimeTracked`). A stored issue stays visible and can only be opened or taken off.
- **A typed key,** or one a session reports, on a project with a tracker is saved as that tracker's issue without asking the tracker. Sending worklogs looks the key up first, since card #111.
- **Today's entry sheet** has an Issue row with the same picker. For a project whose time is not tracked it shows only while an issue is stored.
- **History and Today.** The tables put issue rows under their project, or under the workspace for an entry with no project, sorted by key and indented. Each row sums its entries. An issue whose only entries are breaks that do not count shows 0:00, as projects do.
- **The CSV file** has the columns `issue` (the key) and `issue title` after `project`, with the same formula guard as the other text.
- **The command bar** reads a Jira key after the length, since card #118, and starts the block on that issue and its project without asking the tracker. See [Command bar](#command-bar).

### Notes on blocks, breaks and entries

What card #177 builds. These are the owner's decisions on card #177, 10 Dec, see [decisions.md](decisions.md). A short note on anything on his day, such as "lunch" or "review the checkout PR". It is one line, with no checklist, and `TimeBlock.note` and `TimeEntry.note` already existed, so no schema changed. The rule is `String.savedNote` in `Notes.swift` in `DontBurnCore`: line breaks become spaces and the ends are trimmed. A note is personal, so it stays out of logs, Lock Screen notifications and card comments, like a meeting's title.

- **Where a note is written.**
  - The planned item form has one "Note" row, with the prompt "Add a note", for a block and for a break alike. It stands where a break had its "Name", so the text stays when the kind changes. A break's note is its name.
  - The custom block form has a "Note" row, the last one, so the rows above keep their places. It is drawn like the other rows, with the field at the right.
  - "Break for" has an optional note, see [A break with nothing running](#a-break-with-nothing-running).
  - The entry sheet's Note row is as before.
- **What a note does.** A block started with a note, from the custom block form or from the plan, keeps it, and each work entry it opens starts with it, as card #173 sets. The work entry after a break starts with the block's note again. A split by time away or a taken meeting continues the same entry (card #195): its new work part keeps the entry's own note, as edited or emptied, never the block's. The block's note is copied only at a start, a resume or a switch. A break started inside a running block takes the note given to "Break for". A note survives start, pause, switch and end.
- **Where a note shows.** On [Today's timeline](#the-timeline-in-today), in the day's list as the entry's Note column, in a past day, in the panel's header for a break with nothing running, and to VoiceOver everywhere. A long note never makes an item taller than its time: it is cut, and hover and VoiceOver give the whole note.
- **With no note,** nothing changes in how an item looks.
- **Time review** offers the notes of an issue's work and meeting entries as the worklog comment, see [Time review: the hours are yours to change](#time-review-the-hours-are-yours-to-change).
- **Out of scope.** A checklist of tasks. A note on a meeting from the calendar: its title stays its title, and the timeline draws no note on a meeting.
- **In the day's list,** a planned block's row shows the block's note by the same one-line rule (card #193). An entry's note is shown in its Note column, cut by the column.
- **Known limits, open on the Backlog.**
  - Card #194: in the day's list, an older note with several lines shows only its first line, VoiceOver reads its raw line break, and there is no hover. A note saved since card #177 is one line.
  - Card #196: at 601 pt, three lanes squeeze the meeting suggestions.

### A break with nothing running

A break of the length the owner needs, such as lunch, also when no block runs. This is the owner's decision on card 44. For lunch during a block, he ends the block first. The prototype draws neither this break nor "Break for".

- **Planned.** Since card #153 a break can also be planned on Today, see [Today: plan the whole day](#today-plan-the-whole-day). Its start in the panel is one click, and it is not stored as time.
- **Starting.** From the "Take a break" row in "Nothing running" or under "No workspaces yet", which opens "Break for", or from the "Take a break" submenu in the right-click menu. Both offer 5, 15, 30 and 60 min, and both need a store.
- **"Break for" and its note.** Since card #177, a Note field stands above the lengths, in an outlined row quieter than theirs, with the prompt "Add a note". It is optional, and nothing gives it the focus when the page opens, so the number keys work at once. A click in it does.
  - **Recent picks.** Under the field, up to three of the last notes used, newest first, as capsules with the note cut to fit. A pick fills the field, and the chosen one is outlined in ink. A click on the chosen pick empties the field. With no recent note, the row is left out. A note that is not empty and starts a break joins the picks, once, and a started planned break adds its name.
  - **Keys.** With the field not focused, 1 to 4 start a break of that length, Return or keypad Enter the preselected one, and Escape closes the panel. Other keys pass on, so Tab puts the focus in the field. With the field focused, digits and letters type, Return or keypad Enter starts the preselected length with the note, Escape leaves the field, and a second Escape closes the panel. While an input method composes text in the field, Return and Escape go to it. A key that acts does so once per press. The rule is `BreakLengthKey` in `DontBurnCore`.
  - **Emptied.** The note is emptied when the page opens, from its row, its button or B, and after each start.
  - **No note.** B opens "Break for", which has the Note field. Only "Break now", on its button or on B, for the break a focus rhythm makes due, starts at once with no note. The command bar, the right-click menu and `dontburn-hook run` start a break with no note too. A planned break carries its name.
  - **In a block.** The same page, opened with B while working, gives the break entry the note.
- **Not stored.** It is not a time entry, names no workspace and counts toward nothing, so Today and History stay as they are. It is left out of untracked time, as the [Menu bar item](#menu-bar-item) says.
- **The menu bar item** shows the cup and the time left as `m:ss`, as on a break in a block.
- **The panel** has a muted cup and "Break", or the break's note in its place, for a header, the countdown, "No block running" under it, the strip, which fills in the muted color as the break is used up, the four actions and the footer. Pause is disabled. End break ends it with no sound and returns to "Nothing running". +15 lengthens it and keeps its note, but a break never runs longer than a day from its start: past that, +15 is refused. A new break without a note replaces the note. Switch opens the start list, and choosing a workspace ends the break and starts that block. With no workspaces, Switch is disabled. There is no End block row.
- **The right-click menu** holds End break and Add 15 minutes, with no Pause and no End block.
- **Its note** shows in the panel's header in place of "Break", on one line and cut, with the whole note on hover. VoiceOver reads "Break, <note>". It is never in the menu bar or in a notification: the item shows the cup and the time, and the alert says "Break is over".
- **When it runs out,** the break-end alert plays its sound and shows "Break is over" and "Start a block when you're ready." The panel returns to "Nothing running", and nothing starts by itself, unless [Start planned blocks](#start-planned-blocks) starts a planned item. A break asks for the notification permission under the same rule as a block, see [Sounds and notifications](#sounds-and-notifications).
- **Starting a block** in any way ends the break first, with no sound.
- **Restarts.** It survives quitting the app. A break that ended while the app was quit plays no sound at launch.
- **Where it is kept.** The app's own defaults hold the latest break with nothing running, running or finished, as `break.idle.start` and `break.idle.end`, and the last length used as `break.lastMinutes`. Since card #177 they also hold the break's note as `break.idle.note`, removed when it has none, and the recent picks as `break.recentNotes`, a list of text. None of it is in SwiftData, so the data model did not change, and the notes stay on this Mac and are not synced. Under `-DontBurnSampleData` all of it stays in memory, and the defaults are never read or written. The picks then start as "Lunch" and "Walk".
- **Checked when read.** A stored break counts only when both values are dates, in order, at most a day long, started by now and ending at most a day after now. Anything else is dropped and removed from the defaults. Every time shown is capped, so no stored value can crash the app. A stored note counts as text only: anything else is no note, and text is made one line and cut to 200 characters. The picks are read back the same way, each checked, with empty and repeated ones dropped and the first three kept.
- **A known limit.** If the clock moves back to between a finished break's start and its end, that break runs again until its end. A `ponytail:` comment in `IdleBreak.swift` names it.
- The rules live in `IdleBreak` and `QuickAction` in `DontBurnCore`.

### The question about time away

Built on card 59. When a block counted time away from the Mac as work, the app asks on the return what it was. Which time counts and what each answer does is in [features.md](features.md#rules-worth-fixing-early). The owner approved the look from the Designer's screenshots. The prototype does not draw it.

- **Nothing opens by itself.** The panel takes keys as soon as it opens, so it stays closed and the app stays behind. A notification asks, "Away for 25 min" and "Was it work? The answer waits in the panel.", with no sound. The question waits until he opens the panel.
- **Where.** At the top of the main page, above the workspace header, where he looks first. It waits while the block runs and after it ran out, above "Nothing running". It is not shown in Switch, "Break for" or the custom block form.
- **The look** follows the panel's pages, "Break for" and Switch. The title "Away for 25 min" at 15 pt semibold, with "Was it work?" under it, muted at 12 pt. Then four outlined rows, 44 pt high with 12 pt corners like "Custom block": Work · "nothing changes", Meeting · "becomes a meeting", Break · "becomes a break", Discard · "cut out like a pause". What an answer does stands muted at the row's end, where a page shows a key. A 1 pt line parts the question from the block, as the footer's line does. Under the screen's cap the four rows sit two by two, as tiles 44 pt tall, see [the panel fits the screen](#the-panel-fits-the-screen). The question stays in place above the scrolling part. The rows stay quieter than the four actions, so the countdown is still the largest thing.
- **No keys.** The rows take no keys, so P, B, +, S and E keep acting on the block. A click answers.
- **VoiceOver** reads the title as a heading, "Away for 25 minutes. Was it work?", and each row as one button, such as "Discard, cut out like a pause", so the answer Break is not read like the action Break.
- **After an answer** the question goes and the panel shrinks back. The menu bar label, Today's total and the alerts follow at once, and after Discard the block-end and 5-minute alerts follow the new end. Today's total can lose a minute after Meeting or Break, because each entry is rounded down on its own.
- **Without an answer.** Every action on the timer that succeeds, except +15, drops the question, and the time counts as worked: Pause, Break, a planned break, Switch, End block, a start and ending a break with nothing running. So do a quit and switching the question off. Edits in the window leave it waiting, and an answer after an edit finds the entry again or changes nothing. When the block runs out at its planned end first, the question stays.
- **One question.** A second time away before the answer widens it, from the first start to the latest return, and replaces the notification.
- **Noticing.** `AwayWatcher` reads the seconds since the last input of any kind, with `CGEventSource.secondsSinceLastEventType`, behind the `IdleTimeReading` protocol. It reads no event, so it needs no permission, and no prompt came. While working it reads about once per threshold, and every second once he is away, so the return is found within a second. A changed threshold reads again at once. Watching stops at the block's end, but a time away already under way is followed to the return. Sleep and wake come from `NSWorkspace`.
- **The notification** is posted only when notifications are allowed, and it never asks for the permission. Without it the question still waits in the panel. Its id is `<bundle id>.away`. It is withdrawn when the question is answered or dropped, on quit, and at launch, which covers a crash. After an update, the removal at launch can miss one the version before left (see [the known limit after an update](#sounds-and-notifications)).
- **Settings → General** has a section "When you're away from the Mac", after the four alert sections: a switch "Ask what the time away was", on by default, and a stepper "After 10 min without input", from 1 to 60. While the switch is off the stepper is disabled and its words dim, nothing is watched, and time away counts as worked. VoiceOver reads them as "Ask what the time away was" and "Minutes without input before it asks", with the number as its value. Both are kept in the app's own defaults as `away.ask` and `away.thresholdMinutes`. A stored threshold outside 1 to 60 becomes 10. Under `-DontBurnSampleData` both stay in memory.
- **In memory only.** The question is never stored, so the data model did not change.
- **Quiet on a day off.** While the whole day is off, time away is not watched and nothing is asked, as with nothing running. This is the owner's decision on card #131, see [Out of office](#out-of-office).
- **Known limits.** Answering Break after a planned break ran out while he was away leaves two break entries side by side, which the rhythm counts as two rounds. By the owner's decision, a sleep that begins with 3 minutes of the block left asks about the whole time, such as "Away for 1 h 03", while the same time without a sleep asks nothing, because watching stops at the block's end.
- The rules live in `TimeAway` and `TimerEngine` in `DontBurnCore`. The watcher and the settings are in `Apps/Mac/AwayWatcher.swift`, the question and its view in `Apps/Mac/AwayQuestion.swift`.
- **Settings → General** has a section "Commands from outside", after "When you're away from the Mac", and after "Start at login" where that shows, built on card #139: a switch "Commands from outside", off by default, with a note under it: "Lets an assistant start a block or a break with a terminal command. Each command shows a notification of what it did." The switch is kept in the app's own defaults as `outsideCommands.on`. With the sample data it lives in memory and is off at every launch.
  - **While it is on,** the section shows a text for the owner's assistants, with Copy ("Copy the text for your assistant"). It says which commands to run and holds this Mac's path to the hook tool, so the section warns to keep it out of shared files. The Dev build adds `--target dev` to it. When the tool's path cannot be named, as for a translocated copy, the text is left out.
  - **The permission.** Turning the switch on asks macOS for notifications, only when it was never answered. Without the permission a command still acts, and the terminal prints the result.
  - **While it is off,** `run` and `status` are refused with "Commands from outside are off. Switch them on in the app's Settings, General."
  - **Each command** the app takes shows a notification, such as "Started Acme for 2 h", with "A command from outside the app did this." There is no Undo, by the owner's decision on card #139: a mistake is fixed in the panel or in Today. See [Command bar](#command-bar) for what a command may say.

## Expanded panel on the Mac

Decided: the Mac gets one wide panel, the iPhone gets pages.

⌘E widens the panel to about 780 pt, and it stays wide until it is collapsed. The expand button in the compact panel's header does the same. Two columns:

- **Left, 320 pt.** The compact panel's header, countdown, strip and four actions. Below them "Today": the day as a short list of blocks and meetings with their start times and lengths. Since card 128 it lists what is not over, see [Meetings in the panel](#meetings-in-the-panel). Since card #134 planned blocks are among them, see [The plan in the panel](#the-plan-in-the-panel).
- **Right.** "Sessions": every agent session on this Mac, the same whether a block runs, is paused or nothing runs. A session belongs to the project whose folder it runs in, and through it to a workspace. Filter chips (All 5, Acme 3, Globex 1, Personal 1), plus "Other" when a session is in no project's folder. Then the sessions in three groups:
  - **Needs you:** the project, or the folder's name when it has no project, the session title, "Claude (acme) in iTerm2", a Focus button and ⌘1.
  - **Working:** the same row with ⌘2, ⌘3.
  - **Idle:** the same row with the time since the last activity. Only the row's tile is dimmed, as the prototype draws it.
- **Footer.** Today's totals per workspace, "Log time", and "Open window ⌘O". "Log time" comes with time review in phase 4.

A session of a project whose time is not tracked is listed like any other, and nothing in its row offers to start a block. With no sessions the column says so in one line. Without the hook it says so and links to Settings, Sessions.

⌘1 to ⌘9 jump straight to a session while the wide panel is open. A session's state shows as a small dot on its icon: amber for waiting, green for working, grey for idle.

**Which group a session is in:**

- **Needs you:** a permission prompt waits for the user. Since card 53 the wait ends once the allowed tool has run, with its `PostToolUse`, or its `PostToolUseFailure` when it failed, and only from the agent that asked: a tool end with another `agent_id`, such as a background subagent's, leaves it waiting. Outside a wait a tool end changes nothing, adds no session and does not count as activity. After a deny, `claude` asks "What should Claude do instead?" and sends no event, so the session stays here until the next instruction (`UserPromptSubmit`) or its end. This is the owner's decision on card 53. In a real test no `idle_prompt` came in 7 minutes after a deny. If one ever comes, it ends the wait as a finished turn, with the finished alert.
- **Working:** a turn runs, or the turn stopped while a subagent, a workflow or a teammate it waits for still runs. A background shell does not count. A turn that stopped still reads working for 3 s, so a turn that wakes right after does not flicker. After an Esc no event comes, so the session stays here until its next event.
- **Idle:** the session started and no turn ran yet, or its last turn ended, with a `Stop`, or with Claude Code's `idle_prompt` notification while it was working or waiting. That notification does not count as activity, so the time since the last activity stays right.
- **One waiting agent per session.** When two agents of one session ask at once, the first one's tool end clears the wait until the second prompt's `permission_prompt` raises it again. A known limit, accepted on card 53.
- A session that ended is left out, and so is one whose `claude` process is gone, which the app checks whenever it looks. A resumed session can be open in two tabs, so the end of the older one changes nothing. A `SessionEnd` with the reason `clear` or `resume` ends nothing: the `SessionStart` that follows from the same process gives the row its new id in place, so one tab keeps one row.
- A session keeps the folder, profile, terminal and tab of its process's first event, and takes new ones when it is resumed in another process. Its project is found through [the folder rule](#projects-from-phase-3) each time it is read. An empty or relative folder has none, so the session goes under "Other".

The rules live in `SessionStore` and `HookEvent` in `DontBurnCore`.

What card 50 builds: the wide panel with its session column. The session title and "Log time" are not built yet. The "Today" list came with card 128. Focus came with cards 51 and 52, and ⌘1 to ⌘9 with card 54, below. The needs-you strip came with card 53, in the [compact panel](#a-block-is-running) only, because the column lists the waiting sessions.

- **Widening.** ⌘E, with ⌘ alone, widens the open panel and collapses it again, on every page, Switch, "Break for" and the custom block form included. The header's button does the same where the header has one: on the running block, on a break and in "Nothing running". VoiceOver reads it as "Expand the panel" or "Collapse the panel". The same panel widens, and no window is added. It stays wide across closing and reopening, in memory only, so the app starts with it compact after a restart.
- **Size.** 780 pt wide: the timer's column 320 pt, the sessions' 460 pt. The timer sets the height, at least 500 pt, so the panel does not jump as sessions come and go, and a longer list scrolls. The 500 pt gives way to the cap of [the panel fits the screen](#the-panel-fits-the-screen): on a small screen the panel is shorter, and the left column fits as that section says.
- **The left column** is the compact panel without its footer, with the same pages and keys, and the question about time away above them.
- **The footer** holds today's tracked time per workspace, in the order from Settings, with 0:00 for an active workspace that has none, and "Open window ⌘O", which closes the panel and opens the window. More workspaces than fit scroll sideways. Without a store it holds only the button.
- **The chips.** All, then one per workspace with a session, in the order from Settings, then Other when a session is in no project, each with its count. A workspace [without a name](#settings) reads "Unnamed". When the chosen chip's last session leaves, All is chosen. Chips that do not fit stand closer together, and then scroll sideways.
- **A row** shows a tile, the project's name, or the folder's name for a session in no project or in a project [without a name](#settings), and below it the profile and the terminal. The tile is the terminal icon on the workspace's color, or on a neutral tile for a session in no project, with the state's dot at its corner. The profile folder `.claude-acme` reads "Claude (acme) in iTerm2", and the default profile, `.claude`, reads "Claude in iTerm2". Any other folder keeps its whole name, such as "Claude (acme-claude) in iTerm2". Without a known terminal it is "Claude (acme)" alone. The known terminals are Terminal, iTerm2, VS Code and Cursor. Settings, Sessions keeps showing the folders' names. A session's issue is a third line, which card 108 adds below.
- **The idle time** stands at the end of an idle row, rounded down: "less than 1 min", then minutes, hours and days, such as "12 min", "3 h" and "2 d".
- **The order inside a group.** Needs you and Working list the oldest session first, so rows never swap as their events come in. Idle starts with the session that was active last.
- **Renewing.** The column follows each event and looks again once a second, so a stopped turn turns idle, the idle times count up, and a session whose process is gone leaves. Nothing runs while the panel is closed or compact. The sessions' projects are looked up when the column appears and with each event, so a project or a folder changed in Settings counts the next time the panel appears, or with the next event.
- **No sessions.** "No sessions on this Mac." When no profile has the hook: "The hook is not installed, so no session shows here.", with an "Open Settings, Sessions" button that opens Settings on that tab. To tell the two apart, the app reads each profile's hook, read-only as [Settings, Sessions](#sessions) does, when the wide panel appears with no session, once each time. This is the owner's answer on card 50. A session that showed since proves a hook, so when it leaves the column says "No sessions on this Mac." A [stale hook](#sessions) counts as not installed here, so the column reads "The hook is not installed…" when only stale hooks are found. This is the owner's decision on card 74, 2 Dec.
- **A known limit.** A hook installed only in a project's own `.claude/settings.json`, as in a scratch project, is not seen. Its sessions show, but once the panel is reopened with none, the column reads "The hook is not installed…", because the reason comes from the profiles only. This is as designed.
- **When a part is missing.** Without a bundle identifier, or with a hook channel that cannot be opened, there are no sessions, and the column says one of the two lines above. Without the store or the local store, every session is under Other. The compact panel works as before.
- **VoiceOver** reads each column as a whole, each row as one element and each group's name as a heading. The chosen chip reads as selected.
- The list's rules live in `SessionList` in `DontBurnCore`, and the column in `Apps/Mac/SessionColumn.swift` and `Apps/Mac/SessionColumnView.swift`.

What card 51 builds: Focus for sessions in Terminal and iTerm2. VS Code and Cursor came with card 52, after it.

- **The button.** Every Terminal and iTerm2 row has a Focus button before the idle time, in every group, in the prototype's strong style (`m-btn go`). This is the owner's decision on card 51. A row gets none when its terminal is not one of the four known ones, when the hook sent no valid handle, when the session runs inside tmux or GNU screen (card 89), or when macOS refused the app control of its terminal.
- **Pressing it** brings the session's exact tab forward, un-minimizing or unhiding its window and moving to its Space, and then closes the panel. One Focus runs at a time, and while it runs every Focus button is disabled. VoiceOver reads the row as one element. Its Focus action is offered only on a row with the button, and only while no Focus runs, so VoiceOver never offers a Focus that does nothing.
- **How it finds the tab.** The menu bar app sends the Apple events itself. iTerm2 is reached by the session's unique ID. Terminal is reached by the tab's tty, and only while the session's `claude` process still holds it, which the app checks before every script. The handle goes in only as a parameter of the Apple event, never into the script's text.
- **Terminal's second jump.** Activating Terminal brings forward the window that was in front when it was last active, and macOS moves to that window's Space first. So after the script the app waits up to 1 s for a Space change. When one comes, and a Terminal window is on screen that was not on screen before the first script, it checks the tty again and runs the script once more, which moves on to the tab's Space. Only the window number, its owner and its layer are read, nothing of its content. With another Terminal window in full screen on another Space, the screen then jumps twice. Otherwise the second step is skipped, with the log line "not its own Space change", and the Focus ends with the first script's outcome. Without a Space change, Terminal's panel closes only after the full second, though the tab is already in front. A panel the user opened again during the wait stays open.
- **The notes.** A note replaces the profile and terminal under the name, in the warn color, on up to two lines. "This session's tab is gone." shows for 3 s, and then the row leaves. With the panel closed it leaves at once. Its next event brings it back. "Terminal didn't answer. A dialog may be open." shows for error −1712, until the panel is shown again. Any other error reads "Terminal could not be brought forward." Each names its own terminal.
- **Permission.** macOS asks for Automation at the first Focus for each terminal, never at launch, with the reason "Focus brings the tab that holds an agent session to the front." The column and Settings only read the answer, when they appear. When it is denied, that terminal's rows have no Focus, and [Settings, Sessions](#sessions) says how to allow it. The other terminal still works.
- **Nothing is sent** while the screen is locked, and the lock is read before every Apple event, the second script too, or with the sample data, whose Terminal and iTerm2 rows show Focus with made-up handles.
- **Known limits.** A Space switched by hand during Terminal's 1 s wait stays where the user went. The exception is a switch to a Space that shows a Terminal window that was not on screen before, including the other full-screen Terminal window itself. The second script then runs, and the screen moves on to the tab's Space. A switch that comes before macOS's own move counts as that move, so the second step is skipped and the screen can end on the other full-screen window. When the screen locks during the wait, the second script is not sent, and the Focus reports "not sent" although the first script already brought the tab forward. A panel the Focus was pressed from then stays open. No other tab is selected in any of these cases. A session inside tmux or GNU screen has no Focus, since card 89, because its handle would be wrong. Its tty is the multiplexer's own, which no tab holds. Its terminal and its iTerm2 tab are the ones the multiplexer's server started in, so they can name another tab, or even another app. The hook sends only whether `TMUX` or `STY` is set, even to an empty value, and never their values. Its row's terminal label comes from the same place, so it can name the terminal where the server started. A shell inside tmux that unsets `TMUX` reads as outside, and keeps Focus. zellij is not covered.
- **The log** has one line per press, "Focus in <terminal>: <outcome>", in the `focus` category, with the terminal's name and the outcome only.
- The handle's rules, `FocusHandle`, `AutomationPermission` and `FocusOutcome`, live in `FocusHandle.swift` in `DontBurnCore`. The adapters are in `Apps/Mac/TerminalFocus.swift`. How each case did is in [terminal-focus.md](../spikes/terminal-focus.md#card-51-focus-from-the-menu-bar-app).

What card 52 builds: Focus for sessions in VS Code's and Cursor's integrated terminal. Neither editor has AppleScript or names a tab, so Focus brings a window forward, never the terminal inside it.

- **The button.** Every VS Code and Cursor row has the same Focus button, in every group. A remote or container session names no editor, so its row has none, as for any unknown terminal. A session inside tmux or GNU screen has none either, as in Terminal and iTerm2. This is the owner's answer to [question 9](../spikes/phase-0.md#open-questions-for-the-owner).
- **The folder rule.** The app sends the editor the session's folder only when all of these hold, and the owner chose it on card 52 ([question 7](../spikes/phase-0.md#open-questions-for-the-owner)):
  - the folder came from the `SessionStart` the session's `claude` process began with;
  - it is absolute, with no NUL and no empty, `.` or `..` part;
  - it holds a `.git` that is a real directory.

  Everything else only brings the editor forward: a worktree or a submodule, whose `.git` is a file, a `.git` symlink, a subfolder, a missing folder, and a session the app first saw through another event. The app never looks at a parent folder. The rule is read when Focus is pressed.
- **Pressing it, with the folder.** The app first checks that the editor runs. Then it hands the folder to the running editor through LaunchServices, the same open as `open -b <bundle id> <folder>`, without adding it to Recent Items and without a dialog. The editor brings forward the window that has exactly that folder open, restoring it when it is minimized and moving to its Space.
- **Pressing it, without the folder.** The app activates the editor's process alone. The editor comes forward with its last active window, which is not always the session's. No reopen event is sent, so no new window opens.
- **One press, one command.** No retry, no wait and no timer. One Focus runs at a time, and the panel closes after a Focus that worked, as for the terminals.
- **The note.** An editor that is not running is sent nothing, so it is never started. The row says "VS Code is not running." or "Cursor is not running." in the note style above, until the panel is shown again.
- **No permission.** No Apple event goes to an editor, so macOS asks nothing, and [Settings, Sessions](#sessions) has no Allow button for them.
- **Nothing is sent** while the screen is locked, or with the sample data, whose VS Code and Cursor rows show Focus.
- **Known limits.**
  - A repository folder that no window has open under exactly that path gets a second window. With VS Code's `window.openFoldersInNewWindow` set to `"off"`, it replaces the folder of the last active window instead. That happens for a window open on a folder above the repository, for a multi-root workspace, and for `claude` started after a `cd` into another repository. It may happen for a window opened through a symlinked path, because the hook's folder has its symlinks resolved. That was not measured.
  - An editor that quits in the milliseconds between the check and the open is started again by LaunchServices. A `ponytail:` comment in the code marks it.
- **The log** has one line per press that names the route, "Focus in VS Code opens the session's folder" or "Focus in VS Code brings the editor forward only", before the outcome line. Neither holds a path.
- The rule is `AgentSession.editorFolder(isDirectory:)` with `FolderPath.isDirectory`, which does not follow a symlink, in `DontBurnCore`. A saved session keeps `folderIsFromSessionStart` in `Sessions.json`, an optional field, so an older file still decodes, as not sure. The handle is `FocusHandle.editor`, and the adapter is `EditorWindowFocus` in `Apps/Mac/TerminalFocus.swift`. How each case did is in [editor-focus.md](../spikes/editor-focus.md#card-52-focus-from-the-menu-bar-app).

What card 54 builds: ⌘1 to ⌘9 in the wide panel. The [session switcher](#session-switcher) came with it.

- **The keys.** ⌘1 to ⌘9, with ⌘ alone, focus the rows listed under the chosen chip, in their order, so ⌘1 is the first row of Needs you when a session waits. They work only while the panel is wide. A held key acts once.
- **The key caps.** Every row up to the ninth shows its ⌘n at its end, after Focus and the idle time, in the panel's key style. Its digits are all one width, so the Focus buttons line up. A row without Focus has its number too.
- **Nothing happens** for a row without Focus, for a number past the last row, and while another Focus runs, as for the buttons.
- **A known limit.** On a keyboard layout whose digits need ⇧, ⌘1 to ⌘9 do nothing.
- The rules live in `SessionList.key(of:)` and `SessionList.focusableRow(onKey:)` in `DontBurnCore`, and the keys in `Apps/Mac/StatusItemController.swift`.

What card 108 builds: a session's issue on its row, and the picker. Where the issue comes from is card 106's rule, and the tracker side is under [Settings, Trackers](#trackers).

- **The row's third line** is the issue: its key, its title, and a mark, "set by the agent", "set by you" or "not found". A row with no issue has no third line. This is the owner's decision at intake.
- **The click.** A click on the row's text opens the picker. ⌥⌘1 to ⌥⌘9 open the picker of row n in the wide panel, counted as ⌘1 to ⌘9 are. ⌘⇧3 to ⌘⇧5 were not used, because macOS keeps them for screenshots.
- **The picker, with nothing typed,** lists the current issue's actions, Open and Take off, then "Earlier in this session", then "Assigned to me" when the project's tracker can list them. Open shows only for an https address.
- **The picker, with text typed,** lists a "Use <key>" line for the key, `#n` or https address the text names, then the earlier and assigned issues that match, then "Found in <tracker>" when the tracker can search. An issue shows once, so a typed key that is also listed shows only as its Use line.
- **Keys in the picker.** ↑ and ↓ move, Return chooses, Escape closes only the picker, and Back returns to the list. The timer's keys never fire while typing. Since card #204 they work in every picker sheet (Settings, the Today prompt, Time review's "Choose an issue", and the entry and block forms), because the key monitor matches each key against the picker's own window.
- **A slow or failing tracker** shows Loading…, Searching… or its error in its own part. The rest of the picker shows at once, and the panel is never blocked.
- **The owner's issue stays** until he changes it, the agent reports another, or the conversation is cleared. When the agent reports a different issue than the owner's, only the mark changes.
- **Lookups.** The app looks up a session's issue in the project's tracker only while the wide panel shows. It asks again after a new report or a choice, and when the panel shows again. Only a report the session itself took, with the same process ID, starts a lookup. A failed or silent tracker never marks an issue "not found".
- **Keychain reads.** The session column keeps one tracker per account and scope for the app's run, and sign-ins stay in memory once read. Without any action by the owner, the app reads an account's sign-in at most once per run, at the first lookup while the wide panel shows. After a denial only the owner's actions read it again: opening a picker, Test, "Add account", opening the project's list, or a relaunch. A Keychain item changed outside the app is seen after a relaunch. Opening Proposed or Time review is the owner's action too, and it reads an account's sign-in at most once per opening, for the issue titles ([below](#proposed)). A sign-in already in memory, such as one the session column read, is reused with no prompt. The tracker is made once per account and scope, but a second scope reads the sign-in from memory. The prompt's reason is the existing line under the account in Settings, Trackers. The window reads no sign-in to draw. Its sidebar, Time review, Proposed and the workspace form know whether a tracker keeps time from its kind, so redraws, saves and a block or a break ending read nothing. Its reads are the owner's actions: Send in Time review, which reads each account once and not once per row, and opening a picker.
- **When a part is missing.** Without a tracker on the session's project, the picker offers the earlier issues and the typed key only. Without sessions nothing changes.
- **VoiceOver.** The row stays one element, and the issue is in what it reads. Its actions are Focus, Choose an issue, Open and Take off. Open shows only for an https address.
- **Open** goes to the default browser, and only for an https address (`Issue.browserAddress`).
- Issues are saved only in `Sessions.json`, never synced. The picker's rules live in `IssuePicker.swift` in `DontBurnCore`, and the trackers in `Apps/Mac/SessionTrackers.swift`.

## Pages on the iPhone

The phone keeps the panel small and shows one thing at a time. A bar at the bottom switches between four pages: Now, Today, History and Log. Settings is a sheet behind an icon at the top right. Sessions are not on the phone, because the terminals live on the Mac. The prototype also draws three of them, Now, Today and Log, at Mac size for comparison. On the Mac they are not built. What is and is not on the iPhone is decided in [decisions.md](decisions.md#phase-6-sync-the-iphone-app-and-live-activity).

- **Now, running:** the workspace dot, the workspace and the issue, the countdown, "left of 2:00, break in 19 min", the rhythm strip, and the four actions Pause, Break, +15 min and Switch. A line at the bottom says when it last synced and what is next, such as "Synced 9:35 · Next: Globex at 13:00".
- **Now, nothing running:** "Nothing running" with the day's tracked time, "Planned now" with the planned block that is due and a Start button, and "Quick start" rows for each workspace with its default length.
- **Now, in any state:** a quiet line "Offline. Changes sync when you're back online." shows while there is no network. On a new iPhone, "Loading your data from iCloud" shows until the data arrives. While iOS's notification question is open after the first block started in the app, one line under the four actions of the running block says "Allow notifications for blocks and breaks". It goes away when the question is answered, and never shows after a refusal, as on the Mac panel ([Sounds and notifications](#sounds-and-notifications)).
- **Today:** the tracked time and the number of meetings, then the day as a list: blocks, taken meetings, planned blocks and planned breaks, with free time between items ("30 min free"). Planned breaks are blocks of kind break and sync with the plan, and are listed like planned blocks. One tap starts a planned block, or a planned break that is due, as on the Mac. Planning stays on the Mac.
- **History:** Day, Week and Month. The Mac's History has Week and Month only, since card #174, because its days show in Today. The week is in columns by workspace, with totals per workspace and the hint "Tap a day for its plan against what happened". Entries are added, edited and deleted as in the Mac's list.
- **Log:** the day's tracked time, and its hours by issue with rounded and tracked time. It is read only, with the note "Worklogs are sent to the tracker from your Mac." There is no Send button.
- **Settings sheet**, closed with Done:
  - **iCloud:** the rows Sync (On or Off) and Last synced, such as "Last synced 9:35". When iCloud is signed out or full, this is the only place that says so. Signed out, the footer reads "Sign in to iCloud in the Settings app to sync with your Mac. Until then, your data stays on this iPhone." Nothing is shown anywhere else.
  - **This iPhone:** "Alerts on this iPhone" with its choice (Only for blocks started here, Always, Never) on a second line, Time Sensitive alerts, and Live Activity on or off. These are not synced. Switching Alerts to Always asks for the notification permission, and the footer says "With Always, this iPhone alerts you for blocks started on your Mac too, so the app asks for notifications." With Never the app never asks.
  - **Synced:** workspaces (name, color, default length, rhythm, rounding, breaks, working hours), projects (name, time tracking, tracker and scope, with no folders; the iPhone never talks to a tracker, and how its Settings edits a project's tracker and scope is card #166's), focus presets and the day's working hours, all edited here and synced. The rows show counts and values: Workspaces 3, Projects 4, Focus presets 2, Tracker accounts 2, Working hours 9:00 to 17:00. Tracker accounts are a list only: accounts sync, tokens do not.
  - Proposed time, sessions, hooks, calendars, shortcuts, the command bar, outside commands and launch at login stay on the Mac.

### Live Activity

Shown while a block runs, on the Lock Screen and in the Dynamic Island.

- **Lock Screen:** the workspace, the issue, the countdown, the rhythm strip, and Pause and Break.
- **Dynamic Island:** compact, the workspace dot and the countdown. Held open, the same as the Lock Screen.
- **During a break:** the break's countdown and End break.
- **How it works.** The buttons run App Intents, so the app is not opened. The countdown runs by itself, because iOS gets the block's end time. It starts when a block starts on the iPhone, in the app, through Siri or from a notification action, or when the app opens while a block runs. A block that reaches the iPhone through sync never starts one from the background. A block ended or changed on the Mac updates or ends it when the iPhone gets the change. Until then the countdown runs to the planned end, and the card grays out when it goes stale. A block longer than 8 hours ends the Live Activity, which is Apple's limit, and the block runs on. Push-to-start is not in phase 6. The Apple Watch has no app of its own, and the Live Activity shows in its Smart Stack.
- **StandBy.** While a block runs, a small dot with the countdown sits at the top. A tap opens the Live Activity full screen in its Lock Screen layout, with no background and large digits. At night StandBy tints it red, so contrast is checked there. Pause and Break should work in StandBy, which the first card on a real iPhone checks. The StandBy widget is phase 7, with the home screen widgets.

### Notifications on the iPhone

Each device schedules its own visible notifications, and there is no server. When the app asks for the permission is in [decisions.md](decisions.md#the-iphone-app). Sounds need a license that fits MIT, as [../../rules/safety-and-privacy.md](../../rules/safety-and-privacy.md) says. The Mac's sounds are not on the iPhone, so the app bundles similar short sounds or uses the system sound. Needs-you alerts for sessions stay on the Mac.

| Notification | When | Actions | Level |
|---|---|---|---|
| Block ends in 5 min | 5 min before the end | +15 min, End block | Normal |
| Block end | At the end | +15 min, Break, End block | Time Sensitive |
| End of a focus interval | At its end | Break, Skip | Normal |
| Break end | At its end | Back to work | Time Sensitive |
| A planned block is due | At its start, then every 10 minutes (Mac only, card #188) | Start, Skip | Normal |
| Two blocks after sync | When the app resolves the conflict | Keep the first | Quiet, no sound |

- **The texts:** "Acme block ended · 2:00 done. Take a break or add 15 min." "Acme block ends in 5 min · Wrap up ACM-412, or add 15 min." "Acme ended at 9:10 · Globex started on this iPhone then. Open to keep Acme instead."
- **Time Sensitive** passes Focus and the notification summary, and the user can turn it off. It needs the Time Sensitive Notifications capability. Which device rings is set by "Alerts on this iPhone", as the Settings sheet says above.
- **Who rings.** A block started on the iPhone rings only on the iPhone, and the Mac rings only for blocks started on the Mac, from card #168. See [decisions.md](decisions.md#the-iphone-app).
- **The due alert** "A planned block is due": under the default, Only for blocks started here, only the Mac shows it, as today (card #134). With Always the iPhone shows it too. It skips days off and projects whose time is not tracked, reads no calendar, and so can ring during a meeting. With Never the iPhone shows nothing. The repeats of card #188 and Skip are the Mac's only. The notice "Two blocks after sync" shows on both devices under the default and Always.

### Sync notices

- **Two blocks after sync.** Both devices show a quiet notice with "Keep the first". One tap keeps the first block running (Acme) and the later one (Globex) goes away. The exact data steps are card #160's. On the iPhone it is the quiet notification above. The rule is in [decisions.md](decisions.md#conflicts-between-devices).
- **Offline, loading, signed out and full:** the quiet lines and the Settings text described under the pages above.

## Quick functions

Three ways to act without opening the panel.

### Command bar

Opened with ⌥ Space from anywhere. About 580 pt wide, one text field, results below.

- Typing `ac 2h 412` offers "Start Acme for 2 h" with the issue `ACM-412`. Return starts it. ⌘ Return starts it without an issue. This is the owner's decision on card #118.
- Other things to type: `globex 1h`, `break 10`, `+15`, `end`, `focus web`, `log`.
- With the field empty, only 1 to 3 act at once: they start the quick start presets. Pause, break, end and focus are typed and taken with Return, such as `p` and Return, so a command or a workspace that begins with one of those letters can be typed too. This is the owner's decision on card 61.
- Since card #134, with the field empty and a planned block due, that block is the one selected row, and `next` offers the due or next planned block. See [The plan in the panel](#the-plan-in-the-panel).
- A day off can be taken from here too, with no calendar involved: `off` for every workspace, `off globex` for one, today only. The same words take it back. Since card #131.

How the command bar behaves today, since card 61:

- **Opening.** The global shortcut opens it from any app, and a second press closes it. The shortcut is ⌥ Space until it is changed in [Settings → Shortcuts](#shortcuts-1). "Open the command bar" in the right-click menu opens it too, once the menu has closed. It opens with an empty field, centred on the screen with the mouse and its top a fifth of the way down.
- **The look.** A borderless panel 580 pt wide with 16 pt corners: a magnifying glass and one field, "Type a workspace or a command", at 20 pt. Under it the results, one row 54 pt high each, then the footer. The bar grows downwards as the results change. It follows the app's appearance, so `-DontBurnAppearance` reaches it.
- **Focus.** It takes the keys at once without bringing the app forward, so the first letters typed after the shortcut reach the field, and the keys go back to the app in front when it closes. Opening it closes the compact panel and the session switcher, and opening either closes it.
- **A row** shows an icon, the workspace's dot for a start, and what it does: "Start Acme for 2 h", "Pause", "Resume", "Break for 15 min", "Break now, 5 min", "End break", "Add 15 minutes" or "End block". The timer's commands come first, then the workspaces. The selected row has the sunken background and ↵. A start with an issue shows the key alone on its small line, with no title, because the bar makes no lookup: "Start Acme for 2 h" over `ACM-412`. The row after it is "Start Acme for 2 h without an issue", with ⌘↵. A refused row shows its reason on the small line and has no ↵. Rows stay 54 pt high, and VoiceOver reads the title and the small line. When nothing matches, one row says "No match". VoiceOver reads the field as "Command" and each row as one button.
- **Keys.** ↑ and ↓ move the selection, Return or keypad Enter takes it, and a click takes a row. ⌘ Return on a start with a key, accepted or refused, takes the next row, the same start without an issue and without a project. That row is refused only by the length. On any other row, ⌘ Return does what Return does. Escape closes the bar. With the field empty, 1 to 3 without ⌘, ⌃ or ⌥ start the first three active workspaces. Every other key types. A held key acts once. While an input method composes, every key is its own, Return and Escape included.
- **Typed commands.** `pause`, `resume`, `break`, `break 10`, `end` and `+15`, each matched by its beginning without regard to case. So a letter offers its command first, selected: `p` gives Pause, or Resume while paused, before Personal. A bare `+` offers +15 too.
- **Workspaces.** The active workspaces whose name begins with the typed name match, without regard to case, in the order from Settings: `ac 2h` offers "Start Acme for 2 h". Starts come in reading order: a workspace that the whole typed text names first, then the longest name, then the order from Settings within one reading. So with workspaces named Acme and Acme 2, `acme 2` offers Acme 2 at its default length before Acme for 2 minutes, and `acme 2 25` offers Acme 2 for 25 minutes first. These are the owner's decisions on card 61 and card #118.
- **Lengths.** `90`, `90m`, `90min`, `2h`, `1h30`, `1h30m` and `1:30`, and as two words only `1h 30m`, `1h 30` and `90 min`. A start without a length takes the workspace's default length, and every start, 1 to 3 included, takes the workspace's default rhythm. While a block runs, a start switches to that workspace.
- **Issue keys.** Jira only. The bar asks no tracker and sends no request.
  - A whole key such as `ACM-412`, typed in any case and stored in capitals, picks the workspace's one project that is tracked, not archived, has a Jira tracker account and whose scope equals the key's prefix, compared without regard to case. The length is optional: `ac ACM-412` takes the default length.
  - A bare number needs a length before it, and works only when the workspace has exactly one tracked Jira project. Its scope becomes the prefix, so `ac 2h 412` starts 2 h on ACM-412.
  - After an hours length, a bare number under 60 stays minutes, so `1h 30` is still 1 h 30 min. A number of 60 or more is the issue when the workspace has a tracked Jira project. For a low number, type the whole key: `ac 1h ACM-30`. A workspace without such a project reads as before.
  - With no tracked Jira project in any workspace, keys are not read at all, and `gl 1h GLX-88` says "No match".
  - The typed key is saved as the project's tracker's issue without a lookup, and the block gets that project. The bar still takes no typed project name. Trello's `#31` is not read.
  - Anything else is a muted row with its reason that starts nothing. These are the owner's decisions on card #118.
- **Breaks.** `b` or `break` does what Return does in "Break for": it starts the planned break that is due, otherwise a break of the last length used, and on a break it ends the break. `break 10` starts a break of that length. While paused both are refused. A typed length becomes the last length used only when it is one of the rows of "Break for", 5, 15, 30 or 60, as `break.lastMinutes`. This is the owner's decision on card 61.
- **Refusals.** A row the timer's state does not allow is muted, with its reason under it, and Return on it leaves the bar open: "Nothing is running.", "The block is paused. Resume first.", "Nothing is paused.", "A break is already running.", "No block is running.", "A break can't be longer than a day." for a break with nothing running, and "A block can't be longer than a day." for a start with a typed length over 24 hours, the owner's decision on card 61. For a key: "No tracked project of Acme uses ACMAPP.", "More than one project of Acme uses ACM.", "No tracked project of Acme uses Jira.", "More than one project of Acme uses Jira. Type the whole key." and "Choose a Jira project for Web shop under Tracker in Settings." An over-long length refuses both rows. A step that the timer refuses all the same says "This can't be done right now." The rules are the panel's.
- **A day off,** since card #131. These are the owner's decisions on card #131.
  - **Rows.** The whole word `off` offers "Take today off", for every workspace. `off` with the beginning of a workspace's name, such as `off gl`, offers "Take today off for Globex" for each active workspace that matches, without regard to case. These rows come before the commands. They take today off by hand, and the day ends at midnight.
  - **Taking it back.** When that day off exists, the same words offer "Take back today off", or "Take back today off for Globex". A workspace that is off all day for another reason has the row too, refused: "The day off comes from an Out of office entry. Change it in the calendar." While every workspace has today off, the workspace's row is refused with "Every workspace has today off. Type off alone to take it back."
  - **A start for a workspace that is off asks once.** Its row shows how, such as "Out of office all day" or "Out of office until 13:00", in place of the key, and its dot is outlined. Return selects it as asked, and the row then says "Out of office all day. Press Return again to start anyway." The second Return starts the block and marks the workspace's time off worked anyway, see [Out of office](#out-of-office). Typing, or closing the bar, drops the question, and a Return on another row takes that row. One of the keys 1 to 3 for such a workspace puts its name in the field and asks the same way, and starts nothing. Time off that only begins later today asks nothing.
- **Closing.** Escape, the shortcut, a click elsewhere and a command that succeeded close it.
- **The footer.** "You can also type" with chips: the first workspace's first word with `1h`, such as `acme 1h`, then `break 10`, `+15`, `pause` and `end`. Under it "Or press one key while the field is empty", the key 1–3 and "start a workspace". Without workspaces, the example chip and the second line are left out.
- **Without a store** there is no bar, no menu item and no shortcut.
- **The planned block,** since card #134. With the field empty and a block due, the one selected row reads "Start the planned Acme block for 30 min" over "ACM-412, due now, since 8:34", and Return starts it. After a long pause the row reads "Start the planned Acme block until 16:20, 0:20 of 0:30", see [A late start after a pause](#a-late-start-after-a-pause). `next`, matched by its beginning without regard to case, offers the due block, or else today's next one. The row comes from `BarCommand.planResults(for:plan:dayOff:)`, and its action is `BarAction.startPlanned`. A planned block of a workspace that is off asks "Start anyway" with a second Return, as any start does. These rows never come from outside: `dontburn-hook run` keeps its list, and `OutsideCommand.isAllowed` refuses `.startPlanned`.
- **Not yet:** `focus` and `log` come with their phases. A project's name is left out too: a block gets a project from a typed issue key, or by hand in [the custom block form](#nothing-is-running).
- **From outside the app,** since card #139. The hook tool's `run "<command>"` sends the text to the running app, and `status` asks what is running. Both are refused until the switch "Commands from outside" in Settings → General is on. It is off by default.
  - **The same parser.** The text goes through the bar's own `BarCommand.commands(for:in:)` and must give exactly one command: a block with an optional issue key, such as `acme 2h ACM-412`, `break` with or without a length, `+15`, `pause`, `resume` or `end`. During a break, `break` ends it. `focus`, `log` and the shortcuts' keys are not taken.
  - **A day off is not taken from outside.** `off` gives "No command matches", and a start of a workspace that is off now is refused: "Globex is out of office now. Start it in the app to work anyway.", or "all day" in place of "now" while it is off all day. The tool cannot confirm, and only the app asks. Time off that only begins later today does not refuse.
  - **Several commands or none are refused,** as `p` gives Pause and Personal, and the answer lists what it could mean for several, and gives the forms to send instead for none. A refusal of the timer, such as "Nothing is running.", is the bar's own wording.
  - **The text** is at most 200 Unicode scalars, one line, with no control or invisible characters, the two joiners excepted. It is never used as a path, opened or run, and never goes to the log. A longer answer is cut at 512 scalars.
  - **Exit codes of the tool:** 0 taken, with the answer on stdout. 1 refused, with `dontburn-hook run: <text>` or `dontburn-hook status: <text>` on stderr, also while the switch is off. 64 for usage, or text the tool refuses before sending. 69 when the app is not running or does not answer within 2 s. After a timeout, `run` adds that the app may still have taken the command, so check with `status` first.
  - **Which build** follows the hook tool's target rule: Release by default, Dev with exactly `--target dev`, or `DONTBURN_TARGET=dev` without the option. Any other word starting with `-`, such as `--target=dev` or `-t dev`, is a usage error and sends nothing. See [releases.md](../process/releases.md#everything-with-a-name-outside-the-app-follows-the-bundle-identifier).
  - **Without the app, a store or the switch** the command is refused or unanswered, and nothing else changes. The panel, the bar and the sessions do not depend on it.
  - **Not built:** a link or URL scheme. The owner dropped it on card #139, and it may become a later card.
- The rules live in `BarCommand` in `DontBurnCore`. The parser's doc comments and `CommandBarResultTests` hold the result in each timer state.

### Right-click menu on the menu bar item

Pause, Take a break, Add 15 minutes, End block. Then the quick start presets ("Start Acme for 2 h"), and "Day off". Then Focus the waiting session, Open the command bar, and Open the window ⌘O.

Opened with a right-click, a Control-click, or the item's "Show menu" accessibility action. In phase 1, while a block runs, it holds Pause or Resume, "Take a break" or End break, Add 15 minutes and End block, then a divider. "Take a break" is a submenu with 5, 15, 30 and 60 min, disabled while paused. On a break with nothing running it holds End break and Add 15 minutes, with no Pause and no End block, then a divider. Then "Start Acme for 1 h" for the first three active workspaces at their default lengths, then a divider. While a block runs, picking one switches to that workspace. On a break with nothing running, it ends the break and starts that block. Then "Open the command bar", "Open the window" on ⌘O, "Settings…" on ⌘ and comma, another divider, and "Quit" with the app's name, on ⌘Q. With nothing running it holds the "Take a break" submenu and a divider when there is a store, then the start items, Open the command bar, Open the window, Settings and Quit. With no workspaces or no store, the start items are left out.

Since card #131 the menu holds a "Day off" submenu, after the start items. Its first row is "Take today off" for every workspace, then a divider and one row per workspace, "Take today off for Globex". A day off by hand shows "Take back today off" instead. A row the day off from a calendar entry holds is disabled, because only the calendar takes it back. The start item of a workspace that is off is a submenu too: it names how the workspace is off, such as "Out of office all day", and holds "Start anyway", which marks the time off worked anyway and starts the block. That is the one confirmation.

"Open the command bar" came with card 61. It shows the shortcut's keys at its right while the shortcut is registered, and none while it is off or refused. It opens the bar once the menu has closed. Without a store it is left out.

"Focus the waiting session" came with card 53, before "Open the command bar". It shows only while a session waits for you whose row has Focus, and it focuses the oldest such session, as the Needs you group orders them. The menu looks at the sessions again each time it opens.

### Session switcher

Hold ⌥ and tap Tab to step through the sessions, and release to jump there. The strip shows one tile per session and names the one that needs you.

What card 54 builds: the switcher on its own global shortcut, ⌥ Tab until it is changed in [Settings → Shortcuts](#shortcuts-1).

- **Opening.** Hold the shortcut's modifiers and tap its key, from any app. The strip opens in the middle of the screen with the mouse, with the first session that has Focus selected. A quick tap, whose modifiers are already up when the app handles it, jumps at once without showing the strip.
- **Stepping.** Each further tap steps forward, and the same keys with ⇧ step back. Both wrap around. A shortcut that already holds ⇧ has no way back.
- **Jumping.** Letting go of the shortcut's modifiers closes the strip and focuses the selected session through its row's Focus, so the rules of [Focus](#expanded-panel-on-the-mac) hold: one Focus at a time, and nothing is sent while the screen is locked or with the sample data. Escape and a click elsewhere close it with no jump.
- **Which sessions.** Every session, whatever chip the wide panel has chosen, in the column's order: Needs you, then Working, then Idle. A session without Focus is shown, but stepping passes over it.
- **No sessions.** The strip says "No sessions on this Mac." and closes with no jump.
- **The look** follows the prototype's `m-hud`: the panel's surface with 18 pt corners, and a row of tiles 92 pt wide. A tile holds the session's terminal tile at 46 pt, with the state's dot, and the project's name, or the folder's, under it. Card 108 adds the issue's key under that name, when the session has one. Idle tiles keep full strength, as the prototype draws them. A tile without Focus is dimmed to 55%, so the skip is expected. The selected tile sits on the sunken color, with a 2 pt border in the workspace's color and its name in semibold. A selected tile in no project sits on the surface color, so it does not vanish into the selection. Under the tiles one line names the selected session, such as "**acme-web** needs you, Claude (acme) in iTerm2", without "needs you" for one that does not wait. It follows the app's appearance, so `-DontBurnAppearance` reaches it.
- **Size.** As wide as its tiles, and at most the screen's visible width less 40 pt on each side. More tiles scroll sideways, keeping the selected one in view.
- **Focus.** A borderless, non-activating key panel, as the command bar is: it takes the keys without bringing the app forward. Opening it closes the compact panel and the command bar, and opening either closes it.
- **The release** is read from `NSEvent.modifierFlags` 60 times a second, only while the strip is open. There is no global event monitor and no event tap, so no permission is asked.
- **VoiceOver** reads the strip as one container, "Session switcher", each tile by its name and its issue's key, such as "acme-web, ACM-412", with its state, and the selected one as selected. Each step announces the selected session's line.
- **When a part is missing.** Without the hook there are no sessions, so the strip says "No sessions on this Mac." Without a store every session is in no project, and the switcher works as before. Switched off in Settings, nothing is registered.
- **Known limits.**
  - The strip keeps the sessions it opened with, so a session that changes while it is open shows so at the next opening.
  - A terminal whose Automation was denied stays selectable until the app has read macOS's answer, which it does when the wide panel or Settings, Sessions appears, or at a refused Focus.
- The rules live in `SessionSwitcher` in `DontBurnCore`, with the order from `SessionList.rows` and the release from `GlobalShortcut.isReleased(holding:)`. The strip is in `Apps/Mac/SessionSwitcherPanel.swift` and `Apps/Mac/SessionSwitcherView.swift`.

### Shortcuts

| Action | Keys |
|---|---|
| Open the command bar | ⌥ Space |
| Switch between sessions | ⌥ Tab |
| Pause, break, end, focus the waiting session | ⌥ Space, then P, B, E or F and Return |
| Start preset 1 to 3 | ⌥ Space, then 1, 2 or 3 |
| Expand or collapse the open panel | ⌘E |
| Jump to a session while the wide panel is open | ⌘1 to ⌘9 |

Only ⌥ Space and ⌥ Tab are global. Both can be changed in Settings, in case they clash with something. [Settings → Shortcuts](#shortcuts-1) changes ⌥ Space or switches it off since card 61, and ⌥ Tab since card 54. The owner confirmed on card 54 that ⌥ Tab is free on his Mac.

⌥ Space types a non-breaking space in most keyboard layouts. While the shortcut is registered, that character can't be typed in any app, and a 1, 2 or 3 typed next, without ⌥, starts a block at once. The owner kept ⌥ Space as the default knowing both, on card 61.

## The window

Opened with ⌘O. It is used a few times a week, so it can afford detail. A sidebar on the left, 210 pt wide: Today, History, Sessions, Time review and, since card #147, Proposed, with an amber count beside Time review of what is waiting today and a grey count beside Proposed of what is open, agent rows and waiting meetings. At the bottom of the sidebar, last week's totals per workspace, which double as the legend for the charts.

### Today: plan the whole day

Built on card #133, in `Apps/Mac/TodayPlan.swift`, `PlanItems.swift`, `PlannedBlockForm.swift`, `PlanSummaryRail.swift` and `TodayHeader.swift`, with the rules in `PlanningDay`, `PlanChoice` and `DayPlanner` in `DontBurnCore`. These are the owner's decisions on card #133, 8 Dec, and since card #153, 9 Dec, the form, drawing, planned breaks and the whole day below, which replace card #133's popover and card #146's rule that gaps lie only inside the working day, see [decisions.md](decisions.md). The timeline itself is described in [The timeline in Today](#the-timeline-in-today). Planning never starts a timer by itself. Asking to start a block that is due, and the plan in the panel, are card #134, see [The plan in the panel](#the-plan-in-the-panel).

- **Gaps.** Since card #153 the whole day, 0:00 to 24:00, takes a click or a drag, so a free stretch outside the working day can be planned too. A free stretch of 15 minutes or longer is drawn dashed only where it is working time, and reads "30 min free, click to add" there. Outside working time it is drawn plain, with no words, and still opens the form. A planned item or a gap shorter than about 19 minutes shows one compact 9 pt line in its own slot: the name, then "planned" or "missed" and the length as far as they fit, or "15 min free, click to add". Nothing moves, and every item stays at its time.
- **Adding opens a form first.** A click on free time, or a drag across it, opens the form, and nothing is added before Return or "Add". The form replaces the old "Add a block" popover and holds start, length, kind (Block or Break), workspace, project, issue and rhythm.
  - The workspace starts on the first one that is not off at that time, the workspaces whose hours hold the start first, each group in the order of Settings.
  - The length is cut to the free stretch. A drawn length stays when the kind changes. A length that was not drawn takes the new kind's default from the draft's start, a block's workspace default or a break's. One exception, the owner's option B, 13 Dec, card #172: when the end of the free time that was clicked, or a block's workspace's next time off, cuts that default under both its uncut length and 15 minutes, the form keeps its current length, so switching never leaves a length of 0. This happens, for example, after Start was moved past the free time. The uncut length is the last "Break for" length or 30 minutes for a break, and the workspace's default block length or the app's for a block. A default that is short without being cut stays, so a remembered 5-minute break with room still gives 5. The rule is `PlanningDay.minutes(choosing:in:for:lastBreakMinutes:)`.
  - A new break's default length is the last "Break for" length used (5, 15, 30 or 60 min, `Countdown.lastBreakMinutes`), or 30 min when there is none.
  - A refusal is said in words in the form and names what is in the way by its times. Since card #172 a planned break refused on any path, add, change, move, length change or insert, on the timeline, the list or in the form, names a break: "That leaves the break no time.", "A break can't start in the past.", "A break can't end in the past." and "A break has to stay inside its day." A block keeps "That leaves the block no time.", "A block can't start in the past.", "A block can't end in the past." and "A block has to stay inside its day."
- **Drawing.** Press on free time and drag, up or down, in steps of 15 minutes. The times show while dragging, and the drag stops at a meeting's edge, a planned break's edge and the running block's edge. Since card #178 it passes over planned blocks, and release then opens the form with that start and length, see [Insert into a planned block](#insert-into-a-planned-block). The drag preview stays opaque over a block, so it hides the block while dragging.
- **Notes on planned items.** Since card #177 a planned block or break has a note, written in the form's "Note" row, see [Notes on blocks, breaks and entries](#notes-on-blocks-breaks-and-entries). A planned block shows it in its slot, and a planned break's note is its name, so it has no line of its own.
  - About 55 minutes and taller, a muted line under the title, and a block's note comes before its "Outside … hours" line, as many lines as fit. From about 19 to 55 minutes the note follows the detail after " · ", and is cut first. In the compact line under about 19 minutes it shows only on hover and to VoiceOver.
  - The tooltip gives the whole note, then the outside-hours line, then the keys. VoiceOver reads the note at the end of the block's label.
  - On a past day's plan, [History compares the plan with what happened](#history-compares-the-plan-with-what-happened), the note is in the tooltip and VoiceOver only.
  - Starting a planned block keeps its note, and its entries get it.
- **Notes in the form.**
  - A block outside its workspace's hours says "Outside Acme's hours (7:00 to 9:00)" when the workspace has hours of its own, and "Outside your working hours (9:00 to 17:00)", the day's hours, when it has none. The rule is `PlanningDay.outsideHours`, which returns `OutsideHours.ownHours` or `.dayHours`. A break gets no such note.
  - A block planned in a workspace's time off (Out of office or a day off) is allowed, and the form says "Acme is off at this time". Since card #172 the rule is `PlanningDay.offWorkspace(of:)` in `DontBurnCore`: a block whose workspace is off at the draft's start gets the note, and a break never does. The view only shows its result. Starting that block later still asks "Start Acme anyway?".
  - An insert that drops a leftover part says so, and its Add button names the effect, see [Insert into a planned block](#insert-into-a-planned-block).
- **Insert into a planned block.** Since card #178, a block of another workspace or a break can go inside a planned block, and the planned block splits around it. These are the owner's decisions on card #178, 10 Dec. The rule is `DayPlanner.insert(_:on:now:)` in `DayPlanner+Insert.swift`, with `DayPlan.cuts(by:)` and `PlanningDay.cuts(of:)` saying what a new item would cut. Nothing in `DontBurnCore` reads the clock, and no schema changed.
  - **Ways in.** Draw over a planned block. Right-click a planned block for "Insert here…", at the clicked time snapped down to the quarter hour. Choose a planned block and press **I**. Or use the VoiceOver action "Insert…". The List view's planned rows offer the same three ways, see [What the list shows](#what-the-list-shows). I and "Insert…" open the form at the block's start, or for a due block at the next quarter hour when that leaves 15 minutes, otherwise the next minute. The default length is cut at the block's end.
  - **Which item takes an insert.** One rule, `PlanChoice.takesInsert(_:now:)`, used by the right-click menu, "Insert…", the key I and the help text, on the timeline and on the list's rows (`DayList.blockTakingInsert(on:now:)`). A missed block and a break take none, and a right-click on them opens no menu.
  - **What is stored.** N is the new item and B the planned block. In the middle, B keeps its id and start and ends at N's start, and a copy starts at N's end. At the start edge, or when the part before is under 15 minutes, B moves to N's end. At the end edge, or when the part after is under 15 minutes, B ends at N's start. Over the whole block, or when both parts are under 15 minutes, B is deleted. A due block's part before keeps its start and stays due, and N cannot start before now. A missed block cannot be reached. Two overlapped blocks are both cut.
  - **The parts keep everything.** Both keep B's workspace, project, issue (the copy gets its own link, as `EntryEditor.split` does), rhythm (the settled fields, never worked out again from the workspace default) and note.
  - **Notes.** Since card #177 the insert form opens with an empty Note, never the block's. The new item's note, or a break's name, is saved on one line. Each part shows the block's note by the timeline's note rules, so a part under about 19 minutes shows it only on hover and to VoiceOver. Undo brings the note back, and is refused, as when the records changed, when a part's note changed since.
  - **Leftovers.** A part under 15 minutes is dropped, and the form says so before Add, such as "Acme's 10 min left over is dropped, shorter than 15 min" or "Acme's 10 min before and 10 min after are dropped, each shorter than 15 min". With nothing dropped, the summary's totals stay the same. A dropped part lowers them by its minutes.
  - **The Add button** names what happens: "Add and split Acme", "Add and shorten Acme", "Add and replace Acme" or "Add and change 2 blocks".
  - **Refused.** A meeting, a planned break or the running block in the way. For the running block the line reads "Acme is running until 15:44. Use Switch to change to another workspace." A running block is never split.
  - **The workspace the form opens on.** After I, "Insert here…" or "Insert…", the first active workspace other than the block's own, in the order of Settings, and the block's own only when no other active one is left. A workspace that is off at that time still comes first, with its "is off at this time" note. A drag over a block, and free time, keep the first choice above.
  - **Undo.** ⌘Z, Edit ▸ Undo, undoes an insert. It is the first undo in the app and covers inserts only, and SwiftData's automatic undo stays off. It puts the block back as it was, re-created when it was replaced, and removes the copy and the new item. It is refused, with nothing changed and "The plan changed since, so this can't be undone." in the refusal line of the timeline or of the list, when the records changed since, when a replaced block's workspace is gone, or when another planned item now sits where the block would go back. The snapshot lives in memory only, and is dropped when Today leaves the main window and when Today shows another day. The list's form (see "What the list shows") registers the same undo, and `UndoManager.registerInsert` in `Apps/Mac/PlanInsert.swift` holds it for both. `PlanChoice.undo(_:planner:now:)` and `DayPlanner.undo(_:now:)` hold the rule.
  - **Out of scope.** A meeting is never split. Two planned blocks are not merged back by hand: undo covers a mistake.
- **A meeting added during the day makes room.** Card #207, the owner's decisions of 14 Dec. The rule is `DayPlanner.makeRoom(for:now:)` in `DayPlanner+Room.swift`, with `DayPlanner.undo(_:)` in `DayPlanner+RoomUndo.swift`, and `CalendarConnection` in `CalendarConnection+Room.swift` runs it. It is the same cut as [Insert into a planned block](#insert-into-a-planned-block), made by a meeting instead of by hand.
  - **Making room.** A counted meeting cuts a planned block or a planned break that has not started and ends after now, from today up to the last later day that has a planned item. A meeting in the middle splits it, one at an edge shortens it, and a leftover under 15 minutes is dropped, for a break as for a block. Parts keep everything the original had, as an insert's do. The running block is never cut, and a meeting that does not count (declined, "Not going", free with nobody else invited, all day, Out of office) takes no room.
  - **The original is remembered.** Each part keeps the original's id, start and length, and the keys of the meetings that cut it (never a title). Every run rebuilds the parts from that memory, so running it again changes and saves nothing. This is why the plan can be given back as it was.
  - **Hidden.** A block with no part left, because meetings cover all of it, is not deleted. It waits as a block in the state "hidden", which every reader of the plan, the summary, History and a start ignores, and it comes back whole when the meeting goes. A short item, under 15 minutes, that a meeting hid comes back at its whole time, not cut again.
  - **Giving it back.** When the meeting is declined, marked "Not going", removed from the calendar or moved off the block, or its calendar no longer counts, the parts join and the original is planned again at its remembered time. With two meetings, the one that goes gives back only its own share.
  - **The line and Undo.** Each adjustment shows a line, "Plan adjusted for a meeting 14:00–14:30" or "Plan adjusted for 2 meetings", with an Undo button, see [Meetings in the panel](#meetings-in-the-panel). It shows until the meeting starts. A newer adjustment replaces it. It also goes once a later reading leaves nothing to undo, for example after a give-back. Undo puts the plan back with the block over the meeting, "in the way", and that block is never adjusted for that meeting again (`TimeBlock.roomUndoneKeys`). Undo is refused, with "The plan changed since, so this can't be undone.", when the records changed since.
  - **Hand changes forget.** Any change by hand to a part, a move, a new length, a form edit, a removal or an insert into it, makes every part of that original forget it. A hidden original is deleted then. Nothing joins back later, and the plan stays as the user made it. A hidden break refuses a move, a new length, a form change, a removal and a start.
  - **Two Macs.** When two Macs made the same copy, the one whose id sorts first stays and the other is deleted, when read.
  - **When it runs.** On launch and on every calendar change, `CalendarConnection.reload()` and `reskip()`. Never on the tick, so the clock never edits the plan.
  - **Storage.** `SchemaV15`, see [tech-stack.md](tech-stack.md#data-model-first-cut): five optional fields on `TimeBlock` (`roomOriginalID`, `roomOriginalStart`, `roomOriginalMinutes`, `roomMeetingKeys`, `roomUndoneKeys`) and the state "hidden". The line itself lives in memory only.
  - **When a part is missing.** With no calendar access, no counted calendar or no plan on a day, nothing changes there.
  - **Known limits.**
    - The line lives in memory only, so a relaunch drops it. The adjustment stays.
    - The line shows on any planned day Today shows, not only the day of its meetings.
    - After a change by hand the line stays until the next calendar reading, and Undo then refuses.
    - Hidden blocks on past days stay hidden, because the window starts today.
    - When a meeting goes after its time has passed, past parts join back too.
    - A running block is not counted as taken time, so parts can sit under a running block that was extended into the plan.
    - #178's insert Undo is refused once a settle changed its records.
    - With calendar access revoked, or no counted calendar, nothing settles any more. The adjusted parts and hidden blocks stay as they are, and the line stays until the meeting starts.
    - An item that another Mac planned over all of a hidden original's time leaves two items over the same time when the original comes back. A short original that such an item covers only in part comes back around that item, not whole, and forgets its original.
    - On a single Mac the same holds: an item the user plans into time a meeting freed makes a short original come back around it, not whole, and forget its original.
- **Planned breaks.** A planned break is a `TimeBlock` of kind break (start, minutes, its name as the note, no workspace), the same model as a block since card #173. A started one is done, never running. It covers its time on the plan and refuses an overlap with a meeting, a block or another break, as a block does.
  - It is drawn muted, with the cup, and its name, or "Break", with its length.
  - It counts in "Planned" and in its own "Breaks" row in the summary. It is never work: it is not in History, the time review, worklogs or the workspace columns.
  - When it is due, the panel's plan line reads "Start Lunch, due now, since 12:00". One click starts a break of the planned length, counted from now, and ends a running block first. The notification reads "Break is due", without the name.
  - A break that has been started reads "taken", or "taken, 1 h", and is tinted like done work. It is never offered again and never reads "missed".
- **Planned blocks** show their workspace color and name, and "planned, 1 h 15" or "missed, 2 h". The running block reads "running, 1:24 left".
- **Help text.** A planned block that takes an insert reads: "Drag to move, drag the bottom edge to change the length, right-click to insert here. Once chosen with the arrow keys, Option and an arrow key move it, Shift and an arrow key change the length, I inserts a block or a break, Delete removes it."
- **Move and resize.** Drag a block to move it, and drag its edge to change its length, in steps of 15 minutes. A refused move, resize or form change snaps back and names what is in the way by its times, such as "A meeting from 10:30 to 11:30 is in the way."
- **The block's form** (the Edit… entry sheet's look): workspace, project, issue, rhythm, start and length, with Remove block, Cancel and Save. Remove asks nothing. For a block of today there is a **Start now** button, since card #134, named apart from the block's Start time. It saves any change first, then starts the block, with its length counted from now, or until its planned end after a long pause, see [A late start after a pause](#a-late-start-after-a-pause). A block of a workspace that is off asks "Start anyway" first, as everywhere. A start the plan refuses, such as one that is in the way of the edit, is said in words in the form.
- **Keys,** which work with macOS Keyboard navigation off. The timeline is one focus stop and takes the focus when it shows, with nothing chosen.
  - ↑/↓ choose the item or the free stretch before or after. ⇧↑/⇧↓ stretch the choice, and ⌥↑/⌥↓ move it by 15 minutes. On a chosen block or break, ⌥ moves it and ⇧ changes its length.
  - Return or Space opens the form for a chosen free stretch, or the edit form for a chosen item. Escape clears the choice.
  - **I** on a chosen planned block opens the form to insert a block or a break into it, see [Insert into a planned block](#insert-into-a-planned-block). A missed block and a break take no I.
  - Delete or Fn-Delete removes the chosen item, and nothing is chosen after.
  - The chosen free stretch draws exactly like the drag preview: a white fill, a dashed ink outline of 1.5 pt, and the times. It shows whether or not the window is key.
  - After an add the new item is chosen. After a move or a length change it stays chosen.
- **VoiceOver** has the actions Move earlier, Move later, Shorter, Longer and Remove on a block, and "Add block…" and "Add break…" on a gap, with the same 15-minute step. A planned block that takes an insert also has "Insert…". A planned break has the same actions as a block, without it. The chosen gap or block reads as selected.
- **Days.** Today's ‹ and › go to any day, one day at a time, so a weekend day or a day long past can be shown. "Plan tomorrow" goes to the next weekday, and reads "Plan Monday" on Friday, Saturday and Sunday, and its button shows only while today shows. Every day has the same target. Since card #174 the day lives in one view: a past day shows in Today too, and nothing is planned into the past.
- **The title** is a large heading, the shown day in bold type such as "Thursday 10 December". Beside it, in the accent colour, stands "Today", "Tomorrow" or "Yesterday". An older day or a later one has the date alone. When the line is too narrow, the word goes under the date. Today has no small toolbar title or subtitle. VoiceOver reads the heading as one element with the heading trait.
- **The buttons.** ‹ and › sit in the toolbar, ‹ first. Their tooltip and VoiceOver name say the target day, such as "Previous day, Wednesday, 9 December". "Back to today" is a plain button, shown only while another day shows, and never looks selected.
- **A past day** opens on its read-only timeline, "Plan against what happened" (see [History compares the plan with what happened](#history-compares-the-plan-with-what-happened)), when its plan compares, and on its list otherwise. The switch chooses between them. Its entries can be added and edited, its plan is read only, and nothing is planned into the past. It reads its meetings and time off once and does not tick. Its time-off bands hold only the notes of that day. With no calendar and no plan, a past day shows its entries and a later day its free time.
- **Window shortcuts:** ⌘← the previous day. ⌘→ the next day. ⌘T "Back to today", while another day shows. ⇧⌘→ "Plan tomorrow" or "Plan Monday", only while today shows. ⇧⌘L "Review…", see [Log hours from the day](#log-hours-from-the-day).
- **The toolbar.** Below 560 pt of content, "Plan tomorrow"/"Plan Monday" and "Back to today" show as icons, with their words as the tooltip and the VoiceOver label. › sits apart in its own group. Nothing goes into the toolbar's overflow down to the smallest window, 601 pt, and the narrow layout keeps the title readable before anything else.
- **Known limits, open on the Backlog.** At 601 pt a past day's list cuts its Length and Note columns (card #183). A free stretch's VoiceOver label covers the stretch up to midnight (card #181). Which view a day opens on is still decided in the view, not in `DontBurnCore` (card #182).
- **The Timeline/List switch** always shows. Today opens on the timeline when a calendar counts or the day has a planned block, and on the list otherwise.
- **The summary,** on the right and below the timeline when the window is narrow, 236 pt wide: "Planned 6:00 of 8:00", then done and plan per workspace and for meetings, and the line "No plan yet for 1 hour, 30 minutes of the day." or "Nothing is left without a plan." "Planned" counts each moment of the working day once that a meeting, a planned block, a planned break, the running block or done work covers, and counts only working time, as the target does, so it never reads over the target. Since card #153 time outside every workspace's working day is left out of "Planned X of Y" and has its own row, "Outside hours", and planned breaks have their own row, "Breaks". The per-workspace plan column counts the running block's whole time, from its start to its planned end, as the prototype draws it. The done column counts work entries only, as before. Since card #176 a counted meeting's time counts in its workspace's plan row and not in the Meetings row, and each moment still counts once in "Planned".
- **Working hours.** One start and one end, in Settings, General, the day's hours, kept in this Mac's defaults (`workingHours.start`, `workingHours.end`) and not synced today. Card #161 moves them into synced data ([Phase 6](decisions.md#phase-6-sync-the-iphone-app-and-live-activity)). A workspace without hours of its own uses them. Hours shorter than 15 minutes are refused by Settings, and stored hours that are invalid, such as hand-edited 0:00 to 0:10, fall back to 9:00 to 17:00. They replace the fixed 9:00 to 17:00 everywhere: the countdown, the panel, the timeline, History's time off, and the day-off rules of [Out of office](#out-of-office). The target is their length. Since card #146 each workspace may have its own hours, set in [Settings → Workspaces](#workspaces) and synced with the workspace. The working day is the union of the active workspaces' hours, each moment counted once, and with no active workspace it is the day's hours. **Working time** is a moment that some active workspace whose hours hold it is not off. The gaps, the target, "Planned" and "No plan yet" count only working time. A hole that lies in nobody's hours is no working time. The timeline opens at the span's start. Example: Acme 7:00 to 9:00, Globex 9:00 to 17:00 and Personal with none, with day hours of 9:00 to 17:00, give a working day of 7:00 to 17:00 and a target of 10:00. With Acme off all day the target is 8:00 and 7:00 to 9:00 has no gap. Nothing new is drawn on Today.
- **A workspace that is off** is not the form's first choice in its off hours, and neither is one that is off all day. It can still be chosen, with the note above. The target counts only working time. A whole day off shows "Day off" in place of "Planned X of Y", with no "No plan yet" line.
- **No calendar.** The timeline has no meetings and the whole working day is one gap. Planning still works.
- **Quit** works with any sheet open, in any window, and drops that sheet's unsaved input. Before, AppKit refused to quit without a word.
- **Sample data:** planned sample blocks are placed clear of the sample meetings and the running block.
- **The adjustment line in Today.** The same refusal capsule shows "Plan adjusted for a meeting 14:00–14:30" with a muted calendar icon and an Undo in ink semibold. VoiceOver reads it as one button. A refusal comes first. On a narrow timeline the text may shrink to 90 %.
- **Known limits.**
  - A gap that starts inside a workspace's off hours leaves that workspace out of the whole gap.
  - The meetings row and a workspace's own plan row count all of the day's hours, off or not, although "Planned" and the target count only working time. A Globex block at 7:00 to 8:00 while Acme is off all day shows in Globex's row and not in "Planned". This is kept on purpose.
  - Until card #161 the day's hours stay per Mac, so a workspace without hours of its own can read differently on two Macs. Card #161 moves them into synced data ([Phase 6](decisions.md#phase-6-sync-the-iphone-app-and-live-activity)). History reads past days with each workspace's hours as they are now. After a change in Settings, Workspaces, the menu bar's "Off" catches up only at the next refresh: the tick, or when the menu or panel opens. Different hours on different weekdays are out of scope.
  - The per-workspace rows can add up to more than "Planned" when the running block overlaps meetings, because "Planned" counts each moment once.
  - The chosen block's or break's outline shows only while the window is the key window. A chosen free stretch's selection always shows.
  - A free stretch's VoiceOver label reads "to 0:00" at midnight. Open.
  - Card #178's ⌘Z, right-click menu and drag preview were not checked by an agent. Agents never bring the Dev app forward, so the Edit menu's Undo is not refreshed for them, there is no accessibility action that shows a menu, and agents never drag. The owner checks them by hand. The undo rule itself has 7 tests.
  - `Apps/Mac/PlanInsert.swift` is not in a test target, so the text of the Add title and the refusal was checked by hand. The choice of effect is in the core and tested.
  - A 45-minute part shows one line without the "Outside Acme's hours" note. Its VoiceOver label still carries it.
  - The main window is never released, so `.onDisappear` may not fire when it closes. ⌘Z cannot reach a closed window, so nothing is undone out of sight.
  - On a day off set by hand, a notification's Start still takes a break. Open.
  - Today rebuilds the plan and the summary every second, and reads every planned block of the day, missed ones included. This is the ceiling card #132 noted, and it is fine at today's sizes. Since card #179 it also builds the day's `TimeReview` on every draw, which is a `DayLog` and three to five fetches each second (`ponytail:` in `Apps/Mac/DayView.swift` says how to lower it). It is fine at today's sizes, and it happens only with a tracker that keeps time.
- **Still to come:** dragging a meeting, and a week view.

### Meetings on any day

What card #176 builds, in `Apps/Mac/MeetingActions.swift` and `MeetingViews.swift`, with the rules in `MeetingOffers`, `MeetingSlots`, `PlanChoice` and `TimerEngine` in `DontBurnCore`. These are the owner's decisions on card #176, 10 Dec. They extend [The meeting question](#the-meeting-question).

- **A past day.** "Add as meeting" works on any past day's counted meeting that is not taken, as on today, and on the past day's read-only timeline too. A meeting whose whole time is entries typed by hand, breaks or meeting entries, or has only gaps and work overlaps under 1 minute, is not offered. For a calendar with no workspace the button is a menu of every workspace, off ones included, as card 129 has it.
- **Not yet started.** A meeting that has not started, later today included, offers "Count for <workspace>": one button for a calendar with a workspace, or a menu ("Count ⌄") for one with none. A workspace that is off or archived at the meeting's time is left out. It adds a meeting slot, a `TimeBlock` of kind meeting that keeps the meeting's calendar key in `TimeBlock.calendarEventKey`. The meeting then reads "Counted for Acme", and the slot is not drawn on its own. The summary counts its time in Acme's plan row and not in the Meetings row. Once the meeting is over and not taken, "Add as meeting" is one button, in the slot's workspace. A meeting under way offers neither action.
- **Remove from tracked time.** An added or a counted meeting offers it. The question "Remove from tracked time?" names the meeting, its time and workspace, and says "Any time it took from a block becomes work in that block again. The calendar does not change." It also says so when a worklog was already sent, and nothing is taken back from the tracker. Entries in a block go back to work in that block, with the block's workspace, project and note. A piece keeps the issue it still has. Without one it takes the issue of the block's work entry before it, and with no earlier work entry, the block's issue, as `TimerEngine.begin` does. A piece that becomes work again keeps its worklog state. Entries with no block are deleted, and so is every slot of the meeting. Afterwards the meeting shows "not tracked" again, and History, the sidebar and Time review update at once.
- **The cases.** A moved meeting: the slot follows it by key and counts its current times. A removed meeting, or a calendar that stops counting: the slot counts nothing, is not drawn and stays stored. No calendar: nothing of this shows. Two Macs: duplicate slots merge when read into one count, and the slot whose `id.uuidString` sorts first names the workspace. A slot is never moved, resized, started or missed, and a past day's slot stays out of "Plan against what happened".
- **Keys** (`PlanChoice`), wherever the timeline takes keys. Meetings that offer a step are in the ↑/↓ order. Return on a not-tracked meeting adds it, and Return on a not-started one counts it. With no single workspace, either opens a dialog, "Count for which workspace?" or "Add as meeting in which workspace?". Delete on an added or counted meeting asks to remove. Since card #185 Delete on any other chosen meeting means "Not going", ⇧Delete "Not going to any", and Return on a skipped one "Going after all". A meeting under way now offers "Not going", so the arrows stop at it, which replaces "the arrows pass a meeting under way" of card #176. See [Not going to a meeting](#not-going-to-a-meeting). Move and stretch keys are ignored on a meeting. The past read-only timeline has buttons and context menus but no keys. The keys' workspace dialog has Cancel, which counts nothing. Since card #205 its "Add as meeting in which workspace?" leads to the [meeting form](#the-meeting-form).
- **VoiceOver.** "Add as meeting", "Add as meeting in <workspace>", "Count for <workspace>" (in the order of Settings) and "Remove from tracked time". A label adds ", counted for <workspace>". On the timeline a meeting that offers a step reads as a button, and it is reported as selected while it is chosen, from the choice alone, as planned items are. VoiceOver's press does its step: Add or Count, with the workspace dialog when there is no single workspace, or Remove with its question.
- **The look.** In a narrow lane the source label ("Acme calendar" or "Counted for Acme") goes before the button shortens to "Count", "Add" or "Remove". An added meeting keeps "Acme calendar": "Remove from tracked time" in place of "not tracked" is the sign that it was added.
- **The List view (card #176).** The list's meeting rows offer the same steps as the timeline, on any day, the past day's list included, through the same rule in `DontBurnCore` (`MeetingOffer.stepOnReturn` and `stepOnDelete`, and `DayList.meetingOffer(on:)`).
  - **The button** shows the full words where they fit, and "Add", "Count" or "Remove" where they would cut the meeting's title, which comes first in the Note column. The full words are on hover and in VoiceOver.
  - **A counted meeting** shows its workspace's name in the Workspace column and "counted" in the Kind column (the owner's decision of 11 Dec). The timeline keeps "Counted for <workspace>".
  - **The context menu and the VoiceOver actions** are the same as the timeline's. The keys are Return for the offered step and Delete to ask to remove. A row stays chosen.
- **Known limits.** The pieces given back are not joined into one entry. A slot stays after its meeting is added, until Remove, which deletes both. The keys' workspace choice is a dialog, because SwiftUI cannot open a menu by code. `MeetingSlots` reads every slot each time (`ponytail:`). At the window's minimum width with the sidebar open, the list's fixed columns from card #175 leave no room for the Note column on any row (Backlog card #199). The list's and the panel's meeting rows have named actions but no default VoiceOver press.


#### The meeting form

Card #205, the owner's decisions. "Add as meeting" in the Today timeline and the List, on any day, and Accept in [Proposed](#proposed-meetings) (card #206), opens a form and adds nothing until Add is pressed. The form is `MeetingFormSheet` in `Apps/Mac/MeetingForm.swift`, and its state is `MeetingForm` there, behind `MeetingAdding`. The rules are in `DontBurnCore`.

- **The sheet.** A 440 pt grouped sheet headed "Add as meeting": a read-only Meeting row with the workspace and time, an Issue row, a Note field, and Cancel and Add. Add is the default, so Return adds and Escape cancels. The Note holds the calendar's title, focused and selected when the form opens directly.
- **The note is required.** A note that is blank after trimming disables Add and shows "A meeting needs a note.". `String.isMeetingNote` says what counts. The same rule refuses a blank note in `TimerEngine.take(_:in:issue:note:at:)` (`MeetingEntryError.blankNote`, before any change), in time away's `settle`, and in the entry sheet (`EntryChangeError.meetingWithoutNote`, "A meeting needs a note.", on add and on update, so an old meeting entry with no note must get one when it is saved). Every piece of a taken meeting gets the note. A meeting entry with no note is not split until it has one.
- **The issue shown.** The first that exists: the calendar's issue for the meeting's month (card #204); else, while the Issue row shows, the issue that every block's work during the meeting shares, in the meeting's workspace; else none. This is `TimerEngine.preselectedIssue(for:in:calendarIssue:isShown:at:)`. The row reads the key and title with "Another issue…", or only "Choose an issue…" when none is preselected.
- **Add.** With an issue shown, every meeting entry gets it and its project. With none, card #204's rule applies: the block's issue inside a block, none outside.
- **"Another issue…"** shows the block's issue picker in place of the form, with a Project pop-up of the meeting's workspace. It starts on the preselected issue's project, else the first (`ProjectRoster.startingProject(among:named:)`). The pick is for this meeting only. It never changes the calendar's issue or a month.
- **No Issue row** when no project of the meeting's workspace has a tracker that keeps time. Add then follows card #204's rule unseen. The sample Globex shows this.
- **"An issue per month" with no issue for the month.** The new-month prompt comes first, unchanged. Its pick keeps the month's issue and then the form opens with it. Escape on the prompt adds nothing. Cancel on the form keeps the month's issue and adds nothing.
- **Escape or Cancel** adds nothing, and the meeting stays offered. With no calendar the button does not show, as before.
- **VoiceOver.** The heading, "Meeting" with "Acme from 9:30 to 10:00", "Issue" with the key, "Note", Cancel and Add.
- **The panel has no form.** Its Today list shows only meetings that are not over, so it never offers "Add as meeting", and its form hook does nothing. The panel's meeting question and the answer "Meeting about time away" stay one click, with the calendar's title as the note. A blank title is stored as "Unnamed".
- **Known limits.** The answer "Meeting about time away" with no calendar meeting in that time makes a meeting entry with no note, and the entry sheet asks for one on save. "An issue per month" in a workspace with no project cannot answer the prompt, because the picker offers no "Use" without a project. Switching the calendar's mode is the way out. The issue picked with "Another issue…", and the one picked in the new-month prompt, keep their title (`MeetingsIssue.picked`).
### Not going to a meeting

What card #185 builds, in `Apps/Mac/MeetingActions.swift`, `TodayTimeline.swift`, `TodayTimeline+Meetings.swift`, `DayListView.swift` and `MeetingViews.swift`, with the rules in `MeetingDay`, `MeetingSkips`, `Attendance`, `PlanChoice+Meetings.swift` and `DayList` in `DontBurnCore`. These are the owner's decisions on card #185, 11 Dec. All of it needs a calendar that counts. With no calendar, or none that counts, none of it shows.

- **Three choices.** "Not going" marks one occurrence. "Not going to any" marks the whole series, past and to come, and is offered only on a repeating meeting. "Going after all" takes the marks back: it removes every mark that skips the meeting, so on an occurrence skipped with its series it brings the whole series back.
- **Tracked wins.** An added or counted meeting offers no "Not going" until "Remove from tracked time". An occurrence that has a meeting entry or a meeting slot is never skipped, whatever the marks say.
- **What a skipped meeting does not do.** It is not busy time and never in a planned block's way, so its time is free to click and draw on. It does not hold a due block, which is announced at once. It is not the footer's next meeting or the end of "Free until". It is not "not tracked", and the meeting question and the time-away line never offer it as an entry. It counts in no total, and the summary's Meetings row leaves it out. The menu bar's untracked count never read meetings and is unchanged.
- **Menus.** The context menu, the VoiceOver actions and the panel's "⋯" carry all three choices. In the menus a divider separates the steps ("Add as meeting", "Count for …", "Remove from tracked time") from the marks. The panel's "⋯" also shows on a row that offers only the marks, such as a meeting under way, and opens only to a real click (not new).
- **Keys**, wherever the timeline and the list take them. Delete on a chosen meeting that is neither added nor counted means "Not going", and ⇧Delete means "Not going to any". Return on a skipped meeting means "Going after all". A click on a skipped meeting, or VoiceOver's press, does the same at once, with no question. Delete on an added or counted meeting still asks to remove. A meeting under way now offers "Not going", so the arrows stop at it. The past read-only timeline has buttons and context menus but no keys.
- **The timeline.** A skipped meeting takes no lane. It is drawn full width behind the free time and the plan, with a meeting's grey bar faded to 0.45. Its title and "not going" stay unfaded in a 120 pt strip at the right, where a right-click opens its menu. What lies in front keeps the rest of the width and plans as usual, and a block drawn over it sits on top. VoiceOver reads ", not going", in time order across both layers. The items are split in `items(width:)`, `behindLayer` draws the skipped ones, and `strips(_:behind:)` leaves the strip free.
- **The List view.** A skipped row is muted like a free row, with a faded dot and "not going" in the Kind column, and offers "Going after all".
- **The panel.** The Today list leaves a skipped meeting out. The mark is taken back from Today.
- **How it works.** `MeetingDay` takes `skips` (`MeetingSkips`) and keeps marked meetings in `skipped`, out of `meetings` and `busy`. `CalendarEvent.seriesKey` is EventKit's server identifier, set for repeating or detached events only. `CalendarConnection.mark` and `reskip()` work the new state out at once, and History reads again on `readings`. The marks are `SkippedMeeting` records (`id`, `key`, `isSeries`) in `LocalSchemaV3`, a lightweight step from V2. They stay on this Mac, are never synced and never pruned, and hold the meeting's key only: no title, attendees or time. Nothing is deployed to CloudKit. The sample "Acme weekly" repeats every day, see [dev-setup.md](dev-setup.md).
- **Known limits.**
  - When the organizer edits "this and following", servers often split the series under a new identifier. The series mark then misses the new part, and occurrence marks whose original start changed are lost.
  - Marks are per Mac. An entry or slot synced from another Mac wins over this Mac's mark, but takes effect only at the next calendar reading.
  - A stale mark does nothing and stays.
  - Deleting a meeting entry by hand does not refresh the marks at once. A series mark then skips that occurrence only at the next calendar reading.
  - In the default window the 120 pt strip cuts the words in front ("30 min free, cli…") and the meeting's title ("Acme…"). The whole title is in the tooltip and VoiceOver. A long free stretch that holds a skipped meeting is narrowed along its whole length.

### The meeting question

What card 129 builds, in `Apps/Mac/MeetingQuestionView.swift`, with the rules in `MeetingEntries.swift` in `DontBurnCore` and the Today button in `AddMeeting.swift`. These are the owner's decisions on card 129, 8 Dec.

- **When.** Once, after a meeting that ended while a block's work ran during it, and never live. It is kept in memory. A newer meeting replaces it, and a meeting that ended before launch is left to Today.
- **Where and look.** At the top of the compact panel, quiet, with no notification and no sound, and it never opens the panel. It follows the question about time away: a title naming the meeting, and two rows, "Meeting" and "Not a meeting". It never shows while a question about time away waits.
- **No keys.** The rows take no keys. A click answers.
- **Answers.** "Meeting" takes the whole meeting, see [features.md](features.md#rules-worth-fixing-early). "Not a meeting" changes nothing and the meeting is not asked about again.
- **Time away.** When a time away overlaps such a meeting, that question's line reads "<title> was in your calendar" and lists Meeting first.
- **VoiceOver order.** For a calendar with no workspace, the "Add as meeting in ..." actions read in the order of Settings, Workspaces, and so do a gap's actions. SwiftUI hands named accessibility actions to the accessibility API last first, so the code writes these lists in reverse. The same holds for "Count for <workspace>" (card #176). A known gap: a planned block's own actions still read in reverse.
- **Sample data.** `-DontBurnTimerState meeting`, see [dev-setup.md](dev-setup.md).

### The timeline in Today

What card 128 builds, in `Apps/Mac/TodayTimeline.swift`, fed by `DayTimeline` in `DontBurnCore`. These are the owner's decisions on card 128, 7 Dec.

- **The switch.** Today has a Timeline/List switch in its toolbar. Since card #133 it always shows, and Today opens on the timeline when a calendar counts or the day has a planned block, and on the list otherwise. Its VoiceOver name is "Timeline or list". Add, Edit, Split and Delete stay in the list. A past day's read-only timeline, since card #135, shows in Today since card #174, see [History](#history).
- **The day.** 0:00 to 24:00, one row per hour (23 or 25 on a day the clocks change). It opens about an hour before now.
- **Meetings** are grey and fixed, with their title and "Acme calendar", or "Meeting" for a calendar with no workspace. The day's entries and the running block show in their workspace colors.
- **The running block** is shown whole, from its start to its planned end, in place of its own entries. It reads "running, 1:24 left", "paused, 1:24 left" or "on a break, 0:04 left", and keeps its real end and time left past midnight.
- **Overlap.** Overlapping items share the width in lanes. A done entry, a meeting or the running block under about 19 minutes shows only its bar. A planned block or a free gap that short shows one compact 9 pt line in its own slot, see [Today: plan the whole day](#today-plan-the-whole-day). A line marks now, and the running item's text never sits under it. A title too long for its lane wraps to a second line when the item is about 55 minutes or taller and is not the running block, in Today and in History. Otherwise the title stays on one line and is cut.
- **Notes (card #177).** A work entry, a break entry and the running block show their note, as far as it fits, and a meeting entry shows none: the calendar's title stays its title. The running block shows its block's note. About 55 minutes and taller, a muted line under the title. From about 19 to 55 minutes, the note follows the detail after " · " on the one line, and is cut first. Shorter, only hover and VoiceOver show it. The whole note is the tooltip, and VoiceOver reads it after the item. An item with no note looks as before.
- **VoiceOver** reads the items in time order, such as "Meeting from 9:30 to 10:00, Acme weekly, Acme".
- **Not tracked (card 129).** A counted meeting that is over and not taken is marked "not tracked", with a small neutral "Add as meeting" button at its end. Since card #205 the button opens the [meeting form](#the-meeting-form) and adds nothing by itself. For a calendar with no workspace the button is a menu of workspaces. A short one is drawn at least 30 minutes tall until it is added. In a narrow lane "not tracked" goes whole before the title is cut, then the button reads "Add", and it never goes. VoiceOver adds ", not tracked". A meeting whose only untracked time is a gap under 1 minute is not "not tracked" either (card #192). A meeting marked "Not going" is never "not tracked" (card #185). Since card #176 the button shows on any day, and a meeting that has not started or an added one has its own action, see [Meetings on any day](#meetings-on-any-day).
- **Not going (card #185).** A skipped meeting takes no lane and is drawn faded behind the free time and the plan, see [Not going to a meeting](#not-going-to-a-meeting).
- **A source label** such as "Acme calendar" is shown whole or not at all, never cut. This holds for meeting items from card 128 too.
- **Time off (card #131).** A band at the top, and time off of part of the day as a hatched item, see [Out of office](#out-of-office).
- **Planning (card #133).** Gaps, planned blocks, the summary and the day buttons, see [Today: plan the whole day](#today-plan-the-whole-day).

What the shared package decides since card #132 (`DayPlan`, `DayPlanner` and `WorkingHours` in `DontBurnCore`; the interface is card #133, see [Today: plan the whole day](#today-plan-the-whole-day)):

- A planned block is a `TimeBlock` in state planned. No schema changed. It names a workspace, and may name a project, an issue and a rhythm. The workspace's default rhythm is resolved when the block is planned, so a later change of the default does not reach it.
- **Meetings:** a planned block never overlaps a meeting, except one marked "Not going" (card #185). Adding, moving or lengthening onto one is refused, and the refusal names the meeting by its times only, never its title. Then the running block and other planned blocks are checked. Touching is not overlapping. A block cannot start in the past, and must lie inside its day. A break is refused in the same cases, in words that name a break, see [Today: plan the whole day](#today-plan-the-whole-day). A due block may change its length while its new end lies after now.
- **Working day:** the same hours for every day, such as 9:00 to 17:00, passed in. The target is its real length, so 9 to 17 is 8:00 on a clock-change day too. Since card #133 the day's hours are the setting in Settings, General. Since card #146 a workspace may have its own hours (`Workspace.workingHours`), and `WorkingHours.workingDay(of:on:)` and `span(of:on:)` give the union of the active workspaces' hours. `TimeOffDay.workingTime(during:)` gives the moments some active workspace whose hours hold them is not off, and `DayPlan.summary(of:leavingOut:)` counts over those stretches.
- **Due and missed:** a planned block is due from its planned start to its planned end, and missed after that. Both are derived, never stored. A missed block stays on the plan.
- **Starting:** `TimerEngine.start(planned:at:)` turns the block into the running block, with its length counted from the real start, except after a long pause, see [A late start after a pause](#a-late-start-after-a-pause), and ends whatever ran. A block that is no longer planned is refused. A block planned for tomorrow can be started today. `TimerEngine.start` by hand never starts a planned block: it stays planned and becomes missed. Two devices that both start before they sync are left to sync, phase 6.
- **The summary** per day: meeting time, planned and done time per workspace, the target, and what is left without a plan. Each number is clipped to the working day, and each moment counts once. Done counts work entries up to now, so unlike Today's total it leaves out meetings. The free time ("2 hours have no plan yet") is the time from now not covered by a meeting (one marked "Not going" is not), a planned block or the running block.
- **Since card #133:** "Planned 6:00 of 8:00" has its own number, and the target leaves out what is not working time, see [Working hours](#today-plan-the-whole-day). Card #134 asks nothing about a block whose project is no longer time-tracked, see [The plan in the panel](#the-plan-in-the-panel). Starting replaces the planned start with the real start, so card #135 keeps the plan in two fields of its own on the block, `keptPlannedStart` and `keptPlannedMinutes`, see [History](#history). Project, issue and rhythm are changed in the block's form since card #133.

### History

- Week and month. A day is shown in Today, since card #174. A bar chart of hours per day, in workspace colors.
- A table per task: the issue and its title, the workspace, the time, and its state in the tracker: "3:11 to send" in amber, "logged", or "no issue".
- Amber always means tracked time that a tracker keeps but has not received yet. Time review collects exactly that.

#### History compares the plan with what happened

What card #135 builds, in `Apps/Mac/HistoryPlan.swift`, fed by `PlanComparison` in `DontBurnCore` (`PastPlan.swift`). A past day shows the plan as it stood at the end of that day, beside its entries and meetings, in Today since card #174 (History opened it before). Changing a past plan is not offered. No advice, no score, and the CSV export keeps exporting entries.

- **A past day with a plan** opens on a read-only timeline, which is Today's timeline with no editing. No gaps to add to, no Move or Remove. A past meeting that is not tracked still offers "Add as meeting", and a tracked one "Remove from tracked time" (card #176). A Timeline/List switch sits in the content, not the toolbar, and VoiceOver names it "Timeline or list". History's Week/Month switch keeps "Show". The narrow layout opens at 8:00.
- **A planned block** is a dashed outline at its planned time, behind what was tracked, in the workspace color, or grey when missed. At its right, two lines of words: the workspace, then "planned, 1 h 30" or "missed, 45 min". Words, not color alone, tell planned from done. Only the tracked items that meet a plan block leave the outline's strip free. Since card #185 past planned blocks that overlap each other are drawn full width, with their words side by side, and each item in front leaves a strip for the words of every one behind it (`strips(_:behind:)`).
- **The rail** on the right is headed "Plan against what happened". It lists done against planned per workspace, then "Unplanned".
- **Week and Month** show the same rail, summed, above the table. It sums only the past days that compare, and is left out when no day compares.
- **Unchanged:** a day with no plan, today, and a day off as a whole look as before, and a day off keeps its mark ([Out of office](#out-of-office)). A day off for one workspace still compares.
- **Redraws.** A past day in Today redraws after a save of the store, not every second, because it shows only an earlier day. Today still ticks every second. History recomputes only while the shown range holds now (card #84).

What the shared package decides:

- **Which plan.** A past day's plan is its started blocks at their kept plan, plus its missed blocks. A block started before card #135 has no kept plan and counts as unplanned.
- **Started.** Only a planned block started from the plan counts as started. A block started by hand, even during a planned block's time, is unplanned, and the planned block shows as missed.
- **Numbers.** Planned time per workspace counts each moment once, over the whole day. Done equals History's Work column. Unplanned is work time with no block, or in a block started by hand. Meetings and breaks are never unplanned.
- **A day compares** when it is over, has a plan, and is not off as a whole.
- **Kept fields.** `SchemaV9` adds the optional `TimeBlock.keptPlannedStart` and `keptPlannedMinutes`. Only `TimerEngine.start(planned:at:)` fills them, before it moves the planned start to the real start.

### Log hours from the day

What card #179 builds, in `Apps/Mac/DayReview.swift`, with the rules in `TimeReview+Day` and `TimeReview+Typed` in `DontBurnCore`. These are the owner's decisions on card #179. While looking at a day, he sends its hours, the whole day or one entry, without looking for Time review elsewhere. There is no second way to send: everything goes through [Time review](#time-review-the-hours-are-yours-to-change) and its sheet, and Time review rounds, proposes and sends as before.

- **The day's line** sits under the day's heading in the timeline and in the list, on today and on a past day. It is one of:
  - an amber chip "N to send" or "N changes to send", then "Review…"
  - a muted "Logged" chip, then "Review…", when everything is in the tracker
  - "Review…" alone, when nothing waits and nothing is in the tracker

  "Review…" is in the accent colour in every state. The line is left out on later days, which have nothing to log, and when the day has no review rows. The state is `TimeReview.DayLine`.
- **Opening the review.** One click on "Review…", or ⇧⌘L, opens Time review on that day. A bar above the rows holds "‹ Back to <day>" and "Show the whole day", because the toolbar has no room at 601 pt. "Back to <day>" returns to the day in its default view, as the sidebar did before. Known limit: it does not remember which view the day was on.
- **One entry.** "Log to KEY…" is in an entry's context menu on both timelines, in the list's context menu, and is a VoiceOver action. It opens the review narrowed to that issue's row on that day (`TimeReview.narrowed(to:)`), and Send sends only that row, through the same sheet. "Show the whole day" or Escape clears the narrowing, and so do the previous and next day. In the list, L on a chosen entry does the same, and nothing on an entry with no issue.
- **An added meeting (card #205).** "Log to KEY…" is on an added meeting too, one item per review row its entries lie in (`TimeReview.meetingLogs(for:)`, `DayList.meetingToLog(on:)`). It is in the timeline's and the list's menus, as a VoiceOver action, and as L in the list. Which row L opens is chosen by `DayList.log(on:in:)` in `DontBurnCore`, and its parts are tested there.
- **Logged.** An entry shows "logged" when its issue's row for that day is in the tracker and unchanged: a green chip in the list, a smaller chip on the timeline, and none on an item shorter than about 19 minutes, where VoiceOver still reads ", logged". A changed, failed or left-out row shows no mark.
- **Keys in Time review opened from a day.** ⌘[ goes back, from any field, hours or comment, and keeps what was typed. Escape shows the whole day and keeps typed text. Opened from the sidebar, Time review keeps its keys.
- **Typed hours are kept only when they change something.** A typed number is kept on Return, when the field loses the focus and when the page goes away ("Back to <day>", ⌘[, another day). Text that names no time, or the same whole minutes already shown, keeps nothing (`TimeReview.change(typed:over:)`), so the row keeps following its rounding. Focusing a field and leaving it never turns the shown number into his own, and typing the shown number keeps nothing either. To pin the shown number he types another first, or uses − then +.
- **The comment** equal to the notes the row offers is not his own (`TimeReview.comment(typed:over:)`), so focusing and leaving the field, or typing the notes exactly, keeps the row following its entries' notes. Emptying the field shows the notes again, which is the known limit of card #177.
- **The context menus with card #176.** On the timeline a meeting's menu (Add as meeting, Count for <workspace>, Remove from tracked time) shows only when the meeting offers a step, and an entry's menu holds "Log to KEY…". Since card #205 an added meeting has both "Remove from tracked time" and "Log to KEY…", see below.
- **Without a tracker that keeps time** there is no line, no "Log to", no mark and no menu on timeline entries, and ⇧⌘L and L do nothing. The day view is as before, and meetings keep their own actions.
- **Cost.** The day view builds one `TimeReview` per draw. See the ceiling under [Today: plan the whole day](#today-plan-the-whole-day).

### Time review: the hours are yours to change

Only for projects whose tracker keeps time (`keepTime`), such as Jira. A project whose tracker keeps no time never appears here, and neither does a project whose time is not tracked. Whether a tracker keeps time comes from its kind (`TrackerKind.capabilities`), not from its adapter being made, so nothing reads a sign-in to draw this page. Jira keeps time and Trello does not, so a project on a Jira account has Time review. An account whose sign-in is refused or missing keeps Time review, with its amber count. The sample data shows it too. The sidebar item, with the `checkmark` icon, appears only when at least one project has such a tracker. The words on the screen are generic, not Jira's.

Since card 110 any day can be reviewed. It opens on today, with previous, next and a date picker. A week at once is not built. A heading names each project, and under it one row per issue for the day:

- a switch to leave the row out, the issue and its title
- **Tracked:** what the timer measured. Breaks count by each workspace's switch.
- **Goes to the tracker:** the tracked time rounded by the workspace's step, with − and + to change it in steps, or a typed value. Each row rounds to the nearest step on its own, a tie goes up, and less than half a step is 0:00. Rows are not balanced against each other. A half-typed number stays on its day. A typed number is kept only when it names other whole minutes than the row shows, see [Log hours from the day](#log-hours-from-the-day).
- **Comment for the tracker:** at most 32,767 characters, Jira's maximum. Since card #177 a row with no comment of his offers one, made from the notes of its work entries. A comment equal to that offer is not his own, since card #179.
  - **The offer.** Each note once, in the order of the entries' starts, joined by "; ", and cut to the maximum. It is editable.
  - **Offered from** the notes of work entries and of meeting entries, entries made from the calendar included. **Never offered from** breaks and accepted proposals, which give no note. Since card #205 a meeting's note is the title he confirmed. A meeting's title goes to a tracker only as that note, through the comment he sees before sending, and never to logs or notifications.
  - **Sent text is his.** The comment an add sends is kept as his own, so it stays what was sent. A refused add puts the row back as it was, but keeps any comment, time or left-out he set while the add was out. An unknown outcome keeps the sent comment.
  - **Rows that hold a worklog,** or may hold one, keep what they had, so nothing sent turns "changed" when a note changes. A row whose only push is a failed send still gets the offer.
  - **Known limit.** Such a row cannot be sent with an empty comment: emptying the field offers the notes again. A flag would need a schema field, which the owner declined for now. Meeting notes are covered too (card #205).
- the issue can be changed from a picker headed "Recent", with the project's recent issues. Each key is named by the project's latest entry with a title.
- **Meetings in a row** (card #204). A meeting counts in its issue's row, as it is logged to the calendar's issue. A muted line "including 0:45 meetings" shows under the tracked time, on two lines in the Tracked column, only when the row holds meeting time. VoiceOver reads "Tracked …, including … of meetings, …". Sending is unchanged.

The panel's "Log time" button comes later. See [Sending](#time-review-sending) below for the footer, the Send button and the states after it.

- A project's time without an issue is one "No issue" row with "Choose an issue". It is never sendable.
- His changes are stored per day, project and issue in `ReviewChange`, and nothing leaves the Mac.
- **Changing a row's issue** relinks that day's entries by the entry sheet's rules, and History shows the same. A row that includes a running block is refused: "This time includes a block that is still running. Change its issue after the block ends." A refusal stays on its day.
- **Two rows on one issue.** When a relink puts a row onto an issue that already has a row that day, the merged row starts fresh. His hours and "left out" are dropped for both, so it shows the rounded tracked time and is included. Both comments are kept, joined by "; " and capped at 32,767. A move onto an issue with no row that day carries his changes.
- **A row with a worklog in the tracker** cannot change its issue. The relink is refused with "This time is in the tracker. Untick the row and send to remove it, then change the issue." (`TimeReviewError.inTracker`). Pressing Send clears the message.
- **Deleted time.** A sent row whose time is deleted stays at 0:00, so its worklog can still be removed.
- **Proposed time in a row,** since card #147. An accepted proposal ([Proposed](#proposed)) shows as "+h:mm proposed" under the tracked time. A row that has only proposed time shows "proposed" over its time. "Goes to the tracker" is the rounded tracked time plus the accepted time. The worklog of a proposed-only row starts at the first stretch's start. A row's title is the one its time entry or the agent's session gave it, otherwise the one looked up in the tracker, see [Issue titles](#issue-titles-in-proposed-and-time-review). While it loads, or when it cannot be looked up, the row shows the key alone.
- **Clear proposed time** takes the accepted part off a row. On a sent row that has only proposed time it keeps 0:00, so the next send offers the removal.
- **A relink moves the accepted part** to the new issue. Taking the issue off leaves it on the old one.

#### Time review: sending

What card #111 builds. Sending is one confirmed click, and the worklogs can be changed or removed afterwards. The rules live in `WorklogSender`, `TimeReview+Worklogs` and `SchemaV5.WorklogPush` in `DontBurnCore`, and the views in `Apps/Mac/TimeReviewSending.swift`. Only a tracker kind that declares `keepTime` gets a Send button, and so far that is Jira. With no tracker that keeps time, Time review is hidden and nothing nags, and nothing is read. Send is the only place the window reads a sign-in: `WorklogSender` makes each account's tracker once per `prepare` and per `send`.

- **The footer** reads "Tracked 5:17, going to the tracker 5:15". The status line is "Nothing has been sent yet." or "Sent. Change a number or untick a row, then send again." The button says what it will do: "Send 2 worklogs (5:00)", "Send 2, update 1 and remove 1", "Everything is in the tracker", "Nothing selected" or "Sending…".
- **The sheet** is titled "Send to the tracker?", then "To <site>", then one step per row: Add, Update or Remove. Nothing goes out before he confirms. Unticking a sent row means remove. The app never sends by itself.
- **Before the sheet** the app only reads. It looks each key up (its title, and whether it exists), checks the account, and reads the worklog before an update or a removal. Opening a day reads no worklog. Titles are the one thing read then, see [Issue titles](#issue-titles-in-proposed-and-time-review).
- **A worklog changed in Jira by hand.** When Jira's hours or comment differ from what was sent, the sheet shows an amber line: "The tracker has 0:20 and "…" now, changed there since it was sent. Yours replaces it." His click decides. A worklog deleted in Jira (404) turns the row back to "not sent".
- **The start.** A worklog starts at the row's first entry that day, in the Mac's time zone. For an entry from the day before, it starts at midnight.
- **Row states:** to send, in the tracker, "changed, tracker has 0:30", failed with its reason, and left out. A row also has a note when its tracker account is gone, or when the worklog went to another account.
- **Failure reasons:**
  - "The tracker asked to wait. Try again in a few minutes."
  - "No answer came, so the tracker may have it. Trying again looks for it first."
  - "The tracker could not be reached. Nothing went out. Try again."
  - "The tracker's answer could not be read. Try again later."
  - "The Keychain did not give this account's sign-in. Send again to be asked again." (`WorklogFailure.keychainRefused`). It clears the row's maybe-sent mark, because nothing went out.
  - "The account's sign-in is missing. Remove the account in Settings and add it again."
- **One failure does not stop the others.** Retry is the same button, never automatic.
- **Sending twice never makes two worklogs.** A row whose add may have been made is looked for among the issue's worklogs before it is added again, by author, a start within a minute, and the seconds. Only a match is taken as sent.
- **Estimates.** Jira's defaults are kept, so adds and removals change the issue's remaining estimate, as Jira's own Log work does, and Jira notifies the people it usually notifies.
- **The sidebar** shows an amber count beside Time review: today's rows waiting to be sent, updated or removed. Other days are not counted. The sidebar stays 210 pt. An accepted proposal counts in this amber badge, because it is tracked time a tracker has not received.
- **Not built:** Tempo, which the owner does not use, and sending a week at once.

### Issue titles in Proposed and Time review

What card #189 builds. The rules live in `IssueTitles` in `DontBurnCore`, and `TrackerConnections.issueTitles(in:)` keeps one per store for the launch.

- **A title the row has wins.** A title from an agent's session or a time entry is shown, and a row with its own title starts no lookup. Otherwise the title is looked up in the tracker.
- **When.** Opening Proposed or Time review is his action. That includes Time review from a day's "Review…" and "Log to KEY…". Each opening reads each account's sign-in at most once, see "Keychain reads" under the session column. A day change in Time review looks up that day's keys in the same opening. It may make the tracker of an account this opening has not needed yet, because the day change is his click. It never makes one for an account that failed in that opening.
- **Which account.** A proposal uses its project's account. A Time review row uses the account its worklog went to, otherwise the project's.
- **Kept in memory** for the app's run, by account and key. No schema change. At most 4 lookups run at once, and only when the tracker can look up.
- **While loading, and after a failure or a denial,** the row shows the key alone, with no spinner. A failed or silent tracker never marks an issue "not found". A key whose lookup got an answer, found or "no such issue", is not looked up again for the run. A failed key is tried again at the next opening. After a denied Keychain read, that account's tracker is not made again until the page is opened again, or until a picker, Test, Send or a relaunch.
- **Worklogs** are still read only at Send. This changes the card #111 rule "the app does not read Jira when a day opens", for titles only.
- **Logs.** One info line per tracker made, in category `trackers`, with the account's identifier only, never a key or a title.
- **Known limits:**
  - Rows that appear while a page is open, such as after an Accept, get their title at the next opening.
  - Titles are kept by account and key. A Trello `#44` names a card only within its board, so if Trello projects ever reached these pages, the key would need its board too. Today they cannot, because Trello keeps no time.

### Proposed

What card #147 builds. The agents' time on an issue, offered for logging. The rules live in `ProposedTime` and `AgentTimeLog` in `DontBurnCore`, and the view in `Apps/Mac/ProposedView.swift`. The look follows Time review.

- **Recording.** For each agent session, the stretches it was "working" on an issue are kept in `AgentTime.json` next to `Local.store`, in the folder named after the bundle identifier. The file belongs to this Mac and is never synced. A stretch is kept only while the session is working, has a current issue, and its folder lies in a project.
- **What ends a stretch.** A Stop, a permission prompt, a change of issue or project, or a SessionEnd ends it at that event. A `/clear`, `idle_prompt`, or 30 minutes with no hook event cut it at its last event and mark it as cut.
- **Parallel sessions** on one issue each count. They are not merged. He removes a duplicate himself.
- **Old stretches.** Stretches older than 14 days, and closed proposals one day later, are dropped at each event, at load and at each change of day. A file that is missing, cannot be read or is over 16 MB loads as empty.
- **A proposal** is one per day, project and issue, for today and the 13 days before. Agent time is the sum over sessions in whole minutes. His own time goes on top: 15 minutes by default, 0 to 120, one value for all workspaces. The total is rounded by the workspace's step, at most 24 h.
- **A block already on the issue.** Its time that day is shown beside the proposal and is not subtracted.
- **Which projects.** Only projects that are tracked and whose tracker keeps time (`keepTime`). Trello and untracked projects never are.
- **The sidebar item** is "Proposed", with the `sparkles` icon, after Time review. Its count is grey, not amber, because amber means only tracked time a tracker has not received yet. It shows when the switch in Settings, Sessions is on and some stretch could still be proposed (inside the window, in a project that is tracked and keeps time), and since card #206 also while a calendar counts and a meeting waits ([Meetings](#proposed-meetings)). The count adds the waiting meetings, so the sample at the fixed time of the [Proposed meetings](#proposed-meetings) sample data shows 11: 3 agent rows and 8 meetings.
- **The page** has day headings, project headings as in Time review, and one row per issue: Agent, You, To log, Block (or "-"), a "cut" mark, then Accept and Dismiss. The column header shows only with agent rows.
- **Accept** stores the minutes as an accepted proposal (day, project, issue, minutes, start) and creates no time entry. History and Today show only timer time. Time review shows it as [above](#time-review-the-hours-are-yours-to-change). Accepting again, or accepting onto minutes a relink moved there, adds. Accept also clears the hours typed on that day's row and switches the row back on if it was left out. The row's comment stays. Nothing is sent by accepting. Sending stays in Time review, through its sheet.
- **Dismiss.** A dismissed or accepted proposal does not come back for that day. Later agent work on that issue that day is not proposed again. The owner has an open question on this.
- **Without the hook,** with the switch off, or with no project that keeps time, there is no agent time, and with no waiting meeting either there is no item and no page, and nothing else changes. Nothing is recorded while the switch is off.
- **Known limits of agent time:**
  - A single tool running over 30 minutes with no event is cut.
  - An issue chosen by the owner while the agent works takes effect at the session's next event.
  - The shown agent time can trail the last tool event by up to a minute.
  - With no hook events, a stretch can stay in the file up to a day past 14 days. It is never shown.
  - While the app is not running, `AgentTime.json` keeps old stretches until the next launch drops them.
- **Issue titles,** since card #189. Each row shows what its issue is about, so he can Accept, Dismiss or Send without opening the tracker. See [Issue titles](#issue-titles-in-proposed-and-time-review).
- **The sample data** has stretches for ACM-412 (two sessions), ACM-436 (cut) and ACM-415 (yesterday). ACM-412 has the agent's title. ACM-436 and ACM-415 have none, so the sample trackers' answers give theirs. The mobile app's ACM-413 is not proposed, because that project keeps no time. The `none` and `no-hook` scenarios have none.

#### Proposed meetings

Card #206, the look approved by the owner on 2026-12-14. A counted meeting that is over and not added is offered in Proposed, and Accept adds it with its issue. The rule is `ProposedMeetings` in `DontBurnCore`, the views are `ProposedMeetingsViews.swift` and `ProposedView.swift` in `Apps/Mac`.

- **The rule.** It lists the meetings that the day view offers "Add as meeting" (`MeetingOffers` over `TimeOffDay`). So a meeting counts, is over, is not added, is not "Not going", and is not on a day off or in a workspace that is off, unless it is worked anyway. It covers today and the 13 days before, each meeting once, on the day it starts. A meeting with no key is never listed. Meetings of every workspace are listed, also one with no tracker that keeps time.
- **The look.** Under each day's heading a "Meetings" heading, drawn like a project heading, with a muted "Issue" over the issue column. Each row has the workspace dot, the title and time, the issue key over its title or "–", then Accept and Dismiss, in the agent rows' columns. The page header shows only with agent rows.
- **VoiceOver** reads one sentence per row, such as "Acme weekly, from 9:30 to 10:00, issue ACM-412 …" or "…, no issue", and "Accept <title>" and "Dismiss <title>". The "Issue" label is hidden from VoiceOver.
- **The issue a row shows** is the one the [meeting form](#the-meeting-form) opens with: the calendar's issue for the meeting's month, else the issue every block during the meeting shares, else none. It is none while "An issue per month" has no issue for the month, so Accept asks first. It follows the calendar's choices as they stand, so a change in Settings or in the new-month prompt shows at once.
- **Accept** is the day view's "Add as meeting" (`MeetingDesk`): the workspace question for a calendar with no workspace, the new-month prompt when needed, then the meeting form. Escape or Cancel adds nothing, and the meeting stays.
- **Dismiss** hides that meeting (one occurrence of a series) for good and counts no time. The day view still offers "Add as meeting". The mark is kept in `AgentTime.json` by the meeting's key with its start day. It stays on this Mac, is never synced and needs no schema change. It is dropped one day after its day leaves the 14 days, as closed proposals are. A file written by 0.5.1 or earlier, without the field, loads with its stretches and closed proposals. It is saved whatever the proposals switch says.
- **The page with meetings alone** has no column header. "Nothing proposed" shows only with neither agent rows nor meetings.
- **Redraws** at each meeting's end and at a change of day. With a fixed time it never redraws on its own.
- **When the part is missing.** With no calendar access, or no calendar that counts, there is no group, and Proposed is shown or hidden as before.
- **Known limits.**
  - A dismissal is per Mac.
  - A dismissed meeting moved to a later day can come back for the window's last days.
  - Right after a calendar's workspace changes in Settings, its rows can show "–" until the calendars are read again, at once.
  - The form shows no day yet: Backlog card #216.
  - The sidebar works out 14 days of offers at each draw (`ponytail:` in `Apps/Mac/MainWindow.swift`).
- **The sample data.** The weekday mornings are fully tracked, so the group shows weekend meetings. At `-DontBurnFixedTime 2026-01-12T09:41:30+01:00`, yesterday (Sunday) shows Acme weekly.

### What phase 1 builds

A list of the day instead of the timeline, and corrections by hand. The rules for the entries live in `DayLog` and `EntryEditor` in `DontBurnCore`. What the list shows lives in `DayList`, see "What the list shows" below.

- **Opening.** ⌘O in the compact panel closes the panel and opens the window, once per press. The right-click menu has "Open the window" on ⌘O. The app stays an accessory app with no Dock icon. The window follows `-DontBurnAppearance`.
- **The sidebar** is 210 pt and holds Today and History, and since card 110 Time review. Card 60 added last week's totals at its bottom ([below](#what-phase-2-builds)). The timeline came with card 128, see [The timeline in Today](#the-timeline-in-today), and Sessions comes with its phase.
- **A day** (in Today since card #174) opens with the same table as Week and Month, since card 83: a row per workspace with its dot, its projects indented under it, the columns Work, Breaks and Total, then a Total row. It counts the one day by the rules of [the Week and Month table](#what-phase-2-builds), with active workspaces in the order from Settings, then archived ones, each only when it has time that day. The table is the list's first row, so a day with many projects scrolls as one. Below it a column header: Time, Workspace with its dot, Kind, Length and Note. The subtitle names the day alone.
- **Lengths** are whole minutes, rounded down per entry, and every total is the sum of the rows.
- **The running entry** reads "21:31–now" and counts up.
- **An entry across midnight** shows on both days with its part, "23:30–0:00" and "0:00–0:30", and is stored once.
- **Nothing on the day:** the table is left out, as in Week and Month, and one muted line stands in the middle. See "What the list shows" below.
- **Editing.** A click on a row edits it, and its context menu has Edit…, Split… and Delete…, and with a tracker that keeps time "Log to KEY…" after Edit… for an entry with an issue, see [Log hours from the day](#log-hours-from-the-day). Split… came with card 60 ([below](#what-phase-2-builds)). The sheet has Start, End, Workspace, Kind and Note. Kind offers work and break, plus meeting for a meeting. The workspace picker lists the active workspaces, plus the entry's own one if it is archived. Changing the workspace clears the entry's project.
- **Add (+)** stores a manual entry with no block. It starts as the latest free half hour before now on Today, and the latest free hour ending by 10:00 on an earlier day.
- **Delete** asks once.
- **Refusals.** Every change is checked, and a refused one shows its sentence in the `bad` color: no workspace, an end not after the start, an end in the future, or an overlap with another entry, the running one counted up to now.
- **A running block's entries**, paused ones included, take only a note and cannot be deleted until the block ends, because the timer derives the block's end from the gaps between them. This is the owner's decision. Since card #175 the block is one row in the list, in place of its entries, as on the timeline. So on Today their note-only Edit cannot be reached.
- **A past day** in Today, which History's Day showed before card #174, takes the same corrections.
- **Without a store** the window says "The data could not be opened".

#### What the list shows

Since card #175 the List shows the same day as the timeline, as rows, in `Apps/Mac/DayListView.swift` and `DayListRow.swift`, fed by `DayList` in `DontBurnCore`. A later day is never an empty page. These are the owner's decisions on card #175.

- **The columns** stay: Time, Workspace, Kind, Length and Note. Each kind of row carries its timeline cue.
  - An entry is as before.
  - The running block is one row in place of its own entries. Kind says "running", "paused" or "on a break", and Note says how long is left.
  - A planned block has a dashed dot and reads "planned", or "missed" once its time has passed. Its length is muted. Its Note shows the project or issue, then the block's note, as the timeline shows it under the block's name: one line, line breaks as spaces, and nothing for a blank note (card #193).
  - A planned break has the cup and reads "planned", or "taken".
  - A meeting has a grey dot and the calendar's workspace, or a muted "no workspace". It reads "meeting", "not tracked" or "not counted", and a meeting that does not count is hatched. A meeting marked "Not going" is muted like a free row, with a faded dot and "not going" in the Kind column (card #185). A meeting row offers its step, "Add as meeting", "Count for <workspace>" or "Remove from tracked time", and a counted one shows its workspace and reads "counted". See [Meetings on any day](#meetings-on-any-day).
  - Time off for part of a day has the away door, is hatched, and reads "off".
  - Free time is a quiet, muted "Free" row.
- **The order** is the timeline's: by start, then by the order the timeline draws its parts in (entries and meetings, time off, then the plan's blocks, breaks and openings). The rule is in `DayList`, next to `DayTimeline`.
- **The totals table** stays above the rows when the day has tracked time.
- **An empty day** shows one muted line when it has no rows apart from free time: "Nothing planned for <weekday>. Draw on the timeline." for today and a later day, and "Nothing tracked on <weekday>." for a past day.
- **Keys.** Return, Space and a click do the same.
  - On an entry they open Edit.
  - On a planned block or break they open its form.
  - On a free row they open the plan form at the start of the opening, with no length drawn.
  - On a meeting they take its step, as in [Meetings on any day](#meetings-on-any-day), on a past day too. On a skipped one they mean "Going after all" (card #185).
  - On time off, the running block and a past day's plan they do nothing.
  - **I** (and ⇧I) on a chosen planned block opens the form to insert into it, see "Inserting into a planned block" below. ⌘ keys pass on.
  - On a meeting that is neither added nor counted, Delete means "Not going" and ⇧Delete "Not going to any" (card #185).
  - Delete and Fn-Delete ask "Delete this entry?" on an entry, and do nothing on a note-only one. On a planned block or break they remove it at once, and nothing stays chosen. A refused removal says why in one line at the bottom, which VoiceOver reads. Elsewhere they do nothing.
- **Adding to a planned block.** The list's new-item form adds through `DayPlanner.insert`, as the timeline does. When planned blocks are in the way, the form says "Add and split / shorten / replace …", and Add does that. See [Insert into a planned block](#insert-into-a-planned-block) for the rules.
- **Inserting into a planned block** (card #197). A planned block's row of today or a later day offers the timeline's Insert: "Insert here…" in its right-click menu, the key I, and VoiceOver's "Insert…". The rule is the timeline's, `PlanChoice.takesInsert(_:now:)` through `DayList.blockTakingInsert(on:now:)`. A missed or started block, a break, a meeting, an entry, free time, the running block, time off, a past day's planned rows and an entries-only day offer nothing: no menu, no action, and I does nothing. All three ways open the same form as the timeline's I, with no clicked time: at the block's start, or for a due block at the next quarter hour when that leaves 15 minutes, otherwise the next minute, cut at the block's end. In the block's last partial minute nothing opens. `NewPlanItem.init?(inserting:at:now:)` computes it for both views. After Add the rows match the timeline's, split parts included, and the new item's row is chosen (`DayList.chosen(afterAdding:)`).
- **Undo.** ⌘Z, Edit ▸ Undo Insert, undoes an insert made from the list's form, through the same code as the timeline. It is offered only when the insert cut a planned block. After the undo nothing is chosen (`DayList.chosen(afterUndo:from:)`), and a refused undo keeps the choice. Edit ▸ Undo Insert covers an insert from "Insert here…", I or "Insert…" as well. A refused undo says why in the list's refusal line, the one at the bottom that also shows a refused removal. The undo is dropped when the day changes or the list closes, and there is no redo.
- **A past day** shows its meetings and its plan. Its planned rows are read only, and its meetings offer their steps. Its entries can still be edited.
- **No calendar:** there are no meeting rows and no time-off rows.
- **VoiceOver** reads each row with the timeline's wording, in the same order. A planned break is read with the same words on both views. A free row has the actions "Add block…" and "Add break…", and a meeting has the actions of [Meetings on any day](#meetings-on-any-day).
- **Without a readable day.** This holds in both positions of the Timeline/List switch, on today, a later day and a past day. If the entries cannot be read, the page says "The entries could not be read". If the plan cannot be read, the first row says "The plan could not be read. Only the entries are shown." If the timeline cannot be read, it says "The timeline could not be read. Only the entries are shown." Below that line come the day's entries alone, with Edit, Split and Delete, and the totals above them when there is tracked time. With no entries, the line stands alone, with no "Nothing planned…" or "Nothing tracked…". The list has no meeting, planned, free or time-off rows then. The plan is read first, and when it fails the timeline is not read. The line has the look of the list's other refusal lines. The rule is `DayRead` in `DontBurnCore`. Each failure is logged once per read, with no personal data. The Dev build cannot make a read fail, so tests cover it.
- **Known limits.** When the plan or the timeline cannot be read, the Timeline/List switch still shows Timeline over the entries-only list, and with a calendar connected the time-off bands keep the timeline's inset. A planned block's note about working hours is not shown in the list, only on the timeline. At 601 pt the list cuts its Length column (card #183).

### What phase 2 builds

Card 60 built History's week and month, last week's totals, splitting an entry and the CSV export. The rules live in `HistoryRange`, `RangeTotals`, `EntryEditor` and `EntryExport` in `DontBurnCore`. No schema changed.

- **Weeks and days follow the Mac's setting.** A week starts on the system calendar's first weekday and always shows seven days. A day ends at midnight in the Mac's time zone. This is the owner's decision ([decisions.md](decisions.md)).
- **The header.** A Week | Month switch sits at its right, then Export…, then previous and next. Card #174 took the Day view out, because its days show in Today. Week and Month open on the current week and month, today included and counted up to now, and Next stops there.
- **The subtitle** names the range and its total, such as "16 – 22 Nov 2026, 27:45 tracked" or "November 2026, 92:15 tracked".
- **The chart** stacks each bar in the workspace colors, with the bar's total above it. A week has a bar per day, labelled with its date, such as "Mon 16", and an empty day is an empty bar labelled 0:00. A month has a bar per week, such as "16–22", that counts only the week's days inside the month.
- **A click on a bar** opens it: a day's bar opens Today on that day, today's bar included, and in Month a week's bar opens that week. A bar that starts after now is disabled.
- **The table** under the chart has a row per workspace with its dot, its projects indented under it and, since card 109, their issues, and the columns Work, Breaks and Total, then a Total row. Entries without a project count under the workspace alone, and a break that does not count is in no number. Every number is the sum of the day views.
- **Nothing in the range:** "Nothing tracked". A range that cannot be read says "The entries could not be read".
- **Last week** sits at the bottom of the sidebar: its time per workspace, which doubles as the legend for the charts, or "Nothing tracked".
- **VoiceOver** reads each bar as one button with its days and the time per workspace, such as "Monday, 16 November. Acme, 3 hours. Globex, 2 hours, 30 minutes. In all, 5 hours, 30 minutes.", and pressing it opens that day or week. Each table row reads as one sentence.
- **Split…** in an entry's context menu, on Today, a past day included, opens the "Split entry" sheet: the entry, "Split at" in clock minutes, and the first and second part it makes. Only an ended entry splits, so Split… is disabled for the running entry, for the entries of a running block, paused ones included, and for an entry too short to leave a minute on each side. Both parts keep the workspace, project, kind, note, source and block, and each can then be changed. A split loses no minute, by the rule in [features.md](features.md#rules-worth-fixing-early).
- **Export…** saves the shown week or month as a CSV file. Since card #174 there is no one-day export. The save panel is a sheet on the window, and nothing is written until Save. The file is named after the range, such as `2026-11-16–2026-11-22.csv`. When the file cannot be written, an alert says "The file could not be saved".
- **The file** starts with a UTF-8 byte-order mark, ends each row with CRLF and quotes as RFC 4180 says. Its columns are date, start, end, minutes, kind, workspace, project, issue, issue title, note and source. An entry belongs to the range it starts in, and its row has the real start and end, in ISO 8601 with the offset, and the whole entry's whole minutes. The date is the start's local day. The running entry has an empty end and empty minutes. A text field (kind, workspace, project, note or source) that begins with `=`, `+`, `-`, `@`, a tab or a carriage return gets a leading `'`, so a spreadsheet reads it as text.
- **A day's table.** Card 83 put this table above the list of Today, including a past day, over that one day ([above](#what-phase-1-builds)).

The owner approved the look, with three deliberate differences from the prototype: the subtitle gives the total in h:mm ("27:45 tracked"), the day labels carry the date ("Mon 16"), and a week still to come cannot be clicked.

## Out of office

An Out of office entry in a calendar is not a meeting. It says the user is not working, so the app marks the day and stays quiet. Built on card #131, with the owner's decisions of that card. The day plan's handling of a workspace that is off is on card #133, see [Today: plan the whole day](#today-plan-the-whole-day).

- **A workspace is off.** It belongs to the workspace whose calendar the entry is in. In the quick start list, that workspace's row is hatched in its colour, its dot is outlined, and "Out of office all day" stands in place of its length. Or "Out of office until 13:00" while a timed entry runs, "Out of office for the rest of the day", or "Out of office from 13:00". The other workspaces start as usual. A timed entry that has not begun only says "from"; it asks nothing yet.
- **Starting anyway takes one confirmation.** A click or a number key on a workspace that is off opens a second step inside the panel, not a dialog: "Start Globex anyway?", how it is off, and "The time off stays in History, marked as worked anyway.", with "Start anyway" on Return, Back, and Escape to go back. Nothing starts until then. The command bar asks with a second Return, and the right-click menu with a "Start anyway" in a submenu, see [Command bar](#command-bar) and [Right-click menu](#right-click-menu-on-the-menu-bar-item). A command from outside the app is refused, because it cannot confirm.
- **The whole day is off** when that leaves nothing planned for today, or when the user took the day off for every workspace. The menu bar says "Off" with an away icon, see [Menu bar item](#menu-bar-item). With nothing running, the panel says "Day off" with who is off ("Globex is out of office", "Acme and Globex are out of office" or "You took the day off"), then "No reminders today" over "Nothing else is planned, so untracked time is not counted.", and "Start a block anyway" on ⌘N below. That button opens the custom block form, and its Start asks nothing more, because the button was the confirmation. The number keys still start a workspace, asking first for one that is off. The panel keeps its expand button.
- **Today.** A band at the top, hatched in the workspace's colour, says "Globex is out of office all day", or "until 13:00", "for the rest of the day" or "from 13:00", with a "Work anyway" button. A day off for every workspace says "Every workspace is out of office". "Work anyway" only marks the time off worked anyway and the band goes. It never starts a timer. That workspace's meetings are hatched and marked "not counted", with "Globex calendar, not counted" beside the title, or just "not counted" in a narrow lane, and "Meeting, not counted" for a meeting with no workspace while every workspace is off. They are not offered as "Add as meeting". On the timeline, time off of only part of the day is an item of its own, hatched in the workspace's colour, such as "Globex out of office until 13:00", and never a meeting. VoiceOver adds "not counted" to such a meeting. The summary and "Day off" in place of hours are card #133.
- **History keeps the mark,** so a short week does not look like forgotten time. A past day, shown in Today since card #174, has one hatched band per workspace with time off, as today's, with no button, and "worked anyway" after it when the user worked during it. Week and Month mark each bar of a day or week with time off with a small hatched tag, "Globex off" or "Day off" for every workspace, and list the days in words under the chart, under "Time off", such as "Tue 8 Dec  Globex out of office all day, worked anyway". VoiceOver reads each bar's time off in sentences, and a bar of several days names each day: "Monday 7 December: Globex out of office all day, worked anyway." A past day's entries are read from the calendar when History is opened and never copied, so with no calendar only a day off by hand shows. This is the owner's decision on card #131.
- **Part of a day.** If it covers only part of a day, only those hours are off. A workspace is off all day when its marks cover its own working hours, or the day's hours when it has none. The day's hours are set in Settings, General, and are 9:00 to 17:00 until then, the same on every day. A timed entry over a workspace's hours counts as all day. A day off by hand for every workspace covers the whole working day. The whole day is off as before, each workspace read during its own hours.
- **Quiet means the nags only.** On a day off, nothing counts untracked time in the menu bar, "Off" wins over a due block, and the question about time away is not asked. Card #134's alerts for a planned block that is due stay quiet too, and so does card #188's "due" in the menu bar: the notification and the sound are not made for a block whose workspace is off at its start, nor for one whose workspace is off all day, and a block after an all-day Out of office is not announced either. The panel still shows the block, and starting it asks "Start anyway" first. Every alert of a block, started anyway or not, works as always: the warning, the end and the rhythm's breaks. Session alerts always stay.
- **Working anyway makes nothing off for the rest of that day.** A start the user confirmed, or "Work anyway", marks the time off of that workspace that is not yet over worked anyway: later entries that day, and a day off for every workspace, included. What is already over stays off. The mark stays in History as "worked anyway". Once every mark is worked anyway, the workspace is no longer off and the day is no longer quiet. A start for a workspace with no mark of its own, such as Personal with no calendar on a day off for every workspace, marks nothing, so the day stays quiet.
- **By hand.** The command bar takes a day off, for one workspace or for every workspace, and takes it back. The right-click menu's "Day off" submenu does the same. It is for today only. A day off from a calendar entry cannot be taken back in the app, and the bar says so.
- Out of office is never a meeting and never time worked. It is not logged anywhere. Sending anything to anyone about being away is not part of the app.
- **Without time off,** nothing changes, with the by-hand "Day off" items in the bar and the right-click menu as the one addition. The same holds without calendars, which are optional, and the whole day is then off only by hand.

## Settings

Seven tabs: General, Workspaces, Rhythm, Sessions, Trackers, Calendars, Shortcuts.

**Names.** The name of a workspace, a project or a preset is stored as typed. One that is empty or holds only whitespace, such as spaces, tabs or line breaks, counts as no name, and only what is shown changes. It reads "Unnamed" in the lists and pop-ups here, the confirmations, the panel, the right-click menu, the command bar and the window. A few places have their own wording instead: the menu bar item shows only the time, the panel's header only the dot, a session row its folder's name, and the notifications and the panel's break line leave the name out or say "work", such as "Block finished" and "5 min break, then back to work". A name with spaces around its words is shown as typed, except in the menu bar item, which trims them. Export, sorting, the names of new items and the command bar's search use the name as typed. Since card 79, the rule is `String.isBlank` in `DontBurnCore`.

### Workspaces

A list on the left with + and −, the chosen workspace on the right:

- name and color, from the six swatches
- default block length, and rhythm: the preset's name, and its minutes below ("25 min focus, 5 min break")
- its projects, described below
- the rounding step, and a switch: "Breaks count as working time"
- working hours: the switch "Own working hours", with Starts at and Ends at rows while it is on, see below
- its quick start key ("Shown on key 1")

The order of the list is the order of the quick start presets and their number keys. Removing a workspace archives it: it leaves the menus and its history stays.

#### What phase 1 builds

The window has a fixed size of 760 × 470 pt and two tabs: General, with the alert switches described under [Sounds and notifications](#sounds-and-notifications) and the version at the bottom, and Workspaces. Card 59 added the question about time away to General ([its section](#the-question-about-time-away)), and card 62 the [Start at login](#start-at-login) switch. Phase 2 added the [Rhythm](#rhythm) tab, card 49 the [Sessions](#sessions) tab after it, and card 61 the [Shortcuts](#shortcuts-1) tab after Sessions. So the tabs are General, Workspaces, Rhythm, Sessions and Shortcuts. The other tabs and rows arrive with their phases.

Since card 78 Settings opens on the display that was clicked and takes the keyboard, also while another app is in full screen. Every way in works the same: "Settings…" in the right-click menu, the panel's "Settings…" with no workspaces, and "Open Settings, Sessions". Before, SwiftUI kept the window off a full-screen Space, so macOS moved it to another display, and it refused the app's request to come forward. The button is `OpenSettingsButton` in `Apps/Mac/SettingsView.swift`.

- **The Space.** The window joins the Space in front, as the panels do, also another app's full-screen Space.
- **The display.** When the window is not fully inside the display under the pointer, it opens centered on that display, at its own size. On a display too small for it, its top-left corner stays on the display. This holds without a full-screen app too: a window left on another display, or partly off one, comes to the display under the pointer. A window already inside that display stays where it was.
- **The keyboard.** The app asks to come forward with the app in front as the source, which macOS allows, so Settings takes the keyboard. When the window is not found right after it opens, the app is still asked to come forward, as before.
- **Closing.** When Settings closes while the app is still in front, the front goes back to the app the user was in right before: the one in front at the last opening, or the one the user last switched to while Settings was open. It stays with the app while another of its windows is open to work in, such as the main window. Panels and a minimized main window do not count. Closing Settings from another app activates nothing.
- **A known limit.** A main window open on another Space counts as open. So closing Settings over a full-screen app then keeps the front with this app, as before card 78.

Since card 50 the window opens on the tab it was left on. The app keeps the tab by name in its own defaults, as `settings.tab`, with the sample data too, and a missing or unknown value opens General. SwiftUI's own memory of the tab is not used, because it stops once the app chooses the tab, as the expanded panel's "Open Settings, Sessions" does.

- **The list** is 220 pt wide, with + and − below it. Rows are reordered by dragging.
- **The form** holds the name, the six swatches, a "Default block" pop-up and "Shown on key N". From the tenth workspace on, it says "No number key". VoiceOver reads the name field as "Name", as on the Rhythm tab.
- **The default block** is chosen from a fixed list: 25 min, 30 min, 45 min, 1 h, 1 h 30, 2 h, 3 h and 4 h. A stored value outside the list is kept and shown as an extra choice.
- **The rhythm** row, added in phase 2, is a pop-up between "Default block" and "Shown on key N": "None" and every preset by its name, with the chosen preset's minutes muted below it, such as "25 min focus, 5 min break". With no preset it offers only "None". A long name is cut off. A block that already runs keeps its rhythm.
- **Working hours**, since card #146, are a row after the rhythm, the rounding step and the breaks switch and before the quick start key, with the switch "Own working hours". Turning it on starts from the day's hours, and turning it off clears them. While it is on, Starts at and Ends at rows show, the same steppers as Settings, General (`WorkingHoursStepper`): 15-minute steps, from 0:00 to 24:00, at least 15 minutes. VoiceOver reads them as "Own working day starts at" and "Own working day ends at". The form scrolls, as the project form does. The hours are `Workspace.workingHoursStart` and `workingHoursEnd`, minutes after midnight, and none when empty. A pair that makes no valid hours reads as none: one side only, an end at or before the start, under 15 minutes, or past midnight. With the sample data Acme has 7:00 to 9:00, Globex 9:00 to 17:00 and Personal none.
- **Rounding and breaks**, since card 137, sit in the form between the rhythm and "Shown on key N" and save at once, like the other rows. On an archived workspace they are read-only. The rules were already in force, so only the setting is new. Stored entries never change.
  - **Round to** is a pop-up with 1, 5, 10, 15, 30 and 60 min. A stored value outside the list is kept and shown in its sorted place. It shows only when Time review can show one of the workspace's projects: a project whose time is tracked and whose tracker keeps time, so far Jira. This is the rule of the Time review item in the sidebar. With the sample data only Acme shows it, at 15 min.
  - **Breaks count as working time** is a switch shown for every workspace, because it also changes that workspace's Today and History totals, with a tracker or without. With the sample data Acme and Globex are on and Personal is off.
  - A row already sent to the tracker reads "changed, tracker has h:mm" after a change of step or switch, and updates on the next send. A number the user typed stays. Nothing is sent without a click.
  - The choices live in `WorkspaceRoster` and the form in `Apps/Mac/WorkspaceForm.swift`.
- **+** creates "New workspace", then "New workspace 2" and so on, counting archived names too. It gets the first color no active workspace uses (key `a` when all six are used), 1 hour, and the last place. Its name is focused and selected.
- **−** archives after one confirmation. Nothing deletes a workspace.
- **Archived workspaces** sit in a collapsible "Archived" section under the list, with dimmed rows. Choosing one shows it read-only with a Restore button. Restore puts it last.
- **No active workspaces:** a centered "No workspaces yet" with "Create a workspace", and below it the archived workspaces, if any, each with Restore.
- **The store could not be opened:** the Workspaces tab says "The data could not be opened".

The prototype does not draw the Archived section, the empty state or the list of block lengths. The owner chose the looks above. The rules live in `WorkspaceRoster` in `DontBurnCore`.

#### Projects, from phase 3

The chosen workspace lists its projects.

- Projects are added, renamed, reordered, archived and brought back. Nothing deletes a project.
- Each has a name, a "Track time" switch, on by default, and its folders, added with the system's folder picker and removed again. A folder belongs to one project at most.
- A session started in a project's folder, or below it, shows up under that project and its workspace. When two project folders hold it, the deepest one wins.
- Folder paths belong to this Mac and are never synced.
- Switching "Track time" off keeps the entries the project already has, and a note next to the switch says so.
- Since card 104, a project also names its issue tracker and the project or board there. A project without a tracker that keeps time never appears in time review. The row is described under [Trackers](#trackers).
- A workspace without projects works as in phase 1, and nothing asks for one.

What phase 3 builds:

- **The switch.** A "Workspace | Projects" switch sits at the top of the chosen workspace's side. The Workspace page is the form above, unchanged. The switch keeps its page when another workspace is chosen, and + for a new workspace goes back to the Workspace page, with its name focused.
- **The Projects page** is one bordered box under the switch: the project list, about 160 pt wide, with + and − below it, and the chosen project's form beside it. Rows are reordered by dragging. Archived projects sit in a collapsible "Archived" section under the list, with dimmed rows, by name.
- **+** creates "New project", then "New project 2" and so on, counting the workspace's archived names too. Its time is tracked, it goes last, and its name is focused.
- **The form** holds the name, the "Track time" switch with the note "Its entries stay when this is off." below it, and Folders. The labels sit in a column as wide as the widest one. VoiceOver reads the name field as "Name". The form scrolls when the folders make it taller than the window.
- **A folder row** shows the folder's name, and below it the path, with `~` for the home folder and shortened in the middle. The full path is in a tooltip. A remove button ends the row, and removing takes no confirmation.
- **"Add folder…"** opens the system picker, for folders only, one or several at once. A folder is kept with its symlinks resolved. A folder that another project already holds, in any workspace and archived or not, is refused below the button: "“<folder>” already belongs to <project>." A folder the project already holds changes nothing.
- **−** archives after one confirmation: "Its history and its folders stay. You can restore it from the Archived list." Nothing deletes a project.
- **An archived project** is shown read-only, with an "Archived" line and a Restore button. Restore puts it last.
- **An archived workspace:** the page is read-only and says "Read-only while the workspace is archived." Nothing can be added, archived, moved or restored.
- **No projects:** the page says "This workspace has no projects." and offers "Create a project", except in an archived workspace.
- **The local store could not be opened:** the Folders row says "The folders could not be opened." Everything else works.
- **The folder rule,** ready for the sessions later in phase 3: a path belongs to the project whose folder holds it, and the deepest folder wins. Whole path components are compared after symlinks are resolved, so `~/code/acme` does not hold `~/code/acme-web`. Archived projects and the projects of archived workspaces are skipped, but their folders stay taken. Only an absolute path counts: a relative or empty path belongs to no project, and adding one as a folder is refused. The picker always gives absolute paths, so the user never sees this.

The prototype does not draw this page. The owner chose the layout above. The rules live in `ProjectRoster` and `ProjectFolders` in `DontBurnCore`.

### Rhythm

The focus presets: a name, the minutes of focus and of break, a long break after a number of rounds, and what happens when a break ends: work resumes by itself, or the block waits paused for Resume. The app comes with 25 and 5, with a 15-minute long break after 4 rounds, and 50 and 10, with none. Both resume by themselves. "None" is not a preset: it is a workspace without one. A workspace names its default preset in Workspaces, and "Custom block" may choose another, or none, for one block. A preset that a workspace uses cannot be removed.

Card 57 built the rhythm in the timer engine and the two presets, and card 58 the screens. No workspace has a preset until the user chooses one, so until then every block looks and runs as in phase 1. The rules are in [features.md](features.md#rules-worth-fixing-early), and they live in `FocusRhythm` and `TimerEngine` in `DontBurnCore`. How a block with a rhythm looks is under [The rhythm in the panel](#the-rhythm-in-the-panel).

What phase 2 builds:

- **The tab** works like Workspaces: the presets in a list 220 pt wide with + and − below it, and the chosen one's form on the right. Every change is saved at once. It changes the preset for the blocks that start later, and a running block keeps its own copy.
- **The order** of the presets, here and in the pop-ups, is by focus minutes, then break minutes, then name. It cannot be changed by hand.
- **The form** holds Name, Focus and Break in minutes, Long break, and After a break with the choices "Resume by itself" and "Wait for me".
- **The long break** is a checkbox. While it is on, its minutes stand beside it and "after 4 rounds" below. While it is off, both are hidden. Switching it on starts at 15 min after 4 rounds, and switching it off stores 0 for both.
- **Numbers** are typed or stepped: 1 to 240 minutes, 2 to 12 rounds. A typed number outside the range becomes the nearest one inside, and anything but a number is refused. A stored number outside the range stays until it is edited.
- **+** creates "New preset", then "New preset 2" and so on, with 25 min focus, 5 min break, no long break, and "Resume by itself". Its name is focused and selected. A preset [without a name](#settings) shows as "Unnamed".
- **−** removes after one confirmation: "Remove “25/5”?", "Blocks that already follow it keep their rhythm."
- **A preset in use:** − is disabled, and a note at the bottom of the form says "Used by Acme, so it can't be removed." Archived workspaces count and read "Acme (archived)". Several names are joined, as "Acme and Globex", and a long note is cut to three lines and keeps its end.
- **No presets:** "No presets yet", "A preset splits a block into focus intervals and breaks." and "Create a preset".
- **The app's own presets** are added once. This Mac's defaults remember it as `presets.seeded`, so presets that were removed stay removed after a restart. A store that already has presets counts as seeded. Under `-DontBurnSampleData` the key is never read or written. A known limit: a store deleted by hand, while the defaults still remember, starts without presets. A `ponytail:` comment in `FocusRhythm.swift` names it.
- **The store could not be opened:** the tab says "The data could not be opened" and "Presets can't be shown or changed right now."

The prototype does not draw this tab. The owner chose the layout above. The rules live in `PresetRoster` in `DontBurnCore`.

### Sessions

- **Claude Code profiles.** Each Claude account is its own profile folder. The app finds them, lists them with their path, and shows per profile whether its hook is installed, with an "Install hook" button. Profiles that share one settings file share one install. A profile can also be added by its folder.
- **Other agents.** Codex is listed as "added later".
- **Terminals.** iTerm2 and Terminal jump to the exact tab. VS Code and Cursor bring the window forward. The terminals show whether macOS has allowed the app to control them, with an "Allow" button. The editors need no permission, so their rows show whether they run.

What card 49 builds: the tab after Rhythm, with the profiles and Codex. Cards 51 and 52 add Terminals, last below.

- **The profiles.** `.claude` and every `.claude-*` folder at the top of the home folder, by name, then the folders added by hand, in their order. Only the names in the home folder are read, and of a profile only its `settings.json`. A row shows the folder's name, its path with `~` for the home folder, shortened in the middle, and "Shares its settings file with .claude-globex" when other profiles' settings lead to the same file.
- **The status** at the end of the row: "Install hook", or a green "hook installed" chip with Uninstall. A hook of the app's tool that the app has no record of shows the chip and "Added outside this app, so it is removed by hand." In the Dev build, a profile outside its stand-in folder shows "scratch project only".
- **A stale hook**, since card 74: an install on record whose recorded command is not this copy's command, as after the app was moved, renamed or copied. It wins over outdated. The row says "Installed for a copy of the app at another place. Install again to use this copy." and has **Install again** and **Uninstall**, with no chip.
- **Install again** opens the same "Install the hook?" sheet, with the old command's lines as − and this copy's as +. It writes the file once, atomically, after checking that the file did not change. The record keeps its id, so the backup from before the first install is kept, and it adds what Install again created to what the record already holds. So Install again, then Uninstall, gives back the file from before the first install byte for byte, also over an install by a version that handled fewer or more events. Like Install, it then asks for the notification permission while macOS has not asked yet.
- **Uninstall on a stale row** takes out the recorded, old command, and only groups that are exactly the app's own. Normally the file is byte for byte as before and the row reads not installed. When the file already runs this copy's command, as after a fix by hand, the file stays as it is, the record goes, the backup is kept, and the row reads "Added outside this app, so it is removed by hand." The sheet's headline then reads "Nothing was removed from the file".
- **A refused Install again**, as for a file the app would reformat, shows two blocks: "Take each group with this command out of the file by hand:" with the old copy's command alone, verbatim, then "Add these entries to the file by hand:" with this copy's lines. A refused Uninstall shows only the first block, with the old copy's command on a stale profile and this copy's command otherwise. An Install with nothing stale shows no take-out block. The stale rule is `HookInstaller.staleCommand(ofSettingsFile:)` in `DontBurnCore`.
- **A translocated copy.** When macOS runs the app from a temporary place, a path with an `AppTranslocation` folder, a hook would stop working. `HookCommand` refuses that path, so there is no installer, and the tab says "macOS runs this copy from a temporary place, so a hook would stop working. Move the app to Applications, then open it again." No row offers Install, Install again or Uninstall.
- **Two copies of the app** share the record folder through the bundle identifier, so each sees the other's install as stale. Dev and Release never share records.
- **Known limits of card 74**, which the owner decided stay:
  1. If the record's rename fails after the settings file was written, which only a disk error causes, the error is a write failure whose message says "settings.json is unchanged". That is untrue then: the file runs this copy's command, and the row stays stale.
  2. Install again takes out the containers the first install created and appends them again at the end. A key added after them since, such as `"model"` after `"hooks"`, ends up above them. The result is valid and Uninstall reverses it, but it is not byte for byte apart from the path.
  3. For a newer version's group in an event list that was already in the file before the install, Install again is refused as already installed. Uninstall is the way out: it takes out what it can, keeps the backup, and the row then reads "Added outside this app…".
  4. A copy without quarantine, run from a mounted disk image, is not translocated by macOS, so it is not refused. Its hook becomes stale once the image is ejected, and the stale row of the next copy catches it.
- **An outdated install**, since card 53: an install on record whose file holds some, but not all, of the app's 11 groups, as one made before card 53 added `PostToolUse` and `PostToolUseFailure`, shows the chip, "Installed by an older version. Uninstall it, then install it again." and only Uninstall. One whose groups were all taken out by hand still reads as installed, as before.
- **The footer** says "Sessions that are already running pick up the hook with their next prompt." Since card 74 a line above it, "After you move or rename the app, install the hook again." Seen for a project's settings, not yet for a profile's ([phase-0.md, question 3](../spikes/phase-0.md#open-questions-for-the-owner)). Since card 53 a second line, "Allow notifications to hear when an agent needs you.", shows while macOS can still ask about notifications and either the question is open or a profile shows "Install hook" or is stale (Install again asks for it as Install does).
- **"Add a profile folder…"** opens the system picker for folders, one or several at once, with hidden folders shown. The folders are kept in this Mac's defaults as `ClaudeProfileFolders` and never synced. A folder found already is not added twice. The Dev build opens the picker in its stand-in folder, or in the temporary folder without one.
- **Install** opens a sheet, "Install the hook?", with the file, the real one with every symlink resolved, every profile it affects, and each line that changes with its number, then "These lines change. Nothing else in the file does." Install writes the file once, and every profile that shares it then shows the hook as installed. Since card 53 an install that worked then asks for the notification permission, while macOS has not asked yet, because the hook brings the [session alerts](#what-card-53-builds). A refused install asks nothing.
- **A refusal** says "The hook was not installed", or "was not removed", with the reason and the file. When the change can be made by hand, as for a file that two-space JSON would not give back byte for byte, a missing `settings.json` or a file with a second hard link, it shows the lines to add, or the command whose groups to take out.
- **Uninstall** says "The hook is removed", or "Nothing was removed from the file" when it wrote no byte, as after a hand fix, and "The file is byte for byte what it was before the install." when it is. Otherwise it says the difference was kept, names the top-level keys that differ, says when another file has replaced it since the install, and where the backup is kept.
- **No profile:** "No Claude Code profile found." and "Add one by its folder, such as .claude in your home folder."
- **The Dev build** never looks in the real home folder. It looks for profiles only in the stand-in folder named by `-DontBurnStandInHome` ([dev-setup.md](dev-setup.md#launch-arguments)), installs only into settings files inside it, and writes the command with `--target dev`. Without a stand-in, or for a profile outside it, a "Dev build" section shows the lines for a scratch project's `.claude/settings.json`.
- **Without the hook tool** in the app, the tab says "The hook tool is missing from this copy of the app." and installs nothing.
- **Without the hook** the rest of the app works as before. No profile is read until the tab shows, or until the wide panel appears with no session. Then each profile's hook is read, read-only as here, to tell "no sessions" from "hook not installed" ([Expanded panel on the Mac](#expanded-panel-on-the-mac)). This is the owner's answer on card 50.
- **Issue reports**, built on card 107, after the "Dev build" section and before Other agents. The prototype draws no such block. The owner chose its place. It tells an agent how to report the issue it works on with `dontburn-hook issue` ([card 106](../spikes/claude-hook.md#card-106-clear-compact-and-a-resume)), so the owner does not type it each time. It shows only while the setup has an installer and at least one profile reads "hook installed", also one added outside the app. It does not show with no hook, no profile, a missing tool, a translocated copy, or only outdated or stale hooks, and nothing else changes then. It holds, top down:
  - The line "Paste this into your own instructions, such as CLAUDE.md in your profile folder, so agents report their issue. It holds this Mac's path, so keep it out of shared files." It points to the owner's own instructions and not a project's `CLAUDE.md`, because the text holds this Mac's absolute path, with the user name when the app sits in `~/Applications`, and a teammate without the app would get a command that does not exist.
  - The instruction in a selectable monospaced box, with **Copy** (accessibility label "Copy the instruction"). `IssueInstruction` in `DontBurnCore` builds it from this copy's tool path, the target and the app's name. It stays English and outside the string catalog, because agents read it and the trials measured that wording. The commands read `'<path>' issue --key "<KEY>" [--title "<title>"] [--url <https address>]` and `'<path>' issue --clear`. The key is quoted because a shell reads an unquoted Trello key such as `#44` as a comment. The Dev build adds `--target dev` right after `issue`. It tells the agent to report when a ticket is named, such as ACM-412 or #44 for Trello card 44, or when the task changes, to stay silent without a ticket and never ask for one, and to clear only when the user says the issue is done or dropped. Card 141 added the Trello key and the quotes, after [its trial](../spikes/claude-hook.md#card-141-trello-cards): Trello prompts reported `#44` 30 of 30 times, against 25 of 30 before, 10 of them with the bare number `44`.
  - The line "This entry lets the agent run the command without asking each time. Add it under permissions.allow in the profile's settings.json.", then the entry as a JSON string, `"Bash('<path>' issue *)"`, with **Copy** ("Copy the permission entry"). Without it Claude Code asks at every report. The owner adds it himself.
  - The footer "After you move the app, copy this again."
  - The app writes nothing. Copy uses the general pasteboard only, with no file, defaults or Keychain. Known limits the owner kept: a `*` in the app's folder name widens the entry, and `--title "<title>"` is in double quotes, so the shell may expand `$` and backticks in a title. The rule for which hook states show the block stays in `HookSetup`. The block is in `Apps/Mac/SessionsPane.swift`, and the text in `HookSetup.issueInstruction`.
  - Without the hook, or without the block, agents run as before and no session loses anything. The card adds no command. Installed hook lines are unchanged.
- **Terminals**, built on card 51, after Other agents: iTerm2 and Terminal, each with "Jumps to the exact tab". At the end of the row, what macOS answers about controlling it: a green "allowed" chip, "asked at the first Focus", "not running", or "not installed". Since card 91, a terminal that is not installed reads "not installed" and is sent no Apple event, and one that is installed but not running still reads "not running". When the user refused it, the row says "Turn on Terminal for <app name> in System Settings → Privacy & Security → Automation." and has an Allow button, which only opens that pane. The app never asks from here and never changes the setting. It reads the answers when the tab appears and whenever the app becomes active, such as back from System Settings. With the sample data both read "allowed". Card 52 adds VS Code and Cursor after them, each only when it is installed, with "Brings the window forward" and a green "running" or a grey "not running" chip. They have no Allow button, because they need no permission. This is the owner's answer on card 52. They are read at the same moments as the terminals, and with the sample data both read "running". `-DontBurnNotInstalled` makes the apps it names read as not installed, with or without the sample data ([dev-setup.md](dev-setup.md#launch-arguments)). The section lives in `Apps/Mac/TerminalsSection.swift`, and Focus itself under [Expanded panel on the Mac](#expanded-panel-on-the-mac).

The prototype draws no Uninstall, no shared settings file and no sheets. The rows follow the owner's answer to question 14 in [phase-0.md](../spikes/phase-0.md#open-questions-for-the-owner). How a file is changed is in [../spikes/claude-hook.md](../spikes/claude-hook.md#rules-for-phase-3s-installer). The rules live in `HookSettings`, `HookInstaller`, `ClaudeProfile` and `ProfileReach` in `DontBurnCore`.

- **Proposed time**, since card #147, after Issue reports and before Other agents, in the tab. A section with a switch, on by default, "Propose the time agents worked on". Off, nothing is recorded and the Proposed page is gone. Beside it, his time per issue, a stepper in 5-minute steps from 0 to 120, 15 by default, one value for all workspaces.

### Trackers

The issue trackers the user connected, Jira and Trello first, each with its account. The token goes to the Keychain. A project chooses its tracker under Workspaces.

What cards 104 and 105 build: the tab between Sessions and Shortcuts, with the `checklist` icon, laid out like Workspaces and Rhythm: the accounts in a list on the left, with + and − under it, and the chosen account on the right. Card 104 brings Jira, card 105 Trello. There is one tab, never one per tracker.

- **Several accounts** can exist, one per Jira site and any number of Trello accounts. The list shows each account's name. + is a menu, titled "Add an account" for assistive tools, with "New Jira account" and "New Trello account". Choosing one opens its form on the right, and − while the form is open drops it.
- **The Jira add form** has the site address, the email, the API token, with a line saying why Jira asks for it and a "Create an API token" link, and the name last, which is the site's name when left empty. Under them are Test and "Add account". Nothing is saved before "Add account".
- **The Trello add form** has the API key, with the prompt "Paste your API key" and a hint that the key comes from a Power-Up registered in Trello's admin portal. Then the token in a secure field, with the prompt "Paste the token", and a muted line under it, worded like Jira's: "Trello shows a token once you allow read-only access. The key and the token are kept in the Keychain on this Mac, never in the app's data." "Get a token" opens Trello's authorize page in the browser, asking for read access (`scope=read`) that never expires (`expiration=never`). It stays disabled until a key is typed. Then "Add account", with a spinner while it works and the error under it when it fails. Adding reads Trello once, to learn the member's name, which names the account unless a name was typed. Leaving the form while it adds, or changing a field, cancels it, and nothing is added.
- **The saved account** shows its name, its site, and under Sign-in "Kept in the Keychain on this Mac.", then Test. A muted line follows under every account, Jira or Trello: "After each update, macOS asks once for your login password so the app can read the token. Choose Always Allow." The email, key and token are never shown, so the Keychain is not read just to draw it. Since card 108 the prompt can also come when the wide panel first shows a session's issue, for Jira as well as Trello, as [card 108](#expanded-panel-on-the-mac) says.
- **Test** asks the tracker who the sign-in belongs to, once, and shows a spinner, then "Connected" in green or the error with what to do. It never runs by itself. Trello's errors name the key and token, Jira's the email and the site.
- **Remove** asks "Remove “name”?" and says that its sign-in is deleted from the Keychain, the account's projects lose their tracker, and linked issues keep their key and title.
- **The site** must use https. Plain http is accepted only for the machine itself.
- **No account:** the tab reads "No tracker connected", with an "Add an account" menu that offers the same two kinds as +.
- **The project's Tracker row** sits in the project's details under Workspaces, only while an account exists, so a project shows no Tracker row without one. The first pop-up, Tracker, offers None and the accounts. Once an account is chosen, a second, "Issues from", offers "Anywhere in the tracker" and what the adapter loads, with a spinner while it loads: the Jira projects, shown as key and name such as "ACM · Acme Web Shop", or the open Trello boards, shown by name. A failure shows the error and "Try again". Changing the account clears the choice.

The app reads a tracker when you press Test, press "Add account" or open the project's list. Since card 108 it also reads one while the wide panel shows a session's issue, at most once per run for each account's sign-in unless you act, as the row's Keychain rules say. It never reads on a timer. Each Jira answer is capped at 1 MiB and each Trello answer at 4 MB. Redirects are refused, a request times out after 15 seconds, and when the tracker answers 429 the app waits as told, up to three times. The sample data shows two accounts and uses no network: Acme Jira on Acme Web Shop, and "Personal Trello" on Side project and its board.

What Trello adds:

- The token asks for read access only, and never expires until the user removes it at Trello.
- Each sign-in, the key and the token, is one Keychain item, named by the account's id. With the sample data, sign-ins stay in memory.
- Trello's cards are read only: the cards the member is on in open lists, a search on a board, and a lookup by `#44` or `44` (needs the project's board), an 8-character short link or a `trello.com/c/…` address. A card's key is `#<number>`. Trello keeps no time, so it never appears in time review.
- When a project's kept board has no known name, "Issues from" shows "The chosen part of the tracker" and never the board's id, which means nothing to the user. This happens in a read-only form such as an archived project's, which loads nothing, while the list loads, after a failed load, and when the loaded list lacks the board. Jira shows its project key in those cases, because a key is readable. Once the list holds the board, its name shows. While it loads, the spinner beside the pop-up can cut the text short.
- A saved Trello account whose stored address can't be used reads "This account's Trello address can't be used. Remove the account and add it again." The add form can't reach it.

### Calendars

The Mac's calendars, and which of them count. A calendar chooses its workspace here, so a workspace has no calendar row.

What card 127 builds: the tab between Trackers and Shortcuts, with the `calendar` icon, laid out like Sessions: one grouped form.

- **Not asked.** The reason: "Shows the meetings of the calendars you choose here, and how long you are free between them. Nothing is ever written to a calendar.", a muted note, "macOS asks once. Nothing counts until you switch a calendar on.", and "Connect calendars". The permission is asked only by that button, never at launch.
- **Refused.** "<app name> can't read your calendars." and, muted, "Allow Full Access in System Settings → Privacy & Security → Calendars.", then "Open System Settings". Denied, restricted and "add events only" all read as refused. There is no warning icon, because a refusal is the user's choice.
- **Allowed.** One section per account, with accounts and calendars sorted as Finder sorts names. Each row has the calendar's color dot, its name, a switch spoken as "<calendar> counts", and a workspace pop-up spoken as "Workspace of <calendar>". The pop-up offers None and the active workspaces, plus the chosen one marked "(archived)" if it was archived. A calendar is off by default: one with no choice does not count. Choices save at once, one per calendar, in the local store, and are never synced.
- **Log meetings to (card #204).** A calendar that counts and has a workspace gets a second line in its row, "Log meetings to", with a pop-up of three modes, spoken as "Meetings of <calendar> log to". A calendar with no workspace has no such line.
  - **Ask each time** is the default. Inside a block of the same workspace a meeting takes the block's issue, otherwise none, as before.
  - **One issue** keeps one issue for good. **An issue per month** keeps one issue for each month.
  - **The issue button,** spoken as "Meetings issue of <calendar>", opens the block's issue picker as a 440 × 420 sheet, "Issue for <calendar>", with a Project pop-up of that workspace's projects. A pick sets the project and the issue at once. In the per-month mode a pick in Settings sets the current month.
  - **Changing the calendar's workspace** puts the mode back to "Ask each time" and removes its issue and its months.
  - **Kept** in the local store (`CalendarChoice`, and `MeetingsMonth` for the months, `LocalSchemaV4`), never synced. The picker offers "Use" and picks only with a project chosen (card #205), so a key cannot be set in a workspace with no project. The picker's starting project is `ProjectRoster.startingProject(among:named:)`, and the new-month prompt's words are `IssuePickerIntro.newMonth(_:nearest:)`. What is picked keeps its title through `MeetingsIssue.picked`.
  - **Which issue a meeting gets,** the first that exists: the issue picked for that meeting in the [meeting form](#the-meeting-form) (card #205); the calendar's issue for the meeting's month; the block's issue, inside a block of the same workspace, when the calendar names none; none. The rules live in `MeetingsIssue` in `DontBurnCore`.
  - **How the calendar's issue is used.** Only in the calendar's workspace, and only for a project that still exists and is tracked. Otherwise the block's issue or none applies. The meeting part, and any stretch with nothing running, get the calendar issue's workspace, project and issue. The work before and after keeps the block's issue. An entry keeps the issue it got when it was added, and a later change here rewrites nothing.
  - **The new-month prompt.** In "An issue per month", a meeting whose month has no issue opens the picker with "The meetings issue ACM-100 is set for November. Choose the issue for December." It names the nearest month with an issue: the latest earlier one, else the earliest later one. With none set at all it reads "Choose the meetings issue for December." The month is the meeting's start, by the Mac's calendar, so a November meeting logged in December goes to November's issue. One pick covers the month. Escape or closing adds nothing, and the meeting stays offered. Since card #205 the pick is followed by the [meeting form](#the-meeting-form) with that issue.
  - **Where it shows:** wherever a click logs a meeting. That is "Add as meeting" in the Today timeline and the List, and Accept in [Proposed](#proposed-meetings) (card #206), through the same prompt and form, as the [meeting form](#the-meeting-form) (card #205), with its issue picker in place of the form on "Another issue…", and in the panels the issue page of the meeting question, of "Meeting about time away" and of "Add as meeting" in the expanded panel's Today list. The last is wired but never offered today, because that list shows only meetings that are not over. Time review does not show it.
  - **Titles.** A meeting entry's issue link takes the title and address its project already knows for the key, from the project's latest entry with a title. A key that no entry has named keeps no title, because the calendar stores only the key. An issue picked in the meeting form or in the new-month prompt keeps the title it was picked with (`MeetingsIssue.picked`).
  - **Without the part.** With no calendar access, or a calendar with no issue, everything is as before.
- **The footer** reads "Only calendars switched on count." and "macOS fetches each account on its own schedule, which Calendar's settings set, so a change made on another device can take a few minutes to show here." Each time the tab appears with access allowed, the app asks macOS for a fresh fetch, which macOS may skip.
- **Allowed, with no calendars.** "No calendars on this Mac." and "Add an account in System Settings → Internet Accounts, with Calendars on."
- **The list follows** changes of the calendar store, with a burst of changes as one reload, and reads the permission again when the app becomes active. Since card 128 the app follows them for its whole run, not only while the tab shows. It also reloads at midnight and when the time zone changes, and it uses the Mac's current calendar settings. A reading that fails is logged with the error's description only, and following goes on. The tab reloads when it appears and after each choice, so Today and the panels follow a switch at once.
- **Known limits.** A calendar whose identifier a full sync changed shows up switched off with no workspace, and the fix is to switch it on and choose its workspace again.
- **Not going (card #185).** Meetings marked "Not going" are kept on this Mac, outside the calendar choices, see [Not going to a meeting](#not-going-to-a-meeting).
- **Without a calendar** or without the permission, nothing else changes: the timer and everything else work as before, and nothing nags.
- **The sample data** shows "Acme team" in account Acme and "Globex projects" in account Globex, both counted, in Acme and Globex. See `-DontBurnCalendarAccess` in [dev-setup.md](dev-setup.md).

### Shortcuts

The global shortcuts, each in its own section: the [command bar](#command-bar)'s, and since card 54 the [session switcher](#session-switcher)'s.

What card 61 builds: the tab after Sessions, within the same 760 × 470 pt, as one grouped section, "Command bar".

- **The switch** "Open the command bar with a shortcut". Off, nothing is registered.
- **The recorder** on the "Shortcut" row shows the keys, such as ⌥Space or ⌃⌥⌘F12. A click shows "Type the shortcut", and the next keys pressed become the shortcut. Escape alone, or a second click, keeps the old one. It works while the switch is off too, so new keys can be chosen before anything is registered. While it waits, the shortcut is unregistered, so its own keys reach it. It starts and takes keys only while its own window is the key window, so a press from an accessibility tool while Settings is behind another app starts nothing, and the shortcut stays registered. It stops when that window stops being key or closes.
- **Refused keys** leave the recorder waiting, with a line beside it: "Use ⌘, ⌃ or ⌥ with the key" for a key with none of them, ⇧ alone included, and "Apps use ⌘ with this key. Add ⌃ or ⌥" for ⌘ or ⌘⇧ with any key but Space and F1 to F20, because apps use those for their own commands.
- **What macOS refused** shows in one line with a warning sign: "macOS doesn't allow this shortcut." for one of macOS's own enabled shortcuts, such as Spotlight's, and "Another app already uses this shortcut." when another app holds it exclusively.
- **A hint** under the section, always visible: "If the shortcut doesn't open the bar, another app may use it."
- **Without a store** there is no command bar, so its section says "The data could not be opened", with "The command bar can't be used right now." under it, where the hint stands otherwise. Since card 54 the switcher's section still works then.

What card 54 builds: a second section, "Session switcher", after "Command bar".

- **The same parts:** the switch "Switch between sessions with a shortcut", the recorder on its "Shortcut" row, the refused-key lines, what macOS refused, and the hint "If the shortcut doesn't open the switcher, another app may use it." VoiceOver tells the two recorders apart as "Command bar shortcut" and "Session switcher shortcut".
- **Never the same keys.** A recorder refuses the other shortcut's keys with "The command bar uses this shortcut." or "The session switcher uses this shortcut." and keeps waiting. The switcher's kept keys fall back to ⌥ Tab when they are the command bar's. When ⌥ Tab is the command bar's too, as a command bar set to it before card 54 makes it, the switcher gives way: it registers nothing, and its section shows "The command bar uses this shortcut." in the warning line.
- **One recorder at a time.** Starting one stops the other. While either waits, neither shortcut is registered, so the keys reach Settings even when they are the other's.

How it works:

- Each shortcut is a Carbon hot key, `RegisterEventHotKey`, which needs no permission, registered exclusively under its own id. Each one's handler passes on the presses of the other's id, so a press reaches only its own shortcut. Before registering, the app compares the keys with macOS's own enabled shortcuts (`CopySymbolicHotKeys`). If installing the handler for presses fails, the hot key is dropped and reported as not allowed. Each register, unregister and refusal is one line in the log's `shortcut` category that names the shortcut, such as "Registered the session switcher's shortcut ⌥⇥". A change registers both again at once, the command bar's first.
- **A known limit.** Another app that registered the same keys without asking for them exclusively can't be seen, and both then hold them. The hints cover that case. This is the owner's decision on card 61.
- **Kept in the app's own defaults** as `commandBar.shortcutOn`, `commandBar.keyCode`, the Mac's virtual key code, and `commandBar.modifiers`, with the bits ⌃ 1, ⌥ 2, ⇧ 4 and ⌘ 8, and the same three under `sessionSwitcher.` since card 54. A stored value that makes no valid shortcut falls back to ⌥ Space or ⌥ Tab. Under `-DontBurnSampleData` all six stay in memory.
- **On by default** in Release, and off in Dev, so by default the two builds never take the same keys. A Debug build never turns either on by default, even when its variant is missing ([releases.md](../process/releases.md#build-variants)).
- The rules for valid keys live in `GlobalShortcut` in `DontBurnCore`, the hot key in `Apps/Mac/HotKey.swift`, and the setting of both shortcuts, `ShortcutSetting`, in `Apps/Mac/ShortcutSetting.swift`, which was `CommandBarShortcut.swift` before card 54.

The prototype names this tab but does not draw it.

### Start at login

Built on card 62. A switch in Settings → General makes the app start when the user logs in. It is off by default, and nothing is registered until the user switches it on. The prototype does not draw it.

- **Where.** A section with no header after "When you're away from the Mac", before the note about notifications and the version. It holds one switch, "Start at login", which VoiceOver reads by that name. The form scrolls to reach it.
- **How.** The switch registers the app itself with the system's service for login items, `SMAppService.mainApp`, by its bundle identifier. There is no helper app and no hand-written launch agent. System Settings → Login Items then lists the app under its name, and it can be switched off there too.
- **The real state.** The switch is on only while the system says the app starts at login. The status is read from the system when the switch appears and whenever the app becomes active, such as back from System Settings. Only flipping the switch registers or unregisters, and then the status is read again. Nothing is kept in the app's defaults.
- **Switched off in System Settings.** The app never switches it back on. The switch shows off, with "Starting at login is off for <app name>. Allow it in System Settings → Login Items." and an Open button, which only opens the Login Items pane. This note shows even after a refused change, because it is the reason.
- **A refused change.** When macOS refuses, a line says "macOS refused the change: <the system's reason>", and the switch shows what the system reads, so a refused registration leaves it off. The log keeps only the error's domain and code.
- **A login item the system doesn't know**, as for a build it never registered, shows off with no note.
- **Started at login**, the app opens no window and no panel, as at any launch. It never starts a block.
- **The log** has one line per read, "The login item reads <status>", in the `login` category.
- **The Dev build** leaves the section out, and never registers or unregisters, so the two builds never both start at login. A Debug build counts as Dev, even when its variant is missing. For a check, `-DontBurnLoginItem` shows the section ([dev-setup.md](dev-setup.md#launch-arguments)). In its `system` mode the switch shows the Dev app's own status and is disabled.
- What the switch shows lives in `LoginItemSwitch`, and the check modes in `LoginItemCheck`, both in `LoginItem.swift` in `DontBurnCore`. The system's service, its stand-ins and the section are in `Apps/Mac/LoginItem.swift`.

## Sounds and notifications

From card #168 the Mac rings only for blocks started on the Mac, and a block started on the iPhone rings only on the iPhone. The switches below stay as they are and cover blocks started on the Mac. See [Notifications on the iPhone](#notifications-on-the-iphone).

- A soft chime when a focus interval ends
- A different chime when a break ends
- A longer tone when the block ends
- A short tick when an agent needs you, also with no block running (phase 3). It is not muted during focus, the owner's decision on card 53

### What phases 1 and 2 build

Four alerts, each with a notification and a sound that can be switched off on their own. Phase 2 added the end of a focus interval:

| Alert | Sound | Notification | On by default |
|---|---|---|---|
| A block ends | Submarine | "Acme block finished", "Time to stop or start the next one." | Yes |
| A break ends | Glass | "Break is over", "Back to Acme." After a break with nothing running: "Break is over", "Start a block when you're ready." When the block waits for Resume: "Break is over", "Press Resume to go back to Acme." | Yes |
| A focus interval ends, so a planned break is due | Ping | "Time for a break", "5 min break from Acme." | Yes |
| 5 minutes before a block ends | Purr | "5 minutes left", "The Acme block ends soon." | No |
| A planned block is due (card #134) | Hero | "Acme block is due", "Planned 10:30 to 12:00.", with **Start** and **Skip** actions. Comes again every 10 minutes while due, silent (card #188) | Yes |
| A planned item starts by itself (card #187) | Hero, the same switches as the row above | "Globex started, until 14:00". After a run-out, "Acme ended. Globex started, until 14:00". A block's notification has an **Undo** action | Yes |

**What card #187 adds to the table.** Its rules are in [Start planned blocks](#start-planned-blocks).

- One notification per start, and no "is due" notification as well. The two switches of "When a planned block or break is due" govern it, and one sound plays per moment.
- When a block or a break ran out into the start, the text starts with "<name> ended." and replaces that run-out's own end notification. After a quit, a start at launch names the block that ran out while the app was quit, and a block with an empty name reads "Block ended.".
- With the plan's notification switch off and "When a block ends" or "When a break ends" on, a run-out into a start shows that run-out's own end notification, as before. With both on, only the combined text shows. With the plan's switch on and the block-end switch off, the combined text still begins "Acme ended.".
- Never an issue title, a meeting title or a note. It never asks for the permission: without it, items still start, and the panel row says what started.

**Where the sounds come from.** They are the macOS system sounds in `/System/Library/Sounds`, played by name with `NSSound`. No sound file is in the repository, so no license is needed. The owner chose them. `AlertKind.soundName` in `Apps/Mac/AlertCenter.swift` records this.

How it works:

- The notifications are silent, because the app plays the sound itself. So the sound still plays when notifications are refused.
- Notifications are scheduled ahead and replaced on every change of plan: start, pause, resume, extend, break, switch and end. Their ids are `<bundle id>.<kind>`, such as `<bundle id>.focusEnd`. Pending ones survive quitting the app, but the first plan after a launch always replaces, even an empty one. So it removes the timer's requests an earlier launch left, and none fires for a block that is no longer running. One on its way, or kept in the same second, is spared as in "An alert whose moment has just come" below. Nothing asks for the permission here, and without it the requests are removed and none is added. After an update, those the version before planned can still arrive (see the known limit after an update below).
- A paused block has no notification. A break cut off by the block's end gets only the block-end alert.
- **A pause, a switch or an End after an alert's second has begun** still lets that notification show, without its sound. Its request has already fired, and the app can't take it back. The same holds for a press in about the last 30 ms before that second, whose removal waits in the queue. Every request whose second lies ahead is still removed.
- **A break after which the block waits** gets only its end planned, with the break-end switches. The block's end, its warning and the next focus end are planned again on Resume, because they move later until then.
- **The focus end** is planned for the moment the next planned break becomes due. While a break is due none is planned, because adding the next one takes the notification just shown off the screen. It is planned again once the break is taken or skipped, and that also clears the old "Time for a break". With no later focus end to plan, such as after the last planned break, the old one stays in Notification Center. After an update, one the version before left can stay too (see the known limit after an update below).
- **An alert whose moment has just come** may still be on its way to the screen. When nothing else in the plan changed, its request is removed on a later tick, a second or more after its moment. A change of plan leaves a kind's request alone in two cases:
  - **On its way:** from the start of the alert's whole second until a second after its moment. It stays pending while it is on its way, unless the new plan holds its kind, whose new request then replaces it.
  - **Kept in the same second:** the new plan holds that kind in the same whole second, whatever its text. Its add then replaces the request. Once that second has begun, the add is skipped, and the old request shows the notification with its old text.
- **A press while an alert is on its way**, such as Pause, End or Switch, leaves that alert alone, and its notification shows or stays. A press that plans the same kind again replaces it: +15 right after the warning, taking or skipping the break after a focus end, or a block started right after a block end. A focus end shown still stays while a later one is ahead.
- **A notification keeps only whole seconds** and shows as its second begins. One whose second has begun is never added, because that would only take away the one just shown.
- A known limit: a change of plan in the last few milliseconds before an alert's second can still lose that notification. A +15 about 10 ms before a second can bring back a planned break whose focus end falls in that second, and its add only comes once that second has begun, so it is skipped. An alert added again can also pass the check for its second just before that second, but reach Notification Center after the old request fired. This was seen only in simulations weighted toward it, and only for the focus end, never live. Its sound still plays.
- A known limit after an update of an app signed to run locally: the new version can neither see nor remove the notifications that the version before left. So the first notification of each kind can arrive without a banner, when Notification Center still holds one of that kind from the version before. Its sound still plays, and the entry in Notification Center shows the new one. Notifications the version before had planned still arrive at their old moments, because the first plan after a launch cannot remove them either. An agent session's notification, which shows at once, behaves the same when one of that kind for the same session is left. Starting the same version again loses nothing. This was seen between Dev builds signed to run locally. Signing with a team was not tried.
- When more than one moment passes between two ticks, one sound plays: the block's end before the break's end, then the focus end, then the warning.
- A break with nothing running gets the break-end alert alone, with the same Settings switches and the same notification id. Its notification names no workspace.
- **A planned block that is due** (card #134) has one notification per block, with a **Start** action and the sound Hero. Its id is `<bundle id>.plannedBlockDue.<block UUID>`. The text is "Acme block is due" over "Planned 10:30 to 12:00.", never an issue title or a meeting title. The switches are stored as `alert.plannedBlockDue.notification` and `alert.plannedBlockDue.sound`. See [The plan in the panel](#the-plan-in-the-panel) for when it is held or quiet.
  - **Actions and category.** Every notification of a planned block has **Start** and **Skip** (card #188). A planned break's notification has its own category, `<bundle id>.plannedBreak`, with **Start** only.
  - **Reminders** (card #188). A due block's notification comes again every 10 minutes, on a grid counted from its announcement, until its planned end. Each replaces the last under the same id, never stacked. The first plays Hero, as before, and is scheduled ahead. The repeats are silent, and are posted at once at the refresh on their moment, not scheduled ahead, because a pending add under the id of a notification that is shown takes it off the screen (see "The focus end" above). They follow the switches of the due alert, never ask for the permission, and carry no issue title, meeting title or note. Which blocks and when: [A due block comes again](#the-plan-in-the-panel). The code is `AlertCenter+Plan.swift` (`remind(_:)`) and `Countdown+Plan.swift`.
  - **Skip** reads the plan again like Start, and adds the block to `planStarts.skipped`.
  - **Replaced** whenever the plan, the meetings, the time off or the switches change. Stale requests are found by their id prefix and removed. The first plan after a launch always replaces, even an empty one, so it removes what an earlier launch left.
  - **Start** reads the plan again when pressed. A block that is no longer planned and due, or whose workspace is off now, is not started, and a short notification says why.
  - **The 60 s rule and one sound per tick** hold as for the other alerts: a sound more than 60 s late is skipped, and when several moments pass at once, one sound plays.
  - **No new permission moment.** These alerts never ask for the notification permission. They are scheduled once it has been answered, by the timer's alerts.
- Ending, switching, pausing or ending a break by hand never plays a sound, and neither does a block start that ends a break with nothing running.
- A sound is skipped when it comes more than 60 seconds late, for example after the Mac slept.
- The question about time away has a notification of its own, with no sound and no switch here. It shows at once, and only when notifications are allowed. See [The question about time away](#the-question-about-time-away).
- The rules live in `Alerts.swift` in `DontBurnCore` (`AlertKind`, `AlertSettings`, the plan, and what a change of plan removes).

**Permission.** It is asked at a start of a block or a break made while the compact panel is open, while macOS has not asked yet, and never at launch. The expanded panel counts as the panel. A start from the command bar or the right-click menu does not ask, because both close before the macOS question appears and it would come with no reason. A start that failed does not ask either. The question comes at the next start made in the panel, where the line below shows. This is the owner's decision on card 99. The limit he accepted: someone who starts only from the command bar or the menu, and never installs the hook, is never asked. Sounds still play, and nothing nags. Since card 53 an install of the hook in [Settings → Sessions](#sessions) that worked asks too, while macOS has not asked yet. A session alert never asks. This is the owner's decision on card 53. While the system prompt is open, the compact panel shows one line under the actions of a running block or break, and Settings → Sessions a line in its footer. After a refusal only the note in Settings → General remains. When it is allowed later in System Settings, the app picks it up at the next change of plan.

**Settings → General** is a grouped form that starts with "Working hours" since card #133, a start and an end in 15-minute steps, 9:00 to 17:00 by default, kept as `workingHours.start` and `workingHours.end` on this Mac only until card #161 moves them into synced data ([Phase 6](decisions.md#phase-6-sync-the-iphone-app-and-live-activity)). Its explanation reads "The same on every day, for each workspace without working hours of its own." Then come four alert sections: When a block ends, When a break ends, When a focus interval ends, and 5 minutes before a block ends. Since card #134 "When a planned block is due" follows them, before the session sections. Since card #187 that section is named "When a planned block or break is due" and holds the picker "Start planned blocks" under its two switches, see [Start planned blocks](#start-planned-blocks). Each has a Notification switch and a "Sound (Name)" switch, and both are on by default. Two sections for the [session alerts](#what-card-53-builds) follow them since card 53, "When a session waits for you" and "When a session finishes". "When you're away from the Mac" follows those since card 59 ([its switches](#the-question-about-time-away)), and "Start at login" follows that since card 62 ([its switch](#start-at-login)). "Commands from outside" ends the form since card #139, after "Start at login" where that shows. The switches are stored in the defaults as `alert.<kind>.notification` and `alert.<kind>.sound`, such as `alert.focusEnd.notification`. When notifications are refused, a note says "Notifications are off for <app name>. Allow them in System Settings → Notifications." with an Open button, which only opens that pane. The version is the last row. The form is taller than the window and scrolls. The three sections that are on by default show without scrolling.

**Without notifications** the timer and the sounds work, nothing is scheduled, and Settings shows the way back. The badge and the needs-you strip work too.

### What card 53 builds

Two alerts about agent sessions, with the same kind of switches as the timer's. They depend only on the sessions, so they come with no block running, during focus, and for projects whose time is not tracked.

| Alert | Sound | Notification | On by default |
|---|---|---|---|
| A session starts waiting for you | Tink | "acme-web needs you", "Claude (acme) in iTerm2", with Focus | Yes |
| A session's turn finishes | Pop | "acme-web finished", "Claude (acme) in iTerm2", with Focus | Yes |

- **Waiting** is a session that moved to [Needs you](#expanded-panel-on-the-mac). Besides its alert, it raises the [badge](#menu-bar-item) and the [needs-you strip](#a-block-is-running) for as long as it waits.
- **Finished** is a session that moved from working or waiting to finished, once the 3 s that a stopped turn still reads as working have passed. It raises only its alert, with no badge, no strip and no "seen" state. A turn that starts again within the 3 s alerts nothing.
- **An alert comes on a change of state**, never on an event. So the `PermissionRequest` and the `permission_prompt` of one prompt alert once, and an `idle_prompt` after a finished turn alerts no second time. Sessions that change together play one sound, with one notification each. Sessions loaded at launch raise no alert for a state they already had.
- **The switches** are global, all four on by default, with no switch per project and no mute during focus. These are the owner's decisions on card 53. They are kept as `alert.sessionWaiting.notification`, `alert.sessionWaiting.sound`, `alert.sessionFinished.notification` and `alert.sessionFinished.sound`.
- **The notification** names the project, or the folder for a session in no project, and the row's "Claude (acme) in iTerm2" line, and never a prompt, a command, a file or a path. It shows at once, and only when notifications are allowed. Its Focus button, there when the session's row has Focus, does what the row's Focus does. A click on the banner itself does nothing.
- **Ids.** `<bundle id>.sessionWaiting.<session id>` and `<bundle id>.sessionFinished.<session id>`, in the category `<bundle id>.session`. A session id that is not 1 to 64 ASCII letters, digits, `-` and `_` gets no notification. The waiting one is withdrawn once the session stops waiting. The finished one stays in Notification Center until the session's next finish replaces it. After an update, a waiting one the version before left can stay (see [the known limit after an update](#sounds-and-notifications)).
- **When the app looks.** After each hook event and each Focus, when the panel or the right-click menu opens, once when a stopped turn's 3 s are up, and at the menu bar item's redraw while a session waits. No timer of its own runs while nothing is due.
- **Measured** in a real `claude` session in a scratch project: the sound came 0.17 s and the notification 0.36 s after the `PermissionRequest`. Allow cleared the badge, the strip and the notification within 0.15 s, and the finished alert came 3.03 s after the `Stop`.
- **When a part is missing.** Without the hook, without sessions or without a bundle identifier nothing waits, so no badge, strip, menu item or alert shows. With the sample data the badge and the strip show the sample session that needs you, and no sound, notification or Focus is sent. With a fixed time no alert comes either.
- **Not checked by hand:** the Focus button in the banner. It uses the strip's Focus, which was checked.
- The rule lives in `SessionChange`, in `SessionAlerts.swift` in `DontBurnCore`. The app's side is `Apps/Mac/NeedsYou.swift`, with the notifications in `Apps/Mac/AlertCenter.swift`.

## Which phase builds what

| Surface or part | Phase |
|---|---|
| Menu bar item: running, paused, break, nothing running | 1 |
| Compact panel: countdown, strip, four actions, quick start, custom block | 1 |
| Settings: Workspaces (name, color, default block, order, archive) | 1 |
| Window: Today as a list, simple history | 1 |
| Right-click menu: the block actions and the quick start items | 1 |
| Break gaps in the strip, "break in", the break that is due, the alert at the end of a focus interval, Settings: Rhythm, and the Rhythm rows in Workspaces and Custom block | 2 |
| Command bar, also from the right-click menu, Settings: Shortcuts, week and month charts, last week's totals, splitting an entry, CSV export, the idle question, start at login | 2 |
| Settings: the projects of a workspace, with their folders and the "Track time" switch | 3 |
| Needs-you strip, expanded panel, session switcher and its section in Settings: Shortcuts, Settings: Sessions, the amber badge, "Focus the waiting session" in the right-click menu, the session alerts in Settings: General | 3 |
| Issue on a block, a project's tracker, time review, Settings: Trackers | 4 |
| Proposed time: agent stretches, the Proposed page, accepting into Time review, Settings: Sessions, Proposed time (card #147) | 4 |
| Day plan, the timeline, next meeting, "free until", Out of office, the Off state, Settings: Calendars | 5 |
| iPhone pages, the Live Activity with its StandBy layout, iPhone notifications and the sync notices | 6 |

A part that belongs to a later phase is left out until then. It is not shown disabled.
