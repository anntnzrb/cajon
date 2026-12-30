# Is Blood viable?

*Snapshot of 2026-12-29.*

**Yes for the parts tested. Moving real windows from Blood on this machine is not yet tested.**

## Tested on macOS 27.2.1 with Blood 0.0.26
Source: `evidence/blood-probe/`. It built in 2.1 s into a 221 KB binary.

| Check | Result |
|---|---|
| Register and remove a global shortcut | Pass |
| Create an Accessibility observer | Pass |
| Run-loop callbacks into Blood, with state | Pass, 10 of 10 |
| Call AppKit through the Objective-C runtime | Pass |
| Load private SkyLight symbols | Pass |
| Receive an actual key press | **Not tested** |
| Read, move, and focus a window | **Not tested**: the host app has no Accessibility permission (error -25211) |

## Blood code that already does it (read, not run)

| Project | Use |
|---|---|
| [bloodtype b2812af](https://github.com/ryanmiville/bloodtype/tree/b2812af) `libs/os/mac_ax.blood`, `mac_hotkeys.blood` | Move and resize windows, global shortcuts. No Objective-C files |
| [vena 435b320](https://github.com/brandonarrindell/vena/blob/435b320/src/windows.blood) | Window events, batched reads, 0.06 s timeout, skips hung apps |
| [Switchblade 77e2391](https://github.com/anomalyco/switchblade/tree/77e2391/libs/switchblade_host/mac) | Resilient window-moving recipe, in Objective-C |
| [BloodKit 0f1a4f2](https://github.com/rastreus/bloodkit) | AppKit examples, useful for the menu bar item |
| [blood-nix](https://github.com/polyvariant/blood-nix) | Nix packaging |

No window manager written in Blood was found. Anomaly's own manager, Spaceman, is in Rust.

## Risks
- Version 0.0.26, almost daily releases, no compatibility promise before 1.0, about 3,465 open issues. **Pin the compiler.**
- Issue 717: a local buffer can be freed while C still points to it. Use `defer keep(v)`.
- Issues 3068 and 9960: C string layout across the C boundary.
- Issue 1770: a floating-point bug in release builds. Window coordinates are floats, so test release builds.
- Issue 8179: no framework search paths. Load SkyLight with `dlopen`.
- Accessibility permission is tied to the app's signature. Rebuilding an unsigned binary may lose permission `[?!]`. Use a stable signing identity.

## Test before committing to Blood
With permission from the user: grant Accessibility to a small signed probe, move one test window, receive its events, and press one real shortcut.
