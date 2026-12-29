# Display hotplug behavior in Linux/Windows window managers, and real macOS display bugs

Date: 2026-12-29
Scope: read-only source inspection of dwm, i3, bspwm, Hyprland, xmonad/xmonad-contrib, spectrwm, stumpwm, qtile, and GlazeWM under `work`, plus read-only GitHub issue research for AeroSpace, yabai, Amethyst, FlashSpace, rift, and glide.

## Executive summary

Linux/Windows window managers solve display hotplug with four separable mechanisms:

1. **A stable display identity** independent of screen order: RandR monitor/output names or IDs in i3/bspwm, physical EDID-like metadata in qtile, monitor address in Hyprland, and handle/path/hardware ID in GlazeWM.
2. **A relocation policy** for workspaces orphaned by removal: first output in i3, first monitor in dwm, backup monitor in Hyprland, target monitor in GlazeWM, hidden/reassigned frames in stumpwm, or hidden groups in qtile.
3. **A return-memory policy**: Hyprland explicitly remembers which monitor each workspace came from; qtile can preserve object identity across geometry changes; most simpler X11 managers do not remember and therefore shuffle positionally.
4. **A floating-window geometry policy**: proportional scaling in i3, xmonad, and bspwm; same top-left offset in qtile; monitor-origin translation in Hyprland and spectrwm; centering in GlazeWM; no hotplug-specific floating relocation in dwm and stumpwm float groups.

The macOS issue corpus shows a recurring systems problem rather than isolated app bugs: sleep and docking produce **ordered-but-unreliable sequences** of display removal, display addition, Space destruction/recreation, scaling changes, and macOS-initiated window migration. Window managers often cannot tell whether a window moved because macOS moved it, because the user moved it, or because the WM itself previously parked it offscreen. This is why “just save and restore the layout” repeatedly fails in practice.

The most important implementation lessons for a new macOS window manager are:

- Treat display events as a **transactional, debounced reconstruction problem**, not independent add/remove events.
- Never immediately destroy workspace-to-window mapping on a remove event if a matching add may arrive shortly after.
- Prefer hardware/display UUID identity over display index, display name, Space ID, or frame geometry.
- Keep a tombstone of the prior display/workspace arrangement long enough to survive sleep/wake and dock re-enumeration.
- Assume macOS will move windows by itself. Reconcile against the previous snapshot instead of blindly trusting current positions.
- Do not park windows merely past an edge unless every neighboring display geometry is accounted for. On macOS, “offscreen” often means “a few pixels still visible” or “actually on the adjacent display.”
- Treat `Displays have separate Spaces` as a structural compatibility constraint, not a preference toggle.

## Part A — Linux/Windows implementation comparison

| WM | Display identity | Removal / migration behavior | Zero-output behavior | Clone / mirror behavior | Floating windows on geometry changes |
|---|---|---|---|---|---|
| dwm | Positional Xinerama rectangles; no output name in monitor identity. Removed clients go to `mons` (`dwm.c:1926`, “`c->mon = mons;`”). | Removed monitor clients are detached and attached to first monitor, with no coordinate remap in that path (`dwm.c:1922-1928`). | If Xinerama is inactive, one root-sized monitor is used (`dwm.c:1937-1944`). Zero-Xinerama-output behavior is not explicit. | Only exactly identical geometries are deduplicated: “only consider unique geometries as separate screens” (`dwm.c:1890`); test compares x/y/width/height (`dwm.c:995-996`). | No hotplug scaling. Visibility uses absolute geometry: “`XMoveResizeWindow(... c->x, c->y ...)`” (`dwm.c:1639`) and floating resize reuses the same absolute x/y (`dwm.c:1640-1641`). |
| i3 | RandR 1.5 monitor name is primary, with associated output names as aliases (`randr.c:637`, “`get_output_by_name(name, false)`”; `randr.c:670-673`). | Disabled output content moves to first output: “Move the content of an outputs container to the first output” (`randr.c:853-861`); disable calls `move_content` (`randr.c:1062-1072`). | Creates `xroot-0` covering root (`randr.c:325-339`) and falls back to it when RandR is absent/broken (`randr.c:1079-1083`, `1094-1109`). | Outputs at same x/y are clones; mode becomes the common minimum and duplicate is disabled (`randr.c:942-979`). | Proportional center fractions: computes relative center then scales by old/new output size (`floating.c:822-833`). |
| bspwm | RandR output ID stored as `randr_id` (`types.h:297-303`); lookup is by that ID (`monitor.c:137-144`). | Defaults do **not** remove disabled/unplugged monitors (`settings.h:67-68`). If enabled, disconnected monitors merge into `last_wired` then are removed (`monitor.c:527-535`). | No explicit zero-output fallback found in inspected path; because removal is optional and default-off, stale monitor objects can survive disconnects [inference]. | Optional overlap merging exists but defaults false (`settings.h:69`); exact clone behavior depends on `contains` and is not a dedicated mirror mode (`monitor.c:501-519`). | Proportional adaptation using source/destination monitor rectangles and preserving out-of-bounds proportions (`monitor.c:161-197`). |
| Hyprland | Monitor address is the lifecycle key. Workspaces remember return monitor address: `m_returnMonitors.emplace_back(workspace.identity, monitor.address)` (`LifecyclePolicy.cpp:113-115`). | On disconnect, active workspace is remembered (`LifecyclePolicy.cpp:99-100`) and affected workspaces move to backup (`LifecyclePolicy.cpp:117-118`). On reconnect, matching return workspaces move back (`LifecyclePolicy.cpp:47-60`). | A headless `FALLBACK` output is created (`FallbackState.cpp:100-115`) when the final monitor is removed or startup stalls (`FallbackState.cpp:27-40`, `71-83`). | Mirrors are first-class but excluded from active monitor list: `if (!rm->m_enabled || rm->isMirror()) continue` (`MonitorState.cpp:36-44`); setting a mirror moves its workspaces to backup (`Monitor.cpp:1235-1247`). | Absolute monitor-origin delta, not proportional scaling: “`translate(-POLDMON->m_position + pMonitor->m_position)`” (`PlacementController.cpp:317-321`). |
| xmonad | Core uses positional screen order, not stable output identity. Rescreen zips existing workspaces onto screen list (`Operations.hs:365-371`). | `splitAt` assigns visible workspaces by list order and leftovers become hidden (`Operations.hs:365-371`). This preserves workspace objects but can shuffle them across physical displays [inference]. | Empty cleaned screen list only traces “getCleanedScreenInfo returned []” and does not rebuild (`Operations.hs:361-364`). | Duplicates and fully contained screens removed: “remove all duplicated screens and screens that are entirely contained within another” (`Operations.hs:349-352`). | Floating geometry is a `RationalRect` (`StackSet.hs:160-162`) stored in the floating map (`StackSet.hs:145`) and scaled relative to screen dimensions (`Operations.hs:253-257`). |
| spectrwm | No stable output names in region reuse. Regions are recreated by exact geometry or same/swapped size and rotation (`spectrwm.c:17711-17728`). | Brute-force re-enumeration on RandR change: comment “brute force for now, just re-enumerate the regions” (`spectrwm.c:17930-17931`); old regions moved to `orl` (`spectrwm.c:17821-17831`) then reused by geometry (`spectrwm.c:17709-17735`). | If detection fails, one root-sized region is created (`spectrwm.c:17901-17904`). | No dedicated clone logic found. Clones at identical geometry can match the same geometry reuse path, but overlapping CRTC handling is not output-identity-aware [inference]. | Floating position is absolute then shifted by reference-region delta: “Adjust position to current region” (`spectrwm.c:8416-8420`); not proportional. |
| stumpwm | Heads are numbered in enumeration order (`head.lisp:54-60`), and add/remove/replace is by numeric head number (`head.lisp:192-207`). | Replacement preserves frame tree: docstring “Replaces one head with another, while preserving its frame-tree” (`head.lisp:156-168`). Removed tile heads hide windows and reassign them to another frame (`tile-group.lisp:201-220`). | If RandR/Xinerama fail, one root-sized head is constructed (`head.lisp:75-84`). | No dedicated mirror handling found; RandR outputs become numbered heads, so clone semantics depend on what RandR reports [inference]. | Float groups deliberately ignore head add/remove/replace/resize hooks (`floating-group.lisp:239-257`); float head ownership is geometric, falling back to first head (`floating-group.lisp:81-100`). |
| qtile | `Output` compares port/make/model/serial and excludes geometry: “underlying physical hardware is the same, the geometry doesn't matter” (`config.py:372-380`); `Screen.__eq__` uses output identity when available (`config.py:472-480`). | Reconfigure relayouts groups still attached to live screens and hides groups whose screen disappeared (`manager.py:558-565`). Existing screen objects are reused for the same output (`manager.py:472-483`). | If all outputs disappear, existing screens are kept because placeholder has no group (`manager.py:451-459`). | Outputs with same x/y are aliased and maximum width/height is retained (`manager.py:412-436`). | Same top-left offset, clamped inside destination screen: “place window at same offset from top corner” (`floating.py:100-109`). |
| GlazeWM | Windows matches by handle, then device path, then unique hardware ID (`handle_display_settings_changed.rs:141-167`). | Pending unmatched monitors are removed unless they are the final monitor; workspaces with children or `keep_alive` move to another monitor (`handle_display_settings_changed.rs:64-75`; `remove_monitor.rs:30-43`). | Final monitor is never removed; comment says this deliberately mismatches OS state until a new monitor connects (`handle_display_settings_changed.rs:64-70`). | No dedicated mirror logic found in inspected Windows path [inference]. | Non-custom floating windows recenter; custom placements are kept only if they still intersect the workspace (`handle_display_settings_changed.rs:89-114`). |

### dwm details

dwm uses Xinerama rectangles rather than named outputs. It deduplicates only exact duplicate rectangles: the comment says “only consider unique geometries as separate screens” (`work/linux/dwm/dwm.c:1890`), and `isuniquegeom` returns duplicate only when x, y, width, and height all match (`dwm.c:995-996`). Monitor objects are positional entries in a linked list. When more rectangles exist, new monitors are appended (`dwm.c:1898-1905`); when fewer exist, clients on removed trailing monitors are reassigned directly to `mons` (`dwm.c:1919-1932`).

That removal path is important: it changes `c->mon`, detaches and reattaches the client, but does not translate or scale x/y (`dwm.c:1922-1928`). Tiled windows are later laid out by the monitor, so this is mostly invisible. Floating windows retain absolute coordinates because normal visibility/resizing uses `c->x` and `c->y` directly (`dwm.c:1639-1641`). Thus dwm’s correctness depends on layouts recomputing tiled geometry, not on preserving floating position across display changes.

There is no stable hardware identity to restore when the same monitor returns. If display order changes, the positional mapping can shuffle tags/workspaces across physical screens [inference].

### i3 details

i3’s RandR 1.5 path treats the RandR monitor name as primary identity. It looks up existing outputs by name (`work/linux/i3/src/randr.c:637`), records associated output names as aliases (`randr.c:643-664`), and inserts the monitor name last so it is primary (`randr.c:670-673`). This is substantially more stable than pure positions.

When an output is disabled, `randr_disable_output` sets it inactive and calls `move_content` (`randr.c:1062-1072`). `move_content` explicitly moves workspaces to the first output (`randr.c:853-861`), deleting empty unfocused workspaces but reattaching nonempty/focused ones (`randr.c:871-887`). Docks move too (`randr.c:897-913`).

Clones are detected by equal origin, not by hardware identity. i3 reduces both rectangles to the minimum width/height and marks the duplicate disabled (`randr.c:942-979`). This avoids double-managing mirrored desktop area but can force a smaller logical mode.

If no RandR output exists, i3 creates a synthetic root output named `xroot-0` (`randr.c:325-339`) and uses `fallback_to_root_output` (`randr.c:1079-1083`) when RandR is absent or version querying fails (`randr.c:1094-1109`).

Floating coordinates are proportional around the window center. `floating_fix_coordinates` subtracts the old output origin, adds half the window size, computes fractions, and scales those fractions into the new output (`floating.c:822-833`). This preserves relative visual placement better than top-left translation when resolution changes.

### bspwm details

bspwm stores a RandR output ID in each monitor object (`work/linux/bspwm/src/types.h:297-303`) and looks monitors up by that ID (`monitor.c:137-144`). During `update_monitors`, active outputs either update the existing monitor or create a new one and assign `randr_id` (`monitor.c:463-481`).

By default, disabled and unplugged monitors are **not** removed: `REMOVE_DISABLED_MONITORS false` and `REMOVE_UNPLUGGED_MONITORS false` (`settings.h:67-68`), copied into runtime settings at `settings.c:135-136`. If `remove_unplugged_monitors` is enabled, unwired monitors are merged into `last_wired` and removed (`monitor.c:527-535`). This means bspwm’s default hotplug behavior leans toward preserving monitor/desktop state rather than aggressively collapsing it.

Floating windows are proportionally adapted. `adapt_geometry` first clips the floating rectangle into the source rectangle while remembering the clipped amounts (`monitor.c:168-178`), computes proportional offsets within available space (`monitor.c:180-190`), then translates into the destination rectangle and undoes clipping (`monitor.c:192-196`). This is a sophisticated resolution/arrangement migration strategy.

Overlap merging is optional and default-off (`settings.h:69`). When enabled, a wired monitor contained in another is merged and removed (`monitor.c:501-519`). This is not a first-class mirror model; it is rectangle containment logic.

### Hyprland details

Hyprland has the most explicit return-memory model among the inspected codebases. On disconnect, it remembers the active workspace for the monitor address (`work/linux/hyprland/src/state/workspace/LifecyclePolicy.cpp:99-100`). For every workspace on the disconnecting monitor or orphaned, it records the intended return monitor (`LifecyclePolicy.cpp:113-115`) and moves it to a backup monitor (`LifecyclePolicy.cpp:117-118`).

On reconnect, workspaces whose recorded return address matches the new monitor are moved back (`LifecyclePolicy.cpp:47-60`). A remembered active workspace is also moved back and activated (`LifecyclePolicy.cpp:63-71`). This directly targets the sleep/dock shuffle problem.

Hyprland also handles the zero-real-output case. If the final monitor is removed, the fallback keeper enters fallback (`FallbackState.cpp:27-40`) and creates a headless output named `FALLBACK` (`FallbackState.cpp:100-115`; name constant in `FallbackState.hpp`). A startup timer can enter fallback if real outputs do not appear promptly (`FallbackState.cpp:71-83`).

Mirrors are explicit. Active monitor tracking skips disabled and mirror outputs (`MonitorState.cpp:36-44`). Setting a mirror moves all workspaces off the mirror-to-be onto a backup monitor, clears its active workspace, copies the target position, and links the mirror relationship (`Monitor.cpp:1235-1258`).

Floating movement across monitors is not proportional. When a workspace moves, floating windows are translated by the difference in monitor origins (`PlacementController.cpp:317-321`). This preserves local offset but not relative position under resolution changes.

### xmonad details

xmonad core deduplicates duplicate and fully contained screen rectangles (`work/linux/xmonad/src/XMonad/Operations.hs:349-352`). Its core `rescreen` then assigns existing workspaces to screens by order: current screen gets the first rectangle, visible workspaces are zipped to following rectangles, and remaining workspaces become hidden (`Operations.hs:361-371`). There is no output name, EDID, or stable physical identity in this core algorithm.

This preserves workspace objects and their window stacks, but if screen enumeration order changes or one display disappears, the positional zip can move workspaces to different physical monitors [inference]. xmonad-contrib acknowledges the need for policy customization: `rescreenWorkspacesHook` “allows tweaking the 'rescreen' implementation, to change the order workspaces are assigned to physical screens” (`XMonad/Hooks/Rescreen.hs:100-102`). The rescreen hook also supports a settling delay for event bursts (`Rescreen.hs:104-106`).

Floating windows are proportional by construction. The floating map stores `RationalRect` (`StackSet.hs:145`, definition at `StackSet.hs:160-162`), and `scaleRationalRect` multiplies rational x/y/width/height by the current screen dimensions (`Operations.hs:253-257`). This is robust across resolution changes, though not across semantic display identity because core lacks that identity.

### spectrwm details

spectrwm uses brute-force reconstruction. On a RandR screen change it says “brute force for now, just re-enumerate the regions” and calls `scan_randr` (`work/linux/spectrwm/spectrwm.c:17930-17931`). `scan_randr` moves all current regions to an old-region list (`spectrwm.c:17821-17831`), resets output count (`spectrwm.c:17832`), and recreates regions from CRTC data (`spectrwm.c:17856-17873`).

Identity reuse is geometric. `new_region` first seeks an old region with exact size and location (`spectrwm.c:17711-17714`), then same size and rotation axis (`spectrwm.c:17716-17721`), then swapped dimensions for rotation changes (`spectrwm.c:17723-17728`). If found, it tries to use the old region’s workspace (`spectrwm.c:17730-17735`). Output names/IDs are not part of this matching.

If detection fails completely, spectrwm creates one root-sized region (`spectrwm.c:17901-17904`). Floating windows store a reference region geometry (`spectrwm.c:8389-8398`) and later restore absolute geometry adjusted by the delta between old reference and current region origin (`spectrwm.c:8416-8420`). That is translation, not proportional scaling.

### stumpwm details

stumpwm converts connected RandR outputs into heads numbered by enumeration order (`work/linux/stumpwm/head.lisp:41-60`). It falls back to Xinerama or one root-sized head (`head.lisp:71-84`). Display changes are reconciled by numeric head number: added and removed heads are computed with `set-difference ... :key 'head-number` (`head.lisp:192-194`), replaced pairwise when possible (`head.lisp:200-204`), and existing same-number heads are scaled (`head.lisp:205-209`).

The replacement path is unusually preservation-oriented: `replace-head` says it replaces “while preserving its frame-tree” (`head.lisp:156-168`). Tile groups remove a vanished head’s frame subtree, hide its windows, point them at another frame, then repopulate frames (`tile-group.lisp:201-220`).

Floating groups are explicitly not adapted: add/remove/replace/resize methods are empty ignores (`floating-group.lisp:239-257`). A float window’s head is inferred from whether any corner lies within a head, falling back to the first head (`floating-group.lisp:81-100`). Thus floating windows can be reowned geometrically after a display change rather than proportionally preserved [inference].

### qtile details

qtile has the strongest physical-output equality model among the inspected X11 managers. `Output` contains port, make, model, serial, and rect, but `rect` has `compare=False`; the comment says “we want to know if the underlying physical hardware is the same, the geometry doesn't matter” (`work/linux/qtile/libqtile/config.py:372-380`). `Screen.__eq__` uses that output identity if any identifying field exists, falling back to geometry only when necessary (`config.py:472-489`).

When processing screens, qtile reuses an existing `Screen` object if it compares equal to the newly generated object, adopting new configuration rather than leaving groups with stale objects (`manager.py:472-483`). If all outputs disappear, it returns early and keeps current screens because a placeholder screen has no group (`manager.py:451-459`).

Same-position outputs are aliased into one logical output. The comment says “Alias screens with the same x and y coordinates, taking largest” (`manager.py:412`), and the implementation retains maximum width/height (`manager.py:424-436`).

After reconfiguration, groups whose screen object remains live are relaid out; groups attached to removed screens are hidden (`manager.py:558-565`). Floating windows moved to a screen keep the same top-left offset and are clamped within bounds (`floating.py:100-109`). This is simple and predictable but does not preserve proportional position on resolution changes.

### GlazeWM details

GlazeWM’s display listener treats display change, work-area change, device-node change, and power resume/suspend separately. It suppresses display-change messages while the system is still suspended (`work/glazewm/packages/wm-platform/src/platform_impl/windows/display_listener.rs:49-79`). This is directly relevant to macOS sleep/wake design even though the code is Windows-specific: event streams during sleep are transitional and should not always be applied immediately.

The display-settings handler also ignores retrieval failures because they “can happen transiently during sleep/wake” (`wm/src/events/handle_display_settings_changed.rs:21-23`). Monitor matching uses handle first, device path second, and hardware ID only when unique (`handle_display_settings_changed.rs:141-167`). Unmatched existing monitors are removed only if more than one monitor remains (`handle_display_settings_changed.rs:64-75`).

Removal moves nonempty or `keep_alive` workspaces to another monitor (`remove_monitor.rs:30-43`). Addition activates bound workspaces on the new monitor and guarantees at least one workspace (`add_monitor.rs:42-86`).

Floating windows are recentered when necessary. Custom placements survive only if they still intersect the workspace rectangle; otherwise all affected floating placements are translated to center (`handle_display_settings_changed.rs:89-114`). This is not proportional scaling, but it is a robust “never leave it unreachable” policy.

## Part B — Twenty real macOS window-manager display issues

| # | Project / issue | State | Display failure mode | Maintainer / project response |
|---:|---|---|---|---|
| 1 | [AeroSpace #506 — Crash when monitors connect/disconnect](https://github.com/nikitabobko/AeroSpace/issues/506) | open | Dock connect/disconnect can crash; recent reports show recursive `Monitor.activeWorkspace.getter` stack overflow. Built-in display mirroring is part of the reporter’s setup. | No maintainer comment in fetched thread. Users still report recurrence on 0.21.3-Beta. |
| 2 | [AeroSpace #604 — Long delay and high CPU after wake or display add/remove](https://github.com/nikitabobko/AeroSpace/issues/604) | closed completed | Wake or hotplug causes 30–60 seconds of workspace/window reset, high CPU, windows visibly switching displays. | Maintainer closed as duplicate of #131 and said it “should be fixed in 0.18.x” ([comment](https://github.com/nikitabobko/AeroSpace/issues/604#issuecomment-2807597543)); a user then reported same behavior on 0.18.5. |
| 3 | [AeroSpace #413 — non-active workspace windows placed in wrong bottom corner](https://github.com/nikitabobko/AeroSpace/issues/413) | closed completed | Hidden windows parked in a corner become visible along the bottom of the neighboring monitor. | Maintainer explained the old heuristic required no monitor in bottom 10%, fell back to bottom-right, and later said the optimal hide corner improved in 0.20.0-Beta ([comment](https://github.com/nikitabobko/AeroSpace/issues/413#issuecomment-3572956372)). |
| 4 | [AeroSpace #171 — Windows are visible in bottom right corner](https://github.com/nikitabobko/AeroSpace/issues/171) | closed completed | Parked windows remain partially visible instead of fully offscreen. | No maintainer comment in fetched thread. A user quotes AeroSpace docs saying macOS does not allow windows to be placed entirely outside the visible area, so a few pixels remain visible; other users ask for true hiding instead of corner parking. |
| 5 | [AeroSpace #238 — Workspace switch on one monitor hides fullscreen app on second](https://github.com/nikitabobko/AeroSpace/issues/238) | closed completed | Cross-monitor side effect from moving inactive workspace windows to corners; reporter had `Displays have separate Spaces` enabled. | No maintainer comment in fetched thread. Later users report fixed for ordinary two-monitor arrangements but possibly arrangement-dependent. |
| 6 | [yabai #259 — Preserve layout after sleep](https://github.com/asmvik/yabai/issues/259) | open | External display wakes later than laptop; windows collapse onto laptop and do not return. | Maintainer identified remove-before-add ordering: removal untiles windows, leaving nothing to remap when add arrives ([comment](https://github.com/asmvik/yabai/issues/259#issuecomment-578035452)). Still open. |
| 7 | [yabai #1237 — Window/space messed up after connect/disconnect](https://github.com/asmvik/yabai/issues/1237) | closed completed | Windows move into different Spaces after external displays reconnect. | Maintainer: “Not really much for yabai to do here. macOS quirk.” ([comment](https://github.com/asmvik/yabai/issues/1237#issuecomment-1962077756)) |
| 8 | [yabai #1785 — Workspace numbers mixed when connecting/disconnecting display](https://github.com/asmvik/yabai/issues/1785) | closed completed | Space/window numbering shifts when external display appears or disappears; hotkeys then target wrong Spaces. | Maintainer initially pointed to macOS “Automatically rearrange Spaces,” then said even if not that setting, it remains a macOS behavior: “Yabai does not move your windows when you connect or disconnect a monitor” ([comment](https://github.com/asmvik/yabai/issues/1785#issuecomment-1969433953)). |
| 9 | [yabai #602 — Incomplete JSON when mirroring displays](https://github.com/asmvik/yabai/issues/602) | closed completed | Mirrored displays produce incomplete space query data. | Maintainer said he had never used mirroring and did not know what works; support cost uncertain ([comment](https://github.com/asmvik/yabai/issues/602#issuecomment-662702901)). |
| 10 | [yabai #963 — Yabai without “Displays have separate Spaces”](https://github.com/asmvik/yabai/issues/963) | closed completed | Users request operation without separate Spaces. | Maintainer refused: “This is just not going to happen, sorry.” ([comment](https://github.com/asmvik/yabai/issues/963#issuecomment-1255697614)) |
| 11 | [Amethyst #1167 — Windows move to other monitors after sleep](https://github.com/ianyh/Amethyst/issues/1167) | closed not_planned | After wake, windows appear on different monitors. | Maintainer unsure which parts are Amethyst versus macOS and said it needed retesting ([comment](https://github.com/ianyh/Amethyst/issues/1167#issuecomment-4261680658)). |
| 12 | [Amethyst #1030 — Off-screen windows not pulled back / pushed outside bounds](https://github.com/ianyh/Amethyst/issues/1030) | open | Sleep/hibernation can fling windows far offscreen and outside tiling; changing resolution sometimes brings them back. | No maintainer comment in fetched thread. Users report disabling `restore layouts on launch` avoided recurrence. |
| 13 | [FlashSpace #575 — Apps stuck on MacBook screen after reconnecting external display](https://github.com/wojciech-kulik/FlashSpace/issues/575) | closed not_planned | Apps used while mobile remain on built-in screen after external display reconnects. | Maintainer tried integrating restoration but found display disconnect/sleep event order too unreliable and closed as not planned ([comment](https://github.com/wojciech-kulik/FlashSpace/issues/575#issuecomment-4322847310)). |
| 14 | [FlashSpace #199 — Apps not hidden on built-in display when it is not main](https://github.com/wojciech-kulik/FlashSpace/issues/199) | closed completed | Hide/show ownership breaks when main-display role changes; one app used a 1x1 px main window hidden in a corner. | Maintainer diagnosed coordinate-origin conversion and Orion’s 1x1 main window; built debug versions and workarounds ([comment](https://github.com/wojciech-kulik/FlashSpace/issues/199#issuecomment-2731062932)). |
| 15 | [FlashSpace #204 — Screen detection incorrect with two identical displays](https://github.com/wojciech-kulik/FlashSpace/issues/204) | closed completed | Two same-model displays receive unstable `(1)`/`(2)` suffixes, breaking workspace-display assignment. | Maintainer said macOS exposes only names, reported Apple feedback `FB16953043`, and closed because app-side fix was impossible ([comment](https://github.com/wojciech-kulik/FlashSpace/issues/204#issuecomment-2742080675)). |
| 16 | [rift #440 — Layout not restored after display sleep/wake or display switching](https://github.com/acsandmann/rift/issues/440) | closed completed | Tiling tree disappears after sleep or switching external/built-in display. | Maintainer iterated using logs, said fixed in 0.5.4, but users continued reporting variants; final visible state is cautious rather than clearly proven fixed. |
| 17 | [rift #566 — Display change moves windows onto active virtual workspace](https://github.com/acsandmann/rift/issues/566) | closed completed | Closing lid or unplugging collapses windows from multiple virtual workspaces onto active workspace; app rules are not reapplied. | No maintainer comment in fetched thread. Issue body includes detailed reproduction and code-path analysis. |
| 18 | [rift #602 — Column parked past screen edge lands on adjacent display](https://github.com/acsandmann/rift/issues/602) | closed completed | Scrolling workspace parks a column just beyond screen edge; because adjacent display occupies that global area, macOS/Rift treats it as on the neighbor and reassigns workspace. | No maintainer comment in fetched thread. This is the clearest parked-window-neighbor-display bug. |
| 19 | [rift #633 — Windows stay on built-in display after external monitor wakes](https://github.com/acsandmann/rift/issues/633) | closed not_planned | External monitor standby is reported removed; on return it gets a new Space ID and windows remain on built-in. | Maintainer first suggested turning off separate Spaces, then clarified he meant rift’s shared virtual workspace mode ([comment](https://github.com/acsandmann/rift/issues/633#issuecomment-6509170624)). |
| 20 | [glide #16 — Ignoring space change event: 1 space but 0 screens](https://github.com/tmandry/glide/issues/16) | closed completed | After unlock/hotplug, CoreGraphics screen list can transiently be empty while spaces still exist, disabling the WM. | Maintainer found `cg_screens` empty while `ns_screens` correct; planned to ignore or defer disagreeing events ([comment](https://github.com/tmandry/glide/issues/16#issuecomment-3202185254)). |

## Cross-project failure patterns

### 1. Remove-before-add ordering destroys restorable state

yabai #259 is the canonical example. The maintainer’s diagnosis is explicit: a display removal can arrive before the corresponding addition; yabai untiles windows in the removal handler and then has nothing to remap when the addition arrives. FlashSpace #575 is the same shape at a higher level: the notification arrives after the display is already gone, while windows are already “flying, resizing, etc.” The correct implementation must debounce and reconcile a final display set, or preserve tombstones long enough for the re-added display to claim them.

Linux comparison: Hyprland’s `m_returnMonitors` design is exactly the missing primitive. GlazeWM similarly refuses to drop the final monitor and ignores transient retrieval failure during sleep/wake.

### 2. Transient empty or inconsistent display enumeration is real

glide #16 shows `cg_screens` can transiently be empty while `ns_screens` is correct. GlazeWM’s Windows code independently anticipates transient failures during sleep/wake and ignores the event rather than applying a bogus empty state. A new WM must treat “zero displays” as suspicious unless it persists after a settling window or multiple independent APIs agree.

### 3. macOS itself moves windows and renumbers Spaces

yabai #1237 and #1785 were closed as macOS behavior. Amethyst #1167 has the same ambiguity: the maintainer could not tell which parts belonged to Amethyst versus macOS. rift #633 shows external monitor wake producing new Space IDs. This means a WM cannot use current window positions after wake as ground truth for user intent. It must snapshot desired logical layout before the transition and reconcile after.

### 4. Display identity is much weaker on macOS than desired

FlashSpace #204 is brutal: two identical displays expose names with unstable numeric suffixes, and the maintainer says macOS only returns the name. yabai and rift show Space IDs are unstable. In contrast, qtile compares port/make/model/serial, Hyprland uses monitor address, and GlazeWM uses handle/path/hardware ID. A macOS WM should use the strongest available hardware UUID or service identity and treat names, indexes, and Space IDs as volatile aliases.

### 5. `Displays have separate Spaces` is structural

yabai explicitly refuses to support running without it (#963). rift normally exits when it is off, even though in #633 the maintainer suggested a rift-level shared workspace mode rather than the macOS toggle. AeroSpace users frequently mention it in multi-monitor bugs. This setting changes whether Spaces are per-display or span displays, so it changes the very meaning of workspace ownership. A WM must either require one mode or implement two different ownership models; pretending it is a small preference is broken.

### 6. Parking windows offscreen is not equivalent to hiding them

AeroSpace #171/#413/#238 and rift #602 all converge on this. If inactive windows are placed just beyond a display edge, neighboring display geometry can make them visible, interactive, or owned by the wrong display. rift #602 is especially clear: a scrolling column placed just past the right edge landed inside the adjacent display’s global rectangle and was reassigned to that display’s workspace. AeroSpace #413 shows the inverse problem: choosing a “safe” corner requires reasoning about neighboring monitor overlap, and heuristic failure makes windows visible.

Linux comparison: dwm hides invisible clients by moving them to negative x (`dwm.c:1646`), but X11 coordinate ownership semantics differ and this evidence should not be applied blindly to macOS. On macOS, actual hiding/minimization or alpha/occlusion may be safer than geometric parking [inference].

### 7. Mirroring and identical hardware are second-class edge cases

yabai #602 shows mirroring was not a first-class supported configuration. AeroSpace #506 includes a mirrored built-in display in a crash setup. FlashSpace #204 shows identical monitor names can defeat assignment. Linux managers also vary widely: i3 collapses same-origin clones, qtile aliases same-position outputs, xmonad removes duplicate/contained rectangles, bspwm only optionally merges overlaps, and Hyprland explicitly models mirrors. A serious WM needs an explicit mirror semantics decision.

### 8. Floating windows need a policy distinct from tiled windows

The Linux/Windows implementations diverge: i3/xmonad/bspwm scale proportionally, Hyprland translates by monitor origin, qtile preserves top-left offset, GlazeWM recenters if necessary, spectrwm translates by region delta, and stumpwm float groups mostly ignore head lifecycle. macOS bugs show why this matters: floating windows can end up offscreen, jump displays, or be used by applications as hidden 1x1 proxy windows. There is no universally correct policy, but “do nothing” is definitely a policy—and often a bad one.

## Design recommendations for a new macOS window manager

1. **Model logical displays separately from macOS Spaces.** A physical display object should have stable hardware identity, current frame, scale, main-display flag, and a list of current Space IDs. Never use Space ID as display identity.
2. **Debounce display reconstruction.** Collapse display add/remove/parameter notifications over a short window, then diff final state. Keep the old mapping as a tombstone for seconds, not milliseconds.
3. **Do not apply empty display sets immediately.** If all displays vanish, retain the last non-empty model unless the empty state persists and multiple APIs agree.
4. **Record pre-transition desired layout.** Include workspace identity, owning display hardware ID, tiled tree, floating geometry relative to display, fullscreen state, and z/focus where available.
5. **Separate user intent from observed OS state.** macOS moves windows during sleep. Current position after wake is evidence, not truth.
6. **Use proportional plus clamped floating restoration.** Store center fractions and size fractions or logical dimensions. Clamp to visible bounds. This combines the better parts of i3/xmonad and GlazeWM.
7. **Never park offscreen into global coordinates without checking all displays.** If a point is outside display A but inside display B, it is not offscreen. Prefer hiding windows or workspaces through supported visibility mechanisms.
8. **Require or explicitly emulate `Displays have separate Spaces`.** If supporting both modes, write separate ownership logic and tests. Do not bolt one onto the other.
9. **Treat mirroring as a first-class layout mode.** Decide whether mirrors share one logical workspace surface or are independent views. Exclude mirror slaves from workspace ownership, as Hyprland does.
10. **Build regression tests around event order, not final state only.** Include remove-before-add, add-before-remove, empty CoreGraphics list, duplicate display names, new Space IDs, scaling changes, clamshell transitions, and adjacent-display overlap.

## Limits of this research

- This was source and issue inspection only. I did not run the window managers or reproduce the bugs locally.
- GitHub issue states are snapshots as of 2026-12-29.
- Some issues were closed as duplicates, not planned, or “should be fixed,” so closure does not prove the user-visible behavior is fixed.
- Claims marked `[inference]` are reasoned from code structure rather than directly stated by comments or documentation.