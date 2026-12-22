# Performance: why the app lags after long use

Card #252, part B. Code read and Dev build run at `2f68d8f`.

## The answer first

- **The lag is explained: the main window keeps redrawing after it closes (P1).** The window is made once and kept for the whole run, so closing it only hides it. The page it was on keeps redrawing every second, and each redraw reads the store again. In the 60-minute run, the app used 0.04 s of CPU per minute until the window first opened. After that, with the window closed, it used 3.05 s per minute on Today and 1.70 s per minute on Time review. That is 71 and 40 times as much, about 5 % and 3 % of one core. A 5-second `sample` of the closed window on Today shows its main thread busy in 235 of 2,191 samples, in `TimelineView` updates, `DayView.content`, `DayView.plannedRead` and `DayView.dayReview`. Closed on Time review, it is busy in 152 of 2,480, in `TimelineView` updates and `TimeReviewView.review(at:)`. Before the first opening, every sample of the main thread was waiting.
- **Why it grows with use:** this cost starts at the first opening and lasts until the app quits. The reads in each redraw grow with history and with the day's entries. The benchmark puts Today's reads at 3.7 ms per second with no history and 5.9 ms with a year of it, and History's current month at 18 to 22 ms per second. The run used the sample set, which has two days. While the window stayed closed, the cost per minute also rose a little each minute: on Today from 2.9 to 3.2 s between two cycles, and on Time review from 1.4 to 2.0 s in 9 minutes. Opening the window again brought it back down. The run is too short to say whether it keeps rising. A run of a few hours with the window closed would settle that.
- **Memory does not grow with use.** The first opening of the window added about 75 MiB, from 77 to 152 MiB, which stays because the window is kept. After that, the memory right after each of cycles 1 to 4 was 160 to 163 MiB, so it did not grow from cycle to cycle. `leaks` found the same single 48-byte AppKit object at both ends, and nothing of the app's own.
- **Typing showed no lag with the sample set.** In each of the five cycles, every key typed into a Time review comment reached the field within 54 to 157 ms, which is one or two of the helper's reads, 50 ms apart. Each key still saves the store and makes the window read its sidebar and the review again (P2). That cost grows with history, and on a busy main thread, as with P1, it adds up.
- **What to fix first:** stop the closed window's redraws (P1), then save comments once instead of on every key (P2), then the issue picker's read of all entries (P3).

| # | Severity | Finding |
|---|---|---|
| P1 | HIGH | Today, Time review and History redraw every second from the store, and keep doing so after the window closes |
| P2 | MEDIUM | Every key typed in a Time review comment saves, and every save makes the window read its sidebar, last week and the review again |
| P3 | MEDIUM | Each issue picker reads every entry its project ever had, about 45 µs per entry, on the main thread |
| P4 | MEDIUM | Every hook event of a working session reads all projects and folders and resolves a path on the main thread |
| P5 | LOW | The countdown does a full refresh on every change to the app's defaults, whatever the key |
| P6 | LOW | While the panel is open, every one-second refresh replaces the workspace and preset lists, so the panel redraws them |
| P7 | LOW | A day's entries are found by scanning every entry, with no index, and the window repeats that many times a second |
| P8 | LOW | The looked-up issue titles are kept for the whole run and only grow |
| P9 | LOW | The Debug app is 50 MB, and the hook tool alone is 13 MB because it links all of `DontBurnCore` |

## How this was checked

- **A 60-minute run of the Dev build** with `-DontBurnSampleData YES` and five use cycles, done as [README.md](README.md) says. [`soak.sh`](soak.sh) measured it once a minute. `leaks` ran at the start and the end, and `sample` ran four times for 5 seconds: idle at minute 5, closed on Today at minutes 15 and 35, and closed on Time review at minute 55. At minute 35 `ps`'s `%cpu` had stayed above 5 % for three readings. The cycles ran through [`cycle.sh`](cycle.sh) and [`ax.swift`](ax.swift), as "Running the Dev build" in `rules/testing.md` says.
- **An earlier 40-minute idle run**, the same day. The screen locked before its first use cycle, so it only shows the app with no window opened. It is kept below as its own table.
- **A benchmark of the reads the app repeats**, against `DontBurnCore` at this commit, from a throwaway Swift package in a temporary folder, outside the repository. It used the sample set plus 0 to 365 days of made-up history: 8 entries per weekday, 2,080 entries for a year, 5 of each 8 linked to one of 40 issues. The store was on disk in a temporary folder, the build was Debug like the Dev app, and each figure is the median of 15 runs. The sample data holds only two days, so this is how the findings that grow with data are sized. The appendix says how to rebuild it. None of the owner's data was read.
- **The code** in `Apps/Mac`, `Packages/DontBurnCore/Sources` and `Tools`, read for every `TimelineView`, `Timer`, observer, event monitor, cache, `@Query`, fetch and file read.

## The 60-minute run with use cycles

- **Date:** 2026-12-22, from 17:54 to 18:55 local time. The Dev build of `2f68d8f`, Debug, started with `open -g … --args -DontBurnSampleData YES`. The menu bar item read `Nothing running, 1:00 untracked, 1 session needs you, Dev build`.
- **The Mac was free throughout.** No step had to wait for the input check, the screen did not lock, and no other Dev build ran.
- **Schedule:** idle until minute 10, with a `sample` at minute 5. A use cycle at minutes 10, 20, 30, 40 and 50. Each cycle opens the compact panel and closes it with Escape. It then opens the main window with "Open the window" in the right-click menu, selects Time review, types `abc` into an empty comment and deletes it, selects Today, and closes the window. Cycle 5 closes the window on Time review instead. A `sample` with the window closed on Today at minutes 15 and 35, another on Time review at minute 55, and `leaks` at minutes 0 and 61.
- **Every step closed what it opened.** The panel closed with Escape each time. The window closed with its close button, and the app gave the front back each time. Each comment field held its old, empty text again. The menu bar item read `Nothing running` before and after each cycle, only its untracked time moving on (`1:10 untracked` at cycle 1, `1:50` at cycle 5).
- **CPU, from the growth of `cpu_time`:**
  - Minutes 1 to 10, nothing opened yet: 0.43 s in 10 minutes, 0.043 s per minute.
  - Minutes 12 to 50, the window closed on Today between cycles: 3.05 s per minute on average, from 2.78 to 3.28.
  - Minutes 52 to 60, the window closed on Time review: 1.70 s per minute on average, rising from 1.42 to 1.96.
  - The minute holding each cycle: 3.75 to 3.92 s, and 2.84 s for cycle 5.
  - In all, 144 s of CPU in 60 minutes. Idle all the way through, the app would have used about 2.6 s.
- **`ps`'s `%cpu`**, a decaying average, read above 5 % three times in a row at minutes 14 to 16, 20 to 22, 33 to 35 and 45 to 47. The samples at minutes 15 and 35 cover those stretches.
- **Memory:** 96.2 MiB at launch, 77.4 MiB before the first cycle, 152.8 MiB after it, and between 117 and 160 MiB from then on, ending at 127.8 MiB. The swings follow macOS reclaiming pages, not the cycles. 3 threads throughout. Open files went from 34 to 55 when the window first opened, then stayed at 55.

**Repeated by the Tester, 22 Dec 19:06–20:07,** from the README as written on the same commit, on a fresh folder:

| What | This run, 17:54–18:55 | The Tester's repeat |
|---|---|---|
| CPU per minute, minutes 1 to 10, nothing opened | 0.043 s | 0.041 s |
| CPU per minute, closed on Today, minutes 12 to 50 without the cycle minutes | 3.05 s, from 2.78 to 3.28 | 3.06 s, from 2.91 to 3.29 |
| CPU per minute, closed on Time review, minutes 52 to 60 | 1.70 s, from 1.42 to 1.96 | 1.78 s, from 1.53 to 1.97 |
| The minute holding each cycle | 3.75 to 3.92 s, cycle 5 2.84 s | 3.71 to 3.87 s, cycle 5 2.94 s |
| CPU in the hour | 144 s | 144.8 s |
| Sample, never opened: lines, main thread busy | 0, 0 of 3,896 | 0, 0 of 3,915 |
| Sample, closed on Today | minute 15: 72, 235 of 2,191 (10.7 %) | minute 15: 95, 255 of 2,301 (11.1 %) |
| Second sample, closed on Today | minute 35: 106, 295 of 2,231 (13.2 %) | minute 36: 100, 217 of 2,066 (10.5 %) |
| Sample, closed on Time review | minute 55: 111, 152 of 2,480 (6.1 %) | minute 55: 98, 157 of 2,302 (6.8 %) |
| What the first opening added | about 75 MiB, 77 to 152 | 73 MiB, 95.4 to 168.4 |
| RSS right after cycles 1 to 4, MiB | 162.5, 160.0, 160.9, 162.7 | 168.4, 169.9, 168.1, 166.6 |
| `leaks` | the same single 48-byte AppKit object at both ends | the same |
| Footprint at the end | 83.0 MB | 80.0 MB |
| Typing, key to field | 54 to 157 ms, every field empty again | 53 to 158 ms, 30 of 30 keys, every field empty again |

The Tester's resident memory sat higher throughout, at 95 to 96 MiB before the first opening, because macOS reclaimed fewer pages in that run. The RSS after cycle 5, 137.7 MiB here and 167.5 MiB there, follows that, not the page the window was left on.

Each cycle. The memory is the resident size in MiB. "Window open" runs from Show menu to the window being listed, so it includes the menu. "Time review" runs from selecting it to finding an empty comment field. "Keys" is the time from posting each key to reading it in the field, for `a`, `b`, `c` and three Backspaces, with the field read every 50 ms.

| Cycle | Minute | Before | After the panel | Panel open | Window open | Time review | Keys (ms) | After the cycle | 5 s later |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 10 | 77.4 | 97.9 | 211 ms | 1,467 ms | 241 ms | 133, 62, 62, 58, 63, 68 | 162.5 | 162.3 |
| 2 | 20 | 155.3 | 155.9 | 89 ms | 670 ms | 178 ms | 120, 58, 64, 58, 55, 54 | 160.0 | 159.8 |
| 3 | 30 | 141.1 | 144.0 | 43 ms | 677 ms | 175 ms | 131, 67, 64, 76, 63, 65 | 160.9 | 160.6 |
| 4 | 40 | 153.5 | 154.3 | 46 ms | 656 ms | 200 ms | 157, 62, 63, 67, 62, 69 | 162.7 | 162.4 |
| 5, left on Time review | 50 | 118.4 | 121.0 | 49 ms | 682 ms | 187 ms | 146, 61, 60, 62, 59, 65 | 137.7 | 137.6 |

The samples, each 5 seconds. "Lines" counts the lines of the call graph that name `DayView`, `TimeReview`, `RangeView`, `DayLog` or `TimelineView`. "Busy" is the main thread's samples that were not waiting in `mach_msg2_trap`.

| Minute | The window | Lines | Main thread busy | Heaviest app frames on the main thread, in samples. They nest, so they do not add up |
|---|---|---|---|---|
| 5 | never opened | 0 | 0 of 3,896 | none: every thread waited |
| 15 | closed on Today | 72 | 235 of 2,191 (10.7 %) | `TimelineView` update 103, `DayView.content` 69, `DayView.plannedRead` 68, `DayView.dayReview` 18, `TimeReview.init` 7, `DayLog.init` 5 |
| 35 | closed on Today, the second, while `%cpu` stayed above 5 % | 106 | 295 of 2,231 (13.2 %) | `DayView.content` 62, and the same frames as at minute 15 |
| 55 | closed on Time review | 111 | 152 of 2,480 (6.1 %) | `TimelineView` update 23, `TimeReviewView.review(at:)` 11, `TimeReview.init` 4, `DayLog.init` 3 |

- **`leaks` at the start (minute 0):** `Process …: 1 leak for 48 total leaked bytes.` It is `NSAccessibilityWeakReferenceContainer`, an AppKit object left by the accessibility read of the menu bar item. Physical footprint 27.2 MB (peak 28.5 MB), 72,747 nodes for 10,431 KB.
- **`leaks` at the end (minute 61):** `Process …: 1 leak for 48 total leaked bytes.` The same object at the same address. Physical footprint 83.0 MB (peak 84.4 MB), 340,412 nodes for 45,739 KB. The growth is the kept window's tree, made at the first opening. The memory after each later cycle shows it did not grow per cycle.

Every 5 minutes. `cpu s` is the CPU used in the 5 minutes before the reading.

| Minute | Time | RSS MiB | cpu s | Threads | Open files | Note |
|---|---|---|---|---|---|---|
| 0 | 17:54:00 | 96.2 | (0.49 since launch) | 6 | 34 | launched, `leaks` |
| 5 | 17:59:00 | 84.4 | 0.22 | 3 | 34 | `sample`, never opened |
| 10 | 18:04:01 | 77.4 | 0.21 | 3 | 34 | cycle 1 |
| 15 | 18:09:00 | 153.8 | 15.95 | 3 | 55 | `sample`, closed on Today |
| 20 | 18:14:00 | 155.3 | 15.76 | 3 | 55 | cycle 2 |
| 25 | 18:19:00 | 138.3 | 15.77 | 3 | 55 | |
| 30 | 18:24:01 | 141.2 | 15.75 | 3 | 55 | cycle 3 |
| 35 | 18:29:00 | 155.1 | 15.32 | 4 | 55 | `sample`, closed on Today |
| 40 | 18:34:00 | 153.5 | 15.02 | 3 | 55 | cycle 4 |
| 45 | 18:39:00 | 117.4 | 15.73 | 3 | 55 | |
| 50 | 18:44:00 | 120.1 | 15.58 | 5 | 55 | cycle 5, left on Time review |
| 55 | 18:49:00 | 130.0 | 9.00 | 3 | 55 | `sample`, closed on Time review |
| 60 | 18:54:00 | 127.8 | 9.16 | 3 | 55 | then `leaks`, stopped |

<details><summary>The full CSV from <code>soak.sh</code></summary>

```
time,minute,rss_kb,cpu_percent,cpu_time,threads,open_files
17:54:00,0,98544,0.0,0:00.49,6,34
17:55:00,1,95248,0.0,0:00.54,3,34
17:56:00,2,95424,0.0,0:00.58,3,34
17:57:01,3,95504,0.0,0:00.62,3,34
17:58:00,4,95504,0.0,0:00.66,3,34
17:59:00,5,86464,0.0,0:00.71,3,34
18:00:00,6,86288,0.0,0:00.75,3,34
18:01:00,7,86400,0.0,0:00.80,3,34
18:02:00,8,79056,0.0,0:00.84,3,34
18:03:00,9,79408,0.0,0:00.88,3,34
18:04:01,10,79232,0.0,0:00.92,3,34
18:05:00,11,156464,1.3,0:04.84,3,55
18:06:00,12,155552,0.8,0:07.76,4,55
18:07:00,13,156304,0.9,0:10.75,4,55
18:08:00,14,156656,14.2,0:13.81,3,55
18:09:00,15,157488,9.1,0:16.87,3,55
18:10:00,16,157008,5.8,0:19.99,3,55
18:11:01,17,156816,4.8,0:23.06,3,55
18:12:00,18,157392,2.2,0:26.20,3,55
18:13:00,19,157616,1.0,0:29.35,3,55
18:14:00,20,158992,12.7,0:32.63,3,55
18:15:00,21,163344,12.2,0:36.38,3,55
18:16:00,22,162288,6.0,0:39.33,3,55
18:17:01,23,161248,3.7,0:42.32,3,55
18:18:00,24,141632,2.2,0:45.30,3,55
18:19:00,25,141664,1.2,0:48.40,3,55
18:20:00,26,141776,0.6,0:51.49,4,55
18:21:00,27,142208,15.5,0:54.64,3,55
18:22:00,28,142752,9.4,0:57.78,3,55
18:23:00,29,143856,4.7,1:00.95,3,55
18:24:01,30,144640,2.9,1:04.15,3,55
18:25:00,31,161136,0.6,1:07.93,3,55
18:26:00,32,158832,0.4,1:10.79,3,55
18:27:00,33,158816,15.7,1:13.57,3,55
18:28:00,34,158672,10.3,1:16.52,4,55
18:29:00,35,158816,6.0,1:19.47,4,55
18:30:00,36,158768,2.7,1:22.50,3,55
18:31:01,37,155696,1.4,1:25.41,3,55
18:32:00,38,155840,0.8,1:28.36,4,55
18:33:00,39,155888,3.2,1:31.46,3,55
18:34:00,40,157136,10.1,1:34.49,3,55
18:35:00,41,164272,4.7,1:38.26,3,55
18:36:00,42,160176,2.2,1:41.21,4,55
18:37:00,43,137936,0.8,1:44.16,3,55
18:38:01,44,137680,0.9,1:47.17,4,55
18:39:00,45,120176,15.6,1:50.22,3,55
18:40:00,46,120224,11.1,1:53.23,3,55
18:41:00,47,120464,5.9,1:56.33,4,55
18:42:00,48,120720,3.9,1:59.45,3,55
18:43:00,49,121888,2.0,2:02.61,3,55
18:44:00,50,122976,1.4,2:05.80,5,55
18:45:01,51,138400,1.0,2:08.64,3,55
18:46:00,52,138560,0.4,2:10.06,3,55
18:47:00,53,137760,0.2,2:11.57,3,55
18:48:00,54,138112,7.9,2:13.16,3,55
18:49:00,55,133168,6.3,2:14.80,3,55
18:50:00,56,129904,2.4,2:16.55,3,55
18:51:00,57,130096,2.2,2:18.28,3,55
18:52:01,58,130384,0.7,2:20.14,3,55
18:53:00,59,130672,0.6,2:22.00,3,55
18:54:00,60,130848,0.3,2:23.96,3,55
```

</details>

## The 40-minute idle run

The first try at the run. The screen locked before its first use cycle, so it shows only the app with no window opened. Its idle cost matches the first ten minutes of the 60-minute run.

- **Date:** 2026-12-22, from 16:44 to 17:25 local time. The Dev build of `2f68d8f`, Debug, started with `open -g … --args -DontBurnSampleData YES`. The menu bar item read `Nothing running, 1:00 untracked, 1 session needs you, Dev build`.
- **Planned length:** 60 minutes. **Ran:** 40 minutes. The screen locked at 16:54:24 (`loginwindow`, `screenIsLocked` to 1), just before cycle 1 at minute 10. It was still locked at 17:24:32, after 30 minutes of waiting. As "Running the Dev build" in `rules/testing.md` says, the run then opened nothing more, took `leaks` and stopped the app by its process ID.
- **Idle, nothing opened (minutes 0 to 10):** 0.53 s of CPU in 10 minutes, about 0.09 %. Most of it is the launch settling and the first `leaks`. Minutes 5 to 10 used 0.20 s, 0.07 %. `ps` showed 0.0 % at every reading.
- **Idle, screen locked (minutes 10 to 40):** 1.28 s of CPU in 30 minutes, 0.07 %, the same as before the lock. That is about 0.04 s per minute, which fits the menu bar item's refresh once a minute for "untracked". Memory stayed between 79.8 and 80.1 MiB. There were 3 threads and 33 open files throughout.
- **Use cycles:** none done. The panel, the main window, typing and Time review were not used, so there are no per-cycle memory readings.
- **`leaks` at the start (minute 0):** `Process …: 1 leak for 48 total leaked bytes.` The leak is `NSAccessibilityWeakReferenceContainer` (48 bytes), an AppKit object left by the accessibility read of the menu bar item. The physical footprint was 25.7 MB (peak 27.5 MB), with 67,816 nodes for 10,124 KB.
- **`leaks` at the end (minute 40):** `Process …: 1 leak for 48 total leaked bytes.` It is the same object at the same address, so nothing new leaked. The physical footprint was 28.0 MB (peak 29.0 MB), with 68,348 nodes for 9,680 KB. The live heap shrank by 444 KB. The footprint is one reading at each end, not a trend.
- **`sample` (5 s):** at minute 5, nothing open: 8,606 samples, all `mach_msg2_trap`. Every thread was waiting, with no app frame. At minute 15, screen locked: 7,832 `mach_msg2_trap` and 3,916 `__workq_kernreturn`, again all waiting. CPU never stayed above 5 %, so no `sample` was due for that reason.

Every 5 minutes (`cpu s` is the CPU used in the 5 minutes before the reading, from `cpu_time`):

| Minute | Time | RSS MiB | cpu s | Threads | Open files | Note |
|---|---|---|---|---|---|---|
| 0 | 16:44:31 | 90.3 | (0.45 since launch) | 6 | 33 | launched, `leaks` |
| 5 | 16:49:31 | 80.5 | 0.33 | 3 | 33 | `sample`, nothing open |
| 10 | 16:54:32 | 76.7 | 0.20 | 3 | 33 | screen locked at 16:54:24 |
| 15 | 16:59:31 | 80.0 | 0.21 | 3 | 33 | `sample` |
| 20 | 17:04:31 | 80.0 | 0.21 | 3 | 33 | |
| 25 | 17:09:31 | 79.9 | 0.23 | 3 | 33 | |
| 30 | 17:14:31 | 80.0 | 0.20 | 3 | 33 | |
| 35 | 17:19:31 | 80.0 | 0.22 | 3 | 33 | |
| 40 | 17:24:31 | 79.8 | 0.21 | 3 | 33 | `leaks`, stopped |

<details><summary>The full CSV of the idle run</summary>

```
time,minute,rss_kb,cpu_percent,cpu_time,threads,open_files
16:44:31,0,92512,0.0,0:00.45,6,33
16:45:31,1,87920,0.0,0:00.50,3,33
16:46:32,2,88048,0.0,0:00.54,3,33
16:47:31,3,79408,0.0,0:00.64,4,33
16:48:31,4,82672,0.0,0:00.74,3,33
16:49:31,5,82464,0.0,0:00.78,3,33
16:50:31,6,82448,0.0,0:00.83,3,33
16:51:31,7,82448,0.0,0:00.86,3,33
16:52:31,8,82560,0.0,0:00.90,3,33
16:53:31,9,82128,0.0,0:00.94,3,33
16:54:32,10,78560,0.0,0:00.98,3,33
16:55:31,11,81680,0.0,0:01.02,3,33
16:56:31,12,81552,0.0,0:01.07,3,33
16:57:31,13,81584,0.0,0:01.10,3,33
16:58:31,14,81856,0.0,0:01.15,3,33
16:59:31,15,81904,0.0,0:01.19,3,33
17:00:31,16,81904,0.0,0:01.23,3,33
17:01:31,17,82576,0.0,0:01.28,3,33
17:02:32,18,81824,0.0,0:01.32,3,33
17:03:31,19,81856,0.0,0:01.36,3,33
17:04:31,20,81904,0.0,0:01.40,3,33
17:05:31,21,81920,0.0,0:01.45,3,33
17:06:31,22,81968,0.0,0:01.49,3,33
17:07:31,23,81824,0.0,0:01.53,3,33
17:08:31,24,81824,0.0,0:01.58,3,33
17:09:31,25,81856,0.0,0:01.63,3,33
17:10:32,26,82064,0.0,0:01.66,3,33
17:11:31,27,81968,0.0,0:01.71,3,33
17:12:31,28,81808,0.0,0:01.75,3,33
17:13:31,29,81840,0.0,0:01.79,3,33
17:14:31,30,81872,0.0,0:01.83,3,33
17:15:31,31,81936,0.0,0:01.87,3,33
17:16:31,32,81824,0.0,0:01.91,3,33
17:17:31,33,81824,0.0,0:01.95,3,33
17:18:32,34,81872,0.0,0:02.00,3,33
17:19:31,35,81888,0.0,0:02.05,3,33
17:20:31,36,81776,0.0,0:02.09,3,33
17:21:31,37,81744,0.0,0:02.13,3,33
17:22:31,38,81760,0.0,0:02.17,3,33
17:23:31,39,81760,0.0,0:02.21,3,33
17:24:31,40,81712,0.0,0:02.26,3,33
```

</details>

## The benchmark: what the repeated reads cost as history grows

Milliseconds per call, median of 15, Debug, on-disk store. "Today tick" is what Today reads at each one-second redraw: the day's log, its plan, its review, the plan twice more, and the day off. "Window save" is what the main window reads at each save, without Proposed: whether Time review and Tasks show, the waiting count, and last week. It is the model code alone. SwiftUI's own work to redraw is on top of it.

| Days of history | Entries | Day's log | Day's review | Today tick | Window save | Month totals | Last week | Issue picker (`recentIssues`) |
|---|---|---|---|---|---|---|---|---|
| 0 | 0 | 0.56 | 0.86 | 3.69 | 2.17 | 3.36 | 0.72 | 0.04 |
| 30 | 160 | 0.60 | 0.89 | 3.78 | 8.08 | 18.16 | 6.41 | 6.54 |
| 90 | 512 | 0.69 | 0.94 | 4.15 | 8.70 | 18.56 | 6.52 | 20.65 |
| 180 | 1,024 | 0.88 | 0.98 | 5.29 | 10.13 | 20.27 | 7.63 | 43.81 |
| 365 | 2,080 | 1.22 | 1.13 | 5.93 | 10.82 | 21.85 | 8.02 | 93.29 |

The menu bar item's reads did not grow: the untracked start went from 0.13 to 0.29 ms, and the timer's settle stayed at 0.16 ms.

## Findings

### P1. HIGH: Today, Time review and History redraw every second from the store, and keep doing so after the window closes

- **Severity, and why:** HIGH. The run shows the closed window still redrawing, so this is constant main-thread work from the first opening until the app quits, with no window on screen. It grows with data, and it is the one finding that makes the app slower the longer it runs.
- **Where:**
  - `Apps/Mac/MainWindow.swift:23-48`: the window is a `lazy var`, made at the first opening, with `isReleasedWhenClosed = false`. Its `NSHostingController` and the whole SwiftUI tree stay alive for the run, on the last page shown.
  - `Apps/Mac/StatusItemController.swift:33-46` and `:143-149`: the panel is made once too, and closing it calls `orderOut`.
  - `Apps/Mac/DayView.swift:141-176`: Today and later days redraw every second (`SteppedSchedule { ticks ? $0.addingTimeInterval(1) : nil }`, with `ticks = past == nil`), whether or not anything runs. Each redraw reads the day's log and plan (`:277-318`), the day's review (`:339-353`, flagged by its own `ponytail:` comment), the plan twice more through `hasPlan` (`:382-385`, from the page and from the toolbar at `:193`), and the day off in `TimeOffBands` (`Apps/Mac/DayOffViews.swift:267`).
  - `Apps/Mac/TimeReviewView.swift:72`: `TimelineView(.periodic(from: .now, by: 1))` rebuilds the whole `TimeReview` every second (`:230-242`), with the day's log and three more fetches (`Packages/DontBurnCore/Sources/DontBurnCore/TimeReview.swift:153-163`).
  - `Apps/Mac/RangeView.swift:29`: History redraws every second while the week or month holds now (`HistoryRange.nextRedraw`, `Packages/DontBurnCore/Sources/DontBurnCore/HistoryRange.swift:44-46`), and each redraw reads one day's log per day of the range (`Packages/DontBurnCore/Sources/DontBurnCore/RangeTotals.swift:133`).
- **Evidence:** in the 60-minute run, the app used 0.043 s of CPU per minute before the window first opened, 3.05 s per minute with it closed on Today, and 1.70 s with it closed on Time review. A 5-second `sample` with the window closed on Today has the main thread busy in 235 of 2,191 samples, 103 of them in `TimelineView` updates. Under those, `DayView.content` is in 69, `DayView.plannedRead` in 68 and `DayView.dayReview` in 18. The frames nest, so they do not add up. Closed on Time review, 152 of 2,480, with 23 in `TimelineView` updates and 11 in `TimeReviewView.review(at:)` under them. With the window never opened, none (see "The 60-minute run with use cycles"). The benchmark gives a Today tick of 3.7 ms per second with no history and 5.9 ms with a year, for the model reads alone. History on the current month costs 18 to 22 ms per second once a month holds entries, which is about 2 % of the main thread for as long as that page is up. The work also grows through the day, with each new entry of today. Reports on Apple's forums describe SwiftUI in an `NSHostingController` still updating after its window closed ([one on a `TimelineView` in AppKit](https://developer.apple.com/forums/thread/773682)). The run confirms it for this app.
- **Seen in the run or read in the code:** seen in the run, on Today and on Time review, and read in the code. History was not opened in the run: its every-second redraw is read in the code and sized by the benchmark.
- **When the part is not set up:** this is the timer's own window, so it is always there. Without trackers, `dayReview` returns `nil` and Today reads one less thing. Without calendars, the plan's meetings are empty.
- **Proposed fix card:** "The main window stops redrawing while it is closed or hidden".
  - Tick only while the window is visible: drive `ticks` and the review's schedule from the window's occlusion state, or put an empty root view in the hosting controller on close and build the page again on `show()`.
  - Read the day once per save, and let the one-second tick move only the running entry's end.
  - Redraw History once a minute instead of every second.

### P2. MEDIUM: every key typed in a Time review comment saves, and every save makes the window read its sidebar, last week and the review again

- **Severity, and why:** MEDIUM. This is the "typing in a field" lag, and it grows with 14 days of agent time and meetings. Each key costs milliseconds, so it lags only on a busy main thread, such as alongside P1. The run, with the sample set's two days, showed no lag.
- **Where:**
  - `Apps/Mac/TimeReviewRow.swift:253-255`: the comment's binding writes every key with `row.keep(comment:in:)`, which saves the store (`Packages/DontBurnCore/Sources/DontBurnCore/TimeReview.swift:378-385`).
  - `Apps/Mac/MainWindow.swift:271-273`: every `ModelContext.didSave`, from any context and with no `object:`, sets `savedAt`. That makes `split` (`:157-162`) recompute `isReviewOffered` and `isTasksOffered`, which read every project and every task. It also recomputes `proposedCount`, which runs `ProposedTime` over 14 days of agent time with one day's log per day (`Packages/DontBurnCore/Sources/DontBurnCore/ProposedTime.swift:119-150`, `:220-230`), and `meetingCount`. `meetingCount` reads 14 days of meeting offers, as its own `ponytail:` comment says (`:318-326`). `waitingCount` builds today's review once more (`Packages/DontBurnCore/Sources/DontBurnCore/TimeReview+Worklogs.swift:116-119`).
  - `Apps/Mac/LastWeekTotals.swift:28` and `:54`: each save reads last week again, one day's log per day.
  - `Apps/Mac/TimeReviewView.swift:145-147`: each save rebuilds the review too, on top of its one-second tick.
- **Evidence:** "Window save" in the benchmark costs 2.2 ms with no history and 10.8 ms with a year, without Proposed. Proposed adds a `ProposedTime` and a `ProposedMeetings` over 14 days. Typing `abc` then clearing it is 6 saves, each followed by all of this.
- **Seen in the run or read in the code:** the typing ran in all five cycles of the run, and every key reached the field within 54 to 157 ms, one or two of the helper's reads 50 ms apart. So with two days of data a key does not lag. The save per key and the reads after it are read in the code and measured in parts by the benchmark.
- **When the part is not set up:** without trackers, Time review and its comment field do not show, so nothing is typed there. Without the hook, `proposedCount` returns `nil` at once. Without calendars, `meetingCount` returns 0 at once. Every other save, such as an entry edit or a timer step, still triggers the sidebar's reads.
- **Proposed fix card:** "Typing in a Time review comment saves once, when the field is left or after a pause".
  - Keep the typed text in the row's state, and save on submit, on focus loss or after about 0.5 s without a key.
  - Read the sidebar's counts only on saves that touch what they count, and from the window's own context (`object: context`).

### P3. MEDIUM: each issue picker reads every entry its project ever had

- **Severity, and why:** MEDIUM, because it grows linearly with the project's whole history, on the main thread, at every picker opening. It is 93 ms with a year of history, a visible stall, and 0.04 ms with none.
- **Where:** `Packages/DontBurnCore/Sources/DontBurnCore/IssueChoices.swift:30-35`. `linkedIssues` loads `entries ?? []`, every entry of the project, filters it, and sorts it in memory. Its own `ponytail:` comment names the ceiling. It is reached through `recentIssues` and `earlierIssues` by:
  - the panel's block picker (`Apps/Mac/BlockIssues.swift:25`)
  - the entry form (`Apps/Mac/EntryForm.swift:224`)
  - planned blocks (`Apps/Mac/PlannedBlockRows.swift:106`)
  - the meetings sheet (`Apps/Mac/MeetingsIssueSheet.swift:165`, `:180`)
  - proposals (`Apps/Mac/ProposalChoiceSheet.swift:195`)
  - Time review's row picker (`Apps/Mac/TimeReviewView.swift:251`)

  `titledIssue(key:)` reads the same list once per meeting logged with a calendar issue (`Packages/DontBurnCore/Sources/DontBurnCore/MeetingsIssue.swift:274`) and in Settings, Calendars (`Apps/Mac/CalendarsPane.swift:99`).
- **Evidence:** the benchmark gives 0.04, 6.5, 20.7, 43.8 and 93.3 ms for 0, 30, 90, 180 and 365 days. That is about 45 µs per entry of the project.
- **Seen in the run or read in the code:** read in the code and measured by the benchmark.
- **When the part is not set up:** a project whose time is not tracked offers no earlier issues (`Issue.isOffered`), so it reads nothing. Without trackers the picker still opens and still reads the entries.
- **Proposed fix card:** "Issue pickers open as fast with a year of history as with a week".
  - Fetch the project's newest entries that have an issue link, newest first, in pages with a `fetchLimit`, until `limit` distinct keys are found.
  - Find a titled issue by key with a predicate, not by walking the list.

### P4. MEDIUM: every hook event of a working session reads all projects and folders and resolves a path on the main thread

- **Severity, and why:** MEDIUM. `PostToolUse` comes with every tool call of every session (`Packages/DontBurnCore/Sources/DontBurnCore/HookEvent.swift:46-49`), so a few busy agents send many events a minute. Each one does store reads and file-system calls on the main actor. Finding S5 in [security.md](security.md) adds that the channel queues every datagram on the main queue with no bound. Together they make a busy agent session a steady load on the thread the interface draws on.
- **Where:** `Apps/Mac/SessionMonitor.swift:191-216`: for each event, `receive` decodes it, applies it, and calls `record`.
  - `Packages/DontBurnCore/Sources/DontBurnCore/AgentTimeLog.swift:147-163` runs `dropExpired` (`:236-245`), which filters every stretch, closed proposal and dismissed meeting. It then calls `project(session)` for a working session (`:193`).
  - That is `Apps/Mac/DontBurnApp+Sessions.swift:110-123`: it fetches every project, then every project folder (`Packages/DontBurnCore/Sources/DontBurnCore/ProjectFolders.swift:97-101`), and resolves the session's folder with `realpath` (`ProjectFolders.swift:20-24`).
  - `Apps/Mac/SessionMonitor.swift:211-215`: `prune()` calls `kill(pid, 0)` for every session (`:270`), and `store != before` compares the whole store.
  - `Apps/Mac/SessionColumn.swift:112-127` and `Apps/Mac/NeedsYou.swift:72-90`: `onEvent` runs `NeedsYou.look()`, which prunes again and builds the session list. When the wide panel shows, it also reads every project again (`SessionColumn.swift:240-254`).
  - `Apps/Mac/SessionMonitor.swift:254-266`: when the store changed, as on a prompt or a stop, it is encoded to JSON twice. `fitFile()`'s result is dropped, then `save(in:)` encodes again. It is then written atomically, on the main thread.
- **What is kept per event, and whether it is trimmed:** nothing grows without bound.
  - Sessions are pruned when their process is gone.
  - Stretches, closed proposals and dismissed meetings are kept 14 days (`AgentTimeLog.swift:105`, `:236-245`).
  - Ended sessions' issues are cut to the 1 MiB file (`Packages/DontBurnCore/Sources/DontBurnCore/SessionIssue.swift:279-286`).
  - The column's looked-up keys are pruned to the current sessions (`Apps/Mac/SessionColumn.swift:341`).
  - The issue titles are kept for the run (P8).
  - The agent time file is compared and written only when a stretch begins or ends, or once a minute while one goes on (`Apps/Mac/SessionMonitor.swift:227`, `:241`), but it can reach 16 MiB (`AgentTimeLog.swift:103`).
- **Evidence:** read in the code. The cost per event was not measured. The run had no hook events, because the sample sessions take none.
- **When the part is not set up:** without the hook installed no event comes, and none of this runs. The channel stays open, as S5 says. With proposals off, `record` gets no sessions and stops after `dropExpired`.
- **Proposed fix card:** "A hook event costs a lookup, not a store read".
  - Keep each session's project by session ID, and clear that only when a project or a folder is saved.
  - Run `dropExpired` once a minute, not per event.
  - Encode the sessions once per save, and save at most once a second.

### P5. LOW: the countdown does a full refresh on every change to the app's defaults

- **Severity, and why:** LOW. Each refresh is cheap with small data, but nothing limits how many come.
- **Where:** `Apps/Mac/MenuBarItem.swift:209-216` observes `UserDefaults.didChangeNotification` with `object: nil`, so any write to any key in the process calls `reschedule()`. That is a full `refresh(at:)` (`:342-386`): it settles the timer, finds the untracked start and the running block and rhythm, reads the day off and the plan, reads today's log, the workspaces and the presets, and schedules the alerts. AppKit writes the main window's frame to the defaults (`Apps/Mac/MainWindow.swift:46`, `setFrameAutosaveName`), and so do Settings' switches.
- **Evidence:** read in the code. How often AppKit writes the frame while the window is dragged or resized was not measured.
- **When the part is not set up:** the same with or without trackers, calendars or the hook.
- **Proposed fix card:** "The menu bar item refreshes only when a setting it uses changes". Observe the keys the countdown reads (key-value observing on those keys), or have Settings post its own notification, instead of every defaults change.

### P6. LOW: while the panel is open, every one-second refresh replaces the workspace and preset lists

- **Severity, and why:** LOW. It costs only while the panel is open, and it scales with today's entries, not with history.
- **Where:** `Apps/Mac/MenuBarItem.swift:342-386`. With the panel open, `refresh` runs every second (`CompactPanel.nextRedraw`). Each time it assigns `workspaces`, `presets` and `totals` from new fetches (`:375-377`) and reads today's log (`:371`). Those are `@Observable` properties, so the panel's views that read them redraw each second even when nothing changed.
- **Evidence:** read in the code. Not measured: in the run the panel was open for about 1.7 s per cycle, too short to see a per-second cost. It opened in 43 to 211 ms.
- **When the part is not set up:** the same with or without trackers, calendars or the hook.
- **Proposed fix card:** "The open panel redraws only what changed each second". Assign the lists only when they differ, and read the workspaces and presets on open and after a save, not every second.

### P7. LOW: a day's entries are found by scanning every entry, and the window repeats that many times a second

- **Severity, and why:** LOW on its own, at 0.56 to 1.22 ms. P1 and P2 repeat it many times per second or per save, and History's month reads it once per day of the month.
- **Where:** `Packages/DontBurnCore/Sources/DontBurnCore/DayLog.swift:73-82` fetches with a predicate on `start` and `end`. No model has an index (`#Index` appears nowhere), so each fetch scans every entry. `RangeTotals` makes one such fetch per day of the range (`Packages/DontBurnCore/Sources/DontBurnCore/RangeTotals.swift:133`).
- **Evidence:** in the benchmark a day's log went from 0.56 to 1.22 ms between 0 and 2,080 entries, and the month's totals from 3.4 to 21.9 ms.
- **Seen in the run or read in the code:** read in the code and measured by the benchmark.
- **When the part is not set up:** the same in every configuration.
- **Proposed fix card:** "A week or a month is read with one fetch". `RangeTotals` fetches the range once and splits it by day. An index on `TimeEntry.start` would also help, but it is a schema change. It must be checked against CloudKit's rules first, and it is marked "schema change".

### P8. LOW: the looked-up issue titles are kept for the whole run

- **Severity, and why:** LOW. It is a few bytes per issue key looked up, so it does not explain a lag. It is the one cache found that only grows.
- **Where:** `Packages/DontBurnCore/Sources/DontBurnCore/IssueTitles.swift:45-47` (`found`, `answered`). `Apps/Mac/TrackerConnections.swift:157-167` keeps one per store for the run, by design ("kept in memory for the app's run").
- **Evidence:** read in the code.
- **When the part is not set up:** without trackers there is no `IssueTitles`, and nothing is kept.
- **Proposed fix card:** "Looked-up issue titles are forgotten after a day". Drop the entries older than a day, or keep at most a few hundred keys. Do this only if a profile ever shows it.

### P9. LOW: the Debug app is 50 MB, and the hook tool alone is 13 MB

- **Severity, and why:** LOW. Size does not cause lag, and the Release build is much smaller.
- **Where:** `project.yml:108-114`: the hook tool links the whole `DontBurnCore` package.
- **Evidence:** see "The app's size" below.
- **When the part is not set up:** the hook tool ships inside the app whether or not the hook is installed.
- **Proposed fix card:** "The hook tool links only what it uses". Move the hook's channel and event types into a small target of their own, which both the app and the tool link. Measure the Release sizes first. This is worth doing only if the Release tool is still several MB.

## Checked and found sound

- **No undo manager on any model context.** The containers are made by hand (`Packages/DontBurnCore/Sources/DontBurnCore/ModelStore.swift:98-140`). `.modelContainer(container)` in Settings sets no undo manager. Only the variant with `isUndoEnabled: true` does, see [Apple's documentation](https://developer.apple.com/documentation/swiftdata/reverting-data-changes-using-the-undo-manager). No code sets `undoManager` on a context. The window's own undo actions for Today's list and plan are removed on disappear (`Apps/Mac/DayListView.swift:81-83`, `Apps/Mac/TodayPlan.swift:133-135`).
- **`@Query` appears only in Settings**, on workspaces, projects, presets, folders and tracker accounts (`Apps/Mac/RhythmPane.swift:9-10`, `Apps/Mac/WorkspacesPane.swift:13-15`, `Apps/Mac/ProjectsPane.swift:57`, `:268`, `Apps/Mac/ProjectFolderList.swift:16`, `Apps/Mac/CalendarsPane.swift:14`, `Apps/Mac/TrackersPane.swift:24`). These are small tables, and none of them is history.
- **No fetch per tick in the menu bar item beyond `refresh`.** It is drawn from a `Timer` in the common modes, not a `TimelineView` (`Apps/Mac/MenuBarItem.swift:191-201`). With nothing open it refreshes about once a minute, which matches the 0.04 s of CPU per minute in the run. The untracked start uses `fetchLimit = 1` (`Packages/DontBurnCore/Sources/DontBurnCore/MenuBarLabel.swift:143-153`). The image is set only when the label changes (`Apps/Mac/StatusItemController.swift:307-315`).
- **Observers and monitors are added once.** `Countdown`, `FrontRequest`, `FrontHandBackWatcher`, `SessionMonitor`, `AlertCenter`, `Presence`, `AwayWatcher` and the calendar connection each add theirs in an object that lives for the run. The issue picker's and Shortcuts' `NSEvent` monitors are removed on disappear (`Apps/Mac/IssuePickerKeys.swift:43-48`, `Apps/Mac/ShortcutsPane.swift:160`).
- **Timers are invalidated before they are replaced:** `NeedsYou.swift:131`, `SessionColumn.swift:173`, `Presence.swift:107`, `AwayWatcher.swift:141` and `SessionSwitcherPanel.swift:149`. The session column's one-second timer runs only while the wide panel shows it (`Apps/Mac/SessionColumn.swift:172-204`). The alert queue's chain of tasks lets each finished task go (`Apps/Mac/AlertCenter.swift:255-261`).
- **No transcript is read.** The app reads a session's `transcript_path` only as a string, to tell its profile (`Packages/DontBurnCore/Sources/DontBurnCore/HookEvent.swift:224-233`). On disk it reads only each profile's `settings.json`, capped in size (`Packages/DontBurnCore/Sources/DontBurnCore/SettingsFile.swift:56-59`). It reads that only when the session column shows with no session, once each time (`Apps/Mac/SessionColumn.swift:190`). The sessions and agent time files are read once at launch, capped at 1 MiB and 16 MiB.
- **The hook socket keeps no state per datagram.** Its buffer is made per read event (`Apps/Mac/HookSocket.swift:161-185`). Its unbounded hop to the main queue is S5.

## The app's size

This is the Debug build of `2f68d8f`, from `DerivedData/Build/Products/Debug`. Agents never build Release, so Release was not measured.

| Part | Size |
|---|---|
| `DontBurn.app` in all | 50 MB |
| `Contents/MacOS/DontBurn.debug.dylib`, the app's code in Debug | 39,057,840 bytes (37M in `du -h`): `__TEXT` 16.9 MB (`__text` 15.3 MB of unoptimized code), `__LINKEDIT` 21.7 MB of symbols, `__DATA` 0.7 MB |
| `Contents/MacOS/DontBurn`, the stub that loads it | 40 KB |
| `Contents/MacOS/__preview.dylib` | 20 KB |
| `Contents/Helpers/dontburn-hook`, the hook tool | 13 MB |
| `Contents/Resources/Assets.car`, the asset catalog | 140 KB |
| `Contents/Resources/AppIcon-Dev.icns` | 24 KB |
| `Contents/Resources/en.lproj/Localizable.stringsdict`, from the string catalog | 10 KB. In English the strings themselves stay in the code, so only the plural rules are a file |

What shrinks in Release: the debug dylib and the preview dylib are Debug-only (`ENABLE_DEBUG_DYLIB`), so the code moves into the executable. It is optimized (`-O`, whole module) and its symbols are stripped, which removes most of `__LINKEDIT`. The hook tool is optimized and stripped the same way, and dead-code stripping drops the parts of `DontBurnCore` it never calls. The assets and strings stay as they are. The likely total is a few MB, which a re-run of `du -sh` on a Release product would confirm.

## Steps to repeat

[README.md](README.md) holds every step: the build, the three conditions, the soak run with its use cycles and samples, what to read from the results, the size and the clean-up. Its tools are [`soak.sh`](soak.sh), [`cycle.sh`](cycle.sh) and [`ax.swift`](ax.swift) in this folder. The headers of `sample` and `leaks` hold the app's path, so only their summary lines are copied, with `~` for the home folder.

## Appendix: the benchmark

A throwaway Swift package in a temporary folder, `$OUT/bench`. Nothing of it goes into the repository. Remove the folder when done.

- **`Package.swift`:** tools version 6.2, platform `.macOS(.v26)`, one dependency `.package(path: "<worktree>/Packages/DontBurnCore")`, and one `.executableTarget(name: "Bench")` with `.product(name: "DontBurnCore", package: "DontBurnCore")` and `swiftSettings: [.swiftLanguageMode(.v5)]`.
- **`Sources/Bench/main.swift`** starts with `@testable import DontBurnCore`, `import Foundation` and `import SwiftData`. A helper `ms { … }` runs its block 15 times, timing each with `DispatchTime.now().uptimeNanoseconds`, and returns the median in milliseconds.
- **For each of 0, 30, 90, 180 and 365 days:**
  1. `ModelStore.onDisk(in:)` in a new subfolder of the temporary folder, a `ModelContext` on it, and `SampleData.seed(into:now:calendar:)`.
  2. For each weekday from 2 to `days + 1` days back, 8 entries of 50 minutes, starting each hour from 08:00: `TimeEntry(workspace:start:end:note:)`, inserted, then `assign(_:)` to "Data platform" when `slot % 3 == 2` and to "Web shop" otherwise. A Web shop entry is linked with `link(_:from:)` to `Issue(trackerKind: .jira, key: "ACM-\(100 + n)", title:)`, where `n = (back + slot) % 40`, from the project's `trackerAccount`. Then `save()`.
  3. A fresh `ModelContext` on the same container, as after a launch, for every reading below. `now` is the run's `Date()`.
- **What each column times:**

| Column | The calls |
|---|---|
| Day's log | `DayLog(day: now, in:now:calendar:)` |
| Day's review | `TimeReview(day: now, in:now:calendar:keepsTime: { _ in true })` |
| Today tick | `DayLog`, `PlanningDay(_:workingHours: .standard, in:now:)`, `TimeReview`, `DayPlan(_:in:now:)` twice and `DayOff(_:in:now:calendar:)`, with `MeetingDay(now, in: calendar, events: [], choices: CalendarChoices([]))`. It is what `DayView.page`, its toolbar and `TimeOffBands` read at each tick |
| Window save | `TimeReview.isOffered(in:)`, `OwnTaskList.isOffered(in:)`, `TimeReview.waitingCount(in:now:calendar:)` and `RangeTotals` of last week. It is what `MainWindowView.split` and `LastWeekTotals` read at each save, without Proposed |
| Month totals | `RangeTotals(HistoryRange(.month, containing: now, calendar:), in:now:calendar:)` |
| Last week | `RangeTotals(HistoryRange.lastWeek(now:calendar:), in:now:calendar:)` |
| Issue picker | `recentIssues()` on the Web shop project |
| (not in the table) | `MenuBarLabel.untrackedStart(in:appStart:now:calendar:)` and `TimerEngine(context:).settle(at:)` |

Build and run it with `swift run -c debug --package-path "$OUT/bench"`, so it is unoptimised like the Dev app.
