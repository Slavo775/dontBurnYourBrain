# Code style

Swift 6, SwiftUI and SwiftData as this project writes them. The architecture rules and the data model rules are in `CLAUDE.md` and are not repeated here. This file says how to apply them.

The compiler runs in Swift 6 mode with warnings as errors, SwiftFormat owns the formatting (`.swiftformat`), and SwiftLint runs strict (`.swiftlint.yml`). Never silence a warning or a lint rule to get through the check. If a rule is wrong, say so in your report.

## Naming and comments

- Follow the Swift API Design Guidelines. Judge a name where it is used, not where it is declared. Clear beats short.
- Name by role, not by type: `supplier`, not `widgetFactory`. Leave out words that only repeat the type.
- Types and protocols are `UpperCamelCase`, everything else `lowerCamelCase`. A protocol that names an ability ends in `-able`, `-ible` or `-ing`.
- A method without side effects reads as a noun phrase (`distance(to:)`). One with side effects reads as a verb (`append(_:)`). Pairs: `sort()` changes, `sorted()` returns.
- Every `public` declaration in `DontBurnCore` has a `///` comment that starts with a one-sentence summary. If the summary is hard to write, the design is probably wrong.
- Other comments say why, never what. No commented-out code.

## Where logic lives

- A rule, a calculation or a state change belongs in `DontBurnCore`. It imports no SwiftUI and no AppKit.
- A view reads state and sends the user's intent on. If a view needs an `if` that is about the business and not about layout, the rule moves to `DontBurnCore`.
- What a key or a shortcut does, and which item is chosen after each action, is a rule too. It lives in a plain type that a test target compiles: in `DontBurnCore`, or, when it has to stay in `Apps/Mac`, in a file that the `DontBurnTests` target lists in `project.yml`. The view only turns key events into intents, sends them on and draws the choice.
- A Mac-only service sits in `Apps/Mac` behind a small protocol, with one adapter per agent tool and per terminal. When its part is not set up, not installed or not permitted, the service says so, and the interface leaves that part out. Nothing else breaks and nothing nags.
- Time is passed in, as a `Date` or a clock. `DontBurnCore` never reads the system clock itself (`Date()`, `Date.now`, `ContinuousClock.now`), and never sleeps. It asks only the date or the clock it was given. When a rule depends on the calendar or the time zone, those are passed in too.
- The version, the bundle identifier and the app's name are never written in code. See [releases.md](releases.md).

## Errors

- Each area has its own error enum. An error says what failed in words the caller can act on.
- No `try!`, no force unwrap, no `as!`, and no `fatalError` in product code.
- Never an empty `catch`. `try?` only where failing is truly fine, with a comment that says why.
- Plain `throws` is the default. Typed throws (`throws(SomeError)`) only where callers handle every case.
- What the user reads about an error comes from the string catalog. What goes to the log follows the log rule in [safety-and-privacy.md](safety-and-privacy.md).

## Concurrency

- Types that drive the interface are `@MainActor`, marked on the type.
- `async` does not mean "in the background". Heavy work leaves the main actor on purpose, in a `nonisolated` function marked `@concurrent`.
- An `actor` protects shared state that changes. No actor without state, and no type that mixes isolation between its members.
- Prefer structured concurrency: `async let`, task groups, and the `.task` modifier in views. A bare `Task { }` needs a reason, and `Task.detached` needs a comment.
- A long loop checks for cancellation.
- Never block to wait for async work: no `DispatchSemaphore`, no `DispatchGroup.wait()`, no sleeping.
- Global and static state is a `let` constant or belongs to an actor.
- `@unchecked Sendable`, `nonisolated(unsafe)` and `@preconcurrency` each need a comment that says why it is safe. The Reviewer checks every one.
- State that guards a write to another service, such as "in flight" or "maybe made", lives in `DontBurnCore` or in one object per store, never in a view's `@State`, because the work can outlive the view. It is read again right before the write. A failure counts as "nothing was written" only when it proves it. Otherwise, such as after a timeout once the request went out, an answer that cannot be read, or a 5xx, the next try looks for the write first.
- A callback turned into `async` through a continuation keeps a result that arrives before the continuation is stored, and resumes the continuation exactly once, outside any lock. A cancel can make the callback come first, such as URLSession's completion for a task cancelled before it started.
- A system delegate method whose timing matters, such as URLSession's redirect, uses its completion-handler form. Its `async` form waits for Swift's shared thread pool while the system's timeouts run, and a busy pool makes it time out.

## SwiftUI

- State lives in `@Observable` classes. `@State` holds what only one view owns, `@Environment` what many share, `@Bindable` makes bindings. No `ObservableObject`, `@Published` or `@StateObject`.
- Keep views small. Pull a part out when it has a name of its own.
- Every view has a `#Preview` with the sample data: Acme, Globex and Personal.
- **Text comes from the string catalog**, `Localizable.xcstrings`. Never join translated pieces with `+`. Use interpolation, and the catalog's plural forms. `DontBurnCore` returns values, and the view turns them into text.
- Colours, sizes and type follow `docs/spec/design.md`: system materials, semantic colours and system text styles first. A workspace colour is stored as its palette key, never as a hex value.
- Every control has an accessibility label. A button that shows only an icon gets one by hand.

## SwiftData

- The model rules in `CLAUDE.md` apply to every model from the first version.
- Models live in `DontBurnCore`. The store's place on disk comes only from `StoreLocation`, never from the default.
- Tests and previews use a store in memory.
- A card that changes the data model is marked "schema change". See [releases.md](releases.md).
- A record that two devices can each create for the same thing is merged when it is read, and a test shows that two such records give one result.

## Availability and dependencies

- The app targets macOS 26 and iOS 26. No `#available` branches for older systems, and no deprecated API. Never work around a deprecation warning.
- A new dependency needs the owner's yes on the card, with its license and the reason.

## Known traps

- **A window of a menu bar app opens behind other apps**, and the Settings window can end up hidden behind them. An app without a Dock icon is not brought forward by itself. Bring the app forward when it opens a window, and check this by hand in every card that adds one.
- **A `TimelineView` in a `MenuBarExtra` label hangs the app at launch.** Drive the label from a `Timer` scheduled in the `.common` run loop modes. See "Limits" under "Menu bar item" in `docs/spec/design.md`.
- **`MenuBarExtra` drops a `Text` label's font, `.monospacedDigit()` and `.accessibilityLabel`.** Draw the label as one image, and not as a template image: a template image is drawn in one color and would lose the workspace's dot. Make it with `NSImage(size:flipped:drawingHandler:)`, whose handler runs each time the menu bar draws the item, in the menu bar's own appearance, with `NSColor.labelColor` ink and the workspace color for the dot. Set its `accessibilityDescription`, and give the item's button the same accessibility title. See the same "Limits".
- **`JSONEncoder` with `.iso8601` dates drops fractions of a second.** Anything that compares times written that way needs a strategy that keeps them.
- **A `TextField` or `SecureField` in a `.formStyle(.grouped)` form cannot be seen while empty unless it has a prompt.** It is drawn borderless and right-aligned. Give every text field there a `prompt:` from the string catalog, as `EntryForm` does, and check the form while it is empty, before any field has focus.
- **A `.keyboardShortcut` can run an old action, or none.** SwiftUI keeps the action its button had when it first appeared, while a click takes the latest: on card #227, ⇧⌘L opened the review of the first day shown. A shortcut on a toolbar button can also stop reaching it after the page is swapped: on card #242, ⌘T did nothing after a visit to Time review, while a click worked. So put a window's shortcut on a button in the page's content, hidden when the button people see is in the toolbar, and never on a toolbar button. Its action reads what it needs when it is pressed: the state through a binding, and the clock at that moment, never a `now` taken when the view was drawn. `DayKeys` and `DayPress` in `Apps/Mac/TodayHeader.swift` are the example. Both were seen while the app was not frontmost, before card #243 made the main window open in front, and neither was checked with the app in front. Follow the rule either way.
