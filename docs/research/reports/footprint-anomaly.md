> Report of a research agent from 2026-12-30, as it was written. [Footprint](../22-footprint.md) says what was checked.

# Anomaly research: spaceman, switchblade, strobe, rune, hex

Scope: read-only review of the clones in `a temporary folder` plus `cajon` for comparison. No builds, no running of cajon or any window tool. Line numbers are from the checkouts as of 2026-12-30.

Sources:
- spaceman: `spaceman`
- switchblade: `switchblade`
- strobe: `strobe`
- rune: `rune`
- hex: `hex`
- cajon: `cajon`

Labels below: **read** = in a source file; **measured** = number written by the project or by a tool; **reasoned** = my inference, marked [?!] where unverified.

---

## 1. Spaceman (the closest relative)

Spaceman is ~217k lines of Rust: a CLI binary `spaceman` and an AppKit/Rune host `spaceman-agent` (`agent/`, `Cargo.toml:120-140`, `app/Info.plist` CFBundleExecutable). It is a tiling WM with logical windows, much larger scope than cajon.

### How it notices windows

- **Per-application `AXObserver` on one dedicated thread**, not one thread per app. `src/macos/events.rs:152` spawns `spaceman-ax-events`; `EventRegistration::new` (`events.rs:600-650`) creates one `AXObserver` per PID and adds its run-loop source to that thread's `CFRunLoop`. Callbacks only set atomics (`EventInvalidation`, `events.rs:67-100`): `dirty`, `window_created`, `title_changed`, `frontmost_changed`, `sweep_requested`, `power_off`. Nothing does AX work in a callback.
- Subscribed notifications per app: `AXWindowCreated`, `AXFocusedWindowChanged` (`events.rs:635-650`). Per window: `AXUIElementDestroyed`, `AXMoved`, `AXResized`, `AXWindowMiniaturized`, `AXWindowDeminiaturized`, `AXTitleChanged` (`events.rs:686-694`). A new window subscribes its own six on creation (`events.rs:696-728`).
- **Coalescing**: title changes are folded into `dirty` at most once per 500 ms (`TITLE_REFRESH_INTERVAL`, `events.rs:50-53`, `take_dirty` `events.rs:95-110`). `AXWindowCreated` has a separate bit so creation bypasses the 50 ms activation settle (`perf/new-window-latency.md`; median 63 ms -> 13 ms measured by the repo's fake-backend benchmark).
- **NSWorkspace notifications** (`observe_workspace`, `events.rs:262-360`): didActivate, activeSpaceDidChange, screensDidWake, willPowerOff, didHide/didUnhide, didLaunch/didTerminate. Launch/terminate only set `sweep_requested` and write a byte to a non-blocking pipe (a `CFFileDescriptor` source on the AX thread) to re-read running apps. All blocks only touch atomics/pipe.
- **Sweep of running apps**: every 15 s (`SAFETY_SWEEP_INTERVAL`, `events.rs:45`) to catch processes that own windows without posting launch notifications (trampoline launches). `running_application_instances` (`events.rs:753-786`) uses `NSWorkspace.runningApplications` plus PIDs from one `CGWindowListCopyWindowInfo(OptionAll)` to find them.
- Observer registration failure backs off 500 ms doubling to 60 s (`events.rs:47-51`, `Retry::after` 437-450).
- **Main-thread loop**: a 25 ms repeating `NSTimer` in `NSRunLoopCommonModes` (`TICK_INTERVAL`, `src/app.rs:111`; `agent/src/host.rs:378-393`). A `CFRunLoopSource` fast-path wake (global hotkeys) jumps the 25 ms wait (`host.rs:40-80`, `src/hotkeys.rs`). The timer's tolerance is adaptive: 0 while restoring/exiting or interactive, 5 ms during recent activity or focus-follow, 12.5 ms idle (`src/app/app_loop/automatic.rs:316-377`).
- **Frontmost app**: not queried on every tick. `NSWorkspaceDidActivateApplicationNotification` sets a flag; a 2 s fallback re-check covers missed notifications (`FRONTMOST_FALLBACK_INTERVAL`, `src/app.rs:143`; `automatic.rs:11-16` explains a LaunchServices query every tick cost a synchronous XPC 40 times a second). The AX-thread loop also uses 0.1 s only when no wake pipe exists (`FALLBACK_POLL_SECONDS`, `events.rs:43`).
- **Fallback refresh** (eventless re-observation): 1 s while the user was active in the last 5 s, otherwise 5 s (`FALLBACK_REFRESH_INTERVAL` / `IDLE_FALLBACK_REFRESH_INTERVAL`, `src/app.rs:135-140`; `fallback_refresh_interval` 191-197). The repo's perf doc reports this as 12 fallback scans/min vs the original 240 (`perf/workspace-runtime.md`).

### How it notices displays

- `NSScreen::screens` for usable frames/names and `CGDisplayCreateUUIDFromDisplayID` for stable IDs (`src/macos/displays.rs:313-340`); `CGGetOnlineDisplayList` + `CGDisplayIsBuiltin` for built-in vs external topology (`displays.rs:388-400, 421-446`); `CGDisplayIsAsleep` for all-displays-asleep (`displays.rs:407-414`).
- Display changes arrive through `NSWorkspaceScreensDidWakeNotification` (`events.rs:300-306`, sets dirty) and `NSApplication.didChangeScreenParametersNotification` in the host. `DisplayOutputs` is computed lazily once per tick when needed (`automatic.rs:60, 75-78, 146, 252` — `tick_outputs: Option<DisplayOutputs>`).
- A 500 ms topology poll exists only when `pause_on_builtin_display` is enabled or auto-paused (`DISPLAY_TOPOLOGY_INTERVAL`, `app_loop/builtin_display.rs:14, 186-194`).

### Other window managers

- Only checked in onboarding: `agent/src/apps.rs:217-270` `conflicting_window_managers()` reads `NSWorkspace.runningApplications` (bundle IDs + executable name for yabai) and compares against a static list; `agent/src/onboarding/conflicts.rs:104`. There is no periodic process scan in the running agent. (Spaceman's README tells users to disable AeroSpace/yabai/Amethyst first.)

### Lock screen and Secure Input

- Lock: `is_screen_locked()` = frontmost bundle is `com.apple.loginwindow` **and** `CGSessionCopyCurrentDictionary` says `kCGSSessionOnConsole` false or `CGSSessionScreenIsLocked` true; fails closed when the dictionary is null (`src/macos.rs:360-401`). It is probed only when a fallback refresh is due (`automatic.rs:190`, once per fallback interval) and in parking (`src/app/parking.rs:442`). `observe_application` returns `Unavailable("screen is locked")` before touching AX (`src/macos/observe.rs:402-406`), and `frontmost_application` returns `None` when loginwindow is frontmost (`macos.rs:332-341`).
- Secure Input: `IsSecureEventInputEnabled()` costs ~3 ns and is read on every tick; the holder costs ~10 µs and is read only when Secure Input turns on (`src/macos/secure_input.rs:1-10, 57-66`; `input_supervisor/secure_input.rs:176-183`). Holder PID comes from IORegistry root `IOConsoleUsers` key `kCGSSessionSecureInputPID` (`secure_input.rs:84-118`), name from `proc_pidpath` + outermost `.app` (`secure_input.rs:120-145`), avoiding LaunchServices. Shortcuts that do not include ⌘/⌃ pause while held; the journal records begin/end/blocked episodes.

### What it polls and how often

- 25 ms NSTimer (40 Hz) always, with tolerance 0 / 5 / 12.5 ms as above (`app.rs:111`, `automatic.rs:316-377`). On each tick it checks hotkey health, swipe health (5 s), frontmost (flag or 2 s fallback), active Space change, mouse button state (CGEventSource), pointer only while mouse is down, hover, and the retile predicate (`automatic.rs:4-220`).
- AX event thread: blocks in `CFRunLoop` until wake pipe, next observer retry, or 15 s sweep (`events.rs:390-415`).
- Background retile: 1 s / 5 s fallback; AX creation bypasses settle; activation settle 50 ms; Space settle 700 ms; gesture settle 1500 ms; Mission Control recheck 250 ms, settle 350 ms; window opening settle 500 ms, recheck 40 ms (`src/app.rs:132-167`).
- Journal arrangement check: 1 s, one window-server list copy, reusing the latest cycle's AX observation (`src/app/journal.rs:12-16`).
- Built-in display topology: 500 ms only when that feature is on (`builtin_display.rs:14`).
- Focus reassert polling: 10 ms while waiting for an app to take focus after a cross-app switch, capped (`src/macos/apply/focus.rs:21, 138-160`).
- Updater: start delay 10 s, 1 h interval (15 min dev), 5 min retry backoff (`src/updater.rs:50-53`).

### CGWindowList / window-server calls per switch

- One cycle snapshot: `onscreen_windows_snapshot()` = one `CGWindowListCopyWindowInfo(OptionOnScreenOnly | ExcludeDesktopElements)` (`src/macos.rs:185`, `src/macos/ax.rs:80-101`). It keeps only pid/id/layer for layers 0 and 3, plus non-zero-layer logs.
- Per cycle: `cycle.rs:95` reads one full `window_server_frames()` (`OptionAll`) as `server_snapshot`, reused by all authoritative-frame checks in that cycle; `cycle.rs:310` reads one `onscreen_window_frames()` (`OptionOnScreenOnly`) after the AX snapshot. The benchmark test asserts `snapshot_count == 1` and `observed_apply_count == 1` per cycle (`src/app/tests/benchmarks.rs:5-12`; `perf/workspace-runtime.md`).
- A workspace switch adds, from reading the flow (`src/app/switching.rs:139-300`): `order_back_to_front` -> `onscreen_window_order()` only when >= 2 outgoing (`switching.rs:536-552`); `release_set_aside` -> `onscreen_window_frames()` (`switching.rs:496`); `reveal_frames` tries `onscreen_window_frames()` first and falls back to `OptionAll` only if a pending window is missing (`switching/reveal.rs:121-138`, comment says the on-screen list is "about 5x cheaper"); `apply_while` takes one `onscreen_windows()` for the batch (`src/macos/apply.rs:150`). Tab/omission helpers reuse one `onscreen` per pass via `get_or_insert_with` (`cycle/omission.rs:85,171`, `cycle/hidden_tab.rs:99`, `tab_handoff.rs:95`, `moved_tab.rs:101`).
- So a typical single-display switch is roughly **5–7 window-list copies, all `OptionOnScreenOnly` except one `OptionAll` per cycle** [?! reasoned from the call sites; no runtime counter for switch was run]. The full-list single-window helper `window_server_frame` is documented as unable to use `kCGWindowListOptionIncludingWindow` because it silently returns nothing for some apps (`ax.rs:103-114`).

### Frame caching

- `MANAGED_WINDOWS`: thread-local `HashMap<PhysicalWindowId, CFRetained<AXUIElement>>` of cached AX handles, filled on observation, pruned per app, evicted on exit; apply uses the cached handle and falls back to a fresh `AXWindows` lookup only on failure (`src/macos/apply.rs:133-135, 645-705, 760-786`). Comment: the cache lives on the worker thread that reads it (`apply/managed.rs:184`).
- `WindowAttributes::read` fetches 16 window attributes in one `AXUIElementCopyMultipleAttributeValues` round trip; per-attribute errors are embedded `AXValue` error values, and a batch `CannotComplete` is remembered as `Values::Failed` so `is_settable` does not wait out a second timeout (`src/macos/window_attributes.rs:1-6, 24-45, 66-100, 174-215`).
- `WorkspaceFrameState`: constrained frames, applied frames awaiting bounce readback, per-target attempt counts, transient-unavailability backoff (`src/app/frame_state.rs`).
- `WindowMemory`: remembered placements per app (recall 60 s after launch, relaunch 30 s, settle 10 s), identity document/title retained while parked, title capped only when written to memory (`src/app/memory.rs:14-30`; `window_memory` constants).
- Recovery/park frames: `parked` map of last known frame per window; `reveal_frames` confirms on-screen first (`switching/reveal.rs`).
- `Engine` keeps `Model`, `LayoutTree`, one `DisplayFit`, focus order, recalled tiles, known bundles, reconciliation evidence (`src/runtime.rs:25-45`).

### Threads per app

- **No per-app threads.** One AX observer thread for all apps (`events.rs:152`), one worker thread running all snapshots/cycles (`src/app/worker.rs:15`), main thread for the tick/UI/hotkeys. The worker's AX observation is serial with a thread-local AX cache; `perf/workspace-runtime.md` records "Ephemeral parallel app observation" as **discarded** because it loses the thread-local AX cache.
- Parallelism exists only for applying frames: `apply_managed` splits apps across up to 6 scoped lanes (`MAX_APPLY_LANES = 6`, `apply/managed.rs:35, 149-181`), each lane doing its own app's `AXWindows` walk; lanes keep their own thread-local AX cache.
- Other threads: updater, probe thread (config/login item, 1 s), state writer, control socket, optional presenter/display link behind `motion` feature (`src/macos/display_link.rs`).

### What it keeps in memory

- **Journal**: written line-by-line to a file capped at 4 MB (rotated), read back on demand; no decoded journal entries retained in memory (`src/journal.rs:29, 437-475`; `src/journal.rs:480-560`). `JournalState` keeps only the latest arrangement/snapshot and the latest `NativeObservation` (`src/app/journal.rs:40-55`).
- `Model`/`LayoutTree`/`DisplayFit`, focus order, window memory, parked records, `MANAGED_WINDOWS` AX handles, observed-fullscreen app set, a bounded 256-entry diagnostic log (`observe.rs:63-68`), display outputs cached per tick. Agent keeps an icon cache for running apps (`agent/src/apps.rs`).

### Build profile and bundle

- `[profile.release]`: `opt-level = "s"`, `lto = "thin"`, `codegen-units = 1`, `strip = "none"` (stripped afterwards with Apple `/usr/bin/strip` because rustc's objcopy aborts) (`Cargo.toml:150-155`).
- `scripts/build-app.sh`: `cargo build --release --locked --workspace --bins`; `strip`; `vtool -set-build-version`; bundle `Contents/MacOS/spaceman-agent` (CFBundleExecutable) and `spaceman` (CLI); `Info.plist`; `actool` icon -> `AppIcon.icns` + `Assets.car`; codesign with hardened runtime. `LSUIElement` true, min macOS 14.0.
- The agent depends on Rune with `metal-backend`, `wgsl-compiler`, `text-full`, `accessibility`, etc. (`agent/Cargo.toml`), so the bundle carries a full GPU UI stack even though the core WM is Rust.

---

## 2. Switchblade (Blood launcher)

### Calling AppKit at the smallest cost

- Blood compiles to a native binary and calls a C/ObjC host library through a plain C ABI (`libs/switchblade_host/mac/*.m`, `libs/ui/mac/*.m`, `switchblade_abi.h`; `docs/ARCHITECTURE.md` "platform seam"): no per-call ObjC bridge, no Swift bridging; `objc_msgSend`-style messages inside the host, autorelease pools around batches.
- **Running apps**: cached as an immutable UTF-8 snapshot + sets; refreshed only on `NSWorkspaceDidLaunchApplicationNotification` / `DidTerminate` observers, and read on the main thread; background scans read the immutable copies under a lock and never touch NSWorkspace (`libs/switchblade_host/mac/sys_mac.m:254-370`).
- **App catalog**: disk cache `catalog.tsv` v2 with fingerprints, rescans only when a foreground `.app` outside the standard roots appears or quits (`sys_mac.m:229-330, 432-640`).
- **Clipboard**: `NSPasteboard` has no push API, so a 500 ms `dispatch_source` timer polls only the integer `changeCount` while recording is enabled and the session is on console; it wakes Blood only when it changed (`desktop_clip_mac.m:123-178`). App Nap is held off only while that timer runs (`NSActivityUserInitiatedAllowingIdleSystemSleep`).
- **Event loop**: Blood owns the loop and calls `blood_ui_poll(host, wait_ms, ...)`; the host blocks in `[NSApp nextEventMatchingMask:untilDate:inMode:NSDefaultRunLoopMode dequeue:YES]` (`libs/ui/mac/shell_mac.m:2962-3030`). Wakes are a posted `NSEvent` (`post_wakeup_event`, `shell_mac.m:448-462`) from Carbon hotkeys or async workers; the loop drains an inbox of 256 events.
- **Rendering**: a `CADisplayLink` is created paused and only unpaused while `any_active` (animation) is true (`shell_mac.m:12, 938-951, 2287-2290, 3391-3399`), "0 wakeups idle!".
- Text measurement and icon/texture caches with eviction (`blood_ui_measure_text` cached path, `ui_metal_evict_icon`, `shell_mac.m:3690-3730`).

### Idle behavior

- `app_base_wait_ms` sleep ladder (`src/app/app_features.blood:405-428`): 8 ms while animating or camera flash, 250 ms deferred blur/owed focus/toast, 1 Hz live clock/timer/now-playing, 750 ms visible / 10 s hidden clipboard poll, **60 s idle**. `app_wait_ms_for` clamps to the soonest due timer/widget/http/plugin deadline (`app_features.blood:438-489`).
- Idle hidden with no timers: the Blood loop blocks in AppKit's `nextEventMatchingMask` for 60 s, and the display link is paused (`src/main.blood:519-555`; `shell_mac.m:2962-3010`). One wakeup a minute [?! plus the 500 ms clipboard timer when clipboard recording is enabled, `desktop_clip_mac.m:123-178`].

### Size

- Measured by the repo's own benchmark: `binary_bytes: 9371454` (9.37 MB, 2026-12-26, blood 0.0.23) in `bench/baseline.json`; earlier `4924808` (4.9 MB, s51) in `bench/history.tsv`. Single executable inside `.app/Contents/MacOS` plus icon resources; `Info.plist` `LSUIElement`, min macOS 15 (`scripts/build.sh`).

---

## 3. Strobe (measurement tool)

### What it measures on macOS, and how

- **CPU**: `proc_pid_rusage` v4 user+system Mach time (ns) is `cpu.work`; on macOS `host::tsc()` is `now_ns()`, so cycles == time and `cycles_refused()` is None (`src/host/macos.rs:1-18, 311-319, 640-646`; `src/host/mod.rs:1248-1281`). v6 also reads instructions retired, energy nJ (Apple silicon per-core counters) and package idle wakeups (`macos.rs:347-400`).
- **Wakes**: `proc_taskinfo.pti_csw` context switches per process -> `cpu.wakes` (`macos.rs:1-18, 781-810`). Per-thread rows carry CPU (`PROC_PIDTHREADID64INFO`) but no wakes; `ui.wakes` is refused on macOS.
- **Memory**: `ri_phys_footprint` -> `memory.app.private` (physical footprint, Activity Monitor's number), resident and disk IO from rusage (`macos.rs:311-319`). `memory.app.host` (what holds it) is refused on macOS because another process's regions need its task port (`src/probe/memory.rs:60-80`; `src/host/mod.rs:336-350`; `src/app/outside.rs:22-40`).
- **Threads/IO**: thread list via `PROC_PIDLISTTHREADIDS`, IO via `ri_diskio_bytes*` (`macos.rs:781-810`).
- **Windows/presents**: `CGWindowListCopyWindowInfo(OptionOnScreenOnly|ExcludeDesktopElements)` for bounds/owner/layer without Screen Recording (`src/probe/present/sck.rs:440-480`); pixels/frames use ScreenCaptureKit and need Screen Recording (`sck.rs:620-625`). The window watcher looks every 500 ms for unshared windows.
- **Tree attribution**: launched apps include XPC helpers by `responsibility_get_pid_responsible_for_pid` (`macos.rs:1-18`).
- **Refused on macOS**: CPU affinity metrics, waits (`NoWaits`), per-thread wakes, memory-region breakdown, VRAM per process (`src/app/outside.rs:22-50`; `skill/SKILL.md`).
- **Comparison method**: `strobe run --base/--head` alternates blocks, requires commands that exit; `bench` files measure `cpu.work`, `run.duration`, `memory.app.private`, `cpu.wakes`, counters, phases; `record pid:<n>|proc:<name> --for 10s` attaches to any running process; `record exe:<path> --native --windowless` for a tray app; `query <rec> threads` and `insights` (includes wakes-while-idle) (`README.md`, `skill/SKILL.md`, `src/app/outside.rs:1-10`).

### Could it measure cajon?

**Yes for attached spans; no for its full comparison story as-is.**

- Can measure now, no code change: `strobe record pid:<cajon pid> --for 60s` (CPU ns, footprint, context-switch wakes, threads, disk IO, GPU), `--probes memory --for 60s`, `--probes attribution` for native hotspots, `strobe record exe:/Applications/cajon.app/Contents/MacOS/cajon --native --windowless` (needs the cajon process launched by strobe; would need a test home such as `CFFIXED_USER_HOME` and must not touch the user's real windows — cajon's own `window-tests serve` / a demo home fits). `query <rec> threads` / `insights` reports wakes while idle.
- Cannot: `strobe run --base/--head` because cajon runs forever; use a native bench file with `native()` target and `window: false` cases (metrics `cpu.*`, `memory.app.private`, `io.*`, `count.*`) that trigger one CLI switch per run, if a safe bench home exists. Memory attribution between live heap (7.3 MB) and dirty/compressed (13 MB) is refused on macOS; only the total footprint is available. Per-thread wakes and off-CPU waits are unavailable on macOS.

---

## 4. Rune and Hex where they touch macOS

### Rune

- Hand-written `rune-objc` `msg_send!`/class bindings instead of a heavy binding crate (`crates/rune-objc`); `crates/rune-mac` has quiet launch (`MAC_APP_QUIET` sets activation policy Prohibited then Regular without activating, `crates/rune-mac/src/quiet.rs`) and helpers.
- Event loop (`crates/rune-window/src/macos/event_loop.rs`): a single `CFRunLoopTimer` created armed at `f64::MAX`; `start_at(deadline)` sets its next fire date, `stop()` re-arms to the far future (`event_loop.rs:338-409`). Cross-thread work uses `CFRunLoopPerformBlock` + `CFRunLoopWakeUp` (`queue_closure`, `event_loop.rs:164-207`). CFRunLoop observers before-waiting drive event delivery (`app.rs:640-700`).
- Occlusion: `NSWindowOcclusionState.Visible` + miniaturize callbacks emit `Occluded(bool)` so a hidden window stops drawing (`crates/rune-window/src/macos/occlusion.rs`).
- Frame pacing: `CADisplayLink` with Low Power Mode 60 Hz cap, thermal caps (60/30/20 Hz), 150 ms keep-alive after idle, 1 s power/thermal re-poll (`crates/rune-present/src/pacing/display_link/machine.rs:1-60`); `os_workgroup_interval` work intervals for QoS (`work_interval.rs`).
- Build profiles: release `opt-level="s"`, `lto="thin"`, `codegen-units=1`, `strip="symbols"`; `release-lean` `opt-level="z"`, `lto="fat"`, `codegen-units=1`, `panic="abort"`, `strip="symbols"` (`Cargo.toml:521-525, 663-670`).
- Measured GPU cost: an empty 360x80 overlay at 120 Hz costs ~1,555 Kinstructions/frame in Rune vs ~850 in hand-written Metal (process CPU ~19.5% vs ~11.2%), dominated by command buffers/presents (`research/30-overlay-gpu-cost.md`, historical).

### Hex

- Pump timer pace (`src/macos_rune/wake.rs:1-15, 35-77, 130-160`): 16 ms while the HUD animates, 250 ms while active (menu/open window/meeting/updater), **2 s idle**; timer is recreated (invalidate + schedule) on pace change, added in `NSRunLoopCommonModes`. Any thread wakes it immediately via `wake_pump()` -> `window.update_if(...)` coalesced through `PUMP_WAKE_PENDING` (`wake.rs:78-105`), so the idle 2 s timer is only a safety net.
- Event taps (`src/suppression/tap.rs`): dedicated tap thread with `CFRunLoopRun`, 5 s health timer, recreate/backoff on disabled taps (5 s doubling to 60 s), App Nap opt-out only on that thread (`TAP_HEALTH_INTERVAL_SECONDS`, `disabled_retry_skips`, `AppNapOptOut::begin`). Taps are filtering only for the specific key/mouse bindings; passive observation tap otherwise.
- Secure Input (`src/suppression/secure_input.rs:1-15, 26, 396-402, 639`): `NSTimer` every 0.25 s (tolerance half) reading `IsSecureEventInputEnabled()`; while it is on, shortcuts are also registered as Carbon hotkeys because Carbon hotkeys still fire when taps do not.
- Status item built with `objc2-app-kit` (`src/macos_rune/status_item.rs`), menu bar app; `Cargo.toml` release `strip = true`.

---

## 5. Findings for cajon (ordered by expected gain)

Note: the already-known findings (5 s timer reading 332 windows 4x, per-process WM scan, 1,000 decoded journal entries, own-window `CGWindowListCreateDescriptionFromArray`) are **not** repeated here. Where a finding is adjacent, it says how it differs.

### F1. Batch AX attribute reads per window (`AXUIElementCopyMultipleAttributeValues`)

- **Technique**: spaceman reads all 16 window attributes in one AX round trip (`src/macos/window_attributes.rs:1-6, 39-56, 88-96, 176-215`), with per-attribute errors decoded from the returned array and a fallback to single reads when the batch itself is rejected. Batch `CannotComplete` is remembered so settable checks do not trigger a second timeout.
- **Evidence**: `window_attributes.rs`; `observe.rs:561` uses it for every observed window.
- **Applies to cajon**: `Sources/CajonMac/Accessibility.swift` `Element.kind()/isMinimized()/isFullscreen()/isHidden()/frame()` each do their own `attribute(...)` call (lines ~76-113); `Manager.refresh(pid)` calls `windows()`, `isHidden()`, then per window `id()`, `isMinimized()`, `isFullscreen()` (`Manager.swift:632-662, 715-725`), and `frame(of:)` reads position and size separately (`Accessibility.swift:102-113`). Each `call()` is logged with ms in the journal, so the current cost is already visible there.
- **Expected gain**: one IPC round trip per window instead of ~4-5 per refresh/switch; AX round trips dominate switch latency (cajon's own note: slowest app 119 ms in 538 switches, `Manager.swift:74`; 250 ms timeout). Measure: sum `calls` ms/count from `journal.jsonl` before/after, `window-tests` switch timing, or `strobe record pid:<pid> --probes attribution` hotspots.
- **Cost/risk**: medium-low. Must decode embedded `AXValue` error type, fall back to single reads for apps that reject the batch, and keep the existing `call` accounting.

### F2. One window-server snapshot per work/cycle, shared by every check

- **Technique**: spaceman takes one `window_server_frames()` at the start of a cycle (`src/app/cycle.rs:93-95`) and passes it to all authoritative-frame checks; `reveal_frames` reads the on-screen list first and the full list only when a pending window is missing (`switching/reveal.rs:121-138`, "about 5x cheaper"); the repo's perf doc counts one snapshot per cycle (`perf/workspace-runtime.md`; test `src/app/tests/benchmarks.rs:5-12`).
- **Evidence**: `cycle.rs:93-95, 309-310`, `reveal.rs:121-138`, `switching.rs:536-552`.
- **Applies to cajon**: `Manager.swift` calls `System.windowFrames()` (OptionAll, `System.swift:60-71`) at lines 679, 740 (inside `checkMissing`, once per missing window), 804, 948, 990, 1027, 1055, 1075, 1335, 1439; `work()` also calls `rememberPlaces()` before and after the body (`Manager.swift:1178-1180`), each taking a full copy. That is at least 2 full copies per work plus one per check/missing window. Replacing with one snapshot captured at work start (and invalidated after moves), plus an on-screen-first read for the cover/restore checks, removes repeated copies. This differs from the known own-window `CGWindowListCreateDescriptionFromArray` finding: it is about reusing one snapshot across checks, not the per-window API.
- **Expected gain**: removes N-1 full-list copies per work; at ~3.8 ms per 332-window copy (measured in the brief), a work with 4 calls saves ~11 ms; `checkMissing` with k missing windows saves k-1 copies. Measure: count `CGWindowListCopyWindowInfo` calls per switch (Instruments/dtrace) and journal `ms`; `window-tests`.
- **Cost/risk**: low-medium. A snapshot goes stale after cajon moves a window; refresh it after the move batch (spaceman re-reads only for reveal confirmation) and keep OptionAll where ordered-out tabs matter (`replacedTabs`, `Manager.swift:678-684`).

### F3. Skip AX reads for windows/apps with no on-screen window; fail closed when locked/asleep

- **Technique**: spaceman's snapshot first gets the CG on-screen list and only queries AX for PIDs with layer 0/3 windows (`src/macos.rs:185-240`); `observe_window` ignores any window not in the CG on-screen map or not on layer 0 before reading any attribute (`src/macos/observe.rs:539-558`); when locked, `observe_application` returns Unavailable without AX (`observe.rs:402-406`), and fallback probes are suppressed while all displays sleep (`automatic.rs:389-421`).
- **Evidence**: `macos.rs:185-240`, `observe.rs:402-406, 539-558`, `automatic.rs:389-421`.
- **Applies to cajon**: `Manager.refresh(pid)` lists `AXWindows` and reads minimized/fullscreen for every window of a changed app (`Manager.swift:632-725`), and `checkEverything` walks every running app (`Manager.swift:554-573`). `canSeeWindows` only gates on lock and empty display list (`Manager.swift:600-602`). Filtering by the on-screen CG list before AX reads avoids round trips for hidden apps, minimized windows, and windows on other Spaces.
- **Expected gain**: fewer AX round trips per refresh/5 s tick (proportional to off-screen windows; a 332-window Mac has many). Measure: count AX calls per work (journal `calls`, or a debug counter) and `strobe` CPU hotspots.
- **Cost/risk**: medium. Native tabs are ordered out of the on-screen list; cajon's tab handoff relies on AXWindows seeing the front tab and `windowFrames` seeing ordered-out ones (`Manager.swift:671-684`). Keep AXWindows for tab replacement, or use the full list only when a tab-sized change is suspected.

### F4. Cache display layout and lock state per work

- **Technique**: spaceman computes `DisplayOutputs` lazily once per tick (`tick_outputs: Option<DisplayOutputs>`, `automatic.rs:60, 75-78, 146, 252`) and probes `displays_asleep`/`is_screen_locked` once per fallback interval (`automatic.rs:190, 389-421`), not per app.
- **Evidence**: `automatic.rs:60, 190`; `displays.rs:313-340, 407-414`; `macos.rs:360-401`.
- **Applies to cajon**: `System.layout()` is called at 18 sites in `Manager.swift` (lines 391, 556, 601, 700, 800, 914, 945, 991, 996, 1053, 1074, 1218, 1275, 1293, 1336, 1405, 1411, 1438), and `canSeeWindows` (`Manager.swift:600-602`) calls `environment.isLocked()` + `System.layout()` on every `refresh(pid)` (`Manager.swift:633`), which is per app. `System.layout()` enumerates `CGGetActiveDisplayList`, `NSScreen.screens`, `CGDisplayBounds`, `CGDisplayCreateUUIDFromDisplayID` and `CFUUIDCreateString` per call (`System.swift:8-38`).
- **Expected gain**: removes repeated CoreGraphics/AppKit display enumeration and UUID string creation per app refresh and per work; small per call but many calls per tick. Measure: time `System.layout()` and multiply by calls per switch (Instruments/time profiler, or a temporary counter); `strobe` attribution.
- **Cost/risk**: low. Cache at `work()` entry and invalidate on `didChangeScreenParametersNotification` (already observed, `Runner.swift:234-237`); keep `isLocked` once per work/status check.

### F5. One worker + coalesced dirty flags; parallel apply lanes; no per-app threads

- **Technique**: spaceman runs all AX observation and cycles on one worker thread (`src/app/worker.rs:15`), AX observers on a separate `CFRunLoop` thread that only sets atomics (`events.rs:67-100, 152`), and parallelizes only frame application across up to 6 scoped lanes by app (`apply/managed.rs:35, 149-181`). The perf doc explicitly discarded parallel app observation to keep the thread-local AX cache (`perf/workspace-runtime.md`).
- **Evidence**: `worker.rs:15`, `events.rs:152`, `apply/managed.rs:35,149-181`, `perf/workspace-runtime.md`.
- **Applies to cajon**: `docs/design.md` says everything runs on the main thread; `AppObserver` adds its AX source to `CFRunLoopGetMain()` (`Accessibility.swift:212`) and AX calls run in `Manager.refresh`/`work` on main. A slow app can hold the main thread up to 250 ms per call / 500 ms per switch limit (`Manager.swift:73-75`), delaying hotkeys, menu, and socket replies.
- **Expected gain**: switch wall time and responsiveness for multi-app switches (lanes) and no main-thread stalls; measure switch wall time with `bench`/journal `ms`, and hotkey-to-switch latency during a switch. Memory/CPU cost is small (one extra thread, transient lanes).
- **Cost/risk**: high. Violates cajon's current single-thread design and state ownership; Swift 6 strict concurrency and MainActor isolation in `Package.swift` make it a large refactor. Only worth it if switch latency or main-thread stalls are a target; **do not add per-app threads** — spaceman measured that as a loss.

### F6. Replace the repeating 5 s timer with a one-shot, wake-driven timer

- **Technique**: Rune arms one `CFRunLoopTimer` at `f64::MAX` and sets `nextFireDate` only for the next deadline; cross-thread work wakes via `CFRunLoopWakeUp` (`crates/rune-window/src/macos/event_loop.rs:164-207, 338-409`). Hex uses a 16 ms / 250 ms / **2 s idle** pump, recreated on pace change, with immediate coalesced `wake_pump()` from any thread (`src/macos_rune/wake.rs:1-15, 35-105, 130-160`). Switchblade blocks in AppKit's `nextEventMatchingMask:untilDate:` with a computed wait ladder up to 60 s (`shell_mac.m:2962-3010`; `src/app/app_features.blood:405-428`). Spaceman's timer tolerance adapts (0/5/12.5 ms, `automatic.rs:316-377`).
- **Evidence**: above files.
- **Applies to cajon**: `Runner.swift:88-96` creates a repeating `Timer(timeInterval: 5, repeats: true)` with `tolerance = 2` for `checkStatus()` + `checkForUpdate()`. The known finding covers the work that timer does; this finding is the timer itself: schedule a one-shot timer for the next due check (update check, permission, lock/Secure Input status) and reschedule when it fires or when an NSWorkspace notification arrives (`Runner.swift:210-238` already observes wake/display/session/launch notifications).
- **Expected gain**: idle wakeups drop from ~12/min (5 s ± 2 s) to the minimum needed for lock/update polling; measure with `strobe record pid:<pid> --for 60s` (`cpu.wakes` from `pti_csw`) and `powermetrics` idle wakeups.
- **Cost/risk**: low-medium. Screen-lock detection still needs some poll (`CGSessionCopyCurrentDictionary`, cheap) unless using undocumented lock notifications; keep a slower status poll for lock/Secure Input and a separate 1 h update timer.

### F7. Secure Input: resolve the holder only on a transition; avoid LaunchServices

- **Technique**: spaceman reads `IsSecureEventInputEnabled()` (~3 ns) on every tick and resolves the holder (~10 µs, IORegistry `IOConsoleUsers` `kCGSSessionSecureInputPID`, name from `proc_pidpath`) only when Secure Input turns on (`src/macos/secure_input.rs:1-10, 57-145`; `input_supervisor/secure_input.rs:176-183`). Hex polls `IsSecureEventInputEnabled()` every 0.25 s with half-interval tolerance and swaps in Carbon hotkeys while it is on (`src/suppression/secure_input.rs:1-15, 26, 396-402`).
- **Evidence**: above.
- **Applies to cajon**: `Manager.menuTitle()` calls `System.secureInputHolder()` on every menu-bar title update (`Manager.swift:1283`); `System.secureInputHolder()` calls `IsSecureEventInputEnabled()`, then `CGSessionCopyCurrentDictionary`, then `NSRunningApplication(processIdentifier:).localizedName` (`System.swift:73-81`). While Secure Input is held (a password manager or terminal can hold it for minutes), every title update repeats the session dictionary + LaunchServices lookup.
- **Expected gain**: tiny CPU, but removes a LaunchServices lookup from every menu update during Secure Input; also keeps the cheap path cheap. Measure: call counts / `strobe` attribution over 60 s with Secure Input held.
- **Cost/risk**: low. Cache the holder string while enabled, clear when `IsSecureEventInputEnabled()` goes false; use IORegistry + `proc_pidpath` if the LaunchServices lookup is measurable.

### F8. Measure every change with strobe attached by PID

- **Technique**: strobe `record pid:<n> --for 60s` reads CPU ns (`proc_pid_rusage`), footprint (`ri_phys_footprint`), context-switch wakes (`pti_csw`), thread list, IO, GPU; `--probes attribution` adds native hotspots; `query <rec> threads` and `insights` flag wakes while idle (`src/host/macos.rs:1-18, 311-400, 781-810`; `skill/SKILL.md` "A native app, or any process from outside"). For a launchable build, `record exe:<path> --native --windowless`; for A/B, a `native()` bench with `window: false` cases measuring `cpu.work`, `cpu.wakes`, `memory.app.private`.
- **Evidence**: `src/app/outside.rs:1-10`, `src/host/macos.rs`, `skill/SKILL.md`.
- **Applies to cajon**: verifies F1–F7 without touching the user's windows or permissions; compare `cpu.wakes` before/after F6 and F4, `cpu.work`/hotspots before/after F1–F3, footprint for any memory change. Limits: no live/dirty heap split on macOS (only footprint), no per-thread wakes, no waits; `strobe run --base/--head` needs commands that exit, so cajon needs a native bench file or attached recordings; a safe test home (`CFFIXED_USER_HOME`, `window-tests serve`) is required so it never touches real windows.
- **Cost/risk**: low. Needs strobe installed; recordings stay local. Not a code change.

---

## 6. Famous techniques that do NOT apply to cajon

- **CADisplayLink / CVDisplayLink frame pacing, low-power/thermal frame caps, 150 ms keep-alive, work intervals/QoS** (Rune `rune-present`, `work_interval.rs`): cajon has no animations or render loop; it only shows static covers/menu bar. No frame deadlines to pace.
- **GPU/Metal/wgpu command-buffer consolidation, present-skip patches** (Rune `research/30-overlay-gpu-cost.md`): cajon has no renderer; AppKit draws the few panels.
- **Per-app AX threads** (AeroSpace-style reference in `perf/workspace-runtime.md`): spaceman tested and discarded parallel app observation because it loses thread-local AX caches; no per-app threads in spaceman or cajon.
- **App Nap opt-out** (switchblade clipboard timer, Hex tap thread `AppNapOptOut`): those tools need periodic work; cajon's goal is to be idle, so opting out of App Nap would hurt.
- **Event taps** (spaceman key monitor, Hex suppression taps with 5 s health timer/backoff): cajon's Carbon `RegisterEventHotKey` needs no permission, no tap health timer, and is the right tool; Hex itself falls back to Carbon hotkeys under Secure Input (`src/suppression/secure_input.rs:1-15`).
- **Rust release tricks** (`panic="abort"`, fat LTO, `-Oz`, `strip="symbols"` in Rune; `-Os`/thin LTO/1 CGU in spaceman; `strip=true` in Hex): cajon is already 1.06 MB stripped with `-Osize` (brief); Swift has no direct panic=abort equivalent and spaceman's binary is far larger because of Rune. Spaceman's build script's only transferable trick is Apple `strip` + `vtool` deployment stamping, which cajon's Nix build already does (`nix/package.nix:78-90`).
- **Journal in memory** (cajon's 1,000 entries) is already known; spaceman's 4 MB file-backed journal is the reference, not a new finding.
- **Periodic other-WM process scan** is already known; spaceman only checks in onboarding (`agent/src/apps.rs:251-270`), switchblade refreshes a running-apps cache only on NSWorkspace launch/terminate (`sys_mac.m:332-345`). Reference for the known fix, not repeated as a finding.
- **ScreenCaptureKit / Screen Recording** (strobe frames): cajon has no Screen Recording permission and does not need pixels.
- **Titles/attributes read eagerly**: cajon already reads titles only when the menu's Windows section opens (`docs/design.md`); spaceman's title-change coalescing (500 ms) is not needed.
