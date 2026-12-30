# Displays

*Snapshot of 2026-12-30.*

What macOS does with windows when displays change, what other managers do, and which bugs their users report. The full notes are [displays-mac.md](reports/displays-mac.md) and [displays-linux-issues.md](reports/displays-linux-issues.md). They come from research agents, so treat what is not repeated here as claims.

## Measured on macOS

A test program connected virtual displays to a virtual Mac with macOS 27.0.1 and followed its own windows. The [source](evidence/displays/main.swift) and the [first](evidence/displays/run-1.txt) and [second log](evidence/displays/run-2.txt) are in the evidence. "Displays have separate Spaces" was on.

| Event | Result |
| --- | --- |
| Disconnect | The windows had moved before the first report. The number of the display is gone |
| Disconnect, a window parked on the remaining display | macOS moved it into view, because the resolution also changed |
| Disconnect, a window larger than the remaining display | macOS made it smaller, to its size from before the connection |
| Connect again | A new number and the same UUID. The window returned to its position on that display, also when it was moved in between. A parked window returned to the corner |
| Resolution change | Windows on both displays moved, also on the one that did not change |
| Another main display | Every coordinate changed, because the origin is the corner of the main display |
| Any change | 2 or 3 notifications. The windows moved for up to 200 ms after the first |

These are windows of one AppKit program on a virtual Mac. Other apps can be slower. The mirroring step stopped the virtual Mac both times, so mirroring was **not** measured.

On a locked Mac (macOS 27.2), a new window of the test program had no window number in Accessibility (error -25201), with the screen on or off. With the screen off, the list of displays was also empty.

## Apple's documentation

- `CGDisplayRegisterReconfigurationCallback` calls once for each display before a change, and again after it. Before the change it says only which display. [Reference](https://developer.apple.com/documentation/coregraphics/cgdisplayreconfigurationcallback)
- `CGGetActiveDisplayList` leaves out hardware mirrors, which are online but not drawable. The first display is the one with the menu bar (`CGDirectDisplay.h`).
- Stage Manager needs "Displays have separate Spaces". [Desktop & Dock settings](https://support.apple.com/guide/mac-help/change-desktop-dock-settings-mchlp1119/mac)

## Other managers

| Manager | Waits for macOS | Identity of a display | Position of a hidden window |
| --- | --- | --- | --- |
| AeroSpace | No | Name or order | In proportion to the display |
| yashiki | Merges the reports | Number | Absolute, moved with its display |
| rift | Until two equal samples | UUID | Keeps the old state until then |
| paneru | 350 ms, and again after 1 s | Number | At an edge |
| tatami | 250 ms, and again after 1.5 s | UUID | In a corner, saved in a file |
| spaceman | Polls every 25 ms | UUID, then name | In a corner |
| OmniWM | 100 ms | UUID, then name and place | In a strip |
| FlashSpace | No | Name | Hides the whole app |

i3, bspwm, and xmonad also move floating windows in proportion. Hyprland remembers which monitor each workspace came from.

## Bugs that repeat

- Windows gather on one display after sleep: [yabai 259](https://github.com/asmvik/yabai/issues/259), [rift 440](https://github.com/acsandmann/rift/issues/440).
- Parked windows show on the next display: [AeroSpace 413](https://github.com/nikitabobko/AeroSpace/issues/413), [rift 602](https://github.com/acsandmann/rift/issues/602).
- The list of displays is empty for a moment: [glide 16](https://github.com/tmandry/glide/issues/16).
- Two monitors of the same model are confused: [FlashSpace 204](https://github.com/wojciech-kulik/FlashSpace/issues/204).

## Not tested

Real monitors, hubs, mirroring, a closed lid, sleep with a monitor connected, the moment of a real unlock, and apps of other developers.
