# Footprint

*Snapshot of 2026-12-30, of cajon 0.3.1 (e8efd4b).*

How much processor time, memory, and disk does cajon use, where does it go, and what could make it less? Nothing here is decided. [What could change](#what-could-change) lists the choices with their cost.

The page has two kinds of facts. What is under "Measured" was run for this page on one Mac with an Apple M4, macOS 27.2.1, 332 windows of which cajon managed 6, and about 800 processes. The ideas from other projects come from five research agents that read their source. Their full reports are in [reports/](reports/): [T3 Code](reports/footprint-t3code.md), [Blood](reports/footprint-blood.md), [native apps of Anomaly](reports/footprint-anomaly.md), [the paths through cajon](reports/footprint-audit.md), and [macOS](reports/footprint-macos.md). Treat what is not repeated here as claims.

## Measured

`sample`, `heap`, `vmmap`, `footprint`, and a [small program](evidence/footprint/usage.c) that reads the counters of the kernel looked at the running app without stopping it. A debugger was not used: it stops the process, and then no shortcut works, and macOS does not let one attach to an app that is signed like this one.

| | Now |
| --- | --- |
| Idle, in 20 seconds without an event | 392 million instructions, 104 ms of processor time, 4 wakeups |
| Idle, as a share of one core | About 0.5% |
| Memory | 21 MB, and 25 MB at the start |
| App | 2.05 MB, of which the program is 1.80 MB |
| Switch, median of 699 by shortcut | 49.9 ms |
| Leaks | 80 bytes |

### Processor

A timer runs every 5 seconds. Each time, it uses about 98 million instructions, also when nothing changed.

- **It lists every window of the Mac four times.** That is about 77 of the 98 million instructions, and 69% of the samples. Two of the four are for the [cover](../decisions/0023-cover-parked-windows.md), new in 0.3.0.
- **It looks for other window managers.** That is 29% of the samples. Most of it asks macOS for the ID of each app, and the list of processes takes only 0.35 ms.

macOS can also describe only the windows that it is asked about. [The same work](evidence/footprint/windows.swift) in the same format, [measured](evidence/footprint/run.txt):

| | Instructions |
| --- | --- |
| `CGWindowListCopyWindowInfo`, all 332 windows | 19.05 million |
| `CGWindowListCreateDescriptionFromArray`, the 6 of cajon | 0.54 million |

The time varies with the load and the core, between 2.5 and 9 ms for all of them and between 0.1 and 0.4 ms for the 6. All 6 were in the answer, also the 5 that were parked.

The number of wakeups is already low. A more tolerant timer would not help.

### A switch

In the median switch, the calls to other apps take 21.3 ms, and 26.6 ms are left for cajon itself. The window list is read three times inside the measured time, and by the count of the audit nine times when the check 300 ms later and the cover are included. Saving the state takes about 0.14 ms, so it is not the reason.

The calls that read a window, such as `minimized` and `fullscreen`, take 0.05 ms in the median. Moving takes 1.4 ms, and bringing an app to the front 6.4 ms.

### Memory

[A program that adds one part at a time](evidence/footprint/memory.swift) shows what macOS itself costs:

| After | Memory |
| --- | --- |
| Start | 1.7 MB |
| `NSApplication` and its event loop | 6.9 MB |
| An item with a title in the menu bar | 10.1 MB |
| A menu with 20 items | 11.1 MB |

So an app with an item in the menu bar cannot go much below 10 MB. Of the 11 MB above that, these parts are known:

- About 2 MB for the last 1,000 entries of the journal. A test program that read them grew from 5.2 to 7.2 MB, and used 315 million instructions. With only the last entry it grew by 0.1 MB and used 2 million.
- Between 0.5 and 1.8 MB that remain after each list of all windows.
- Holes: cajon has 7.3 MB in use, in 13 MB of pages.

The rest is not explained yet. It probably comes from menus and fonts that were used once `[?!]`.

`malloc_zone_pressure_relief` returned nothing in three separate tests.

### Size

| Build | Program |
| --- | --- |
| Now | 1.80 MB |
| Without symbols | 1.21 MB |
| Optimized for size, without symbols | 1.06 MB |
| The same, and without exported symbols | About 1.00 MB |

Without its symbols, a crash report shows only addresses, so each release would have to keep them in a separate file. Whether a program that is optimized for size is slower was not measured. The other 0.25 MB of the app are the icon, the license, and the documents.

## Learned from other projects

| Idea | From | Does it fit cajon? |
| --- | --- | --- |
| Do not check while the Mac is locked or asleep, and check less on battery | T3 Code | Yes |
| Fail a build that becomes larger than a limit, and compare a version with itself first to know the noise | T3 Code, Blood | Yes. Size and memory are stable enough for a limit, and time is not |
| Read the window list once for each piece of work, and pass it on | Spaceman | Yes, but it is wrong after a window moved |
| Compare instructions and not only time, because they vary less | Blood | Yes, `usage.c` does it |
| Avoid hidden copies, and reuse memory | Blood | Only where a measurement shows it. The heavy work is in calls to macOS |
| Ask for many attributes of a window at once | Spaceman | No gain here: these calls take 0.05 ms |
| Several apps at the same time | Spaceman | No. Every step of cajon relies on the one before |

macOS can report more than the design of cajon assumes:

| Fact | Report | Public |
| --- | --- | --- |
| An app without a Dock icon started or quit | Observe `runningApplications` of `NSWorkspace`. An agent measured that it also reports programs without an app bundle, if they use AppKit | Yes |
| A person finished dragging a window | `kAXWindowMovedNotification` | Yes |
| The Mac was locked or unlocked | `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked` | Not documented, but used by several apps |
| The permission changed | `com.apple.accessibility.api` | Not documented, but used by several apps |
| Secure Input changed | Two private events of SkyLight | No |

None of these was tried in cajon.

## What could change

The gains with `[?!]` are estimates.

| | Change | Gain | Cost or risk |
| --- | --- | --- | --- |
| 1 | Ask only for the windows of cajon | About 75% fewer instructions when idle, and maybe 10 ms less for a switch `[?!]` | Small. The tabs of a window and new windows still need the whole list |
| 2 | Read them once for each piece of work, and again after a move | Little after 1 | An old position could be saved as the place of a window. This is the worst bug here, so it needs tests |
| 3 | Look for other window managers when macOS reports an app, and only rarely with the timer | Most of the remaining idle work `[?!]` | A manager without AppKit is noticed later than the 5 seconds that the design promises |
| 4 | Do nothing while the Mac is locked or asleep | The rest, during that time | The report is not documented, so the timer must stay as a second way |
| 5 | Notice the end of a drag by its report | Faster than 5 seconds with several displays | cajon also causes this report when it moves a window |
| 6 | Leave the journal on the disk, and read it when someone asks | About 2 MB, and a faster start | `events --last` and the diagnostics read a file |
| 7 | Remove the symbols, and optimize for size | The app goes from 2.05 to about 1.3 MB | Each release has to keep the symbols. The speed has to be measured |
| 8 | A limit for the size and the memory in CI | None by itself. It keeps the others | A limit that is too tight stops good changes |

A sensible order is 1, 3, 6, 7, and 8, with a measurement before and after each. 2, 4, and 5 are worth a look after that, if the numbers still ask for it.

## Not worth it

- **Another language.** Swift, Blood, C++, and Rust need [the same memory](16-benchmark.md) for an app with AppKit.
- **To turn off the checks of Swift** (`-Ounchecked`). A wrong index would then damage memory instead of ending the program.
- **Private events for Secure Input.** cajon has only [two private calls](../macos-updates.md), and asking costs almost nothing.
- **Fewer frameworks, or a faster list of processes.** The first changed nothing, and the second saves 0.3 ms in 5 seconds.
- **To write own code for JSON.** It is much code for a file that change 6 stops reading.

## Not known

- Where the rest of the memory goes, and how much each change saves in the real app.
- How AeroSpace compares under the same conditions. It used 24 to 25 MB and 0.03% of a core [over 33 hours](03-aerospace-cost.md), but cajon was never measured for that long.
- Everything about a Mac with several displays, a much slower Mac, or more windows of its own.
