# How macOS window managers handle display connect/disconnect/rearrange/sleep

Audit of 12 managers in work. Every claim has file:line evidence.
"Inference" marks conclusions drawn from absence of code rather than explicit statements.

---

## 1. AeroSpace (Swift)

### Q1 — Detecting display changes
AeroSpace registers **no** display-change notification at all. No `CGDisplayRegisterReconfigurationCallback`,
no `NSApplication.didChangeScreenParametersNotification` anywhere in `Sources/` (searched:
`ScreenParameters`, `ReconfigurationCallback`, `NSDisplay`, `didWake` — zero hits outside tests).
It reacts only to `NSWorkspace` app/space notifications and AX events
(`Sources/AppBundle/GlobalObserver.swift:59-67`: observers for didLaunch/didActivate/didHide/didUnhide/activeSpaceDidChange/didTerminate),
each scheduling a full `refreshSession`. Because every refresh re-reads `NSScreen.screens`
(`Sources/AppBundle/model/MonitorInfo.swift:110`), display changes are picked up lazily the next time
*any* event fires. No debounce specific to displays; only the config-file watcher debounces at 200 ms
(`Sources/AppBundle/config/ConfigFileWatcher.swift:29`).
`mainMonitorInfo` has a defensive fallback "If main screen can't be found (e.g., during display reconfiguration),
return screens.first or testMonitor to avoid crash" (`Sources/AppBundle/model/MonitorInfo.swift:96-100`).

### Q2 — Display identity
Identity is **positional and nominal only**: 1-based index into `NSScreen.screens` (`monitorAppKitNsScreenScreensId`),
`screen.localizedName`, and `isMain` detected by `frame.minX == 0 && frame.minY == 0`
(`Sources/AppBundle/model/MonitorInfo.swift:83-85`). No UUID/serial anywhere.
`workspace-to-monitor-force-assignment` patterns are `main`, `secondary`, left-to-right sequence number,
or a **regex on the display name** (`docs/guide.adoc` ~line 751-780). Two identical monitors are
indistinguishable except by position index.

### Q3 — Disconnect/reconnect of workspaces
Workspaces are bound to monitors dynamically per refresh; there is no persistent display identity, so
"the same monitor" after reconnect is only recovered if the user configured a `main`/`secondary`/name
regex assignment that matches again. No explicit disconnect logic exists — inference: the next
refreshSession just relayouts everything against whatever `NSScreen.screens` now returns.

### Q4 — Parked windows across display changes
Key design: saved frames are **proportional, not absolute**. Before parking, AeroSpace stores
`prevUnhiddenProportionalPositionInsideWorkspaceRect` = position within the monitor rect as x/y fractions
(`Sources/AppBundle/tree/MacWindow.swift:146-154`:
`prevUnhiddenProportionalPositionInsideWorkspaceRect = Point(x: absolutePoint.x / monitorRect.width, y: absolutePoint.y / monitorRect.height)`).
On unhide, floating windows are re-placed proportionally into the *current* workspace monitor rect and
clamped (`Sources/AppBundle/tree/MacWindow.swift:184-196`). Tiling windows are just re-laid-out.
Consequence: resolution changes and monitor rearrangements are survived gracefully — but precision is lost
and the restore is relative to whatever monitor the workspace is now on.
Zoom workaround: the 1-px reveal is dropped for Zoom because "Zoom will jump off if you do one pixel offset"
(`Sources/AppBundle/tree/MacWindow.swift:161-168`, references issue #527).

### Q5 — Parking corner choice
Per-monitor corner choice by overlap scoring (`Sources/AppBundle/layout/refresh.swift:158-190`):
for each monitor it probes bottom-left and bottom-right corners with three sample points each
(two near-edge, one exactly at the corner with weight `important = 10`) and picks the corner whose
points are inside the *fewest other monitors*. Hide position: `visibleRect.bottomRightCorner - Point(x: 1, y: 1)`
(i.e. window's top-left is placed so exactly 1x1 px remains visible). The docs demand users arrange
monitors so "every monitor has free space in the bottom right or left corner" with bad/good arrangement
diagrams (`docs/guide.adoc`, "Proper monitor arrangement"); failure means hidden-window parts peek onto
other monitors. No private API or app-hiding fallback.

### Q6 — Mirroring
Nothing found. Search terms: `mirror`, `CGDisplayIsMirrored`, `CGDisplayMirrorsDisplay` in Sources/ — zero hits.

### Q7 — macOS settings
`docs/guide.adoc` "A note on 'Displays have separate Spaces'": recommends **disabling** it; with it enabled,
"wrong window may receive focus in multi-monitor setup (#101)", "#247", "#333 performance", "#289 focus switches back".
Workspaces are designed for a single macOS Space per display. `NSScreen.screensHaveSeparateSpaces` is read in
`Sources/AppBundle/tree/MacApp.swift:153` and reported in `commonUtil.swift:37`.

### Q8 — Zero displays / sleep
Nothing explicit. Inference: `NSScreen.screens` empty falls back to `testMonitorInfo` (a fake 1920x1080
monitor, `MonitorInfo.swift:87-96`), so the engine never sees zero monitors; state is kept implicitly.

### Q9 — Display bugs on record
Issue #527 (Zoom jumping when parked at 1 px) quoted in code. Issue #1519 on floating-window sizing
after unhide (`MacWindow.swift` todo). Guide documents arrangement-dependent sliver visibility.

---

## 2. yabai (C/ObjC)

### Q1 — Detection
`CGDisplayRegisterReconfigurationCallback` (`src/display_manager.c:508`). The callback maps flags to event-loop
events: `kCGDisplayAddFlag`->DISPLAY_ADDED, Remove->DISPLAY_REMOVED, Moved->DISPLAY_MOVED,
DesktopShapeChanged->DISPLAY_RESIZED (`src/display.c:6-17`). No debounce and no stability waiting:
events post directly to the event loop; each handler acts immediately. No delays anywhere in this path.

### Q2 — Identity
`CGDirectDisplayID` internally, plus UUID through `CGDisplayCreateUUIDFromDisplayID` / reverse
`CGDisplayGetDisplayIDFromUUID` (`src/display.c:101-119`), exposed in display queries since the changelog
entry "New attribute uuid returned through display queries [#346]" (`CHANGELOG.md:674`). SkyLight private
APIs key managed spaces by **display UUID string** throughout (`src/osax/payload.m` uses
`SLSCopyManagedDisplayForSpace`, `spacesForDisplay:`). Arrangement index config:
`display_arrangement_order` (`CHANGELOG.md:203`). Identical-monitor handling: nothing found
(searched `duplicate`, `identical`, `same model`).

### Q3 — Disconnect/reconnect
DISPLAY_ADDED: `space_manager_handle_display_add` re-matches existing views to the new display's spaces
by comparing the **space UUID** (`SLSSpaceCopyName`) — when a space with the same UUID reappears, the view
(layout state) is re-keyed to the new space id and its label preserved (`src/space_manager.c:1154-1198`).
Then `window_manager_handle_display_add_and_remove` re-scans windows on the first user space and refreshes
or invalidates views (`src/window_manager.c:2686-2714`).
DISPLAY_REMOVED: drops display labels and runs the same add/remove handler against the **main display**
(`src/event_loop.c`, `DISPLAY_REMOVED` handler). Windows of the vanished display are whatever macOS does
with them — yabai rescans the surviving spaces rather than tracking per-display windows itself.
DISPLAY_MOVED: `space_manager_mark_spaces_invalid` (all). DISPLAY_RESIZED: invalidates that display's spaces only.

### Q4 — Parked/hidden windows
yabai tiles natively on macOS Spaces; it doesn't park windows in corners as a workspace mechanism,
so N/A. Changelog: "Don't draw borders for minimized or hidden windows when a display is (dis)connected [#250]"
(`CHANGELOG.md:712`) — borders on hidden windows across display churn were a real bug.

### Q5 — Corner/arrangement workarounds
N/A (native spaces). Window animation uses `CVDisplayLink` matched to monitor refresh (`CHANGELOG.md:270`).

### Q6 — Mirroring
Nothing found beyond flag bits. Search: `mirror` in src/ and doc/ — only space-mirroring layout
(`space_manager_mirror_space` mirrors the *split axis*, unrelated).

### Q7 — Settings
README.md:53-67: "Displays have separate Spaces" **must be enabled**; "Automatically rearrange Spaces based on
most recent use" should be disabled; "Show Items On Desktop" should be enabled and "Click wallpaper to reveal
Desktop" set to "Only in Stage Manager" for reliable display/space focus commands.

### Q8 — Sleep/clamshell/zero
No explicit handlers. Changelog evidence of pain: "Properly preserve layout of spaces belonging to 4k and 5k
displays after waking from sleep [#259]" (`CHANGELOG.md:679`) — resolution-dependent layout loss after sleep.
"Prevent the last user-space from being destroyed or moved to another display, because macOS does not
actually support this [#182]" (`CHANGELOG.md:714`).

### Q9 — Bugs on record
- Windows snap back when moved between displays in mission control: #820, twice fixed (`CHANGELOG.md:436,455`).
- Window invisible after cross-display mouse move: #506 (`CHANGELOG.md:596`).
- Freeze focusing inactive space on inactive display: #1309 (`CHANGELOG.md:434`).
- Regression moving windows to wrong space of inactive display: #1053 (`CHANGELOG.md:406`).
- 4k/5k layout loss after sleep: #259 (`CHANGELOG.md:679`).

---

## 3. yashiki (Rust) — richest reconnect logic after rift

### Q1 — Detection
Both channels: `CGDisplayRegisterReconfigurationCallback` **and** `NSApplicationDidChangeScreenParameters`,
unified into one enum `DisplayChangeSignal` (`yashiki/src/macos/display.rs:36-49`). The pre-change callback is
explicitly dropped: "Handling the pre-change notification would retile against stale geometry"
(`display.rs:61-64`). Delivery is through a `CFRunLoopSource` woken on the main runloop
(`display.rs:79-86`). Coalescing: the handler drains the channel and reconciles **once**:
"Drain the queue and reconcile once rather than repeating it per signal" (`yashiki/src/app.rs:894-913`),
plus a second dedup layer: if the configuration read from the OS equals the one held, return `None` —
"emitting events or retiling here would move every window and wake every subscriber for nothing"
(`app.rs:918-928`). No time-based debounce: coalescing is purely structural (drain + compare).

### Q2 — Identity
`CGDirectDisplayID` (`yashiki/src/macos/display.rs:15`). Display UUID used only for the Spaces layer
(`yashiki/src/macos/space.rs:137` display_uuid). Identical monitors: nothing found.

### Q3 — Disconnect/reconnect (the model answer)
`yashiki/src/core/state/display.rs:29-200` — two explicitly ordered branches:
- Comment lines 15-25: "On reconnect: must sync first to create Display entries, then restore saved state.
  On disconnect: must save state before removing displays."
- **Disconnect**: windows on removed displays become orphans — `window.orphaned_from = Some(window.display_id)`
and are reassigned to the fallback (main) display (disconnect branch, ~lines 140-165);
`focused_display` is reassigned; `visible_tags` per display are saved into `state.saved_display_tags` before removal.
- **Reconnect**: saved `visible_tags` restored ("Restoring visible_tags for display");
orphaned windows are moved back to their original display when it returns
("Restoring orphaned window {} to original display"), guarded by `added_ids.contains(&original_display_id)`;
orphans whose display never returns keep `orphaned_from` for future restoration.
- Retile list covers **all** displays because "Existing displays may have shifted coordinates during the
disconnection period" (reconnect branch comment) and "the surviving displays may have shifted coordinates
when a neighbour was removed" (disconnect branch comment).
- Test coverage: `mod.rs:3136` "Simulates sleep/wake: display removed then quickly re-added".

### Q4 — Hidden windows
Tags-based virtual workspaces; hidden windows are moved offscreen with exactly 1 px visible:
`compute_hide_position_for_display` (`yashiki/src/core/state/layout.rs:290-330`) tries all four corners,
scoring them unsafe if an adjacent display exists in that direction
("Position is calculated so that 1px of window remains visible at the corner").
`window.saved_frame` stores the frame **in absolute coordinates** before hiding
(`layout.rs:270`: `window.saved_frame = Some(window.frame)`); restore writes the same rect back.
When a hidden window is sent to another display, `saved_frame` is rebased to the target display origin
(`state/display.rs` send_to_output: "If window was already hidden, update saved_frame to target display
position so that when it becomes visible, it appears on the correct display") — i.e. saved frames are
absolute and must be actively rebased on any display topology change, unlike AeroSpace's proportional scheme.

### Q5 — Corner choice
Adjacency-aware corner picking per display (see Q4). No private API, no app hiding. Adjacency is tested per
direction (`has_right_adjacent_display` etc.), a refinement over AeroSpace's 3-point scoring.

### Q6 — Mirroring
Nothing found (search: `mirror` in yashiki/src — only "mirrors WindowID" comment, unrelated).

### Q7 — Settings
Spaces layer handles both modes: `"Main" means all displays share one set of Spaces
('Displays have separate Spaces' is off)"` (`yashiki/src/macos/space.rs:174`). No user-facing warnings found
in docs/ or README (searched `stage manager`, `separate spaces`, `rearrange`).

### Q8 — Sleep/zero displays
Sleep handled as remove+re-add (test at `mod.rs:3136-3152`). Zero displays: the disconnect branch has an
explicit "No fallback display available" bail that does nothing but report removals (`display.rs`).

### Q9 — Bugs on record
Nothing found in docs/changelog (searched `lost`, `stuck`, `shuffled` in docs/ — no changelog exists).

---

## 4. rift (Rust; fork of glide, heavily extended)

### Q1 — Detection (the most elaborate of all 12)
`CGDisplayRegisterReconfigurationCallback` (`src/actor/notification_center.rs:126-131`) forwarding
`DisplayReconfigured{display_id, flags}` to the spaces actor (`notification_center.rs:287-304`), plus
`NSWorkspaceActiveDisplayDidChangeNotification` and `NSApplicationDidChangeScreenParametersNotification`
mapped to `ActiveDisplayChanged` / `ScreenRefreshRequested` (`notification_center.rs:152-157`); dock and
menubar pref changes also trigger `ScreenRefreshRequested` (`notification_center.rs` recvDockPrefChanged).
Sleep/wake/lock: `recvWakeEvent` -> `SystemDidWake`, `recvSleepEvent` -> `SystemWillSleep`, session resign/active
and screen lock/unlock distributed notifications (`notification_center.rs` handle_session_event).

**Stability model** (`src/actor/spaces.rs`): the file header is the best single explanation in any repo:
"Sleep, display churn, and lock/login transitions retain the last accepted snapshot until a fresh coherent
sample settles… When the system finally stabilizes, this actor forwards a single coherent snapshot" (lines 1-17).
Concrete numbers: `REFRESH_DEFAULT_DELAY_NS = 100 ms`, space-switch 50 ms, retry 100 ms, max 10 retries,
recovery delay 1 s (`spaces.rs:39-43`); "Recovery needs two matching physical/Space samples and a quiet
WindowServer": `DISPLAY_STABLE_REQUIRED_HITS = 2` (`spaces.rs:46`). Churn begins only for topology-relevant
flags — ADD/REMOVE/MOVED/SET_MAIN/SET_MODE/ENABLED/DISABLED/**MIRROR/UNMIRROR**/DESKTOP_SHAPE_CHANGED —
with a comment that ordinary space switches emit callbacks on a single display and must *not* start churn
(`spaces.rs` should_begin_display_churn). Topology comparison normalizes by sorting on `display_uuid`
because "Enumeration order alone is irrelevant; physical identity, scale and geometry are not"
(observe_stable_topology). A `TopologyGuard` revision counter prevents the reactor accepting stale snapshots
(`spaces.rs:48-57`).

### Q2 — Identity
`ScreenInfo` carries `id` (CGDirectDisplayID), `display_uuid` (CGDisplayCreateUUIDFromDisplayID),
`backing_scale`, `is_builtin`, `name` (`src/sys/screen.rs:61-73`). Screens can be looked up by uuid or name
(`screen.rs:103-108`). Sorting for stability comparison is by uuid. Identical-monitor dedup: nothing found
beyond uuid-keyed maps (inference: identical monitors have distinct CG uuids so the problem doesn't arise).

### Q3/Q4 — Disconnect and parked windows
Rift parks inactive-workspace windows offscreen with `REVEAL_PX = 1.0` point visible
(`src/model/hidden_window_placement.rs:99`), corners chosen by adjacency:
`ScrollingDisplayBounds::for_screen` checks every other display for horizontal overlap and marks `left`/`right`
edges occupied; edges facing another display keep the window fully contained, free edges allow the 1-point
reveal (lines 21-46, 88-96). `VISIBLE_THRESHOLD_PX = 3.0` distinguishes parked from visible.
Unique trick: **opaque covers** — `src/actor/reactor/parking_occluders.rs` uses ScreenCapture-based
`CoverPainter`/`OpaqueCover` to paint over the 1-px slivers so they are invisible even where the corner
abuts another display (cover frames computed per corner in `cover_frame`, lines 26-41). Parking state is
keyed per `(ScreenId, SpaceId)` and retired when either disappears (`retire`, lines 57-66).
On churn, the spaces actor *retains the last accepted snapshot* — workspaces are not remapped until a
coherent sample arrives, specifically to prevent "all windows reset to workspace 1" (header lines 13-17).

### Q5 — macOS relocations
`pre_resize_origin` (hidden_window_placement.rs:53-86) is explicit defensive geometry for macOS clamping:
when moving a window across a screen boundary it first places the origin inside the screen so macOS
doesn't clamp/resize the window mid-write.

### Q6 — Mirroring
MIRROR and UNMIRROR flags trigger churn (`src/sys/skylight.rs:286-287`, spaces.rs flag set). Also window
flags `NO_MIRROR_REFLECTION` exist in the SkyLight bindings (`skylight.rs:97`).

### Q7 — Settings
README.md:45: "works with 'Displays have separate Spaces' enabled (unlike all other major WMs)".

### Q8 — Sleep/zero
Full lifecycle: SystemWillSleep/SystemDidWake, screen lock/unlock, session resign — all quarantine snapshots
(`spaces.rs`, `lifecycle_quarantined` gate on refresh processing).

### Q9 — Bugs
The spaces.rs header itself documents the "windows reset to workspace 1" failure mode. Tests
`src/actor/spaces/tests.rs` include many DisplayReconfigured scenarios (lines 172-536).

---

## 5. glide (Rust; rift's upstream)

### Q1 — Detection
**Only** `NSApplicationDidChangeScreenParametersNotification` — no CG reconfiguration callback anywhere
(searched; zero hits). On receipt it snapshots NSScreens on the main thread and sends
`ScreenParametersChanged` (`src/actor/notification_center.rs:76-85`).
Stability: if NSScreen count != CG display count — "This occasionally happens when unlocking (#16)" —
the update is **dropped** and retried at 100/250/500 ms
(`src/sys/screen.rs` update_screen_config warn; `src/actor/window_server.rs` schedule_screen_config_retry
RETRY_DELAYS). After 3 failed attempts: "Giving up on inconsistent screen configuration" and the counter resets.
Dedup: "The system has been observed to send long runs of this notification with no actual change; drop them
here" — compares full ScreenConfig including *visible window ordering* because restacking is itself a cue
(`window_server.rs` handle_screen_parameters).

### Q2 — Identity
CGDirectDisplayID keyed, UUID per display via `uuid_for_rect` (`src/sys/screen.rs` ScreenCache.uuids).
Main screen forced first, detected by `bounds.origin == CGPoint::ZERO` (screen.rs update_screen_config).

### Q3 — Disconnect
Workspaces are per-native-space; `ScreenParametersChanged` flows window_server -> space_manager -> reactor
with frames/spaces/scale factors (`src/actor/space_manager.rs:147-167`). No orphan tracking — inference:
windows are managed on whatever space macOS puts them; layouts are per-space and simply re-render.

### Q7 — Settings
README.md:37: requires "Displays have separate Spaces" to be **on** (CHANGELOG.md:232 documents it).

### Q8/Q9
Unlock bug #16 quoted above; "Integrate with mission control… Glide now updates its layouts correctly after
using Mission Control to rearrange windows between spaces" (CHANGELOG.md:339). Portrait/landscape adaptation
(CHANGELOG.md:136,148-149) — layout responds to display rotation/aspect.

### Q6 — Mirroring: nothing found. Q5: N/A (native spaces).

---

## 6. paneru (Rust)

### Q1 — Detection
`CGDisplayRegisterReconfigurationCallback` (`src/platform/display.rs:59`), mapped to DisplayAdded/Removed/
Moved/Resized/Configured events (`display.rs:110-127`), with fallback: "Changes to the main display, mode or
mirroring also need a full scan, even when macOS does not send an add/remove/move flag" (display.rs:123-126).
Also listens for `didChangeScreenParameters` (`src/platform/workspace.rs:201,377`), SystemWoke and ScreenUnlocked.
**Debounce/settle**: any of these events arms `DISPLAY_SETTLE_DELAY = 350 ms` (`src/ecs/display.rs:42`);
when it fires, it reconciles and then schedules a **second verification pass** at `DISPLAY_VERIFY_DELAY = 1 s`
because "A begin-configuration callback can precede the final macOS space assignment even after a quiet period"
(`display.rs` comment in reconcile tail). If the OS display list is empty or incomplete (any display with no
spaces), reconciliation is deferred through `DISPLAY_RETRY_DELAYS` (4 entries) — "macOS may report an empty or
incomplete display list during reconfiguration; applying that transient list would orphan every workspace"
(`display.rs` reconcile_displays header) — and if still empty after retries: "keeping current layout until a
display returns" (`defer_incomplete_scan`, lines 190-206).

### Q2 — Identity
CGDirectDisplayID everywhere (`src/ecs/display.rs` HashMaps keyed by it). Nothing on identical monitors.

### Q3 — Disconnect/reconnect
`remove_display`/`add_display`/`move_display` reconcile ECS state; surviving displays "refresh their bounds
(resolution or menubar may have changed) and re-home any workspaces that drifted" (`display.rs:448-449`).
`migrate_moved_windows_across_displays_inner`: "Windows that macOS moved to a display's space are grouped by
their previous virtual workspace strip and placed together into a strip on that display (populating its empty
first workspace, or appending new virtual workspaces if multiple source workspaces moved)" — i.e. paneru
reconstructs workspace grouping after macOS scatters windows, using the grouping as evidence.

### Q4/Q5 — Parking
Paneru is a scrolling WM that hides windows horizontally off-screen. README: "when macOS notices a window being
moved too far off-screen it will relocate it to a different display - which confuses Paneru! The solution is to
change the spatial arrangement of your additional display - instead of having it to the left or right, move it
above or below your main display" (README.md:104-114) with a link to AeroSpace's arrangement guide.
And: "Because macOS will forcibly relocate windows that are moved fully off-screen, Paneru keeps a thin sliver
of each off-screen window visible at the screen edge. The `sliver_width` and `sliver_height` options control the
size of this sliver. This is a workaround for a macOS limitation, not a design choice." (README.md:117-122).
A `horizontal_mouse_warp` option makes vertical arrangements feel horizontal.

### Q6 — Mirroring
Mirror/mode changes funnel into DisplayConfigured full scan (display.rs:123) — no dedicated handling.

### Q7 — Settings
README.md: "Displays have separate spaces … should be enabled" (line ~95). macOS 27.3 note: `WindowManager`
restricts bridged space operations for third-party binaries; paneru detects and disables `desktop_*` mutations.

### Q8 — Sleep
SystemWoke/ScreenUnlocked are first-class settle triggers (display.rs:372-373).

---

## 7. OmniWM (Swift)

### Q1 — Detection
`NSApplication.didChangeScreenParametersNotification` + private `_NSScreenDidChangeSafeApertureNotification` +
distributed `com.apple.MenuBarHidingDidChange` (`Sources/OmniWM/Core/Monitor/DisplayConfigurationObserver.swift:33-47`).
**Debounce 100 ms** (`debounceInterval = 100_000_000` ns, line 23; task-cancel-and-reschedule pattern, lines 56-64).
After sampling: no-change samples are dropped and even reported via `onSampleWithoutChange` (lines 66-72).
`Monitor.isUsableConfiguration` guards against transient configs (line 67).
Diffs produce connected/disconnected/reconfigured events per monitor (lines 74-99).

### Q2 — Identity (best-in-class with komorebi)
`Monitor.ID` is the CGDirectDisplayID, but persistent matching uses `OutputId` = displayUUID + displayId + name
(`Sources/OmniWM/Core/Monitor/OutputId.swift`). Resolution order: exact UUID -> displayID+name -> name-only.
UUIDs canonicalized through `UUID(uuidString:)` round-trip (`Monitor.swift` DisplayUUID.canonical).
**Identical monitors**: `discardingAmbiguousDisplayUUIDs` — when two connected monitors report the *same* UUID,
the UUID is discarded for all of them and the system falls back to displayId+name
(`Monitor.swift:183-200`), recording a `duplicateDisplayUUID` fallback metric.
`MonitorRestoreKey` matches by UUID, else displayId+name+anchorPoint+frameSize, and the restore matcher
scores candidates by name penalty and geometry delta (`MonitorRestoreAssignments.swift`) — a full
assignment-optimization pass for reconnecting multiple displays.

### Q3 — Workspaces on disconnect
Workspace-restore snapshots: workspace assignments are remembered per monitor key and re-matched on reconnect
(MonitorRestoreAssignments.swift, WorkspaceRestoreSnapshot). Display-arrangement helpers even **offer to fix the
user's macOS arrangement** (`AppDelegate+DisplayArrangement.swift`, DisplayArrangementNoticeController).

### Q4/Q5 — Parking
Uses a niri-style scrolling layout with offscreen strips; `DisplayStaircase.swift`, `DisplayPositioning.swift`
handle arrangement geometry. (Detail beyond scope of the scan time — marked partial.)
Mirroring: the arrangement UI refuses with "Not possible while your displays mirror each other."
(`Sources/OmniWM/UI/DisplayArrangementSection.swift:53`) — the only explicit mirror UX found anywhere.

### Q6 — Mirroring: see above (explicitly detected and blocked in arrangement UI).

### Q8 — Sleep: `Sources/OmniWM/Core/Sleep/SleepPreventionManager.swift` exists (sleep prevention, not just reaction).

---

## 8. FlashSpace (Swift) — different model: hide whole apps, not windows

### Q1 — Detection
`NSApplication.didChangeScreenParametersNotification` -> **wipes all active-workspace state**
(`FlashSpace/Features/Workspaces/WorkspaceManager.swift` observe(): sets `activeWorkspace = [:]`,
`mostRecentWorkspace = [:]`, `activeWorkspaceDetails = nil`). No debounce, no stability check.
Separate hide pipeline debounced at 0.2 s (`hideAgainSubject.debounce(for: 0.2)`).

### Q2 — Identity
**`localizedName` only**. `DisplayName = String`; `NSScreen.isConnected(display)` =
`NSScreen.screens.contains { $0.localizedName == display }` (`FlashSpace/Extensions/NSScreen.swift:23-25`).
Two identical monitors are literally indistinguishable — a known weakness of this design.
Mitigation for disconnects: user-configured `alternativeDisplays` mapping
("source=target;…") resolving to a fallback display when the assigned one is missing
(`FlashSpace/Features/Displays/DisplayManager.swift` resolveDisplay).

### Q3 — Disconnect
On disconnect the workspace's display assignment falls back through alternativeDisplays or `.current`.
Since state is wiped on any screen change, activation re-resolves lazily.
No windows are moved or restored — macOS does everything.

### Q4/Q5 — Parking model
None. FlashSpace **hides entire applications** with macOS `NSRunningApplication.hide()`
(`WorkspaceManager.swift` hideApps, lines 198-218) rather than moving windows offscreen —
no 1-px corners, no arrangement constraints, no macOS relocation fights. Cost: coarse granularity
(all windows of an app hide together) and apps can unhide themselves.
Window positions are not saved at all — restoring a workspace just unhides apps wherever macOS left them.
Also: apps hidden manually by the user are respected (`appsHiddenManually`).

### Q6 — Mirroring: nothing found (search `mirror` in FlashSpace/Features).
### Q7 — README: requires "Displays have separate Spaces" enabled; one macOS space per display (README.md:18,43).
### Q8/Q9 — nothing found (searched `sleep`, `clamshell`, `disconnect` in docs).

---

## 9. komorebi-for-mac (Rust; port of Windows komorebi)

### Q1 — Detection
`CGDisplayRegisterReconfigurationCallback` (`komorebi/src/display_reconfiguration_listener.rs:70-85`).
Only two flags acted on: DesktopShapeChanged->`Resize`, Add/Remove->`DisplayConnectionChange`
(lines 14-34). Moved/Enabled/Disabled/Mirror flags are present but **commented out** (lines 36-66) —
inference: they caused noise or double-processing. No debounce; the channel is bounded(20) and
drops when full ("channel is full; dropping notification", monitor_reconciliator.rs:62-66).
All heavy work runs on the main dispatch queue.

### Q2 — Identity (unique approach)
**Display serial number** via `CGDisplaySerialNumber`, cross-referenced with IOKit EDID data
(`komorebi/src/macos_api.rs` latest_monitor_information; `komorebi/src/ioreg.rs` parses manufacturer,
product, serial, manufacture week/year). Explicit rationale: "Display ids change when a display is
reconnected, the serial number does not" (`macos_api.rs:187`). Network-attached displays (Sidecar/iPad)
get special "total hackery" treatment (macos_api.rs:230). A `"PLACEHOLDER"` serial exists for unknown
displays (macos_api.rs:128-141). `DISPLAY_INDEX_PREFERENCES` let users pin a preferred serial id.
Two identical monitors: same model, but serial numbers differ per unit — the one scheme that truly
survives identical twins, *if* the monitor reports a real serial (many don't — inference).

### Q3 — Disconnect/reconnect/clamshell
`monitor_reconciliator.rs` handle_notifications: on connection change it rebuilds `attached_devices` and:
- If count unchanged but membership differs — **clamshell case**, explicitly: "closing a laptop lid with an
external display connected swaps one display for another. Hand the unplugged monitor's workspaces to the
display that took its place" (lines ~147-153) — monitor objects are re-keyed in place and workspaces survive.
- If displays were removed: walk every workspace/container/window of the removed monitors (windows collected
into `windows_to_remove`); commented-out Windows legacy code about minimizing the focused window remains
("TODO: Do we need this on macOS?").
- Empty scan: "no devices found, skipping reconciliation to avoid breaking state" — zero displays is a no-op.
- Resize notifications update work areas and reflow only (`update_monitor_work_areas`).

### Q4/Q5 — N/A (native tiling on spaces; no corner parking found).

### Q6 — Mirroring: flag handling present but commented out (see Q1).

---

## 10. Amethyst (Swift)

### Q1 — Detection
`NSApplication.didChangeScreenParametersNotification` -> `screens.updateScreens` (`Amethyst/Managers/WindowManager.swift:106,216-218`).
No debounce, no stability logic, no CG callback. Every change triggers full screen rebuild + reflow-all
(`Screens.swift:97-98` updateSpaces + markAllScreensForReflow).

### Q2 — Identity
`screenID()` — the CGDirectDisplayID-as-string ("NSScreenNumber") (`Amethyst/Model/Screen.swift:47,146`).
ScreenManager objects cached by screenID (`Screens.swift:80-90`), so a reconnect that hands out a new id
creates a fresh ScreenManager — layouts for the old id linger in the cache but the screen's state is cold.
Per-space layout state keyed by **space UUID** (`ScreenManager` `layoutsBySpaceUUID`, ScreenManager.swift)
which does survive in some cases. Nothing for identical monitors.

### Q3-Q5 — N/A mostly: Amethyst tiles on native spaces, no parking, no virtual workspaces. On disconnect,
inference: windows land wherever macOS puts them and get retiled on next reflow; nothing is preserved or restored.

### Q6/Q8/Q9 — nothing found (searched `mirror`, `sleep`, `clamshell`, `separate spaces` in README/docs — no hits).

---

## 11. tatami (Zig) — exceptional documentation

### Q1 — Detection
`CGDisplayRegisterReconfigurationCallback` registered in `src/macos/shell.zig:1802`. Callback just marks dirty:
"Reconfiguration arrives as a burst of callbacks; act once it has gone quiet" — `monitors_dirty_at_ms = now +
monitors_debounce_ms` where `monitors_debounce_ms = 250` (`shell.zig:27,1304-1306`).
Additional triggers for usable-area changes: `NSApplicationDidChangeScreenParametersNotification`,
`com.apple.dock.prefchanged`, `AppleInterfaceMenuBarHidingChangedNotification`, `com.apple.screenIsUnlocked`
(docs/DESIGN.md:86). AppKit lag compensation: "AppKit learns the new usable area of a display a moment after
the Dock says it moved" — `usable_recheck_ms = 1500` (shell.zig:37) schedules a second look.
Unlock: `unlock_settle_ms = 1000` — "macOS may have moved windows while the screen was locked; go over all
of them" (shell.zig:29-30, system_changed). DESIGN.md:85: "While it lasts macOS moves windows about by itself;
those reports are dropped and every frame is read once at the end."

### Q2 — Identity
UUID-hashed stable ids: "macOS numbers a display anew when it is plugged into another port or the graphics
card switches… so it is made from the display's UUID, which stays" — FNV hash of
`CGDisplayCreateUUIDFromDisplayID` bytes, collision-resolved by incrementing (`shell.zig:1214-1231`).
Plus reconnect heuristics: `displays_renumber` — "A display that is gone, while one that was not there has its
frame, is the same display under another id" — identity by identical frame when UUID matching fails
(`src/engine.zig` displays_renumber, ~line 793).
`docs/COMPLAINTS.md:22`: "Workspaces get lost when a monitor is unplugged | Workspaces remember their display
and return to it."

### Q3 — Disconnect/reconnect/sleep (engine.zig:723-790)
- Zero displays: "Every display is asleep. Keep all state; it comes back with the displays" — monitors_asleep
remembers the count; workspaces untouched.
- Reconnect: monitors keep the workspace they were showing when it's still theirs (display match);
`shown_remember`/`shown_restore` snapshot which workspace each display showed before the change so that
"the first displays there are show what a window manager before this one left showing".
- The focused window is force-kept visible: "Whatever happened to the displays, the window in use stays in view."
- After any change: every window off its target is re-sent — "Where macOS lets a window be depends on the
displays: a frame it refused before may be allowed now, so every window that is off its target is sent there
again, even to the same target" (`window.desired_valid = false`).

### Q6 — Mirroring
`CGDisplayMirrorsDisplay(id) != 0` -> skipped entirely: "A display that only repeats another one is no place
for windows of its own" (`shell.zig:1190`). DESIGN.md:85: "Mirrors are left out."

### Q5 — state file
Everything persisted to `/tmp/tatami-<uid>.state` "two seconds after the layout changed" — workspace->display
assignments survive restarts/crashes (DESIGN.md:90). On restart windows are matched by id+pid and no window in
view is sent a frame — zero visual disruption across restarts.

### Q7/Q9
Docs are the audit gold standard: COMPLAINTS.md maps user complaints (lost workspaces on unplug) to mechanisms.
`scenarios_*.zig` fuzz/hostile scenario simulators include "displays that are replugged and a Dock that moves"
(README.md:34).

---

## 12. spaceman (Rust)

### Q1 — Detection
**Polling**: a ~25 ms NSTimer tick drives the cycle; each tick snapshots displays with `macos::outputs()`
(`src/app/app_loop/automatic.rs:76,249`; dispatch.rs:220) and `note_outputs` diffs frame sets
(`src/app/displays.rs` — "When they differ from the last ones, every parked window is due a re-park").
No CG callback or screen-params notification found (searched `Reconfiguration`, `ScreenParameters`, `didChangeScreen`
— zero hits). Sleep is detected by `macos::displays_asleep() || is_screen_locked()` polling
(`automatic.rs:190`), and periodic AX snapshots are skipped while asleep (automatic.rs:380-381).
Display primitives: CGDisplayCreateUUIDFromDisplayID + CGDisplayIsBuiltin + CGDisplayIsAsleep + CGGetOnlineDisplayList
(`src/macos/displays.rs:15-22`).

### Q2 — Identity
UUID-string `id` per display, `DisplaySelector::{Main, Secondary, Preferred(uuid-or-name)}`
(`src/macos/displays.rs`). Docs: "prefer UUIDs over duplicate display names, and missing displays fall back to
`main` until reconnected" (docs/compatibility.md:89). Settings preserve unplugged UUID assignments under
"Disconnected displays" (docs/configuration.md:375).

### Q3/Q4 — Disconnect and parked windows (very thorough)
- `per_display_workspaces` mode: "unplugging an external display rehomes its windows onto the main display's
1-10" (docs/configuration.md:363-366). Missing displays "fall back to `main` and reclaim their workspace lane
on reconnect" (configuration.md:373-374).
- Parking: 1-pixel corner slice per window; "Parking checks every attached display's bounds (allowing at most
a 1-pixel corner slice on screen and ignoring empty gaps between staggered monitors) and re-parks hidden windows
before focus-follow runs whenever display topology changes" (compatibility.md:88-91).
- `lost` display frames are remembered: "A window still on one of them, and on no remaining display, was stranded
by the unplug, not hidden there by its app, so it still needs a recovery frame and a park write (#589)"
(`src/app/displays.rs:9-14`).
- After a change "a frame read back against a target applied before the change says nothing about what the app
accepts, so it must not freeze the tile as refused" — `clear_applied` on all frame state (displays.rs).
- "A learned minimum was measured against the display that is gone… the next layout learns the [new one]"
(displays.rs tail) — resolution-dependent learned state is invalidated on topology change.
- Recovery frames: recovery entries retry "until the window server drops the window or its app quits
(sleep/lid-close and the lock screen also [defer])" (docs/recovery.md:31-32).
- Anti-flap: apps that undo reparks get honored-after-N-strikes logic and can become `parking_exempt`
for the session (compatibility.md:60-66).
- Apps that reopen windows at the 1-pixel parking spot are "cascaded back onto the display first"
(configuration.md ~line 355).
- Auto-pause when only built-in display connected: `pause_on_builtin_display` (configuration.md:176-186) —
clamshell-adjacent UX decision.

### Q6 — Mirroring: nothing found (search `mirror` in src/, docs/ — no relevant hits).
### Q7 — Separate Spaces etc.: nothing found in docs (searched).

---

## Cross-cutting raw evidence index

| Mechanism | Where |
|---|---|
| CG reconfig callback | yabai display_manager.c:508, yashiki display.rs:100, rift notification_center.rs:126, paneru display.rs:59, komorebi-for-mac display_reconfiguration_listener.rs:70, tatami shell.zig:1802 |
| NSApplicationDidChangeScreenParameters only | glide notification_center.rs:76, Amethyst WindowManager.swift:106, OmniWM DisplayConfigurationObserver.swift:33, FlashSpace WorkspaceManager.swift observe() |
| Nothing / reactive only | AeroSpace (no display notification at all) |
| Polling | spaceman automatic.rs (~25 ms tick) |
| Debounce delays | paneru 350 ms + 1 s verify, tatami 250 ms + 1500 ms usable-recheck, OmniWM 100 ms, rift 100 ms default + 2-hit stability, glide retry 100/250/500 ms |
| UUID identity | yabai display.c:101, rift screen.rs:70, OmniWM OutputId, tatami FNV(uuid), spaceman displays.rs, glide uuid_for_rect |
| Serial identity | komorebi-for-mac macos_api.rs + ioreg.rs |
| Name-only identity | FlashSpace, AeroSpace (regex on localizedName) |
| Mirror handling | tatami skips mirrors; OmniWM blocks arrangement UI; rift churn flags; others nothing |
| 1-px parking | AeroSpace (1 px, except Zoom), yashiki (1 px, 4-corner adjacency), rift (REVEAL_PX=1.0 + opaque covers), paneru (sliver_width/height), spaceman (1-px corner slice) |
| App-hide instead of parking | FlashSpace |