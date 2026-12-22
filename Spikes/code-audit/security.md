# Security audit

Card #252, part A. Code read at `2f68d8f`.

## The answer first: the Keychain and the Apple ID

The app can't reach your Apple ID. Its code asks the Keychain for one kind of item only: generic passwords under the service `<bundle id>.trackers`, which hold the Jira email and API token and the Trello key and token you added. The items are in the login keychain and never sync to iCloud. The app has no Keychain entitlement and no access group, so it can't read Apple ID, iCloud Keychain or other apps' items. It never asks for one, and if it did, macOS would show a prompt naming the app.

A program already running as you could still get those tracker tokens through the app, with no prompt, in two ways:

- It could load its own code into the app. macOS allows this because the hardened runtime is off (S1).
- It could change a tracker account's address in the app's database. The app then sends the token to that server (S2).

Fixing S1 and S2 closes both ways. A program running as you can still ask macOS for any Keychain item itself, and macOS always shows a prompt for that. So never approve a Keychain prompt you didn't expect.

## How this was checked

- Code reading only. No Keychain item was read. No app was started. The Release build and its data were not touched. No exploit was written, so S1 is shown from the settings and the signature, not demonstrated.
- The Dev build that part B built in this worktree was read with `codesign`.
- `git grep` found every caller of `SecretStoring`, `KeychainSecrets` and `RememberedSecrets`. It also found every `URLSession`/`URLRequest`, `Process`, `NSAppleScript`, `NSWorkspace.open`, pasteboard write, file read, `UserDefaults` key and `privacy: .public` log interpolation in `Apps/`, `Packages/DontBurnCore/Sources/` and `Tools/`.

| # | Severity | Finding |
|---|---|---|
| S1 | HIGH | The hardened runtime is off, so code loaded into the app reads the tracker tokens without a prompt and uses the app's permissions |
| S2 | HIGH | A tracker account's address comes from the database and is not tied to its token, so changing it sends the token elsewhere |
| S3 | MEDIUM | The Keychain items trust an ad-hoc signature that changes with every build, so every update asks for the login password |
| S4 | LOW | The "Commands from outside" switch is a defaults key that any program running as the user can turn on |
| S5 | LOW | The hook channel is always open, has no rate limit, and queues every datagram on the main thread |
| S6 | LOW | A hook install keeps a full copy of the profile's settings file, which can hold tokens, until uninstall |

---

## S1. HIGH: the hardened runtime is off, so code loaded into the app reads the tracker tokens and uses the app's permissions

**Severity:** HIGH. A program running as the user can read the tokens the Keychain is meant to guard, with no prompt. It can also use the permissions the user gave the app: Automation of Terminal and iTerm2, and full access to Calendars.

**Where:**

- `project.yml:62-64` and `project.yml:14-16`: no `ENABLE_HARDENED_RUNTIME` and no entitlements file. `git ls-files '*.entitlements'` finds none.
- `Signing.xcconfig:4-6`: ad-hoc signing unless `Local.xcconfig` names a team.
- `scripts/check:57-59`: the check always signs ad-hoc.
- `scripts/install-release:30-38` and `scripts/install-release:68-69`: Release is signed ad-hoc, or with Apple Development when a personal team is set. In both cases the hardened runtime stays off.

**Evidence:**

```yaml
# project.yml:62-64
# The reason macOS shows when it asks for full access to events, only
# when "Connect calendars" in Settings, Calendars is pressed. The
# hardened runtime is off, so no calendars entitlement is needed yet.
```

`codesign -dvvv --entitlements - DerivedData/Build/Products/Debug/DontBurn.app`, run on the Dev build in this worktree. The path is shortened and the hashes are left out:

```
Identifier=io.github.slavo775.dontburn.dev
CodeDirectory v=20400 size=440 flags=0x2(adhoc) hashes=3+7 location=embedded
Signature=adhoc
TeamIdentifier=not set
[Dict]
	[Key] com.apple.security.get-task-allow
	[Value]
		[Bool] true
```

`codesign -d -r- …/DontBurn.app` prints `designated => cdhash H"…"`. The embedded `Contents/Helpers/dontburn-hook` reads the same: `flags=0x2(adhoc)`, with `get-task-allow`.

The flags read `0x2(adhoc)` and not `0x10002(adhoc,runtime)`. Without the runtime flag:

- macOS honours dyld's code-injection environment variables for the app.
- It loads a library of any signature into the app, because there is no library validation.
- A debugger can attach. It can attach to Dev at once, because Dev carries `get-task-allow`. It can attach to Release once this Mac has allowed developer tools.

Code inside the app counts as the app:

- The login keychain item trusts the app's designated requirement (S3), so `SecItemCopyMatching` in `Packages/DontBurnCore/Sources/DontBurnCore/SecretStore.swift:40-52` answers without a prompt.
- The tokens are also in memory for the whole run. `RememberedSecrets` (`SecretStore.swift:120-151`) keeps each one it read, and `SessionTrackers` (`Apps/Mac/SessionTrackers.swift:28`) keeps each tracker it made.
- The app's Automation permission lets it control Terminal and iTerm2 (`Apps/Mac/AppleEvents.swift:34-40`). Its Calendars permission reads every event.

The Release build's own signature was not read, by the rules. It is built with the same settings except for `get-task-allow`, which Xcode adds to Debug builds only.

**What an attacker needs:** a program already running as the user that can start the app with its own environment or attach to it. For the app's macOS permissions to apply, the app must also be started through LaunchServices.

**When the part is not set up:**

- With no tracker account there is no token to take.
- With Automation not given, or neither terminal installed, there is no terminal to drive.
- With calendars not connected there is nothing to read.
- The weakness itself, that code can be loaded into the app, is always there.

**Proposed fix card: "The app runs with the hardened runtime"**

- Set `ENABLE_HARDENED_RUNTIME: YES` for the app and the hook tool. Add `Apps/Mac/DontBurn.entitlements` with only `com.apple.security.automation.apple-events` (Focus in Terminal and iTerm2) and `com.apple.security.personal-information.calendars`. Never add `cs.disable-library-validation` or `cs.allow-dyld-environment-variables`.
- `get-task-allow` stays in Debug only. The hardened runtime works with ad-hoc signing, so a clone with no team still builds.
- The Tester checks in Dev that the following still work, and reads the new flags with `codesign`:
  - Focus in Terminal, iTerm2, VS Code and Cursor
  - calendars
  - notifications
  - the global shortcuts
  - the login item
  - the hook channel
  - the debug dylib
- This is the step that `docs/spec/plan.md:120` and `docs/spec/feasibility.md:39` leave open. Notarization in phase 8 needs it anyway.

---

## S2. HIGH: a tracker account's address is read from the database and is not tied to its token

**Severity:** HIGH. A program that can write the app's database can make the app send the `Authorization` header to a server of its choosing, with no prompt and no code inside the app. For Jira that header holds the email and API token in Basic form. For Trello it holds the key and token. A Jira API token acts with the user's full Atlassian permissions.

**Where:**

- `Packages/DontBurnCore/Sources/DontBurnCore/SchemaV16+Models.swift:139-140`: the address is a plain stored field. It will sync through iCloud from phase 6.
- `Packages/DontBurnCore/Sources/DontBurnCore/TrackerAccountRoster.swift:104-109`: the Keychain item holds the sign-in only, with no address.
- `Packages/DontBurnCore/Sources/DontBurnCore/TrackerAccountRoster.swift:160-180`: each tracker is made from `account.baseAddress`.
- `Packages/DontBurnCore/Sources/DontBurnCore/JiraTracker.swift:21-36`: any `https` host is accepted, and `http` on a loopback host.
- `Packages/DontBurnCore/Sources/DontBurnCore/JiraTracker.swift:318-319` and `Packages/DontBurnCore/Sources/DontBurnCore/TrelloTracker.swift:79` and `:249-251`: where the header is set.
- `Apps/Mac/TrackerConnections.swift:309-311`.

**Evidence:**

```swift
// TrackerAccountRoster.swift:165-180
guard let site = JiraSite.address(from: account.baseAddress) else { … }
return try JiraTracker(site: site, signIn: jiraSignIn(for: account), …)
…
return try TrelloTracker(address: account.baseAddress, signIn: signIn, …)

// JiraTracker.swift:29
scheme == "https" || (scheme == "http" && loopbackHosts.contains(host))

// TrackerConnections.swift:309-311
// Nobody types Trello's address: only a kept account's can be wrong.
case TrackerAccountError.invalidSiteAddress:
```

The user never types Trello's address. Release always adds Trello accounts at `TrelloTracker.defaultAddress`. Yet a kept account at any `https` host is used as it is.

The Jira site is checked only for its shape, and the token is never compared with the site it was given for. Requests go out without a click once the user works, such as a session's issue lookup while the sessions show (`Apps/Mac/SessionColumn.swift:357-368`), or issue titles in Proposed and Time review. No redirect is followed (`Packages/DontBurnCore/Sources/DontBurnCore/HTTPFetching.swift:100-105`), but here the first request already goes to the wrong host.

**What an attacker needs:** a program running as the user that writes `~/Library/Application Support/<bundle id>/DontBurn.store`. macOS doesn't protect that folder, because the app is not sandboxed. Once sync is on, any device signed in to the same iCloud account can do the same, because the address syncs.

**When the part is not set up:** with no tracker account there is nothing to redirect. Own tasks have no sign-in (`TrackerAccountRoster.swift:181-184`).

**Proposed fix card: "A tracker's token only ever goes to the host it was given for"**

- Release always uses `https://api.trello.com` for Trello, whatever the store says. The Dev stand-in alone may differ.
- A Jira sign-in saves the site's root inside its Keychain item, next to the email and token. Making a tracker refuses an account whose stored address differs from the one in the item, and says so in the interface.
- Items saved before the change take the current address once, at the first read. A test covers the refusal.

---

## S3. MEDIUM: the Keychain items trust an ad-hoc signature, so every update asks for the login password

**Severity:** MEDIUM. Nothing leaks by itself. But the user learns to type the login password into Keychain prompts after every update, and that habit is exactly what a malicious prompt for another item counts on. The workaround, keeping each token in memory for the whole run, widens S1.

**Where:**

- `Packages/DontBurnCore/Sources/DontBurnCore/SecretStore.swift:25-28`: the login keychain is used because the data protection keychain needs a team.
- `SecretStore.swift:76-82`: the query has class, service and account only. There is no `kSecAttrAccessible`, no `kSecAttrAccessControl` and no `kSecUseDataProtectionKeychain`.
- `SecretStore.swift:112-151`: `RememberedSecrets`.
- `Apps/Mac/TrackerConnections.swift:77-82`.
- `Signing.xcconfig:4`.

**Evidence:**

```swift
// SecretStore.swift:115-117
/// A Keychain read may ask the user for the login password each time, as it
/// does after every update of an app signed for one Mac only, so a secret
/// that was read is read once.
```

`codesign -d -r-` on the Dev build prints `designated => cdhash H"…"`. That is the identity the item's access list stores, and it changes with every build. `Internal requirements count=0`, so there is no team or identifier requirement that would survive an update. A login keychain item has no accessibility class: it is readable whenever the login keychain is unlocked, which means the whole time the user is logged in.

**What an attacker needs:** a program running as the user that shows its own Keychain prompt and relies on the habit. Together with S1, it can also read memory.

**When the part is not set up:** with no tracker account no item exists and nothing prompts. With the sample data the secrets stay in memory (`Apps/Mac/TrackerConnections.swift:70-75`).

**Proposed fix card: "Tracker sign-ins survive updates without a password prompt"**

- When a team signs the app (`Local.xcconfig` now, Developer ID once card #157 is done), save items in the data protection keychain with `kSecUseDataProtectionKeychain` and `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`. Move the existing items once.
- A clone without a team keeps the login keychain.
- Once reads no longer prompt, drop the run-long cache in `RememberedSecrets`, or limit it to a few minutes.

---

## S4. LOW: the "Commands from outside" switch is a defaults key any program running as the user can turn on

**Severity:** LOW. The door starts, pauses and ends blocks and breaks, and `status` answers with the running workspace and issue key. It touches no secret, sends nothing to a tracker and removes no data (`Packages/DontBurnCore/Sources/DontBurnCore/OutsideCommand.swift:263-268`). But the switch that makes such a command "the owner's own click" can be flipped outside Settings.

**Where:** `Apps/Mac/OutsideCommands.swift:18-23` and `:31-35`.

**Evidence:**

```swift
static let isOnKey = "outsideCommands.on"
var isOn: Bool { didSet { defaults?.set(isOn, forKey: Self.isOnKey) } }
…
isOn = defaults?.bool(forKey: Self.isOnKey) ?? false
```

The value is read at launch from the app's standard defaults domain, which any process of the user can write.

**What an attacker needs:** a program running as the user. The change applies from the app's next launch.

**When the part is not set up:**

- The switch is off by default. While it is off, every request is refused (`OutsideCommand.swift:209-210`).
- With the sample data it stays in memory (`Apps/Mac/DontBurnApp+Sessions.swift:22`).
- With the hook tool not installed, a program can still send to the socket directly, because the tool is not needed.

**Proposed fix card: "Commands from outside are switched on only in Settings"**

- Keep the switch in the app's Keychain item, readable without a prompt once S1 and S3 are fixed, and not in the defaults.
- Or show "Commands from outside are on" in the right-click menu and in a notification at the first command of each launch, so a switch the user did not flip is seen.

---

## S5. LOW: the hook channel is always open, has no rate limit, and queues every datagram on the main thread

**Severity:** LOW. A program running as the user can slow or stall the app and grow its memory without limit. It can't read anything this way. It can also fill the session list with made-up sessions, which `IssueReport.swift:3-6` accepts by design as labels only.

**Where:**

- `Apps/Mac/HookSocket.swift:161-185`: the reader drains the socket and posts each message to `DispatchQueue.main.async` with no bound.
- `Apps/Mac/SessionMonitor.swift:191-216`: decoding and saving happen on the main actor, for every message.
- `Apps/Mac/DontBurnApp+Sessions.swift:49-58`: the channel opens at every launch with real data, whether or not a hook is installed, and whether or not "Commands from outside" is on.

**Evidence:**

```swift
// HookSocket.swift:166-184
while case let count = … recvfrom(socket, &buffer, buffer.count, 0, $0, &length) …, count >= 0 {
    let message = Data(buffer[..<count])
    …
    DispatchQueue.main.async { … receive(message, arrival) }
}
```

Each message can be up to 64 KiB (`HookEvent.swift:30`). The receive buffer is bounded (`HookSocket.swift:49`), but the queue behind it isn't. Every event that changes a session writes `Sessions.json` (`SessionMonitor.swift:213-215`).

**What an attacker needs:** a program running as the user. The socket is mode 0600 inside `~/Library`, which is `drwx------`, so other users can't send.

**When the part is not set up:** without the hook, no real events come, but the socket is still open. With the sample data it opens only with `-DontBurnOutsideCommands` or `-DontBurnAgentTimeFolder` (`DontBurnApp+Sessions.swift:38-44`).

**Proposed fix card: "The hook channel drops a flood instead of queueing it"**

- Decode on the socket's queue and hand only accepted events to the main actor.
- Drop messages above a fixed rate, such as 200 a second, and log how many were dropped.
- Open the channel only while a hook is installed in some profile or "Commands from outside" is on. Hand this to part B as well: it bears on the lag after long use.

---

## S6. LOW: a hook install keeps a full copy of the profile's settings file until uninstall

**Severity:** LOW. A Claude Code settings file can hold tokens in `env`. The install keeps a byte-for-byte copy in the app's folder, mode 0600. So a token the user removes or rotates in `settings.json` stays on disk, and in Time Machine, until the hook is uninstalled. If the uninstalled file differs from the copy, it stays for good. This goes against "Secrets … never in … a file" in `rules/safety-and-privacy.md`. The exposure is the same as the original file's: same user, same mode.

**Where:**

- `Packages/DontBurnCore/Sources/DontBurnCore/HookInstaller.swift:247-249`.
- `HookInstaller.swift:300-306`: the copy is removed only when the file is identical.
- `HookInstaller.swift:311`: the copy is kept and named to the user otherwise.

**Evidence:**

```swift
// HookInstaller.swift:248-249
// The settings can hold tokens in `env`, so only this user may read the backup.
_ = try writeNewFile(plan.original, at: backup(id).path(percentEncoded: false), mode: 0o600)
```

**What an attacker needs:** read access as the user, which the original file already gives, or the user's backups.

**When the part is not set up:** with no hook installed there is no copy. Dev writes only inside a stand-in home (`HookInstaller.swift:144-145`).

**Proposed fix card: "A hook install keeps no copy of another tool's secrets"**

- Keep a SHA-256 of the original bytes for the "identical" check.
- Keep the original value of the `hooks` key only, for the differing-keys report, instead of the whole file.
- Migrate the existing backups when the hook is next installed or uninstalled.

---

## Checked and found sound

**Keychain**

- The service is derived from the bundle identifier, so Dev never reads Release's items (`Apps/Mac/TrackerConnections.swift:77-82`).
- The query matches class, service and account exactly, so it can't match another service's items (`Packages/DontBurnCore/Sources/DontBurnCore/SecretStore.swift:76-82`). The items are not synchronizable.
- The database holds only the item's name: `keychainItemID` (`SchemaV16+Models.swift:143-145`).
- A failed add removes the item (`TrackerAccountRoster.swift:109-119`). Removing an account deletes the item first (`TrackerAccountRoster.swift:128-129`).
- A Trello item changed outside the app is checked again before its values go into a header (`TrackerAccountRoster.swift:172-177`).

**Where a token could leak**

- Descriptions of the sign-ins are redacted (`TrelloTracker.swift:20-28`, `JiraTracker.swift:62-70`).
- The token travels only in the `Authorization` header and never in a URL (`TrelloTracker.swift:248-252`, `JiraTracker.swift:317-319`). Trello's "Get a token" page carries only the Power-Up's API key, which Trello treats as public, and no token (`TrelloTracker.swift:91-104`).
- Token fields are `SecureField` (`Apps/Mac/TrackerAccountForms.swift:42`, `:168`). The only pasteboard write copies the shown hook lines (`Apps/Mac/SessionsPane.swift:253-257`).
- Errors shown to the user carry an OSStatus or a fixed sentence, never a value (`TrackerConnections.swift:285-360`). Product code has no `fatalError`, `print`, `NSLog` or `os_log`.
- Logs: all 23 `privacy: .public` interpolations hold constants, enum cases, terminal names, account UUIDs or a known event name (`Apps/Mac/SessionMonitor.swift:206-208`). Errors that may hold a path are logged by code only (`SessionMonitor.swift:249-250`, `:262-263`). `localizedDescription` interpolations are private by default.

**Network**

- There is one `URLSessionFetcher` for all requests (`TrackerConnections.swift:32`) and no `URLSession.shared`. Its session is ephemeral, with no cookies, no cache and no credential storage (`HTTPFetching.swift:26-36`). It follows no redirect (`HTTPFetching.swift:100-105`), and answers are size-limited (`HTTPFetching.swift:107-128`).
- No delegate answers an authentication or server-trust challenge, so the system's trust checks apply.
- Only `https` is accepted, and plain `http` only to a loopback host (`JiraTracker.swift:21-36`).
- The built `Info.plist` has no `NSAppTransportSecurity`, no `CFBundleURLTypes` and no Apple event handler (`plutil -p` of the Dev build, and `git grep`).

**Signing**

- Launch arguments are compiled out of Release and read only from the argument domain (`Apps/Mac/DontBurnApp.swift:229-234`).

**Ways in from outside**

- The socket path comes from the bundle identifier and is checked to fit (`HookChannel.swift:187-190`, `:210-220`).
- The socket is mode 0600 (`HookSocket.swift:84`). Between `bind` and `chmod` it is guarded by `~/Library`, which is `drwx------` (`stat` on this Mac), and by the umask 0022.
- A leftover socket is removed only when no copy listens on it and it is a socket (`HookSocket.swift:131-140`).
- Reads are cut at 64 KiB + 1 (`HookSocket.swift:162`) and refused above 64 KiB (`HookEvent.swift:203-204`).
- Answers go only to a sender that bound a path (`HookChannel.swift:226-232`), and are at most 4096 bytes (`OutsideCommand.swift:346`). The tool's reply socket sits in a `mkdtemp` folder with mode 0700 (`Tools/dontburn-hook/main.swift:106-112`). Its standard input is capped at 16 MiB + 1 (`main.swift:224`, `HookEvent.swift:188`).
- Events are decoded into known fields only. An issue is taken only under its own name, and the topic and branch are checked (`HookEvent.swift:143-154`). An issue report's key, title and address are limited and shape-checked (`IssueReport.swift:54-61`, `:127-132`).
- The text of `run` is refused while the switch is off, held to an allow-list, and never logged (`OutsideCommand.swift:209-210`, `:263-268`, `Apps/Mac/OutsideCommands.swift:46-47`).
- The branch is read with `O_NOFOLLOW | O_NONBLOCK`, from a regular file of at most 2048 bytes (`GitBranch.swift:95-108`). Profiles are found by folder name only (`ClaudeProfile.swift:63-75`).
- Settings files are resolved inside the allowed folder (`SettingsFile.swift:24-30`), limited to 4 MiB (`SettingsFile.swift:59-63`), and parsed at most 256 levels deep (`JSONText.swift:36`, `:189`).
- The app's own files are size-limited when read (`SessionStore.swift:346-357`, `AgentTimeLog.swift:249-261`).
- There is no URL scheme and no watched file.

**Commands the app runs**

- There is no `Process`, `posix_spawn`, `system` or `popen` anywhere.
- AppleScript gets its argument as an Apple event parameter, never in the script's text (`Apps/Mac/AppleEvents.swift:48-73`).
- Focus handles are shape-checked: a UUID for iTerm2, `ttys` and three digits for Terminal, and the tty is checked to be still held (`FocusHandle.swift:29-36`, `:53-62`, `:96-99`).
- An editor gets only an absolute folder with no `.` or `..` part, whose `.git` is a folder, from a `SessionStart` (`FocusHandle.swift:79-86`).
- `NSWorkspace.open` gets only an `https` address with a host and no user name (`IssueReport.swift:79-85`, `IssueTracker.swift:83`, `:89-91`, `SessionIssue.swift:36-38`). It is called at six places, each only on the owner's press.

**Hook installation**

- The command is the tool's path in single quotes, with control characters refused (`HookSettings.swift:82-95`).
- Symlinks are resolved, hard links are refused, and writes use `O_EXCL` and 0600, then the target's mode, then a rename after a changed-meanwhile check (`SettingsFile.swift:76-99`, `:108-133`).
- Uninstall takes out only the recorded command's groups and the containers the install created (`HookInstaller.swift:284-299`, `:384-388`).

**Scripts**

- Both stand-in servers bind to 127.0.0.1 only (`scripts/trello-stand-in/serve:23-24`, `scripts/jira-stand-in/serve:201`).
- `scripts/install-release` replaces only an app with the same bundle identifier and quits it by bundle identifier (`scripts/install-release:84-103`).
