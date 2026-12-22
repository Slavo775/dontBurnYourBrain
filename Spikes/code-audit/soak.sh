#!/bin/bash
# Records a running process's memory, CPU, threads and open files once a
# minute, as CSV, for the given number of minutes. It only reads: it stops nothing.
#
# Usage: soak.sh <pid> <minutes> <output folder>
# Writes <output folder>/soak.csv and prints each row as it is taken.
# rss_kb is the resident memory in KiB. cpu_percent is ps's %cpu, a decaying
# average over about the last minute. cpu_time is the CPU time used since
# the start, as ps prints it (minutes:seconds), so its growth per minute is
# the exact CPU use of that minute. The tools are called by their full
# paths, so a shell hook cannot rewrite them.
set -u
# A point, not a comma, in %cpu, whatever the language of the Mac.
export LC_ALL=C
pid=${1:?usage: soak.sh <pid> <minutes> <output folder>}
minutes=${2:?usage: soak.sh <pid> <minutes> <output folder>}
out=${3:?usage: soak.sh <pid> <minutes> <output folder>}

mkdir -p "$out"
csv="$out/soak.csv"
echo "time,minute,rss_kb,cpu_percent,cpu_time,threads,open_files" >"$csv"
start=$(/bin/date +%s)
for ((m = 0; m <= minutes; m++)); do
    if ! read -r rss cpu cputime < <(/bin/ps -o rss=,%cpu=,time= -p "$pid"); then
        echo "process $pid is gone at minute $m" >&2
        exit 1
    fi
    # Both print one header line.
    threads=$(($(/bin/ps -M -p "$pid" | /usr/bin/wc -l) - 1))
    files=$(($(/usr/sbin/lsof -p "$pid" 2>/dev/null | /usr/bin/wc -l) - 1))
    echo "$(/bin/date '+%H:%M:%S'),$m,$rss,$cpu,$cputime,$threads,$files" | /usr/bin/tee -a "$csv"
    # Against the start, so the time each reading takes does not add up.
    if ((m < minutes)); then
        /bin/sleep $((start + 60 * (m + 1) - $(/bin/date +%s)))
    fi
done
