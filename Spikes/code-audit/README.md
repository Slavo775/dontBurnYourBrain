# Spike: code audit (card #252)

What lets another program reach the app's secrets, what makes it slower the longer it runs, and which code is duplicated or dead. Throwaway tools only: nothing here is part of the app, in `project.yml` or built by the check.

- [security.md](security.md): part A, the secrets. 6 findings, S1 to S6.
- [performance.md](performance.md): part B, the lag after long use, the soak run and the app's size. 9 findings, P1 to P9.
- [cleanup.md](cleanup.md): part C, duplicates, dead code and clean-code hot spots. 16 findings, C1 to C16.

| File | What it is |
|---|---|
| `soak.sh` | Records a process's resident memory, CPU, CPU time, threads and open files once a minute, as CSV. It only reads |
| `cycle.sh` | One use cycle of the soak run: the compact panel, then the main window with Time review, typing and Today. Drives `ax` |
| `ax.swift` | The accessibility helper `cycle.sh` drives: reads the menu bar item, opens and closes the panel and the main window, types into a Time review comment and deletes it. It acts only on the process ID it is given, and only as "Running the Dev build" in `rules/testing.md` allows |

Run every step from the card's worktree root. Put every output in a new folder, `OUT=$(mktemp -d)`, and remove that folder by its literal path at the end.

**Raw output holds the user name.** The headers of `sample` and `leaks` print the app's path, which holds the user name, and so do build logs. Copy only the summary lines named below into any file, with `~` for the home folder. Never commit raw output.

## Part B: the soak run

It needs a free Mac for about 65 minutes, and the Dev build only. It never waits for the owner. A step the Mac is not free for is tried again every 15 s. When the waits add up to 30 minutes, stop as "Running the Dev build" in `rules/testing.md` says.

1. **Build the app and the helper.**

   ```sh
   OUT=$(mktemp -d)
   xcodegen generate
   xcodebuild -project DontBurn.xcodeproj -scheme DontBurn -configuration Debug -derivedDataPath DerivedData build \
     | xcbeautify > "$OUT/build.log"; tail -3 "$OUT/build.log"
   swiftc -O -swift-version 6 Spikes/code-audit/ax.swift -o "$OUT/ax"
   ```

   `ax` uses the accessibility API, so the app it runs in, such as the terminal, needs Accessibility in System Settings, Privacy & Security. Without it, `ax` says so and exits 5. The maintainer answers that prompt.

2. **Check the three conditions** of "Before starting the Dev build" in `rules/roles/tester.md`: the screen is unlocked, no other Dev build runs, and `/usr/bin/git -C . status --porcelain` lists nothing outside `Spikes/code-audit/`. If one fails, start nothing.

3. **Start the Dev build with the sample data, note its process ID, and confirm it is Dev.**

   ```sh
   open -g DerivedData/Build/Products/Debug/DontBurn.app --args -DontBurnSampleData YES
   /bin/sleep 2
   PID=$(/bin/ps -axww -o pid=,comm= | awk -v exe="$(pwd -P)/DerivedData/Build/Products/Debug/DontBurn.app/Contents/MacOS/DontBurn" '{ pid = $1; sub(/^ *[0-9]+ /, "") } $0 == exe { print pid }')
   "$OUT/ax" title "$PID"
   ```

   The title must end with `, Dev build`. Otherwise run `kill "$PID"` and stop.

4. **Start the soak, and `leaks` at once.**

   ```sh
   Spikes/code-audit/soak.sh "$PID" 60 "$OUT" > "$OUT/soak.out" 2>&1 &
   S=$(date +%s)
   leaks "$PID" > "$OUT/leaks-start.txt"
   /usr/bin/grep -E 'Physical footprint|nodes malloced|leaks? for|ROOT LEAK' "$OUT/leaks-start.txt"
   ```

5. **Run the schedule.** Minutes count from the soak's start. Each line waits for its minute, and a late step pushes the next ones back:

   ```sh
   until_minute() { d=$((S + $1 * 60 - $(date +%s))); [ "$d" -gt 0 ] && /bin/sleep "$d"; }
   (
     until_minute 5;  sample "$PID" 5 -file "$OUT/sample-idle.txt"
     until_minute 10; Spikes/code-audit/cycle.sh "$PID" "$OUT" c1
     until_minute 15; sample "$PID" 5 -file "$OUT/sample-closed-today.txt"
     until_minute 20; Spikes/code-audit/cycle.sh "$PID" "$OUT" c2
     until_minute 30; Spikes/code-audit/cycle.sh "$PID" "$OUT" c3
     until_minute 35; sample "$PID" 5 -file "$OUT/sample-closed-today-2.txt"
     until_minute 40; Spikes/code-audit/cycle.sh "$PID" "$OUT" c4
     until_minute 50; Spikes/code-audit/cycle.sh "$PID" "$OUT" c5 stay
     until_minute 55; sample "$PID" 5 -file "$OUT/sample-closed-review.txt"
     until_minute 61; leaks "$PID" > "$OUT/leaks-end.txt"
   ) > "$OUT/schedule.log" 2>&1
   ```

   - Nothing is open until minute 10. The idle sample at minute 5 shows only waiting threads.
   - The sample at minute 35 is a second one closed on Today. `ps`'s `%cpu` stays above 5 % for three readings in a row there, as in both runs so far.
   - Cycles c1 to c4 leave the main window closed on Today. c5 leaves it closed on Time review.
   - Each cycle follows "Running the Dev build". It runs the input check before each step. It opens the panel and closes it with Escape. It opens the main window with Show menu and "Open the window", which brings the app forward by design. It selects Time review, types `abc` into an empty comment field, checks each key in the field, and deletes the text with three Backspaces. It waits 10 s and the input check, selects Today, closes the window with its close button, and checks that the app gives the front back.

6. **Stop the app,** and check that it is gone: `kill "$PID"`, then `/bin/ps -p "$PID"` for up to five seconds.

7. **Read the results.**

   ```sh
   # Memory, and the CPU each minute from the CPU time
   LC_ALL=C awk -F, 'NR > 1 { split($5, t, ":"); s = t[1] * 60 + t[2]; if (NR > 2) printf "%s min %2d  %6.1f MiB  %.2f s\n", $1, $2, $3 / 1024, s - p; p = s }' "$OUT/soak.csv"
   # Each cycle: memory before and after, whether each window closed, the typing and the menu bar title
   /usr/bin/grep -vE 'not free' "$OUT/cycles.log"
   # P1: does a closed window still redraw? A count above 0 says yes
   for f in sample-idle sample-closed-today sample-closed-today-2 sample-closed-review; do
     printf '%s: ' "$f"; /usr/bin/grep -cE 'DayView|TimeReview|RangeView|DayLog|TimelineView' "$OUT/$f.txt"
     sed -n '/Sort by top of stack/,/^$/p' "$OUT/$f.txt"
   done
   /usr/bin/grep -E 'Physical footprint|nodes malloced|leaks? for|ROOT LEAK' "$OUT/leaks-start.txt" "$OUT/leaks-end.txt"
   ```

8. **The app's size,** of the Debug build: `du -sh DerivedData/Build/Products/Debug/DontBurn.app`, `du -sh DerivedData/Build/Products/Debug/DontBurn.app/Contents/* DerivedData/Build/Products/Debug/DontBurn.app/Contents/*/*`, and `size -m DerivedData/Build/Products/Debug/DontBurn.app/Contents/MacOS/DontBurn`. The numbers in [performance.md](performance.md) come from a build whose code was in `DontBurn.debug.dylib` beside it. Since card #254 a Debug build makes no such file, and the code is in the executable.

9. **The benchmark** of the reads that grow with history is described in the appendix of [performance.md](performance.md): how to build it in a temporary folder, and the calls each column times. It is never added to the repository.

10. **Clean up:** look at `$OUT`, then remove it by its literal path.

## Part C: duplicates, dead code and hot spots

The scripts are pasted in the appendix of [cleanup.md](cleanup.md). Save each one as named there in `$OUT`, then run these from the worktree root. The shell steps at the end of that appendix give the launch-argument, settings-key, crash-path, file-length and object-size numbers.

```sh
python3 -I "$OUT/dup.py" 8 40 exact
python3 -I "$OUT/dup.py" 8 60 renamed
python3 -I "$OUT/dup.py" 12 40 exact; python3 -I "$OUT/dup.py" 16 40 exact
python3 -I "$OUT/dead.py"
python3 "$OUT/types.py"            # without -I, so it finds dead.py next to it
python3 -I "$OUT/funcs.py" "$OUT/dead.py" 20
python3 -I "$OUT/catalog.py"
```

The object sizes read the Debug build's object files, so build first, as in step 1 of part B.

## Part A: the secrets

Part A read code only. Its commands read the Dev build that part B's step 1 makes. They read no Keychain item and start no app.

```sh
APP=DerivedData/Build/Products/Debug/DontBurn.app
codesign -dvvv --entitlements - "$APP" 2>&1 | /usr/bin/grep -E '^(Identifier|Signature|TeamIdentifier)=|^CodeDirectory |get-task-allow|runtime'
codesign -d -r- "$APP"
codesign -dvvv --entitlements - "$APP/Contents/Helpers/dontburn-hook" 2>&1 | /usr/bin/grep -E 'flags=|get-task-allow'
plutil -p "$APP/Contents/Info.plist" | /usr/bin/grep -E 'NSAppTransportSecurity|CFBundleURLTypes|NSAppleScriptEnabled|OSAScriptingDefinition' || echo "none of them"
```

What they print, and what it means:

- The app: `Identifier=` the Dev bundle identifier, the `CodeDirectory` line with `flags=0x2(adhoc)`, `Signature=adhoc`, `TeamIdentifier=not set`, and the `com.apple.security.get-task-allow` key. No line says `runtime`, so the hardened runtime is off (S1).
- `Executable=` the app's path, which holds the user name, then `# designated => cdhash H"…"`: the signature changes with every build (S3).
- The hook tool: its `CodeDirectory` line with `flags=0x2(adhoc)`, and the `get-task-allow` key.
- `none of them`: no App Transport Security exception, no URL scheme, and no scripting dictionary through which other apps could send the app Apple events. The `NSAppleEventsUsageDescription` that `plutil -p` also lists is for the events the app sends itself, for Focus.

The code searches behind each finding are named in each one's "Where" in [security.md](security.md). `git grep -n -E 'SecretStoring|KeychainSecrets|RememberedSecrets' -- Apps Packages/DontBurnCore/Sources Tools` is the first of them.
