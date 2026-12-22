#!/bin/bash
# Spike helper for card #252: one use cycle of the soak run. Not part of the app. See README.md.
# Usage: cycle.sh <pid> <output folder> <name> [stay]
# Opens and closes the compact panel, then, 11 s later, the main window: Time review, typing in a
# comment and deleting it, then Today, or with "stay" no Today, and closes the window. Uses the helper
# built as <output folder>/ax, appends to <output folder>/cycles.log, and notes the app's resident
# memory before and after. A step the Mac is not free for is tried again every 15 s, for up to 10 minutes.
set -u
pid=${1:?usage: cycle.sh <pid> <output folder> <name> [stay]}
out=${2:?usage: cycle.sh <pid> <output folder> <name> [stay]}
name=${3:?usage: cycle.sh <pid> <output folder> <name> [stay]}
stay=${4:-}
log="$out/cycles.log"

note() { echo "$(/bin/date +%H:%M:%S) [$name] $*" | /usr/bin/tee -a "$log"; }
rss() { /bin/ps -o rss= -p "$pid" | /usr/bin/tr -d ' '; }
step() {
    for _ in $(/usr/bin/seq 1 40); do
        "$out/ax" "$@" >>"$log" 2>&1
        result=$?
        [ "$result" -ne 2 ] && return "$result"
        /bin/sleep 15
    done
    return 2
}

/bin/ps -p "$pid" >/dev/null || {
    note "process $pid is gone"
    exit 1
}
note "start, rss_kb=$(rss)"
step panel "$pid"
note "panel step exit $?, rss_kb=$(rss)"
# Escape counts as input, so the next step waits for the input check's 10 s.
/bin/sleep 11
step window "$pid" ${stay:+"$stay"}
note "window step exit $?, rss_kb=$(rss)"
/bin/sleep 5
note "5 s later, rss_kb=$(rss)"
