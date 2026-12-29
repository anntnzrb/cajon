# Benchmark plan and first evidence

**Status:** the language test is done. The comparison of managers is a plan, because cajon does not exist yet.

## Does Blood use fewer resources than Swift?
**No.** The same idle skeleton in four languages: one Accessibility observer, one shortcut, one timer and one run loop. Medians of five interleaved runs on macOS 27.2.1, Apple M4, sampled about 1.5 s after launch with `footprint`.

| | Memory | Memory with AppKit | Program size, without and with AppKit |
|---|---:|---:|---:|
| Swift 6.4.4 | 2,944 KB | 5,649 KB | 36 KB, 54 KB |
| Blood 0.0.26 | 2,976 KB | 5,617 KB | 154 KB, 154 KB |
| C++ | 2,992 KB | 5,537 KB | 34 KB, 34 KB |
| Rust 1.100.1 | 3,040 KB | 5,601 KB | 343 KB, 343 KB |

- With AppKit, the medians are within 112 KB of each other, and some runs of the same program differ by about 100 KB. This is a tie.
- CPU time since launch was 0.03 s or less for all.
- AeroSpace, written in Swift, uses 23 MB. The same language fits in 5.6 MB when idle, so what the program keeps in memory matters more than the language.
- **Limits:** an idle floor. It has no visible menu bar item, no window data and no work. The Swift version uses AppKit directly, not SwiftUI.

Source, script and raw log: `evidence/language-bench/` (`a.swift`, `run.sh`, `run.log`). Program sizes were read separately with `ls`.

## What this means for the language
A larger test with working code came later: [17-agent-experience.md](17-agent-experience.md).

The user's rule on 2026-12-29: Blood instead of Swift makes sense only with evidence of lower resource use. That evidence does not exist.

| | For | Against |
|---|---|---|
| **Swift (recommended under that rule)** | Same memory. Uses Apple's headers directly. Stable. More people can contribute | nixpkgs-unstable lists Swift 6.4.2, but a build with it is not tested |
| **Blood** | The language the user wants to write. All macOS calls tried so far worked. `grisetio/blood-nix` is ready | Before 1.0, changes almost daily, open bugs around calls into C |
| **Rust** | Stable. Most reference managers use it | Apple calls are `unsafe`. No resource advantage |

Choosing Blood is still legitimate. The honest reason would be "I want to build it in Blood", not performance.

## Comparing managers

**Tools**
- [Hyperfine](https://github.com/sharkdp/hyperfine) 2.0.0, in nixpkgs, for commands: `state` and complete switches. It exports JSON.
- `footprint` for memory. Not RSS, which counts shared system code.
- CPU time from `ps`, before and after a fixed period.
- `cajon events --debug` for the number and duration of macOS calls.

Hyperfine measures until the command returns. If one manager replies before the windows move and another replies after, the comparison is false. So a separate observer must measure **from the command until the last window is in place**, reading positions from macOS. It works the same for every manager.

| Measure | How |
|---|---|
| Idle memory | `footprint` after 10 minutes |
| Idle CPU | CPU time over 10 minutes without input |
| Switch time, median and 95th percentile | 200 switches with 5, 20 and 50 windows |
| CPU per 100 switches | CPU time before and after, including WindowServer |
| Slow app | One test app that stops answering |
| Windows lost | 50 forced kills while windows are parked |

**Fairness**
- Same Mac, same test windows, one manager at a time, random order, several rounds.
- Tiling and animations off where possible. List what each manager does beyond switching, because more features cost more.
- Publish versions, settings, raw data and the script, including the results that cajon loses.
- Real windows are needed, so the user's Mac runs it with their permission, or a GitHub Mac if that proves possible. GitHub machines vary, so CI checks only for large regressions.

**Test ourselves:** AeroSpace first, since it is installed. Then yabai, FlashSpace and Tatami, each only with the user's OK, because they need installation and Accessibility permission.

## Claims by the projects
Not reproduced here. Different Macs and methods, so they must never share a table with our own measurements.

| Project | Claim | Source |
|---|---|---|
| Tatami | Workspace switch 45 to 100 ms, focus 15 to 55 ms, including process start | `tatami/README.md` |
| HyprMac | Memory about 45 MB | `plans/performance-investigation.md` |
| Tinycast | Native Space switch about 56 ms, about a second for the system's own | `website/content/docs/features/window-management.md` |
| Spaceman | Slowest relayout after a missed event: 1,000 ms | `perf/workspace-runtime.md` |

Rift says it "focuses on performance", with no number in the README line read.
