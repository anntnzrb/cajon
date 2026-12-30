# macOS 27 constraints

*Snapshot of 2026-12-29.*

| Finding | Evidence | Consequence |
|---|---|---|
| On 27.3 betas, moving single windows between native Spaces fails with SIP on | [yabai #2853](https://github.com/asmvik/yabai/issues/2853), Paneru README.md:98, CONFIGURATION.md:383, Paneru #511 | Do not build on native Spaces |
| The remaining workaround moves whole apps only | Same yabai issue | It cannot hold Firefox windows in two groups |
| 27.3 lets the user allow control of only some apps, and renames the permission. See [below](#the-permission-from-macos-273) | AeroSpace `accessibility.swift:17-53`, Rift `src/sys/accessibility.rs:45`, Spaceman `docs/compatibility.md:17` | Open System Settings and explain the step |
| `AXIsProcessTrusted()` can return stale answers | Switchblade `changelog/0.1.7.md` | Test with a real call, and recheck after a short delay |
| New system windows cover the screen at layers 19 and 20 | Spaceman `src/macos/ax.rs:96-263` | Filter by layer when asking which window is on top |

## Usable building blocks
- **Accessibility API:** read, move, resize and raise windows. Requires user permission.
- **Carbon `RegisterEventHotKey`:** global shortcuts without Accessibility or Input Monitoring permission. Registration was tested from Blood on this machine.
- **NSWorkspace notifications:** app launched, quit, activated, hidden.
- **`_AXUIElementGetWindow`:** private, but used widely. Maps an Accessibility window to its window number.

## Avoid
- Anything that needs SIP disabled.
- Bridged Space operations in SkyLight.
- Building on private SkyLight events as the only source of truth.

## Secure Input can block Option + number
Found in Tatami (`docs/INSTALL.md`) and confirmed by Spaceman's design notes (`src/input_supervisor.rs:14`): while any process holds Secure Input, macOS does not deliver character shortcuts that use only Option or Option + Shift. That covers **every binding this user has**, in any window manager, AeroSpace included.

- A password field turns it on normally. Tatami also reports a macOS 26.3.1 bug where the lock screen leaves it on until logout.
- On this Mac it was **not held** when checked on 2026-12-29 with `ioreg`. Whether the lock screen bug exists on 27.2.1 is not known.
- **Design:** no workaround exists for Option-only shortcuts. Show it in the menu bar and report it in `wm state`. The CLI keeps working.

## Crash recovery can be simple
- Tatami's `rescue` needs no saved state: a window whose center is on no display gets centered (`main.zig:362`).
- It runs by replacing the crashed process. That cannot catch a forced kill.
- **Proposed:** let `launchd` restart the manager, and have startup restore from the small state file, or center whatever is stranded. This covers forced kills without Rift's second process. `[?!]` Not tested.

## Findings from report A
Checked in source:
- **AeroSpace and yabai both cap a stuck app at 1 second** instead of the 6-second default (`AeroSpace/.../initAppBundle.swift:12`, `yabai/src/window_manager.c:2719`). Tatami uses 250 ms. **Proposed:** set a short timeout too.
- **AeroSpace and yabai both write size, position, size**, because macOS limits a window to the screen it is on (`MacApp.swift:540`, `window_manager.c:751`). This project never resizes, so a workspace switch needs one position write for each window that changes visibility. `[?!]` Displays of different sizes may still need more.
- **Amethyst writes frames on the main thread** (`ReflowOperation.swift`, `DispatchQueue.main.sync`), and no timeout is set in its own source. One hung app can block it. Avoid.

Reported by the scout, not checked: yabai needs partly disabled SIP to create native Spaces or switch to them reliably. This is another reason not to build on native Spaces.

## The permission from macOS 27.3
Apple documents this in the [release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes), a [support article](https://support.apple.com/en-us/149699), and the header `AXUIElement.h`.

- For apps like cajon, the permission is called **System & App Protection Override**.
- The user can allow control of only some apps, or ask every time.
- `AXIsProcessTrusted()` can return true when only one app is allowed, so the answer must not be cached.
- macOS shows an indicator while an app controls another.
- Permissions from before 27.3 stay in effect.
