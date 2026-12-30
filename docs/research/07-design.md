# Final recommendation

*Snapshot of 2026-12-29.*

**Decided by the user:** build a new manager, not adopt one. Keep it small (KISS, YAGNI). Tinycast keeps window placement.
**Still open:** the choices below. The user likes the direction but has not said go. Nothing has been built.
**Platform:** macOS 27.2.1 or later on Apple silicon only. See [01-needs.md](01-needs.md).
**Words:** see [11-vocabulary.md](11-vocabulary.md).

The name is **cajon**, and the command is `cajon`. Older files say `wm`. Live control, debugging and recovery are in [15-control-and-recovery.md](15-control-and-recovery.md). `[?!]` means reasoned but not tested.

## Decisions

| | Decide | Recommended | Alternative | Why |
|---|---|---|---|---|
| 1 | Language | **Swift. Settled on 2026-12-29** | Blood | All four languages tie on memory. Swift needs the least code and checks calls to macOS. See [17-agent-experience.md](17-agent-experience.md) |
| 2 | Philosophy | **sowm's scope, dwm's discipline, xmonad's structure** | i3 or awesome style | One idea from each, listed below |
| 3 | Settings | **A table in the source** | A config file | No parser, no reload, no invalid file. The cost is a rebuild for each change |
| 4 | Focus on a parked window (Dock, Cmd-Tab) | **Go to its workspace** | Stay, and mark it | Otherwise clicking an app in the Dock appears to do nothing |

## 1. Language
**Settled: Swift.** The user has no wish to learn Blood, agents will write the code, and the choice must rest on evidence. The rest of this section is history. See [17-agent-experience.md](17-agent-experience.md). The gate now applies to Swift.

| | Memory, idle test | For | Against |
|---|---:|---|---|
| **Blood 0.0.26** | 3.0 MB, 5.6 with AppKit | Shortcuts, run loop, AppKit calls, observer creation, socket and JSON all worked in probes | Before 1.0, changes almost daily, open bugs around calls into C |
| **Rust 1.100** | Same | Stable. Most reference managers use it | Calls into macOS are `unsafe` there too |
| **C++26** | Same | Uses Apple's C headers directly | Apple clang 21 has neither reflection nor contracts, so the reasons to pick C++26 are missing. No memory safety |

Rust is the lower-risk choice. Blood is recommended because this is a small personal program, so switching later costs little.

**Gate, before writing the manager.** One signed Blood program must, with Accessibility permission granted by the user:
1. Move a real window and read its position back.
2. Focus one specific window of an app that has two.
3. Receive an event when a window opens and closes.
4. React to a real Option + 1 press.
5. Repeat 1 and 2 in a release build, because of Blood issue 1770.
6. Keep its permission after a rebuild with the same signature.

If any of these fails without a clean workaround, use Rust.

## 2. Philosophy
- **sowm for scope.** Any number of named lists of windows, and three verbs: go, send, focus.
- **dwm for discipline.** Settings in the source, one program, and a small core that refuses features. `dwm.c` is 2,175 lines. Treat that as a warning sign for the window logic, not as a limit for control, debugging or recovery.
- **xmonad for structure.** Pure functions decide, and one function touches the system. The workspace logic can then be tested without a display.
- **Rule for new features:** name the last time it was needed. Otherwise it stays out.

**One deliberate exception:** dwm refuses remote control. This manager has it, because agents are its main users.

## 3. What it does

| Part | Contents |
|---|---|
| Default shortcuts (21) | Option + 0-9 goes. Option + Shift + 0-9 sends. Option + Tab returns to the previous workspace |
| Menu bar | The active workspace number, and a mark when Secure Input is blocking shortcuts |
| App rules | Firefox and Brave to 1, terminals to 2, WhatsApp to 4. Applied once, when a window first appears |
| Command line | `state`, `workspace`, `send`, `focus`, `events`, `doctor`. See [15-control-and-recovery.md](15-control-and-recovery.md) |
| Safety | No window stays stranded after a crash, quit or display change |

**Defaults that need no setting**
- A window without a rule joins the active workspace.
- Sending a window does not follow it.
- A rule that sends a window away does not switch the workspace or move focus.
- Pressing the number of the active workspace does nothing.
- Dialogs follow their app's focused window. Menus and popups are ignored.

**Left out:** tiling, resizing, placement, gaps, borders, animations, modes, tags, sticky windows, scratchpads, scripting, config file, plugins.

## 4. What to copy

| Take | From | Reference |
|---|---|---|
| Window lists, and go/send logic | sowm | `sowm.c:148-196` |
| Pure decisions, one function that applies them | xmonad, Tatami | `Operations.hs:158`, `tatami/src/engine.zig` |
| Show the new windows and set focus **before** parking the old ones | i3 | `i3/src/x.c:1204-1212` |
| One "previous workspace" value | i3, qtile | `workspace.c:477`, `config.py:607` |
| Park windows with one pixel visible, and the Zoom exception | AeroSpace | `MacWindow.swift:140-172` |
| 250 ms limit per call, and a pause for apps that hit it | Tatami | `ax.zig:14`, `engine.zig:1402` |
| Save positions to disk before parking | Rooms, Spaceman | `spaceman/docs/recovery.md` |
| Center stranded windows | Tatami | `main.zig:362` |
| Accept a window's new position when another tool moves it | Tatami | `engine.zig:2191` |
| Plain-text command in, one reply out | bspwm | `bspwm/src/bspc.c` |
| Show Secure Input | Tatami, Spaceman | `input_supervisor.rs:14` |

**Licenses:** AeroSpace, yabai, Yashiki, Tatami, Spaceman and Glide allow reuse with attribution. Tinycast, OmniWM and FlashSpace are GPL, and komorebi has its own license: take ideas from those, not code.

**Do not copy**
- AeroSpace's full refresh on every event and mouse click.
- Amethyst's window moves on the main thread.
- FlashSpace's hiding of whole apps: Firefox could not have windows in both 0 and 1.
- qtile's message format, which its own source says can run code if the data is untrusted (`ipc.py`).
- Native macOS Spaces. macOS 27.3 beta rejects moving single windows between them with SIP on.

## 5. How it works

```
shortcut, command, or macOS event
        |
   pure core: old state -> new state + list of actions
        |
   shell: calls macOS, saves state, updates menu bar, emits an event
```

**State:** for each window its ID, app, workspace and frame. Plus the active and previous workspace.

**A switch, in order**
1. The core computes which windows arrive and leave.
2. Save the frames of leaving windows to disk.
3. Move arriving windows in.
4. Focus the last used window there. If the workspace is empty, leave focus on Finder.
5. Park leaving windows: one position write each, no resize.
6. Update the menu bar and emit an event.

For one window arriving and one leaving, that is about 6 calls, against about 35 counted for AeroSpace. This is a count, not a speed measurement.

**One thread.** Tatami's approach: every call gives up after 250 ms, and an app that hits the limit is skipped for a while. It is simpler than AeroSpace's thread per app. The cost is that one hung app can delay a switch once by up to 250 ms per call. `[?!]`

**Missed events.** macOS sometimes does not report closed windows. Read the full window list again at startup, after wake, after a display change, and when an app comes to the front. Not on a timer or on clicks.

**Restart and crash.** `launchd` starts it again. Startup reads the saved file and restores each window that still matches by ID and process. Anything stranded without a record is centered. `[?!]`

**Private macOS calls:** only `_AXUIElementGetWindow`, which gives a window its number. It appears in the source of eleven of the macOS managers reviewed.

## 6. Build order
Each step must pass before the next one starts.

| | Step | Done when |
|---|---|---|
| 0 | Gate | The six checks above pass |
| 1 | Pure core with tests | Go, send, previous, rules, closing and focus events pass without a display |
| 2 | Move real windows | Switching 100 times leaves every window at its original position |
| 3 | Recovery | A forced kill while windows are parked loses none |
| 4 | Shortcuts and menu bar | A day of normal use with AeroSpace off |
| 5 | Command line | An agent can read, send and follow events without taking focus |
| 6 | Nix package, signed and started at login | Survives a reboot |

Recovery comes before daily use on purpose. Steps 2 to 4 need AeroSpace turned off, because two managers would fight over the same windows.

## 7. Main risks

| Risk | Response |
|---|---|
| Blood changes or has a bug around C calls | Pin the compiler. Keep macOS calls in one file. Move to Rust if needed |
| Secure Input stops every Option shortcut | No workaround. Show it. The command line keeps working |
| A new window flashes in the wrong workspace before its rule applies | Expected: macOS reports windows after they appear |
| Closing the last window makes macOS focus an app that is parked elsewhere | Ignore focus changes to parked windows for about 400 ms after a close, as Tatami does (`guard_ms`) |
| Several displays | One display today. Start with one shared set of workspaces and add support when a second display is really used |
