# Build or adopt, and in which language

*Snapshot of 2026-12-29.*

## Does a minimal one already exist?
Searched GitHub by topic and keyword on 2026-12-29. No exact match was found; an obscure one may exist.

| Project | Fit | Problem for this user |
|---|---|---|
| Yashiki | Closest. Numbered groups, floating rules, menu bar tag. Moves only windows whose visibility changes (`core/state/layout.rs:172`) | Also has tags, layout engines, IPC and a CLI: 19,808 lines in the daemon, tests included. Issue 197 is open: tags are not restored after sleep in some cases |
| **Tatami** (5a510c7, MIT or Apache) | Best match on features. See below | Tiling-first, no built-in menu bar indicator, little real use |
| FlashSpace | Workspaces without tiling | Assigns and hides whole apps. Firefox cannot have one window in 0 and another in 1 (`WorkspaceManager.swift:198-223`) |
| Rooms | Small, about 4,600 lines | Named projects with layouts, not numbered groups |
| HyprMac | Ten workspaces on number keys | Tiling-first, 67,503 non-test lines |
| Spaceman (f7bd5c4, MIT) | Good crash recovery | Tiling-first, 121,238 lines of Rust outside files with "test" in the path |
| Paneru (9eb3a19, MIT) | None: it scrolls a strip of tiles | 79,769 lines outside its tests folder, built on the Bevy game engine |
| AeroSpace | Works today | See 03-aerospace-cost.md |

The user ran Yashiki for under 7 hours on 2026-09-29 before going back to AeroSpace. The reason is not recorded.

### Tatami, the late find
Zig, with no dependencies beyond system frameworks. Read in source, never built or run here. About 10,600 lines without its scenario tests and simulator; that count still includes tests written inside the source files.

**What it already has**
- Option + number switches and Option + Shift + number sends, by default (`src/default.conf`). `workspace recent` goes back.
- App rules by name, bundle ID or title that send a window to a workspace or float it. They run once (`rules_apply`, engine.zig).
- A window sent away by a rule may not steal focus.
- A CLI with JSON queries that include the window frame, and a live event stream.
- When another tool moves a floating window, it adopts the new frame (`float_adopt`, engine.zig:2191). That suits Tinycast.
- On a crash it replaces itself with `tatami rescue`, which brings windows back (`crashed`, main.zig:224).

**Why not simply adopt it**
- Its install guide says it "has run live on one Mac for one session", on macOS 26.3. Rules, `rescue` with parked windows, and Option-only shortcuts had not been checked live.
- The workspace indicator is a separate Swift bar that covers the macOS menu bar.
- Tiling is its core. The user would carry that code without using it.

**Use:** the main reference for design and edge cases. It is also the only candidate worth a trial if the user prefers not to build.

**Idea to take from Rooms and Spaceman:** write each window's original position to disk *before* parking it, so a crash cannot lose it.

## Does the language change the footprint?
No. A later run adds Swift, with the same result: [16-benchmark.md](16-benchmark.md). Measured on macOS 27.2.1 with the same idle skeleton: one Accessibility observer, one global shortcut, one timer, one run loop. Second build of each adds AppKit, which a menu bar item needs. Three runs, sampled 8 s after launch with `footprint`.

| | Memory | Memory with AppKit | Binary |
|---|---:|---:|---:|
| Blood 0.0.26 | 3.0 MB | 5.6 MB | 154 KB |
| Rust 1.100.1 | 3.0 to 3.1 MB | 5.6 MB | 343 KB |
| C++ (`-std=c++26`) | 3.0 MB | 5.6 MB | 34 KB |
| AeroSpace, live, for scale | - | 24 to 25 MB | - |

- CPU time after startup was 0.04 s or less for all.
- These are floors, not forecasts. A real manager adds window data, one thread per app, and a visible menu bar item.
- AeroSpace holds 14 MB in ordinary allocations. Its footprint is mostly the program's own data, not a macOS minimum.
- Earlier notes quote about 55 MB for AeroSpace. That was RSS, which includes shared system code. Footprint is the fairer number.
- Assembly would use the same frameworks, so it cannot go meaningfully below this floor.

## Language choice

| | For | Against |
|---|---|---|
| **Blood** | Same footprint. The user's preference. bloodtype and vena show the hard parts | Pre-1.0, almost daily releases, open bugs around C calls |
| **Rust** | Stable. Most reference code: Rift, Paneru, Spaceman, Yashiki, Glide | Apple calls are `unsafe` there too |
| **C++26** | Includes Apple's C headers directly | Apple clang 21 reports neither reflection nor contracts, two headline C++26 features. No memory safety |

Also considered: Swift is Apple's native option (AeroSpace, Amethyst, OmniWM) and C works (yabai). Neither was measured.

**Recommendation:** build it, in Blood, after one gate: a small signed test app must move, focus and observe a real window. If that fails, use Rust. The program is small, so changing language early is cheap.
