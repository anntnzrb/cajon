# What AeroSpace costs

*Snapshot of 2026-12-29.*

Source read: commit [0f0fc0e](https://github.com/nikitabobko/AeroSpace/tree/0f0fc0e) (2026-12-28). The installed version is 0.23.0-Beta, so details may differ slightly.

## Resources are not the problem
- 24 to 25 MB of memory footprint (about 55 MB RSS, which includes shared system code) and 35 s of CPU in 33 h of uptime, or 0.03% of one core.
- A replacement will not noticeably improve battery life.

## Unused surface
- The app is 12,130 lines of Swift in `Sources/AppBundle`, plus 4,381 shared lines. Another 6,491 lines are tests.
- `command/impl` holds 45 command files. The user's bindings and rules use 8 commands: workspace, workspace-back-and-forth, move-node-to-workspace, focus, move, fullscreen, move-workspace-to-monitor, layout.

## Work done per switch
Every switch runs a quick pass and then schedules a full refresh ([refresh.swift:61-91](https://github.com/nikitabobko/AeroSpace/blob/0f0fc0e/Sources/AppBundle/layout/refresh.swift#L61-L91)).
The full refresh asks every regular app for its window list, reads the state of every window, and applies the layout again.

**Parked windows are parked again on every pass.** `hideInCorner` skips the position *read* for a window that is already hidden, but still *writes* the same position ([MacWindow.swift:140-172](https://github.com/nikitabobko/AeroSpace/blob/0f0fc0e/Sources/AppBundle/tree/MacWindow.swift#L140)). Each write also reads `AXEnhancedUserInterface` first (`disableAnimations`, MacApp.swift:553).

Calls to other apps, counted by hand for the live setup: 5 floating windows, 7 known apps, 1 display, switching 1 to 2.

| Step | Quick pass | Full refresh |
|---|---:|---:|
| Read focused window | 1 | 1 |
| List windows of each app | 0 | 7 |
| Read fullscreen/minimized state | 0 | 5 |
| Show the arriving window | 2 | 0 |
| Read floating window geometry | 1 | 1 |
| Read position before hiding | 1 | 0 |
| Park 4 windows (read + write each) | 8 | 8 |
| **Total** | **13** | **22** |

- About 35 calls per switch. The app activation and window-moved events can trigger more refreshes, and new ones cancel old ones, so the real number varies.
- The switch itself needs about 6: save one position, move one window in, move one out, and up to three focus calls.
- Not counted: `_AXUIElementGetWindow`, because it is unclear whether it leaves the process.
- **Limit:** this is counted, not timed. Calls to different apps run in parallel, so 6 times fewer calls does not mean 6 times faster.

## The same refresh also runs on
Every app launch, activation, hide, unhide and quit, Space change, window created/closed/moved/resized/minimized event, and **every left mouse button release** (`GlobalObserver.swift`, `initObserver`).

## Why it is built this way
Accessibility events are unreliable. The author notes that the window-destroyed event is "that unreliable" (`GlobalObserver.swift`). Full refreshes recover from missed events. A small manager still needs a recovery scan, but not on every click.

## What to copy
- One thread per app, so a frozen app does not freeze the rest (`MacApp.swift`, `getOrRegister`).
- Cancel a pending move when a newer one arrives (`setAxFrame`).
- Show arriving windows before hiding leaving ones, to reduce flicker (`layoutWorkspaces`).
- Leave one pixel on screen. Zoom is an exception and jumps (issue 527).
- Restore all windows on quit.
