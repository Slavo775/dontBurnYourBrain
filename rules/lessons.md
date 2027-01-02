# Lessons

What went wrong, and the rule that came from it. The Leader reads this file at the start of every card.

## When an entry is written

The Leader writes one after a bad outcome: two or more failed rounds, a decision the owner corrected, a blocked merge, or a cancelled task.

An entry never goes onto the card's own branch, because a change to `rules/` there would need new verdicts, and a cancelled card's branch never merges. The Leader shows the entry to the owner in the chat and in a comment on the card. It is then committed in a pull request of its own, together with the rule change when the owner accepted it. That is a task like any other: a card of its own when there is a board, and a branch named as `rules/git.md` says.

## The entry format

```
## <date> · <short title> · <status>

- **What happened:** <facts, with the card and the pull request>
- **Root cause:** <why, not who>
- **Proposed change:** <the rule, and the file it goes into>
```

## The three statuses

| Status | Meaning |
|---|---|
| `proposed` | Written by the Leader and waiting for the owner, in the chat or in an open pull request. Not binding yet |
| `accepted` | The owner said yes. The rule is written into the file named, through a pull request, and is binding |
| `declined` | The owner said no. The entry stays, with his reason, so it is not proposed again |

Nothing in a rule or an agent changes without the owner's yes.

## Carried over from the reference flow

These were learned in the reference flow before this project started. All are `accepted`, and each is already written where the table says.

| Rule | Written in |
|---|---|
| Stop only the processes you started, by the process ID you recorded. Never a name pattern | `safety-and-privacy.md`, `testing.md`, `roles/developer.md`, `roles/designer.md`, `roles/tester.md` |
| Anything that deletes or rewrites data runs against a throwaway store | `testing.md`, `safety-and-privacy.md` |
| A pull request that conflicts only because another merged first gets `main` merged in with a normal merge commit. No rebase, no force-push. Not a failed round | `git.md`, `roles/release-master.md`, `roles/leader.md` |
| A blocked task whose session has stopped can be taken over by any Leader, in its own worktree | `roles/leader.md` |
| Before work starts, list the open pull requests and the files they change | `roles/leader.md` |
| A skipped test is not a pass. Tests run with the check command's settings | `testing.md`, `definition-of-done.md` |
| A card that touches a shared element lists that element's documented limits | `roles/leader.md` |
| A new dependency is named on the card with its license and the reason, and the Reviewer checks both | `roles/leader.md`, `roles/reviewer.md`, `safety-and-privacy.md` |
| Light and dark are each checked on a fresh launch with the mode already set | `testing.md`, `roles/designer.md` |
| A look the design docs do not show needs the owner's reference first, and the proposal is shown as a whole screen | `roles/leader.md`, `roles/designer.md` |
| A screen test performs at least one real interaction | `testing.md` |
| Every new way into the app from outside limits the size and checks the shape of what it reads | `safety-and-privacy.md`, `roles/reviewer.md` |

## Entries

## 2026-11-16 · Trying a rule change before the Tester · accepted

- **What happened:** card #3 (PR #6) needed three test rounds. The Tester rejected the new rules twice, and the Reviewer then found three more gaps of the same kind. Rules contradicted each other, a command did not prove what its rule claimed, and a new procedure, taking a card over, was not followed through in the other role files.
- **Root cause:** the Leader sent new rules to the Tester without running the commands they name, and without following a new procedure through every role file it touches.
- **Proposed change:** one rule in `rules/roles/leader.md`, section 8 "Changing the flow".

## 2026-11-17 · Clicking the menu bar item · accepted

- **What happened:** on card #4 (PR #7), two synthetic mouse clicks meant for the app's own menu bar item landed in other apps on the maintainer's Mac. One hit the built-in display where the cursor had rested, the other a browser's tab bar on another display. The last test round used `AXPress` only and had no stray input.
- **Root cause:** no rule said how to interact with a menu bar item. On this macOS, status items are hosted by `MenuBarAgent`, their positions span several displays, and the owner's live mouse moves under the clicks. So clicks aimed at coordinates miss.
- **Proposed change:** one rule in `testing.md`, "Checking a screen".

## 2026-11-17 · Typing into a terminal by script · accepted

- **What happened:** on card #5 (PR #8), an agent sent `/exit` into a Terminal tab with `do script`, which sends the text and Return at once. Claude Code completed it to a different slash command, which offered to change a real profile's settings. The agent cancelled it. Later, Terminal and iTerm2 stopped answering Apple events (error −1712) while a dialog was open on screen.
- **Root cause:** no rule said how an agent types into a terminal by script, or what an Apple event timeout means.
- **Proposed change:** two rules in `safety-and-privacy.md`, "Permissions and the system".

## 2026-11-17 · A profile's settings file can be shared · accepted

- **What happened:** on card #5 (PR #8), the owner approved changing one profile's `settings.json`. It was a symlink to another profile's file, which every profile on the Mac shares. The spike's precheck stopped, and the owner then approved the shared file itself.
- **Root cause:** the rules treat each profile's settings file as its own.
- **Proposed change:** one rule in `safety-and-privacy.md`, "Claude Code profiles and other tools".

## 2026-11-17 · Removing a temporary folder · accepted

- **What happened:** on card #5 (PR #8), Claude Code's safety check refused an agent's `rm -rf "$WORK"`, and nothing ran. The folder was then removed by its literal path.
- **Root cause:** no rule said how an agent removes the temporary folders the rules ask for.
- **Proposed change:** one rule in `safety-and-privacy.md`, "Builds and data", which every role reads.

## 2026-11-18 · Making the Dev app frontmost while testing · accepted

- **What happened:** on card #11 (PR #23), the Tester made the Dev app frontmost with `NSRunningApplication.activate()` so it could type into the app by script. The owner's live keystrokes then landed in the app's name field and never reached the app the owner was using. The data was in memory only. In the same round, a menu helper that searched MenuBarAgent's accessibility tree too deeply pressed one of the app's own buttons and created a workspace in the Dev store. The store was restored from a backup.
- **Root cause:** no rule said that an agent must not activate the app, even though typing with `CGEventPostToPid` and accessibility focus work without activating it. The app was also started with plain `open`, which brings it forward. "Checking a screen" names the path window → group → item, but it does not say that a deeper search finds the app's own controls.
- **Proposed change:** in `testing.md`, "Running the Dev build", which the Tester, the Developer and the Designer all read: the app starts with `open -g`, and it is never made frontmost, with one exception, closed right after, for a control that brings it forward by design, such as Settings…. In "Checking a screen", the menu bar is searched exactly three levels deep.

## 2026-11-18 · Owner's keystrokes landing in the open panel · accepted

- **What happened:** on card #14 (PR #28), the Tester reopened the compact panel several times during a block-end test while the maintainer was working. The sample block went "On a break" with no key sent by the Tester. A "b" the maintainer typed in another app most likely went to the panel, and that keystroke was lost from the app he was using. The data was the in-memory sample.
- **Root cause:** by the card #13 design, the panel takes keys as soon as it opens, without bringing the app forward. "Running the Dev build" forbids making the app frontmost, but says nothing about the panel, which takes the keyboard without being frontmost.
- **Proposed change:** one rule in `rules/testing.md`, "Running the Dev build", which the Tester, the Developer and the Designer all read.

## 2026-11-18 · Screenshots by region · accepted

- **What happened:** on card #16 (PR #31), the Tester twice took a region screenshot (`screencapture -R`) meant for the Dev app's window. Both times it captured whatever was on the maintainer's screen at those coordinates instead. The Tester deleted both files from its scratchpad at once and switched to `screencapture -l <window ID>`. Neither file reached the screenshots folder, the repository or the pull request.
- **Root cause:** "Checking a screen" says to take screenshots with `screencapture`, but not how. A region is a place on the screen, not a window. The Dev app is never frontmost, so anything else can cover that region.
- **Proposed change:** one rule in `rules/testing.md`, "Checking a screen", which the Tester, the Reviewer and the Designer read.

## 2026-11-19 · Keys while the owner works, and a locked screen · accepted

- **What happened:** on card #44 (PR #39):
  - The Designer opened the compact panel for screenshots, and the running sample block came out paused with no key sent by the Designer. Most likely a "p" the maintainer typed in another app landed in the panel, and that keystroke was lost from the app he was using. Only the in-memory sample data was affected, and the run was discarded.
  - The Tester sent five keys with `CGEventPostToPid` right after a menu bar lookup failed. No panel was open, and the app beeped five times. Nothing changed.
  - The maintainer's screen was locked twice during the Tester's runs, for about a quarter of an hour each time. The menu bar item could not be reached, and the Tester read what happened from the system log.
- **Root cause:** "Running the Dev build" says to open the panel only for the check that needs it. It does not say to confirm the panel is open before a key is sent, to send a check's keys at once, or what to do when the menu bar item cannot be reached. A key sent with no panel open goes nowhere useful. The longer the panel stays open, the more of the maintainer's typing it can take.
- **Proposed change:** one rule in `rules/testing.md`, "Running the Dev build", which the Tester, the Developer and the Designer read.

## 2026-11-24 · A spike's steps, the owner's real data, and starting other apps · accepted

- **What happened:** on card #56 (PR #50), the Tester rejected round 1: the README had no step for one reported result, and its clean-up check never matched a running instance, because the path was spelled `/private/var` in one place and `/var` in the other. The Reviewer rejected round 2: the recommendation gave two opposite rules for the case without the App Data permission. In round 3, the Developer pointed the profile-name reader at a differently cased path to the owner's real Chrome folder, outside the commands the owner had approved. It refused before reading anything. Earlier, Chrome's binary was started as Terminal's child, and macOS charged Chrome's Local Network request to Terminal with a prompt the owner had to answer.
- **Root cause:** no rule says that a spike's author runs every written step as written, on a fresh folder, before the Tester. No rule says that a proof that code refuses the owner's real data uses a stand-in at another path. No rule says how an agent starts another app.
- **Proposed change:** three rules. Running a spike's steps before the Tester, in `rules/roles/developer.md`, "Workflow". Another app's real data and a stand-in for a refusal proof, in `rules/safety-and-privacy.md`, "Builds and data". Starting another app with `open`, in `rules/safety-and-privacy.md`, "Permissions and the system".

## 2026-11-25 · Ready to merge before the pull request named first had merged · accepted

- **What happened:** at intake, the Leader named the merge order on card #49 (PR #58): PR #57 (card #58) first, then this branch merges `main`. The Leader still moved the card to Ready to merge while #57 was open. #57 merged five minutes later. PR #58 then conflicted in `Apps/Mac/SettingsView.swift` and `Apps/Mac/Localizable.xcstrings`, and the Release master moved the card to Merge blocked.
- **Root cause:** checklist 1 of `rules/definition-of-done.md` checks neither that the pull request can merge, nor that a pull request named earlier in the merge order has merged.
- **Proposed change:** one item in `rules/definition-of-done.md`, checklist 1.

## 2026-11-25 · The open panel takes the owner's keys · accepted

- **What happened:** on card #50 (PR #59), at least three keys that no agent sent reached the Dev build's open panel while the Developer checked it: an E ended the sample block, and an S opened "Switch to" twice. Most likely the maintainer typed them in another app. The data was the in-memory sample. After a check for recent input was added, one S still got through. The same happened on cards #14 and #44.
- **Root cause:** the panel takes the keyboard as soon as it opens. "Running the Dev build" says to open it only for the check that needs it, but not to agree a time with the maintainer, so an agent opens it while he works.
- **Proposed change:** one rule in `rules/testing.md`, "Running the Dev build".

## 2026-11-27 · A Dev build read as Release and took a global shortcut · accepted

- **What happened:** on card #61 (PR #62), several Dev runs registered ⌥ Space for the whole system, between about 08:14 and 08:24, although Dev registers no global shortcut by default. Incremental builds had dropped `DontBurnVariant` from the built `Info.plist`, and a missing variant reads as Release. The bug had been known since card #46 and waited on card #70. No key was pressed by script. While a run was up, the maintainer's ⌥ Space may have gone to the Dev bar.
- **Root cause:** every Dev-only default rests on the variant key, and no rule made an agent confirm that the running build reads as Dev before it checks anything.
- **Proposed change:** one rule in `rules/testing.md`, "Running the Dev build".

## 2026-11-28 · Start each card with the AI Session Lab brief · accepted

- **What happened:** In the 30 days up to 28 November 2026, the same Trello tool error, a rejected `boardId` on `trelloReadList`, came back in 40 sessions, and roles stopped for a decision or failed (tester: 14 asked, 16 failed; developer: 18 asked, 0 failed).
- **Root cause:** Nothing carries what earlier sessions taught into the next one, apart from lessons written by hand.
- **Proposed change:** At the start of a card, if `~/.ai-session-lab/bin/aisess` exists, run `~/.ai-session-lab/bin/aisess brief .` and follow the rules it lists. Where it does not exist, nothing changes. Where: `rules/roles/leader.md`, section 1 "Start", step 1.

## 2026-11-28 · Check the test conditions before a run in the Dev build · accepted

- **What happened:** On cards 49, 58 and 60 (25 to 27 November 2026) the Tester stopped with NEEDS_DECISION several times for conditions that could have been checked first: a locked screen, a window in the wrong place, another Dev build still running. Card 49 took about 17 hours and was released twice.
- **Root cause:** Nothing checks the maintainer's Mac before a run, so the Tester finds out during the test and has to wait for the owner.
- **Proposed change:** Before starting the Dev build for a check, the Tester verifies that the screen is unlocked and no other Dev build is running; if a condition fails, the check waits and the owner gets one message that says what to fix. Where: `rules/roles/tester.md`, "Before starting the Dev build", with its row in the routing table of `rules/roles/leader.md`.

## 2026-11-28 · Give Trello the board's ARI, not its link · accepted

- **What happened:** From 16 to 27 November, 40 of 64 sessions began with a failed `trelloReadList` `list_by_board` call. The tool takes a board ARI (`ari:cloud:trello::board/workspace/...`) and got the board's link or short id. Each time the agent found the ARI by itself, with a median of two extra calls and about a minute, and the error came back in the next session.
- **Root cause:** The only board id in the repository is the link in `CLAUDE.md`, and the first step of `/next` and of the Leader is a list read that needs the ARI. The rule to take ids from read results cannot help before the first read.
- **Proposed change:** Keep the board's ARI in `CLAUDE.md` beside its link and pass it as `boardId`; when it is missing or rejected, get it once with `trelloReadBoard` `get` and the link. Where: rule 1 of `CLAUDE.md` for the ARI; step 1 of `.claude/skills/next/SKILL.md` and step 2 of `rules/roles/leader.md` for its use.

## 2026-11-30 · The brief chose when a permission is asked, without its reason · accepted

- **What happened:** on card #53 (PR #70), the Leader's brief told the Developer to ask for the notification permission at the first session alert. The Reviewer rejected `e8a46fd`: the question came with the panel closed and often with no block running, so no reason was shown, against "Permissions one at a time, each asked when it is first needed, with the reason" in `rules/safety-and-privacy.md`. The owner moved the question to Install in Settings → Sessions, and the fix took another round of the Developer, the Tester and the Reviewer.
- **Root cause:** section 2 of `rules/roles/leader.md` asks the Leader to challenge a card, but nothing makes the brief name, for a permission the change asks at a new moment, that moment and where the app shows the reason. The Leader filled the gap with "the same way the first block asks", which held for blocks started from the panel only, because the panel is open then.
- **Proposed change:** one item in `rules/roles/leader.md`, section 2 "Intake and brief".

## 2026-11-30 · A longer reply ends with a four-point summary · accepted

- **What happened:** in reviewed sessions from 25 October to 27 November 2026, long replies of 138 to 1,145 words were followed by the owner asking what they came to. Owners asked three times for the status, twice where to see the result, and once what a deletion changed. One task took nine extra messages.
- **Root cause:** a longer reply had no fixed ending. The owner had to dig out what changed, how to check it, where it was and what waited for him, and a deletion was not listed on its own.
- **Proposed change:** a longer reply to the owner ends with a short summary of four things: what changed, including anything deleted, merged or deliberately kept; how to verify it; where it is; what waits for the owner. Where: "Report" in `rules/roles/leader.md` and `rules/roles/release-master.md`.

## 2026-11-30 · The owner hears when the flow waits for him · accepted

- **What happened:** on 27 November 2026, card #60 waited about 23 hours for the owner. The Tester ended with `NEEDS_DECISION` because another Dev build was running. The Leader never said that the flow was waiting, so the question was lost until the owner asked what he needed to do.
- **Root cause:** `NEEDS_DECISION` was only a status inside the flow. Nothing told the owner that his decision was blocking the work.
- **Proposed change:** when the flow waits for the owner, the Leader and the Release master send a notification that starts "Waiting on you: " and names the decision, with that opening in the session's language. Without notifications, the message in the chat is the notice. Where: "Report" in `rules/roles/leader.md` and `rules/roles/release-master.md`.

## 2026-11-30 · One yes per card, and a list before any other change · accepted

- **What happened:** in reviewed sessions from March to November 2026, agents wrote to external tools, moved tickets, and deleted or merged things the owner had not meant. One created an item in an external tool that it should not have created. One deleted what the owner wanted to keep, one moved the wrong tickets, and a merge was interrupted twice. Each time the owner saw the wrong scope only after the change.
- **Root cause:** short requests were acted on without first listing what would change, so the agent worked out on its own what to create, delete, move or merge.
- **Proposed change:** the owner's choice "one yes per card". At intake the Leader lists every change the flow will make for the card on the board and on GitHub, and gets one yes. A new card, a change to another card, a label, a delete of anything the flow did not make for the card, or a bulk change to files or branches that the card does not ask for, each gets a yes of its own, asked with the exact list of items. The Release master's merge question names the branches and worktrees it removes. A subagent never waits for the owner: a delete of anything it did not make itself, or a bulk change, that neither its brief nor its role's rules ask for is `NEEDS_DECISION`, which the Reviewer and the Documenter can now return too. Where: section 2 of `rules/roles/leader.md`, `rules/roles/release-master.md`, "How every role works" in `rules/README.md`, the Report of `rules/roles/reviewer.md` and `rules/roles/documenter.md`, and their files in `.claude/agents/`.

## 2026-11-30 · An unrelated topic goes into a new session · accepted

- **What happened:** on 11 November 2026, one reviewed session mixed three unrelated tasks and reached 18 messages of mixed context. One of the tasks needed two failed rounds, and an earlier Developer hung until after the merge.
- **Root cause:** nobody checked whether a new request belonged to the session's goal, so topics piled up in one context and the agents lost focus.
- **Proposed change:** when the owner raises a topic unrelated to the card, the Leader proposes continuing it in a new session. Where: "Report" in `rules/roles/leader.md`.

## 2026-11-30 · A task from the chat is restated before work starts · accepted

- **What happened:** in reviewed sessions from March to November 2026, a request was unclear, terse or split into many short messages, up to 12 in about a minute. The agent acted or answered on a guess, and the owner corrected it afterwards.
- **Root cause:** work started from scattered requests before the goal, the scope and what counts as done were agreed, so wrong guesses surfaced only after the work.
- **Proposed change:** a task from the chat that is unclear, terse or split across several messages gets its goal, its scope and what counts as done restated in one sentence, and nothing runs before the owner's yes. Where: step 3 of section 1 in `rules/roles/leader.md`.

## 2026-11-30 · Read what a message names before answering · accepted

- **What happened:** in reviewed sessions in March and April 2026, the owner named a file, a path, a setting or existing code, and the agent answered without opening it, from memory or by guessing. The answers were long, up to 637 words, and the owner corrected their direction several times within a minute.
- **Root cause:** short messages hide their context, and the agent filled the gaps with general knowledge instead of reading what was named.
- **Proposed change:** every role reads each file, path, pull request or link that a message or a brief names before it answers or proposes a change. Left out are the card's Trello link in a brief, a file to be created, and a path that `rules/safety-and-privacy.md` or `rules/releases.md` keeps off limits. One that cannot be read is said, and a subagent then returns `NEEDS_DECISION`. Where: "How every role works" in `rules/README.md`.

## 2026-11-30 · Run the allowed diagnostics yourself · accepted

- **What happened:** in two reviewed sessions in November 2026, access or a tool failed. In one, a login failed, and the agent handed the diagnostics to the owner, who ran them by hand and pasted the output. In the other, a browser tool took six turns of errors until the owner fixed its setup.
- **Root cause:** no rule said that the agent runs the diagnostics it is allowed to run. When a tool was missing, it retried, and did not say what was missing or how to fix it.
- **Proposed change:** when access or a tool fails, run the allowed diagnostics yourself and work from their output. A missing tool is named in one sentence, with the steps to install it. It is not retried, and the owner is not asked to run diagnostics. The −1712 rule in `rules/safety-and-privacy.md` still retries once, and a part the rules make optional is handled as its own rule says. Where: "How every role works" in `rules/README.md`.

## 2026-11-30 · Keep long tool output out of an agent's context · accepted

- **What happened:** in 14 days, the Tester, the Developer, the Documenter and the Reviewer each got 300 to 430 tool results longer than 8,000 characters, mostly from Bash and Read. While these stayed in their context, they cost about $31 a week together.
- **Root cause:** whole logs and files went into the agents' context and were read again at every later turn.
- **Proposed change:** pipe a command through `tail` or `grep`, write a long log to a file and search it, and read a file with an offset and a limit. Where: "How every role works" in `rules/README.md`.

## 2026-11-30 · Find every similar place first · accepted

- **What happened:** in reviewed sessions in April and November 2026, an instruction applied to many similar places. The agent changed the first places it saw. Then 2 to 13 short corrections followed, or a whole part was left out and had to be asked for again.
- **Root cause:** the agent did not search for every occurrence first, and did not compare the result with the list it was given, so the gaps surfaced only through the owner's corrections.
- **Proposed change:** when an instruction applies to many similar places (names, style, values), search the whole repository for every occurrence first, change them in one pass, and compare the result with the given list before reporting. Where: step 5 of "Workflow" in `rules/roles/developer.md`.

## 2026-11-30 · Compare each screenshot with the reference · accepted

- **What happened:** on 10 November 2026, a design system was proposed without a reference, and two proposals were rejected before one arrived. On 19 November, a screen meant to match a reference design did not look the same to the owner, after three failed verdicts.
- **Root cause:** visual work started without a concrete reference, and nobody compared the result with it before handing it over, so the look was judged only after delivery.
- **Proposed change:** the reference comes first, as step 3 of section 2 in `rules/roles/leader.md` and step 2 of `rules/roles/designer.md` already say. When the card has a reference, each screenshot is compared with it, and every difference is listed in the report. Where: "Checking a screen" in `rules/testing.md`, above the note for the Developer.

## 2026-11-30 · The Tester reads state as text · accepted

- **What happened:** in 14 days, the Tester looked at 347 images. They stayed in its context, at about $3.40 a week.
- **Root cause:** each image is read again at every later turn.
- **Proposed change:** the Tester reads state as text, through the accessibility API, logs or the store, and takes a screenshot only to check something visual. Where: step 3 of "Workflow" in `rules/roles/tester.md`.

## 2026-11-30 · The worktree is clean before the Dev build starts · accepted

- **What happened:** on 24 and 25 November 2026, cards #49, #56 and #58 waited for the owner because of conditions that could have been checked first. Card #49's Tester returned `NEEDS_DECISION` four times, and the card took about 17 hours.
- **Root cause:** the Tester found the state of the Mac only while it ran. The entry of 2026-11-28, "Check the test conditions before a run in the Dev build", added the screen lock and another running Dev build, but not a worktree with changes nobody committed.
- **Proposed change:** the owner's choice "add a clean-tree check", with no new script: a third condition in "Before starting the Dev build", where `git status --porcelain` in the card's worktree prints nothing. A worktree that is not clean is reported at once, not waited for, and the Tester commits its own test changes first. Where: `rules/roles/tester.md`.

## 2026-11-30 · The Documenter runs on Sonnet · accepted

- **What happened:** the Documenter updates docs from a diff the Reviewer has approved. That is mechanical work, not a quality gate. All 71 of its runs ended `DONE`, at about 13,000 output tokens each, and it cost about $26 a week on the session's model.
- **Root cause:** the agent inherits the session's model, which is stronger than its work needs. Sonnet saves about $13 a week. The risk, a subtle doc change missed or a Commands section phrased less precisely, is small after the Reviewer's approval.
- **Proposed change:** `model: sonnet` and `effort: medium` in the frontmatter of `.claude/agents/documenter.md`.

## 2026-11-30 · A one-hour prompt cache for the Tester · accepted

- **What happened:** in 14 days and 85 runs, the Tester paused 70 times for 5 to 60 minutes, for a build, a test or a wait. After each pause its whole context went into the cache again, at about $32 a week.
- **Root cause:** a subagent gets a 5-minute prompt cache, so a pause longer than that writes the whole context again. A one-hour cache costs more per write, and leaves about $9 a week.
- **Proposed change:** `experimental:` with `cacheTtl: 1h` under it in the frontmatter of `.claude/agents/tester.md`. Claude Code documents it for subagents from version 2.1.248, and ignores it while the subscription uses usage credits.

## 2026-11-30 · Card moves are done by the Leader or the Release master, never by a subagent · accepted

- **What happened:** AI Session Lab proposed, from session numbers and with no card that shows a case, that a card move is never handed to a separate subagent. The owner accepted it in the chat on 2026-12-03, after card #98.
- **Root cause:** none shown. A card move is a mechanical step, and a subagent would add cost and the risk of a wrong or partial move without adding judgment.
- **Proposed change:** none, because the rule is already written. "Comments on the card" in `rules/README.md` says that only the Leader and the Release master touch the board. Section 3 of `rules/roles/leader.md` has the Leader move the card before it calls the next role. Every agent file in `.claude/agents/` says that its role never touches Trello, and none of them lists a Trello tool. `docs/process/agent-flow.md` says that `/lead` and `/release` run in the main session because they move cards.

## 2026-11-30 · The Tester reads only the rule files its work needs · accepted

- **What happened:** AI Session Lab measured that most Tester runs read about 10k tokens of rule files at the start, such as `rules/testing.md`, `rules/safety-and-privacy.md`, `rules/code-style.md`, `rules/README.md` and `rules/git.md`. They stay in its context for the whole run, at about $6.3 a week. On a card that changes no app behaviour, the Tester starts no app and writes no test, yet it read all of `rules/testing.md` and `rules/code-style.md`.
- **Root cause:** the Tester's "Must read" line named every file in full, whatever the card. About 25 of the 28 KB of `rules/testing.md` are "Running the Dev build" and "Checking a screen", which a Tester who only reads and writes files, builds, and runs the tests and the check does not use.
- **Proposed change:** the "Must read" line of `rules/roles/tester.md` reads those two sections only before a step that runs more than reading files, writing files in the worktree or in a temporary folder you made, building, the tests, `./scripts/check`, git and `gh`, such as starting the Dev build or a spike's steps. A spike's steps can bring another app forward, post a key or move to another Space with no Dev build running, and the input check and the stand-ins for those are in "Running the Dev build". It reads `rules/code-style.md` only when it starts the Dev build, for the checks by hand in its "Known traps", or writes or changes a test. A section is read on its own, with an offset and a limit, found with `grep -n '^## '` in the main checkout, where the rules are read. The code-style and testing rows of the table in `rules/README.md` say the same. `.claude/agents/tester.md` sends the agent only to `rules/README.md` and the role file, so it needs no change.

## 2026-11-30 · The Developer reads only the rule files its work needs · accepted

- **What happened:** AI Session Lab measured that most Developer runs read about 8k tokens of rule files at the start, such as `rules/testing.md`, `rules/safety-and-privacy.md`, `rules/code-style.md`, `rules/README.md` and `rules/git.md`, at about $4.0 a week.
- **Root cause:** the Developer's "Must read" line named "Running the Dev build" for every run, though a Developer who only reads and writes files, builds, and runs the tests and the check does not use it. The line also left out "Who writes tests", which step 6 of `rules/roles/developer.md` points to for a test that fails on purpose.
- **Proposed change:** the "Must read" line of `rules/roles/developer.md` adds "Who writes tests", and reads "Running the Dev build" only before a step that runs more than reading files, writing files in the worktree or in a temporary folder you made, building, the tests, `./scripts/check`, git and `gh`, such as starting the app or a spike's steps, as the Tester's line does. A section is read on its own, with an offset and a limit, as the Tester's line says. The testing row of the table in `rules/README.md` says the same. `.claude/agents/developer.md` sends the agent only to `rules/README.md` and the role file, so it needs no change.

## 2026-12-01 · Tests waited for the owner · accepted

- **What happened:** on card #90 (PR #81), the hand test needed the owner at the Mac for 30 to 40 minutes, to press Focus and swipe between Spaces, as card #51 had. The flow stopped twice to ask him for a time. He decided in the chat that no test waits for him any more.
- **Root cause:** the agreed time from the entry of 2026-11-25, "The open panel takes the owner's keys", made every check that opens the panel or the menu wait for him. Card texts gave him hand steps, such as his own full-screen window and his swipes, that a role can do with its own windows and the Space shortcuts.
- **Proposed change:** in `rules/testing.md`, "Running the Dev build": no agreed time, a 10-second input check before each opening and each key posted to the whole Mac, and stand-ins for the owner's hand steps. Its parts in `rules/roles/tester.md`, `rules/roles/leader.md`, `rules/roles/developer.md`, `rules/roles/designer.md` and `rules/safety-and-privacy.md`.

## 2026-12-01 · A changelog left out what a user cannot do and must do first · accepted

- **What happened:** on card #55 (PR #72), the 0.3.0 changelog failed two rounds. Every sentence was true each time, but each finding was something missing:
  - The Tester, on 1bc8f3e: line 13 read as if every session row had Focus, though only Terminal, iTerm2, VS Code and Cursor rows do. Line 33 left out the editors' `window.openFoldersInNewWindow` limit from `docs/spec/design.md`.
  - The Reviewer, on 5c35449: line 31 never said to uninstall the hook before deleting the app. Without that, the hook's lines stay in a Claude Code profile and may show hook errors. No doc said this.
- **Root cause:** the Leader's brief listed the notes to cover from `docs/spec/plan.md` and left the rest to the Developer. It did not ask, for each feature, who or what it does not reach, which of its limits are in `docs/spec/design.md`, and what the app writes outside its own data folder, with how a user removes it.
- **Proposed change:** one rule in `rules/roles/leader.md`, section 2 "Intake and brief".

## 2026-12-03 · A text field in a grouped form had no prompt · accepted

- **What happened:** on card #105 (PR #102), the Reviewer rejected `12509ae`: the add sheet's API key and Token fields, in a `.formStyle(.grouped)` form, had no prompt. They were drawn borderless and right-aligned, so the empty sheet showed two labels and nothing to type into. `EntryForm` had already solved the same case with a prompt. The Designer fixed it in `27feb64`.
- **Root cause:** the fix lived only in a comment in `EntryForm`, and no rule said it, so the next form repeated the trap.
- **Proposed change:** one trap in `rules/code-style.md`, "Known traps", which the Developer, the Designer, the Tester and the Reviewer read.

## 2026-12-03 · Setting focus brought the Dev app forward · accepted

- **What happened:** on card #105 (PR #102), round 2, the Tester set `AXFocused` on a field of the add sheet while the Dev app was in the background, and the app came to the front while the maintainer was typing. Two steps started without the 10-second input check, and the Developer pressed Add after 6 seconds without input. Nothing was left behind.
- **Root cause:** "Running the Dev build" names focus through the accessibility API as the safe way in, and puts the input check only before an opening, a key posted to the whole Mac and a step that brings another app forward.
- **Proposed change:** in `rules/testing.md`, "Running the Dev build": the input check also comes before each step that sets focus, presses a control or sends keys in the Dev app, with one check's keys and presses as one step, and the focus rule says that setting focus can bring the app forward. Closing what a role's own steps opened in the Dev app needs no input check and is done at once.

## 2026-12-03 · A window on another Space looked closed · accepted

- **What happened:** on card #105 (PR #102), when the maintainer moved to another Space, the Dev app's window dropped out of the app's `AXWindows`, and it looked closed.
- **Root cause:** `AXWindows` lists only the windows on the current Space, and no rule said how to tell a closed window from one on another Space.
- **Proposed change:** one point in `rules/testing.md`, "Checking a screen", below the note for the Developer: a window the role's own step closed counts as closed once it leaves `AXWindows`, and one that left without such a step gets nothing sent or pressed and is looked for again. `.optionAll` is no test, because the app keeps its compact panel, command bar, session switcher and main window after it closes them. The panel's point closes it only while the accessibility API shows it open.

## 2026-12-03 · A key sent to one process did nothing · accepted

- **What happened:** on card #105 (PR #102), keys sent with `CGEventPostToPid` arrived only when made with a HID event source and with their character set. Escape, sent without its character, did nothing, and the secure Token field took typing only this way.
- **Root cause:** the rules say to send keys only with `CGEventPostToPid`, and to close the panel, the menu and the command bar with Escape, but not how to make the key.
- **Proposed change:** in `rules/testing.md`, "Running the Dev build", the point "Never make the Dev app frontmost": each key is made with `CGEventSource(stateID: .hidSystemState)` and carries its character, set with `keyboardSetUnicodeString`.

## 2026-12-03 · A pull request's body came out empty · accepted

- **What happened:** on card #105, round 2, the Developer updated PR #102's body with `gh pr edit --body-file -`, and the body was empty for about 20 seconds, from 21:51:18 to 21:51:38 UTC on 2026-12-02, until the Developer restored it.
- **Root cause:** not reproduced. On 2026-12-03, text piped or sent as a heredoc reached `gh` and `git` intact. But the agents' shell rewrites some commands before they run, and a top-level `cat` of two files failed there. `gh pr edit` takes an empty body without a word, so nothing caught it.
- **Proposed change:** one rule in `rules/git.md`, "The pull request": a body or a comment, a verdict included, is written to a file outside the repository and passed by its path, never through stdin, and read back afterwards. "Verdicts" in the same file points to it, and `rules/roles/reviewer.md` and `.claude/agents/reviewer.md` name the verdict's file as the one file the Reviewer writes.

## 2026-12-03 · A scope choice rested on a code comment · accepted

- **What happened:** at the intake of card #98 (PR #111), the Leader offered the owner a change of scope, "choice A". It rested on the comment at `Apps/Mac/SessionSwitcherPanel.swift:84-86`, which says that the strip `-DontBurnShowSwitcher` shows never becomes key. The owner chose it, and the Leader wrote the rule that way in 1d6d10c. The Developer's trial on a running Dev build showed that the strip opens as the key window and closes on Escape. The owner went back to the card's first text, which had been right, in dfc3488.
- **Root cause:** the card already asked for a trial on a running Dev build before the Tester. The Leader proposed the scope change before that trial, and gave the comment as how the app behaves.
- **Proposed change:** in `rules/roles/leader.md`, section 2 "Intake and brief", at the end of item 2, so no item is renumbered: when a question to the owner rests on how the running app behaves, it says whether that was seen on a Dev build or only read in the code. A claim read only in the code is tried through a role before the owner chooses.

## 2026-12-04 · A card moved on a stale read · accepted

- **What happened:** on card #119, one session's Leader read the card in Ready before 09:17 UTC and then waited about five hours for the owner's yes. In that time another session took the card to Ready to merge (PR #117). At 14:25 UTC the first Leader moved the card from Ready to merge back to In development without reading it again. 45 seconds later the Release master merged PR #117 and moved the card to Done. The first session made no commit, push or pull request.
- **Root cause:** the Leader reads the card's list once, at the start (section 1 of `rules/roles/leader.md`). Nothing makes it read the list again before a move, so a read taken before a long wait for the owner looks current.
- **Proposed change:** in `rules/roles/leader.md`, section 3, step 1: right before each move, and before the comment that announces it, the Leader reads the card's list again. When the card is not in the list the Leader last saw it in, someone else has it: the Leader stops, moves nothing, and tells the owner the list it is in and its newest comment. The one exception is a card the Leader moved to Ready to merge itself, which the Release master has since moved to Merge blocked with a comment that says what failed. That card is routed as the table says.

## 2026-12-03 · A merge order written on one card only · accepted

- **What happened:** at intake, card #117 (PR #108) was to merge before PR #106 (card #108), and that order was written on card #117 only. PR #106 merged first, as `83143db`. PR #108 then went `DIRTY` in `docs/spec/design.md`, and the Release master moved card #117 to Merge blocked. It took a merge of `main`, resolved by hand in the docs, and both verdicts given again before it merged as `a4e7c71`.
- **Root cause:** step 9 of section 2 in `rules/roles/leader.md` wrote the merge order on the card being started only. The Release master of the other card never saw it, and checklist 2 of `rules/definition-of-done.md` did not check it.
- **Proposed change:** in `rules/roles/leader.md`, section 2, step 9: the Leader writes the merge order in a comment on every card it names, and step 11 says that this note on another card is covered by the card's one yes. In `rules/definition-of-done.md`, checklist 2: "Every pull request named in the card's comments to merge before this one has merged", with how to check it in step 3 of `rules/roles/release-master.md`. The owner said yes to two changes from the card's wording, "No open pull request is named on this card or on the other card's comments": the other card's comments are left out, because the order is now on both cards and a Release master cannot know which other card to read; and a pull request named first that was closed without merging now fails the item too, as it fails checklist 1.

## 2026-12-03 · A Dev launch without a stand-in home · declined

- **What happened:** on card #109 (PR #110), in the Tester's first Dev launch, Settings opened on its Sessions tab before a stand-in home was set, because Settings reopens on the tab it was last on. The Tester feared that the Dev app showed the names of the maintainer's real Claude Code profile folders. It read nothing, switched tabs at once, and used a stand-in home in its second launch.
- **Root cause:** none in the rules. `ProfileReach` in `Packages/DontBurnCore/Sources/DontBurnCore/LaunchArguments.swift` gives a Dev build without `-DontBurnStandInHome` no home folder, so it never looks at the real one. `ProfileStandInTests.swift` tests it. On card #121, on 2026-12-07, a Dev build started with the sample data and no stand-in showed "No Claude Code profile found." and no profile row in Settings → Sessions. The only other source of rows is a folder added by hand, which the Dev build's defaults did not hold.
- **Proposed change:** every Dev launch that may open Settings starts with `-DontBurnStandInHome`, in `rules/testing.md`, "Running the Dev build", and its mention in `rules/roles/tester.md`, `rules/roles/developer.md` and `rules/roles/designer.md`, where they name launch arguments. **Declined** by the owner on 2026-12-07: the app already guards it, and a test checks it, so the rule would add a step to every such launch for nothing.

## 2026-12-05 · A guard against sending twice lived in a view · accepted

- **What happened:** on card #111 (PR #120), the Reviewer rejected 7c5fb3f. "Sending" was the view's `@State`, but the send ran in a `Task` that outlived the view. Going to Today and back, or reopening the window, while a send waited turned Send on again, and a row could reach Jira as two worklogs. An add whose answer could not be read was also added again on the retry. 76f0bc5 fixed both. It keeps one sender per store with a busy state, reads the row again before each add, and saves it as maybe sent before the request goes out.
- **Root cause:** the card said that sending twice never makes two worklogs, and round 1 proved it for one send after another. No rule said where the state that guards a write to another service lives when the work outlives the view, or which failures prove that nothing was written.
- **Proposed change:** one rule in `rules/code-style.md`, "Concurrency". State that guards a write to another service, such as in flight or maybe made, lives in `DontBurnCore` or in one object per store, never in a view's `@State`, because the work can outlive the view. It is read again right before the write. A failure counts as "nothing was written" only when it proves it. Otherwise, such as after a timeout once the request went out, an answer that cannot be read, or a 5xx, the next try looks for the write first.

## 2026-12-05 · A test waited by counting yields · accepted

- **What happened:** on card #111 (PR #120), the Reviewer rejected c20cf63. The fixture's `waitUntilHolding` gave up after 100,000 `Task.yield()` calls. Run alone with `--filter Worklog`, the tests failed 5 times in 6. The full suite passed them 12 times in 12, so the check missed it. 11198b7 waits for the event instead: a continuation resumed when the call is held, checked and stored under one lock, that ends on cancellation, with a time limit on the test.
- **Root cause:** "The clock and the data" in `rules/testing.md` says a test never sleeps, but not how it waits for work on another task. A count of yields passes or fails with how busy the Mac is.
- **Proposed change:** one rule in `rules/testing.md`, "The clock and the data". A test that waits for work on another task waits for the event itself, such as a continuation the work resumes, never for a count of yields or a sleep. The wait ends on cancellation, and the test carries a time limit (`.timeLimit`), so a broken test fails instead of hanging. A new test of that kind runs alone at least 10 times in a row before it is pushed, with `swift test --filter` for `DontBurnCore` or `-only-testing` for `Apps/MacTests`, and every run shows the test ran and passed.

## 2026-12-08 · A brief fixed what a record covers without walking the card's cases · accepted

- **What happened:** on card #130 (PR #133), the Leader's brief said that marking a calendar Out of office entry "worked anyway" stores a record with the entry's times. The Reviewer rejected `0646303`. For an entry over several days, the record kept every later day off after the entry was removed, and nothing could take it back. `7fa8399` clipped the record to the day it was marked on.
- **Root cause:** the brief fixed what a stored record covers, and checked it only against a one-day entry. The card's done-when list named an entry over several days and the removal rule.
- **Proposed change:** one item in `rules/roles/leader.md`, section 2 "Intake and brief", at the end, so no item is renumbered. When a brief says what a stored record holds or covers, the Leader first walks it through each case the card names, such as an entry over several days, a removed source and two devices, and writes the outcome of each into the brief.

## 2026-12-08 · Two Macs can store the same record · accepted

- **What happened:** on card #130 (PR #133), the Tester rejected `aaa3b16`. Two "worked anyway" records of one Out of office entry, one from each Mac, made two marks once the entry was removed. Days off by hand had the same gap. `a337ab3` merged them when they are read.
- **Root cause:** for CloudKit, the model has no unique constraints, so two devices can each store the same record before they sync. No rule told code that reads such records to expect duplicates.
- **Proposed change:** one rule in `rules/code-style.md`, "SwiftData". A record that two devices can each create for the same thing is merged when it is read, and a test shows that two such records give one result.

## 2026-12-01 · A test script resized the owner's Terminal window · accepted

- **What happened:** on card #90 (PR #81), round 2, the Tester's window script took Terminal's "window 1" for the window it had just opened. The owner had just switched apps, so window 1 was his own, and its bounds were set to 600 × 400 in a corner of his external display. Nothing in it was typed, closed or put in or out of full screen.
- **Root cause:** no rule says how a role finds the window it opened, and "window 1" is the owner's whenever Terminal was not in front.
- **Proposed change:** one point in the stand-ins of `rules/testing.md`, "Running the Dev build".

## 2026-12-08 · Keyboard rules lived in a view no test reaches · accepted

- **What happened:** on card #133 (PR #135), the Tester rejected two rounds. In round 1 (`f6cc7de`), 3 of 7 findings were key handling: Delete matched the wrong character, the first key acted on a block, and keys alone did not reach the plan with Keyboard navigation off. In round 2 (`f9a48f0`), a block added from the popover was not chosen afterwards, although the Developer's report said it was, and ⇧⌘→ on a Friday opened Saturday. The choice, the keys and the next-day pick lived in `Apps/Mac/TodayPlan.swift` and `TodayHeader.swift`, which no test target compiled, so only a hand check in the Dev build could find them. Round 3 moved them into `PlanChoice` and `ShownDay` in `DontBurnCore`, and 16 tests now pin both findings.
- **Root cause:** "Where logic lives" in `rules/code-style.md` moves an `if` about the business into `DontBurnCore`. It says nothing about interaction rules, such as what a key does or which item is chosen after an action, so they stayed in views with no test.
- **Proposed change:** one rule in `rules/code-style.md`, "Where logic lives": what a key or shortcut does, and which item is chosen after each action, live in a plain type that a test target compiles. The view only turns key events into intents, forwards them and draws the choice.

## 2026-12-09 · A trial that missed the states its rule meets · accepted

- **What happened:** on card #150 (PR #145), the window-id rule failed three rounds. The Tester rejected `7f13b9f`: the rule asked for an id check before accessibility steps, but gave no way to read an accessibility window's id. The Reviewer rejected `b2a4253`: when macOS prefers tabs, `do script` may open a tab in one of the maintainer's windows, and the rule took that window's id. The Reviewer rejected `9096195`: Terminal's AppleScript lists a native tab as a window of one tab, so the tab count added in round 3 could not see it. The Leader's trials opened only plain new windows, on a Space the accessibility API could not see, with no window in full screen and no tab.
- **Root cause:** section 8 of `rules/roles/leader.md` asks the Leader to run the commands a rule names, but not in the states the rule and the steps around it create. Each trial passed in the plain case, and each later state (another Space, tabs, full screen) turned up only in review, one round at a time.
- **Proposed change:** one rule in `rules/roles/leader.md`, section 8. A trial of a rule about the maintainer's Mac runs each command it names in every state that the rule and the steps around it put the Mac in, such as full screen, tabs and another Space, on windows the Leader opened itself. A state the trial cannot reach is named to the owner before the Tester, with what the rule does in it.

## 2026-12-18 · A shell hook rewrote the commands of the Tester's checks · accepted

- **What happened:** on card #212 (PR #191), on 2026-12-18, the Tester's condition "No other Dev build is running", `ps -axww -o pid=,comm= | grep '…/DontBurn$'`, printed nothing while its own Dev build ran. On card #225, each command run on its own in the agents' Bash with Finder's path: `ps … | grep …` and `ps … | /usr/bin/grep …` printed nothing, and so did `ps … | awk …`, the form `rules/testing.md` and `CLAUDE.md` use to note a process ID. `/bin/ps … | /usr/bin/grep …` and `/bin/ps … | awk …` found Finder. The condition "The worktree is clean", `git -C <worktree> status --porcelain`, printed `ok` for a clean tree, where `/usr/bin/git` printed nothing. `ps -p`, the Release master's `git log` and `git show` checks and `gh … --jq` gave the right output.
- **Root cause:** a shell hook on the maintainer's Mac rewrites some commands in the agents' Bash before they run. A command that started with a bare `ps` lost its lines, and a bare `git status` printed `ok` where git prints nothing. No rule said that a check which reads a command's output calls that command so the hook cannot rewrite it.
- **Proposed change:** in `rules/roles/tester.md`, "Before starting the Dev build": `/bin/ps … | /usr/bin/grep …` and `/usr/bin/git -C <worktree> status --porcelain`, with one sentence on why the paths are absolute. In `rules/testing.md`, "Running the Dev build", and in the Commands of `CLAUDE.md`: `/bin/ps` in the `awk` form.

## 2026-12-21 · A posted click brought the Dev app forward · accepted

- **What happened:** on card #238 (PR #228), the Tester posted a click to the Dev app's process ID, after the hit test that "Checking a screen" asks for, to open the menu form's "+" in a timeline item. No menu opened, and the Dev app came to the front for a moment while its main window was open. A second click the same way, on "Add ⌄", also opened nothing. Nothing was typed or saved, and the data was the in-memory sample.
- **Root cause:** "Interaction goes through the accessibility API" in `rules/testing.md` allowed a mouse event after a hit test, but did not say that a mouse event on a window of an app that is not in front brings it forward, against "Never make the Dev app frontmost". It did not say what to do with a control only a click can reach, or that a method that brought the app forward is not tried again.
- **Proposed change:** in `rules/testing.md`, "Checking a screen", "Interaction goes through the accessibility API": a mouse event on a window of the Dev app brings it forward, so it counts as making the app frontmost. A control that only a click can reach is reported as not checked, with what the code shows. A step that brought the app forward outside a rule's exception is stopped, reported and never repeated.

## 2026-12-21 · A callback bridged to a continuation, and a test that waits on one · accepted

- **What happened:** on card #234 (PR #217), the Reviewer rejected two rounds. In round 1 (937057c), `AnswerReader` turned URLSession's delegate callbacks into `async` through a continuation stored in `read(_:into:)`. A cancel before `read` let `didCompleteWithError` arrive first, `finish(_:)` dropped it, and the fetch waited forever: 6 of 8 probe processes stuck. In round 2 (cc7db85), the test that pins it waited on a continuation only the reader resumes, so its `.timeLimit` could not end it, and the old reader would have hung `./scripts/check` instead of failing it. The card's own first cause was a URLSession delegate method in its `async` form, which waited for Swift's shared pool while the session's timeouts ran.
- **Root cause:** "Concurrency" in `rules/code-style.md` did not say that a callback can arrive before the continuation is stored, nor that a system delegate's `async` form waits for the shared pool. `rules/testing.md` said a wait "ends on cancellation" but not that a continuation wait does not do so by itself.
- **Proposed change:** in `rules/code-style.md`, "Concurrency": a callback turned into `async` through a continuation keeps a result that arrives before the continuation is stored, and resumes it exactly once, outside any lock. A system delegate method whose timing matters, such as URLSession's, uses its completion-handler form. In `rules/testing.md`, "The clock and the data": `.timeLimit` only cancels the test's task, so a wait on a continuation, or on an unstructured task's `value`, is made to end on cancellation, and its author shows once, against code that never resumes, that the test fails on its time limit instead of hanging. The owner said yes on 2026-12-21. The proposal named only `withTaskCancellationHandler`. The rule also names an `AsyncStream`, the way card #234's `end(of:)` does it.

## 2026-12-22 · A rule named the app's controls without checking where each one is · accepted

- **What happened:** on card #244 (PR #232), the Leader rewrote the Settings exception in `rules/testing.md:45`. In round 1, the Reviewer rejected `dce1b70`: the open "such as Settings…" had become a closed list, which left out "Open Settings, Sessions", the expanded panel's "Open the window" and the "+N more" row. All three bring the app forward the same way. In round 2, the Tester rejected `808d7f3`: the fix put the "+N more" row in the compact panel, but it shows only in the expanded panel. The Leader had checked where each name is written in the code, not which view shows it.
- **Root cause:** section 8 of `rules/roles/leader.md` asks the Leader to run a rule's commands in the states it meets. It did not ask the Leader to find, before the Tester, every caller of the code path the rule is about, or to check that each control the rule names is at the place it names.
- **Proposed change:** one sentence in `rules/roles/leader.md`, section 8. When a rule names the app's controls, the Leader lists every caller of the code path it is about, keeps the list open with "such as" unless every caller is named, and checks each named control's place against `docs/spec/design.md` and the view that uses it, before the Tester.
