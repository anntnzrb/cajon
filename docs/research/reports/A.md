# Window-manager implementation audit

Audit date: 2026-12-29. Paths below are relative to `work/` unless absolute. I treated the checkouts as data only and did not build or run them.

## Method and scope notes

* Line counts are physical lines, including blanks and comments, counted with `find ... | xargs cat | wc -l`; they are measurements from this checkout, not statements made by the projects. Test lines are reported separately.
* “Core” is approximate because none of the repositories uses that exact boundary. I state each grouping explicitly.
* “Code shows” means direct behavior visible in source. “Inference” means my interpretation of that evidence. Nothing here proves runtime behavior on macOS 27.2.1.
* Important macOS 27 caveat: private APIs can be present but change semantics. Source compatibility is not runtime proof.

---

# 1. AeroSpace

## 1. Size, language, license, minimum macOS

* Swift application code plus a tiny C private-API target. `Package.swift` declares SwiftPM targets `PrivateApi`, `Common`, `AppBundle`, `AeroSpaceApp`, `Cli`, and tests (`AeroSpace/Package.swift:51-96`).
* License: MIT (`AeroSpace/LICENSE.txt:1-3`; also `AeroSpace/legal/README.md:1-4`).
* Runtime compatibility: README says macOS 13+; building from source is guaranteed on macOS 15+ (`AeroSpace/README.md:139-143`). The Swift package deployment target is computed dynamically, while the comment says parameterized protocol runtime support requires macOS 13 (`AeroSpace/Package.swift:30-34`).
* Physical-line measurement:
  * `Sources/AppBundle`: **12,130** lines in 145 Swift files; `Sources/AppBundleTests`: **6,491** lines.
  * Approximate core WM inside AppBundle: **5,996** lines = `tree` 2,583 + `layout` 403 + `model` 709 + `mouse` 315 + `util` 1,138 + root files 848.
  * Approximate command/config/UI/extras inside AppBundle: **6,134** lines = `command` 2,936 + `config` 1,776 + `ui` 922 + `shell` 500.
  * Other production targets: `Common` 4,381, `Cli` 228, `PrivateApi` 34, `AeroSpaceApp` 25.
* Inference: for the target user, the command/config/UI half is mostly unnecessary mass. The core is closer to 6k lines than the often-quoted whole-app 12k.

## 2. Workspace mechanism and recovery

* It **emulates virtual workspaces** rather than using native macOS Spaces. The intended workflow is one native Space per display and no user interaction with native Spaces (`AeroSpace/docs/guide.adoc:440-448`).
* Invisible workspace windows are moved just outside the visible area at a bottom-left or bottom-right monitor corner (`AeroSpace/docs/guide.adoc:440-441`). The corner is selected per monitor by testing three points around each bottom corner; the implementation deliberately chooses the corner least likely to intersect another monitor (`AeroSpace/Sources/AppBundle/layout/refresh.swift:164-188`).
* Exact positions:
  * bottom-left: `visibleRect.bottomLeftCorner + (1,-1) + (-windowWidth,0)`; Zoom exceptionally uses no one-pixel offset (`AeroSpace/Sources/AppBundle/tree/MacWindow.swift:158-165`).
  * bottom-right: `visibleRect.bottomRightCorner - (1,1)`; Zoom exceptionally uses zero offset (`AeroSpace/Sources/AppBundle/tree/MacWindow.swift:166-170`).
* To reduce flicker, visible workspaces are restored and laid out first; invisible workspaces are hidden afterward (`AeroSpace/Sources/AppBundle/layout/refresh.swift:190-205`).
* macOS does not allow complete off-screen placement: a 1-pixel vertical line remains visible, and users can drag such windows back after a bad crash (`AeroSpace/docs/guide.adoc:449-453`).
* Quit or detected termination recentres every window on its monitor and restores its last floating size or the visible monitor size, then saves the persisted world (`AeroSpace/Sources/AppBundle/util/appBundleUtil.swift:32-49`).
* On startup it loads the persisted world, validates format version and login session, and after a crash asks whether to restore layout (`AeroSpace/Sources/AppBundle/tree/persisted/persistedWorld.swift:130-156`). Startup then either restores it or applies a simple startup layout (`AeroSpace/Sources/AppBundle/initAppBundle.swift:22-44`).
* Inference: crash recovery is thoughtful but inherently fragile because the source of truth is a position hack. If the process dies before the termination handler, windows are only recoverable manually or through the 1-pixel slivers unless persisted state can be restored.

## 3. Window discovery and events

* Each application gets AX observers for window-created and focused-window-changed notifications, plus main-window-changed only when experimental native tabs are enabled (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:64-72`).
* Every AX observer callback schedules a complete refresh session on the main actor (`AeroSpace/Sources/AppBundle/layout/refresh.swift:143-148`).
* NSWorkspace launch, activation, hide/unhide, active-space, and terminate notifications also schedule complete refresh sessions; left-mouse-up gets special handling because destroyed-window notifications are unreliable (`AeroSpace/Sources/AppBundle/GlobalObserver.swift:47-78`).
* A heavy refresh reads native focus, updates the focus cache, refreshes the model, garbage-collects monitors/windows/workspaces, normalizes layout, and lays out workspaces (`AeroSpace/Sources/AppBundle/layout/refresh.swift:25-51`).
* Duplicate events are mostly collapsed because refresh is state reconciliation rather than incremental application of each event. Code fact: every event schedules the same complete refresh (`AeroSpace/Sources/AppBundle/layout/refresh.swift:143-148`). Inference: duplicates are therefore usually harmless but expensive.
* Missed destroyed windows are compensated in two ways: global mouse-up triggers another complete refresh (`AeroSpace/Sources/AppBundle/GlobalObserver.swift:72-75`), and periodic/app refreshes compare live IDs and garbage-collect missing windows (`AeroSpace/Sources/AppBundle/layout/refresh.swift:120-141`).
* `kAXWindowsAttribute` does not return windows on inactive native Spaces (`AeroSpace/Sources/AppBundle/util/accessibility.swift:323-328`). This is mostly irrelevant to the design because hidden virtual-workspace windows remain on the active native Space, merely parked off-screen (`AeroSpace/docs/guide.adoc:447-448`). Inference: this is a major reason the emulation works around a common AX limitation.
* New-window detection is delayed while the left mouse button is down to support dragging tabs out into windows (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:520-524`).

## 4. Threading and hung applications

* AeroSpace creates **one `Thread` with a CFRunLoop per application** and stores the thread in the `MacApp` object (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:64-100`).
* AX work is posted onto that thread with `perform(_:on:with:waitUntilDone:)`; async jobs use `RunLoopJob` cancellation (`AeroSpace/Sources/AppBundle/runLoop.swift:4-39`).
* The global AX messaging timeout is changed from the documented default of 6 seconds to **1 second** (`AeroSpace/Sources/AppBundle/initAppBundle.swift:11-13`).
* `kAXErrorCannotComplete` is interpreted as timeout (`AeroSpace/Sources/AppBundle/util/accessibility.swift:452-459`). Timed-out applications are excluded from “dead window” garbage collection, avoiding accidental deletion when an app merely hangs (`AeroSpace/Sources/AppBundle/layout/refresh.swift:120-141`).
* Inference: per-app threads isolate a hung application from other applications, but termination is a dangerous exception: termination-time frame reads/writes use blocking noncancellable jobs (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:186-210`, `AeroSpace/Sources/AppBundle/tree/MacApp.swift:447-455`). The 1-second AX timeout should eventually cap individual AX calls, but the main thread still waits for the job future.

## 5. Moving windows

* Frame writes are **size → position → size**, with cancellation checks between writes. The comments say order matters because of macOS visible-screen constraints (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:540-548`).
* `AXEnhancedUserInterface` is temporarily disabled around frame mutation and restored in `defer` (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:550-565`).
* Frame-setting jobs for the same window cancel the previous job (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:177-183`).
* I found **no read-back verification and no retry loop** in the frame-write path shown at `AeroSpace/Sources/AppBundle/tree/MacApp.swift:540-548`.
* Application minimum sizes are not explicitly probed here; the second size write is the accommodation for screen/app constraints. Inference: this is simple and fast, but a misbehaving app can silently end at a different frame.

## 6. Focus

* Normal focus sequence is: set `AXMain` true, perform `AXRaise`, then activate the application with `NSRunningApplication.activate` (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:163-173`).
* There is a fast path that skips AX requests and only activates the application when there is one monitor/no separate Spaces and the target is already last-focused or the only window (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:147-161`).
* Focus state is stored as frozen window/workspace/monitor identity rather than mutable object references (`AeroSpace/Sources/AppBundle/focus.swift:14-61`). `setFocus` immediately returns if the frozen focus is unchanged (`AeroSpace/Sources/AppBundle/focus.swift:63-75`).
* Focus-change callbacks compare frozen focus to `_lastKnownFocus`, track previous focus/workspace for back-and-forth, and use `onFocusChangedRecursionGuard` to avoid recursive callback execution (`AeroSpace/Sources/AppBundle/focus.swift:117-153`).
* Inference: this design is substantially better than unconditional activation loops, but it is still complex because AeroSpace maintains its own focus shadow state separate from macOS focus.

## 7. Hotkeys and secure input

* Hotkeys use the external `HotKey` package (`AeroSpace/Package.swift:43-48`, `AeroSpace/Package.swift:71-83`). The bundled legal documentation explicitly says it is a convenience wrapper around the **Carbon global-shortcut API** (`AeroSpace/legal/README.md:9-13`).
* Bindings instantiate `HotKey` with key code/modifiers and run configured commands inside a light refresh session (`AeroSpace/Sources/AppBundle/config/HotkeyBinding.swift:28-56`).
* Secure input is detected with `IsSecureEventInputEnabled`; AeroSpace displays a HUD warning that it cannot respond to shortcuts (`AeroSpace/Sources/AppBundle/ui/SecureInputView.swift:16-32`, `AeroSpace/Sources/AppBundle/ui/SecureInputView.swift:64-67`). I found no logic that blocks or reconfigures commands beyond surfacing the warning.

## 8. Private symbols and SIP

* The only explicit private C API target found is `_AXUIElementGetWindow(AXUIElementRef, uint32_t *)`, declared in `AeroSpace/Sources/PrivateApi/include/private.h:22-26` and exposed as target `PrivateApi` (`AeroSpace/Package.swift:51-58`).
* It maps an AX window element to a CGWindowID in `containingNativeWindowId` (`AeroSpace/Sources/AppBundle/util/accessibility.swift:441-449`).
* Framework attribution: the header imports ApplicationServices (`AeroSpace/Sources/PrivateApi/include/private.h:4`); more precise framework ownership is not stated in the checkout.
* Required/optional: inference — it is effectively required for stable CGWindowID identity in the current architecture, not for merely moving windows.
* I found no code injection, scripting addition, or SIP-disable requirement in AeroSpace. “Not found” means searched private/SIP/injection-related source and docs in the checkout.

## 9. macOS 26/27-specific code

* macOS 27.3 accessibility permission behavior has a dedicated workaround: the normal prompt supposedly no longer appears, so AeroSpace shows its own alert (`AeroSpace/Sources/AppBundle/util/accessibility.swift:15-24`, `AeroSpace/Sources/AppBundle/util/accessibility.swift:28-48`).
* It resolves new 27.3 constants at runtime through `CFBundleGetDataPointerForName` so older SDK builds can still run (`AeroSpace/Sources/AppBundle/util/accessibility.swift:50-65`).
* No Golden Gate/Tahoe/bridged-window-management-specific window-control code was found. `StrictContinuation` mentions a backport “from #macos27” but is not window-manager behavior (`grep` result: `AeroSpace/Sources/Common/util/StrictContinuation.swift:3`).

## 10. Tabs, dialogs, minimized/fullscreen, sleep/display changes

* Experimental native tabs use `kAXMainWindowChangedNotification` only when enabled (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:64-69`) and maintain native/opaque window-ID mappings (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:106-115`). Documentation says native tabs are separate windows underneath and AeroSpace can treat a tab group as one stable logical window (`AeroSpace/docs/util/interpolation-vars-window.adoc:3-4`).
* AX objects are classified as window/dialog/popup. Nonstandard subroles, disabled fullscreen buttons, app-specific exceptions, and other heuristics decide whether something is a real tileable window (`AeroSpace/Sources/AppBundle/model/AxUiElementWindowType.swift:18-104`).
* Popups are bound to a global popup container; dialogs become floating windows; real windows enter tiling (`AeroSpace/Sources/AppBundle/tree/MacWindow.swift:232-241`). Popup/minimized containers are deliberately outside workspaces (`AeroSpace/Sources/AppBundle/tree/shimContainers.swift:13-31`).
* Native minimized/fullscreen states are represented as `MacosWindowNativeState` and special parent relations (`AeroSpace/Sources/AppBundle/tree/Window.swift:57-80`). Commands are restricted for native fullscreen/minimized/hidden windows; the code notes unminimizing is unsupported (`AeroSpace/Sources/AppBundle/tree/MacWindow.swift:123-127`; command evidence from grep: `AeroSpace/Sources/AppBundle/command/impl/MacosNativeMinimizeCommand.swift:18-22`).
* No sleep/wake handler or `CGDisplayRegisterReconfigurationCallback` was found. Display handling appears to rely on refresh/reconciliation; there is a fallback when the main screen cannot be found during display reconfiguration (`AeroSpace/Sources/AppBundle/model/MonitorInfo.swift:97-105`). This is a gap, not proof that display changes never work.

## 11. State model and testability

* The model is a mutable tree: `TreeNode` has parent/children, MRU children, weights, and physical/virtual layout rectangles (`AeroSpace/Sources/AppBundle/tree/TreeNode.swift:4-28`). Workspaces are tree nodes keyed by name (`AeroSpace/Sources/AppBundle/tree/Workspace.swift:4-30`).
* There are also shadow caches: focus cache, window ID mappings, monitor/workspace assignments, persisted worlds, closed-window caches, and native state containers. Inference: the tree is central, but behavior is not a single pure reconcile pass because commands mutate the tree and refresh sessions then normalize/reconcile native state.
* Refresh is centralized in heavy/light sessions (`AeroSpace/Sources/AppBundle/layout/refresh.swift:25-89`), but mutations originate in many commands and event paths.
* Testability is deliberately built in: `isUnitTest` switches AX objects into `AxUiElementMock` representations (`AeroSpace/Sources/AppBundle/util/accessibility.swift:361-379`), and there are 6,491 physical test lines. Inference: layout/tree logic is highly testable without real applications; end-to-end AX behavior is not.

## 12. Best idea, worst problem, irrelevant pieces

* Best idea worth stealing: **virtual workspaces using active-native-Space parking**, because it avoids the private/SIP-dependent native-Space manipulation problem and sidesteps inactive-Space AX discovery (`AeroSpace/docs/guide.adoc:440-448`; `AeroSpace/Sources/AppBundle/util/accessibility.swift:323-328`).
* Also worth stealing: per-app AX threads plus a 1-second timeout and timeout-aware garbage collection (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:64-100`; `AeroSpace/Sources/AppBundle/initAppBundle.swift:11-13`; `AeroSpace/Sources/AppBundle/layout/refresh.swift:120-141`).
* Worst design problem: **complete refresh after nearly every event**. Every AX callback schedules the heavy reconciliation pipeline (`AeroSpace/Sources/AppBundle/layout/refresh.swift:143-148`), NSWorkspace events do too (`AeroSpace/Sources/AppBundle/GlobalObserver.swift:13-20`), and even light sessions refresh the model before and after a command then schedule a complete refresh (`AeroSpace/Sources/AppBundle/layout/refresh.swift:60-88`). Inference: this is robust but wasteful and creates many cancellation/race edge cases.
* Close second worst: termination does blocking noncancellable AX work (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:447-455`).
* Irrelevant for the target user: shell-like command composition/pipes, broad CLI query surface, modes beyond simple hotkeys, mouse move/resize/focus-follows-mouse, volume HUD/menu UI, experimental native tabs, debug recording, JSON subscriptions/server events, sophisticated persistence. Inference from target requirements; the size of command/config/UI is measurable above.

## Extra: is AeroSpace inefficient or badly designed?

**Code facts:** its architecture repeatedly performs full reconciliation (`refresh.swift:25-51`, `refresh.swift:143-148`); commands already perform two model refreshes and then schedule another complete one (`refresh.swift:60-88`); it creates one thread/runloop per application (`MacApp.swift:64-100`); and the concurrency model crosses main-actor tasks, thread-local tokens, cancellation jobs, and blocking termination paths (`runLoop.swift:17-39`, `MacApp.swift:447-455`).

**Inference:** AeroSpace is not “badly designed”; it is a robustness-first reconciler with significant overkill for a small personal WM. The design cost is real: excess AX traffic, difficult concurrency, and lots of state normalization. For a small WM, steal the workspace mechanism and timeout isolation, but replace the refresh-per-event model with a serialized event queue plus targeted invalidation and periodic reconciliation.

---

# 2. yabai

## 1. Size, language, license, minimum macOS

* C11 plus Objective-C/Objective-C++-style `.m` files. The build uses `-std=c11`, links Carbon, Cocoa, CoreServices, CoreVideo, and private SkyLight (`yabai/makefile:1-4`).
* License: MIT (`yabai/LICENSE.txt:1-3`; `yabai/README.md:69-72`).
* Compile-time minimum is macOS 11 (`-mmacosx-version-min=11.0`) for both x86_64 and arm64 (`yabai/makefile:4`, `yabai/makefile:27-32`). README says Apple Silicon is supported on macOS 12+ through Tahoe 26+, while Intel starts at Big Sur 11 (`yabai/README.md:47-50`).
* Source has explicit Golden Gate/macOS 27 detection (`yabai/src/workspace.h:4-11`), even though the README requirement table visible in this checkout still stops at Tahoe 26 (`yabai/README.md:47-50`). Inference: code is ahead of documentation; runtime support is not proven.
* Physical-line measurement:
  * top-level production `src` C/H/M files: **16,240** lines.
  * all `src` C/H/M excluding `osax`: **18,210** lines.
  * scripting-addition `src/osax`: **1,994** lines.
  * all `src`: **20,204** lines.
  * tests: only **156** lines.
  * `message.c` alone: **3,045** lines.
* There is essentially no separate UI; extras are CLI/message handling, animation/borders/scratchpad/rules, and the scripting addition.

## 2. Workspace mechanism and recovery

* yabai uses **native macOS Spaces**. It refuses to start unless “Displays have separate Spaces” is enabled (`yabai/src/yabai.c:276-278`).
* There is no off-screen workspace parking or app-hide workspace emulation.
* Because ordinary windows remain in native Spaces, quitting yabai does not strand normal windows. Code evidence: workspaces are native, not repositioned for hiding. Inference: ordinary crash recovery is mostly unnecessary.
* Scratchpad windows are an exception: documentation says they can become inaccessible after restart/crash and exposes a manual `recover` operation (`yabai/doc/yabai.asciidoc:450-459`).
* Space creation/destruction/move/reorder require the scripting addition in implementation (`yabai/src/space_manager.c:1041-1075`) and documentation (`yabai/doc/yabai.asciidoc:306-329`).

## 3. Window discovery and events

* Carbon process events watch launch, terminate, and front-switch (`yabai/src/process_manager.c:230-251`).
* NSRunningApplication KVO watches `finishedLaunching` and `activationPolicy`; changes post `APPLICATION_LAUNCHED` into the event loop (`yabai/src/workspace.m:69-87`, `yabai/src/workspace.m:209-258`).
* AX observers watch created/focused/moved/resized/title/menu/minimized/destroyed events but callbacks only post events into the central queue (`yabai/src/application.c:6-40`).
* Observers are attached to the **main CFRunLoop** (`yabai/src/application.c:43-61`).
* SkyLight connection notifications are registered by numeric event IDs, with different registrations by macOS version (`yabai/src/yabai.c:312-337`). Workspace notifications include active display/space, hide/unhide, wake, Dock restart/preference changes (`yabai/src/workspace.m:157-195`).
* Display reconfiguration uses `CGDisplayRegisterReconfigurationCallback` (`yabai/src/display_manager.c:500-508`).
* Duplicate application launches with the same PID/PSN are explicitly discarded (`yabai/src/process_manager.c:160-171`).
* If AX observer subscription fails with `.cannotComplete`, yabai retries after 0.1 seconds by reposting the launch event (`yabai/src/application.c:45-52`; `yabai/src/event_loop.c:150-164`).
* Focus or front-switch events can arrive before windows/apps exist. They are stored in “lost” tables and replayed when the object is later registered (`yabai/src/event_loop.c:168-170`; `yabai/src/window_manager.c:1369-1397`; `yabai/src/window_manager.c:1471-1474`).
* Destroyed-window stale events are invalidated with an atomic compare-and-swap on `id_ptr` (`yabai/src/application.c:27-39`; `yabai/src/event_loop.c:648-652`).
* AX does not expose elements for windows on inactive Spaces. yabai brute-force probes element IDs up to `0x7fff` using `_AXUIElementCreateWithRemoteToken` and matches them to CGWindowIDs (`yabai/src/window_manager.c:1661-1718`). Unresolved applications are retried when frontmost (`yabai/src/window_manager.c:1720-1745`; `yabai/src/event_loop.c:389-394`).

## 4. Threading and hung applications

* AX observer callbacks run through sources attached to the main runloop, but they only enqueue events (`yabai/src/application.c:6-40`, `yabai/src/application.c:56-58`).
* A single pthread serially pops a lockless queue and handles all events (`yabai/src/event_loop.c:1668-1703`). Producers use atomic CAS operations and semaphores (`yabai/src/event_loop.c:1705-1741`).
* AX messaging timeout is **1.0 second** on the system-wide element (`yabai/src/window_manager.c:2716-2720`).
* Code fact: most window-manager AX work happens in event handlers on the single event-loop thread because callbacks post events there (`application.c:6-40`; `event_loop.c:1668-1689`). Inference: a hanging app can stall subsequent events for up to the AX timeout per call, but it does not independently stall every app-specific thread because those do not exist.

## 5. Moving windows

* Frame writes are **size → position → size**, explicitly because visible-screen constraints may require resizing both before and after moving (`yabai/src/window_manager.c:731-763`).
* The writes are wrapped in an `AXEnhancedUserInterface` workaround (`yabai/src/window_manager.c:743-763`).
* The code explicitly rejects using its frame cache to skip writes because high-rate operations can make the cache stale and skip changes that should happen (`yabai/src/window_manager.c:731-740`).
* No read-back verification or retry is present in the write path (`yabai/src/window_manager.c:743-763`).
* Windows that cannot move, are nonstandard, are sticky, or are undersized/nonresizable become floating rather than tiled (`yabai/src/window_manager.c:1510-1516`); movement/resizability is checked through AX settable attributes (`yabai/src/window.c:773-799`).

## 6. Focus

* With raise: `_SLPSSetFrontProcessWithOptions(psn, wid, kCPSUserGenerated)`, then two crafted key-window event records through `SLPSPostEventRecordTo`, then `AXRaise` (`yabai/src/window_manager.c:1275-1296`, `yabai/src/window_manager.c:1329-1339`).
* Without raise: it posts old-window/new-window event records with a deliberate 40 ms sleep because some applications become confused when both arrive instantaneously, then calls `_SLPSSetFrontProcessWithOptions` and makes the window key (`yabai/src/window_manager.c:1298-1327`).
* Focus events are state-reconciled: unknown focused windows go into a lost-focus table (`yabai/src/event_loop.c:638-647`) and replay after the window is registered (`yabai/src/window_manager.c:1471-1474`).
* Inference: the forged event sequence is fragile private behavior, but it is also one of the most useful implementation details to steal if native-space windows must be focused without SIP-disabled injection.

## 7. Hotkeys and secure input

* yabai has no internal global keyboard shortcut manager. README directs users to skhd or third-party software (`yabai/README.md:30-31`, `yabai/README.md:38-40`).
* It does install a CGEventTap for mouse/gesture events, re-enables it after timeout/user-disable, and can consume modifier clicks (`yabai/src/mouse_handler.c:21-87`).
* Secure input behavior: **not found** in yabai source, as expected because keyboard hotkeys are external.

## 8. Private symbols, required/optional, SIP

### Direct private/undocumented inventory

The central inventory is `yabai/src/misc/extern.h:4-97`; additional payload-only imports are `yabai/src/osax/payload.m:44-67`. The binary links private SkyLight plus Carbon/Cocoa/CoreServices/CoreVideo (`yabai/makefile:1-4`). Framework attribution below is inference from names/linking because `extern.h` does not label frameworks.

* ApplicationServices/HIServices-ish AX private symbols: `_AXUIElementCreateWithRemoteToken`, `_AXUIElementGetWindow` (`extern.h:7-8`).
* SkyLight/SLS/CGS symbols, direct or dynamically resolved:
  `CGSGetConnectionPortById`, `SLSPerformAsynchronousBridgedWindowManagementOperation`, `mig_get_special_reply_port`, `SLSMainConnectionID`, `SLSNewConnection`, `SLSReleaseConnection`, `SLSRegisterConnectionNotifyProc`, `SLSGetWindowBounds`, `SLSGetWindowLevel`, `SLSGetWindowSubLevel`, `SLSGetWindowAlpha`, `SLSSetWindowAlpha`, `SLSSetWindowResolution`, `SLSCopyWindowProperty`, `SLSCopyManagedDisplayForWindow`, `SLSCopyBestManagedDisplayForRect`, `SLSCopySpacesForWindows`, `SLSDisableUpdate`, `SLSReenableUpdate`, `SLSNewWindow`, `SLSNewWindowWithOpaqueShapeAndContext`, `SLSReleaseWindow`, `SLSSetWindowTags`, `SLSClearWindowTags`, `SLSSetWindowShape`, `SLSSetWindowOpacity`, `SLSSetWindowBackgroundBlurRadiusStyle`, `SLSOrderWindow`, `SLSWindowIsOrderedIn`, `SLSSetWindowLevel`, `SLSSetWindowSubLevel`, `SLWindowContextCreate`, `CGRegionCreateEmptyRegion`, `CGSNewRegionWithRect`, `CGDisplayCreateUUIDFromDisplayID`, `SLSCopyManagedDisplays`, `SLSManagedDisplayGetCurrentSpace`, `SLSCopyActiveMenuBarDisplayIdentifier`, `SLSSetActiveMenuBarDisplayIdentifier`, `SLSCopyBestManagedDisplayForPoint`, `SLSManagedDisplayIsAnimating`, `SLSSetMenuBarInsetAndAlpha`, `SLSGetMenuBarAutohideEnabled`, `SLSGetRevealedMenuBarBounds`, `SLSGetDisplayMenubarHeight`, `SLSGetDockRectWithReason`, `CoreDockGetAutoHideEnabled`, `CoreDockGetOrientationAndPinning`, `SLSCopyManagedDisplayForSpace`, `SLSSpaceSetFrontPSN`, `SLSSpaceGetType`, `SLSSpaceCopyName`, `SLSCopyWindowsWithOptionsAndTags`, `SLSGetSpaceManagementMode`, `SLSCopyManagedDisplaySpaces`, `SLSProcessAssignToSpace`, `SLSProcessAssignToAllSpaces`, `SLSMoveWindowsToManagedSpace`, `CoreDockSendNotification`, `SLSMoveWindow`, `SLSCopyAssociatedWindows`, `SLSWindowQueryWindows`, `SLSWindowQueryResultCopyWindows`, `SLSWindowIteratorGetCount`, `SLSWindowIteratorAdvance`, `SLSWindowIteratorGetParentID`, `SLSWindowIteratorGetWindowID`, `SLSWindowIteratorGetTags`, `SLSWindowIteratorGetAttributes`, `SLSWindowIteratorGetLevel`, `SLSGetWindowOwner`, `SLSGetConnectionPSN`, `SLSConnectionGetPID`, `SLSGetConnectionIDForPSN`, `SLSFindWindowAndOwner`, `SLSGetCurrentCursorLocation`, `SLSWindowSetShadowProperties`, `SLSRequestNotificationsForWindows`, `SLSSetWindowTransform`, `SLSTransactionCreate`, `SLSTransactionCommit`, `SLSTransactionSetWindowTransform`, `SLSTransactionOrderWindow`, `SLSTransactionOrderWindowGroup`, `SLSTransactionSetWindowAlpha`, `SLSTransactionSetWindowSystemAlpha`, `SLSHWCaptureWindowList`, `SLSSpaceSetCompatID`, `SLSSetWindowListWorkspace` (`extern.h:4-97`).
* Process/frontmost private symbols: `_SLPSGetFrontProcess`, `_SLPSSetFrontProcessWithOptions`, `SLPSPostEventRecordTo` (`extern.h:76-82`).
* SIP inspection: `csr_get_active_config` (`yabai/src/sa.m:1-5`).
* Payload-only: `SLSMoveWindowWithGroup`, `SLSReassociateWindowsSpacesByGeometry`, `SLSGetWindowTransform`, `SLSManagedDisplaySetCurrentSpace`, `SLSShowSpaces`, `SLSHideSpaces`, plus repeats of SLS window/space/transaction functions (`payload.m:44-67`).
* Two especially fragile symbols are not linked normally but found at runtime inside the SkyLight Mach-O image: `_CGSGetConnectionPortById` and the mangled `SLSPerformAsynchronousBridgedWindowManagementOperation` (`yabai/src/yabai.c:149-150`).

### Which are required?

* Required for core operation, inference: `SLSMainConnectionID`, managed-display/space queries, `_AXUIElementGetWindow`, front-process/event functions, and many window query functions. There is no pure-public-API fallback for most of them.
* Optional/feature-specific, inference: opacity/shadow/layer/sticky/scratchpad/order/proxy animation/space mutation functions. They are unnecessary for the target user except robust space switching/creation.
* The dynamic bridged-operation symbol is optional in source: the code checks it before use and falls back to older paths (`yabai/src/space_manager.c:665-684`, `yabai/src/space_manager.c:686-704`).

### SIP requirement

* Loading/uninstalling the scripting addition requires root and partial SIP disablement: filesystem protections (`CSR_ALLOW_UNRESTRICTED_FS`) and debugging restrictions (`CSR_ALLOW_TASK_FOR_PID`) must be disabled (`yabai/src/sa.m:301-315`, `yabai/src/sa.m:350-386`).
* On arm64 it additionally requires the nvram boot argument `-arm64e_preview_abi` (`yabai/src/sa.m:393-400`).
* The payload is injected into Dock through `/Library/ScriptingAdditions/yabai.osax` (`yabai/src/sa.m:333-347`, `yabai/src/sa.m:402-410`).
* User documentation marks SIP-required: loading/uninstalling SA (`doc/yabai.asciidoc:35-44`); shadow/opacity/frame animation (`183-207`); display-space assignment (`276-279`); space switch/create/destroy/move/swap/display (`299-329`); sticky/pip/shadow/sub-layer/opacity/raise/lower/scratchpad (`426-459`); matching rule properties (`608-611`, `666-696`).

## Exact macOS 27 SIP-enabled vs scripting-addition matrix

“Works” below means code path exists in this checkout, not runtime-verified behavior on macOS 27.2.1.

### SIP enabled, no scripting addition

* Core window discovery, focus, move/resize, minimize, native fullscreen, tiling, rules, display/space queries: code paths exist through AX plus private SLS/SLPS calls (`window_manager.c:731-764`, `window_manager.c:1275-1340`, `window_manager.c:2303-2330`, `extern.h:4-97`).
* Move windows to an existing native Space: preferred path dynamically constructs `SLSBridgedMoveWindowsToManagedSpaceOperation` and passes it to `SLSPerformAsynchronousBridgedWindowManagementOperation` (`space_manager.c:665-704`). On macOS 15+ the fallback is SA first and then a compat-ID hack (`workspace.m:17-26`; `space_manager.c:675-683`). Inference: on macOS 27 the bridged operation is the important SIP-enabled path, but only runtime testing can prove Apple did not break it.
* Assign a process to a Space/all Spaces: direct `SLSProcessAssignToSpace`/`SLSProcessAssignToAllSpaces` (`space_manager.c:1078-1086`).
* Focus/switch to an existing numbered Space: first tries SA; without it falls back in `space_manager_focus_space` to synthesized high-velocity Dock swipe gestures (`space_manager.c:927-986`, `space_manager.c:989-1012`). Inference: this is not the robust instant primitive the target user wants. Also note the function returns success even though the gesture fallback can return false (`space_manager.c:1004-1012`).
* Move a window with AX size/position writes: yes (`window_manager.c:731-764`).
* Native fullscreen: yes through `AXFullscreen`, after focusing and spin-waiting through Space animation (`window_manager.c:2303-2330`).

### Requires partially disabled SIP + scripting addition

* Create/destroy spaces: `space_manager_add_space` and `space_manager_destroy_space` return scripting-addition errors without it (`space_manager.c:1041-1075`); docs confirm (`doc/yabai.asciidoc:306-314`).
* Reorder/move/swap spaces or move a Space to another display: SA paths (`space_manager.c:891-923`; docs `316-329`).
* Reliable direct display/space switching primitives: docs mark `display --space` and `space --switch` SIP-required (`doc/yabai.asciidoc:276-304`).
* Window opacity, shadow, sub-layer, sticky/pip/scratchpad, raise/lower ordering: docs mark SIP-required (`doc/yabai.asciidoc:426-459`); implementations call SA wrappers (`sa.h:12-29`, `sa.m:442-580`).
* Window frame animation proxies: SA swap operations (`sa.h:23-25`; animation usage `window_manager.c:686-704`).
* Mouse-drag window movement uses `scripting_addition_move_window` at `event_loop.c:1281` according to grep; normal tiling moves do not need it because they use AX frames.

### Target-user implication, inference

For workspaces 0-9 with instant switching and creation, yabai’s SIP-enabled story is inadequate. Moving windows to existing Spaces may be possible through the bridged operation, but robust direct numbered-space activation and Space creation are SA/SIP-dependent. The gesture fallback is a hack, not a foundation.

## 9. macOS 26/27-specific code

* Golden Gate is explicitly macOS 27 in the support macro (`yabai/src/workspace.h:4-11`).
* Startup registers different SkyLight notifications for Sequoia/Tahoe/Golden Gate and requests per-window notifications on those systems (`yabai/src/yabai.c:312-345`; `yabai/src/event_loop.c:18-36`).
* Golden Gate Mission Control detection treats type-3 Spaces named `SpacesBarWindowController` specially (`yabai/src/event_loop.c:970-990`).
* Mach message ID for window sublevel changes to `0x76E3` on Tahoe/Golden Gate versus `0x73C3` earlier (`yabai/src/window.c:930-960`).
* The macOS space workaround applies to macOS 15+ (`workspace.m:17-26`), and the dynamic bridged operation is resolved at startup (`yabai.c:149-150`).

## 10. Tabs, popups/dialogs, minimized/fullscreen, sleep/display changes

* README warns that NSDocument native tabs, such as Terminal and Finder, do not behave correctly when creating tabs and recommends avoiding them or floating them (`yabai/README.md:62-63`).
* Only root windows are eligible; child windows are floated/ignored. Misreported roles can be overridden by rules (`yabai/src/window_manager.c:1478-1497`, `yabai/src/window_manager.c:1532-1538`). Inference: this is how many popups/dialogs are excluded, but there is no AeroSpace-style elaborate dialog classifier.
* Minimized windows are observed through AX notifications (`application.c:23-26`) and excluded from normal tiling at creation (`window_manager.c:1500-1503`).
* Native fullscreen toggling first focuses the window, spin-waits for its Space to become active, sets `AXFullscreen`, then spin-waits in 100 ms loops until transition completion (`window_manager.c:2265-2330`).
* Wake is observed through `NSWorkspaceDidWakeNotification` and posted as `SYSTEM_WOKE` (`workspace.m:177-180`, `workspace.m:261-264`). Display changes use both `NSWorkspaceActiveDisplayDidChangeNotification` and CG reconfiguration callbacks (`workspace.m:157-160`, `display_manager.c:500-508`).

## 11. State model and testability

* Global state consists of process/application/window hash tables plus a table of per-Space `view` objects (`space_manager.h:10-30`). Each view owns a BSP tree of `window_node` objects with parent/left/right/zoom, split, ratio, up to 32 windows per node, layout type, gaps/padding, validity and dirty flags (`view.h:151-216`).
* Mutation logic is scattered across event handlers and manager functions, but all events are serialized through one queue/thread (`event_loop.c:1668-1741`).
* The design deliberately batches tree mutations: views are marked dirty and flushed once after final layout computation so windows are moved/resized once rather than per tree edit (`event_loop.c:203-245`).
* Testability without a real Mac is poor: tests total only 156 physical lines and the core is a single translation unit including `.c/.m` implementation files directly (`manifest.m:80-97`). Inference: this is the least testable architecture of the three.

## 12. Best idea, worst problem, irrelevant pieces

* Best idea worth stealing: **serialized central event queue**. AX callbacks only post events, and a single event-loop thread serializes reconciliation (`application.c:6-40`; `event_loop.c:1668-1741`).
* Also worth stealing: batch layout mutations and flush once (`event_loop.c:203-245`), and the exact focus event sequence if native-Space focusing is needed (`window_manager.c:1275-1340`).
* Worst design problem: dependence on a huge private API surface and Dock injection for key workspace operations (`extern.h:4-97`; `sa.m:301-410`). For the stated SIP-enabled target, this is disqualifying as a workspace model.
* Technical worst inside the core: spin-waiting in 100 ms loops for fullscreen/Space transitions (`window_manager.c:2265-2330`). Inference: this can stall the single serialized event loop and is exactly what a small WM should avoid.
* Irrelevant for the target user: borders, animations, opacity/shadow/sticky/scratchpad/pip, complex mouse controls, external bars, scratchpad recovery, huge query/rule command language, SIP-only space manipulation.

---

# 3. Amethyst

## 1. Size, language, license, minimum macOS

* Swift app using AppKit, Silica, RxSwift, KeyboardShortcuts, Sparkle, YAML/JSON libraries, and private SkyLight linkage. Dependencies are pinned in `Package.resolved`, including Silica master revision `09353df...` and KeyboardShortcuts 3.1.0 (`Amethyst/Amethyst.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved:67-84`).
* License: MIT-style license text (`Amethyst/LICENSE.md:1-18`).
* README says macOS 10.15+ (`Amethyst/README.md:20-24`), but the current app target sets `MACOSX_DEPLOYMENT_TARGET = 12` and version 0.25.0 (`Amethyst/Amethyst.xcodeproj/project.pbxproj:1084-1085`, `Amethyst/Amethyst.xcodeproj/project.pbxproj:1128-1129`). Treat 12 as the current project minimum and the README as stale or broader marketing.
* Physical-line measurement:
  * approximate core: **8,377** lines = `Managers` 2,896 + `Model` 1,861 + `Layout` 2,749 + `Events` 463 + `Categories` 85 + `AppDelegate.swift`/`main.swift` remainder.
  * preferences/view/xib: **3,001** lines.
  * all production Swift+xib+JS+default config under `Amethyst/Amethyst`: **11,976** lines.
  * tests: **6,354** Swift lines.
* Inference: after excluding UI/preferences, Amethyst’s core is broadly comparable to AeroSpace’s core, but much of its layout zoo is irrelevant to the target user.

## 2. Workspace mechanism and recovery

* Amethyst uses **native Spaces** and does not create or emulate workspaces. `Space` is just `id/type/uuid` (`Amethyst/Amethyst/Model/Space.swift:12-16`).
* Per-screen managers are assigned the current native Space by reading private managed-display-space descriptions (`Amethyst/Amethyst/Managers/Screens.swift:23-63`; `Amethyst/Amethyst/Model/Screen.swift:161-169`).
* Layouts are stored per Space UUID (`Amethyst/Amethyst/Managers/ScreenManager.swift:55-58`).
* On termination it JSON-encodes the window manager into user defaults (`Amethyst/Amethyst/AppDelegate.swift:112-123`); on launch it can decode that state when `restoreLayoutsOnLaunch` is enabled (`Amethyst/Amethyst/AppDelegate.swift:69-78`).
* Because windows stay in native Spaces, quitting does not strand them. Inference: the persisted state is layout/order state, not a window-position rescue mechanism. A crash does not run `applicationWillTerminate`, so latest layout state may be lost, but windows themselves are safe.

## 3. Window discovery and events

* Carbon application events watch launch/termination (`Amethyst/Amethyst/Managers/WindowManager.swift:221-233`; `Amethyst/Amethyst/Model/ApplicationEventHandler.swift:80-99`).
* NSWorkspace notifications watch application hide/unhide and active-Space changes (`Amethyst/Amethyst/Managers/WindowManager.swift:95-114`).
* Apps whose activation policy or launch state is initially undetermined are watched through KVO and added when regular/finished (`Amethyst/Amethyst/Managers/WindowManager.swift:415-464`).
* AX observers cover created, deminiaturized, miniaturized, focused-window, application activation, moved, resized, main-window-changed, plus per-window element-destroyed (`Amethyst/Amethyst/Model/ApplicationObservation.swift:105-177`).
* Every AX callback is dispatched back to the main queue before handling (`Amethyst/Amethyst/Model/ApplicationObservation.swift:272-290`).
* Observer subscription and window tracking retry with quadratic backoff up to six attempts (`ApplicationObservation.swift:200-227`; `WindowManager.swift:495-532`).
* Duplicate application/window additions are guarded: existing apps only re-add windows (`WindowManager.swift:285-304`), and already tracked windows are refreshed instead of duplicated (`WindowManager.swift:489-493`).
* On active Space change it re-enumerates windows for every running app, regenerates active IDs, clears tab/focus heuristics, drains queued events, and reflows all screens (`WindowManager.swift:187-214`).
* Inference: this brute-force re-enumeration is a practical workaround for inactive-Space AX limitations, but it means every Space switch is expensive.

## 4. Threading and hung applications

* Layout operations are queued on a per-screen serial `OperationQueue` backed by a utility DispatchQueue (`ScreenManager.swift:46-53`, `ScreenManager.swift:89-92`).
* Actual frame writes are forced back to the main thread using `DispatchQueue.main.sync` (`Layout/ReflowOperation.swift:212-235`).
* No `AXUIElementSetMessagingTimeout` occurrence was found in Amethyst itself. Dependency internals are not present in this checkout, so a Silica timeout cannot be ruled in or out.
* Inference: this is the worst hang design of the three. A blocked AX write can block the main thread because the utility queue synchronously waits on main; there is no source-visible timeout in Amethyst.

## 5. Moving windows

* Layouts produce frame-assignment objects; execution first computes margins and user-configured minimum width/height (`Layout/ReflowOperation.swift:161-186`).
* For the focused window, Amethyst first writes the size at the current origin to learn hidden application minimum-size constraints, reads the real frame, clamps the origin onscreen, then writes the final frame (`Layout/ReflowOperation.swift:212-235`).
* All writes go through `window.setFrame(...threshold 1...)`, implemented by Silica rather than visible in this repository (`Layout/ReflowOperation.swift:218-235`).
* There is no explicit size→position→size ordering or read-back verification in Amethyst itself. Inference: Silica may implement the primitive, but this checkout does not contain that implementation.
* Move-to-screen scales the window down to fit the target screen, writes the scaled frame if needed, then calls `move(to:)` through Silica (`Model/Window.swift:383-400`).

## 6. Focus

* Exact sequence: `GetProcessForPID`, `_SLPSSetFrontProcessWithOptions(..., wid, kCPSUserGenerated)`, two crafted `0xf8` event records through `SLPSPostEventRecordTo` with bytes `0x01` then `0x02`, then `super.raise()` (`Model/Window.swift:328-361`).
* If mouse-follows-focus is enabled it posts a synthetic mouse-move event to the HID event tap at the window center (`Model/Window.swift:363-375`).
* Focus-screen avoids acting if the currently focused window is already on that screen (`Managers/FocusTransitionCoordinator.swift:127-145`).
* I found no broader general focus-loop suppression. There is mouse/focus timing logic to avoid jumping the cursor after focus-follows-mouse (`WindowManager.swift:781-802`), but not a general recursion guard like AeroSpace.

## 7. Hotkeys and secure input

* The app imports Carbon in its hotkey manager (`Events/HotKeyManager.swift:9-11`) but registration is delegated to the external KeyboardShortcuts package (`Managers/HotKeyRegistrar.swift:10-27`).
* Shortcuts must be registered on the main thread according to the comment, and handlers are installed with `KeyboardShortcuts.onKeyUp` (`HotKeyRegistrar.swift:17-27`).
* The checkout does not contain KeyboardShortcuts’ implementation, so whether the actual registration primitive is Carbon `RegisterEventHotKey` or another mechanism cannot be proven from this checkout. The package identity/version is pinned (`Package.resolved:67-84`, visible lines 76-84 for Silica; KeyboardShortcuts pin appeared in opened file but outside the cited line range).
* Secure input behavior: **not found** in Amethyst source.

## 8. Private symbols and SIP

* Directly declared private/undocumented process symbols: `_SLPSSetFrontProcessWithOptions` and `SLPSPostEventRecordTo` (`Model/Window.swift:13-22`). `GetProcessForPID` is also manually declared there, but it is better described as deprecated Carbon/Process Manager API rather than clearly private (`Model/Window.swift:13-14`).
* `GetProcessPID` is manually declared in the Carbon event handler (`Model/ApplicationEventHandler.swift:12-15`); again it is deprecated/legacy rather than necessarily private.
* Private CGS/SkyLight APIs used through Silica/types:
  * `CGSCopySpacesForWindows(CGSMainConnectionID(), kCGSAllSpacesMask, ...)` (`Model/CGInfo.swift:57-73`).
  * `CGSCopyBestManagedDisplayForRect` (`Model/Screen.swift:146-150`).
  * `CGSCopyManagedDisplaySpaces` (`Model/Screen.swift:161-169`).
* The project links `/System/Library/PrivateFrameworks/SkyLight.framework` (`Amethyst.xcodeproj/project.pbxproj` grep-opened lines 53 and 193; framework inclusion shown in opened project excerpt around `303` in full file output). Exact declarations are not in this checkout because Silica is external.
* Required/optional inference: managed-space queries and front-process/event forging are required for its current native-Space design. Move-to-Space primitives are hidden inside Silica and cannot be fully inventoried from this checkout.
* No SIP disablement, scripting addition, or injection requirement was found. README only requires Accessibility permission (`README.md:25-31`).

## 9. macOS 26/27-specific code

* No meaningful macOS 26/27, Golden Gate, Tahoe, `#available(macOS 26/27)`, or bridged-window-management-specific code was found.
* The only `WindowManager` operating-system-related hit is the ignored bundle ID `com.apple.WindowManager` (`Categories/NSRunningApplication+Manageable.swift:18-48`), not a compatibility workaround.
* Inference: Amethyst has no source-visible preparation for macOS 27 private API changes.

## 10. Tabs, popups/dialogs, minimized/fullscreen, sleep/display changes

* Native tabs are handled heuristically: a newly appearing same-app window can replace a recently offscreen or invalid tracked window, with a 0.1-second focus-change guard (`WindowManager.swift:622-715`). The source itself calls the result “a bit wonky” during transitions (`WindowManager.swift:622-629`).
* `kAXMainWindowChangedNotification` is treated as potentially finding a new window; created notifications are deliberately ignored because main-window changes are more reliable (`ApplicationObservation.swift:330-352`).
* Only movable standard windows are managed (`Model/Window.swift` logic opened in full; exact visible lines around `shouldBeManaged` in full file). Small windows can float by user preference (`Model/Window.swift:294-306`).
* Minimized/deminimized windows are AX events (`ApplicationObservation.swift:105-177`) and map to remove/add (`ApplicationObservation.swift:335-338`). Window-limit enforcement minimizes excess windows (`ScreenManager.swift:204-247`; `WindowManager.swift:1115-1127`).
* Native fullscreen Spaces are not tiled: reflow exits unless current Space type is user (`ScreenManager.swift:262-265`), and the logging comment says fullscreen Spaces are an expected skip (`ScreenManager.swift:323-325`).
* Display parameter changes are observed through `NSApplication.didChangeScreenParametersNotification` and cause screen manager updates (`WindowManager.swift:103-108`, `WindowManager.swift:216-218`).
* No sleep/wake handling was found.

## 11. State model and testability

* State is list/layout-oriented rather than one universal tree: a global window list, per-Space last-main map, active-ID cache, deactivated PID set, and floating map (`Managers/Windows.swift:12-18`).
* Per-screen `ScreenManager`s hold layouts per Space UUID (`ScreenManager.swift:55-58`). BSP layout has its own tree internally, but the global model is not a tree.
* Reflow is centrally initiated per screen, but mutations originate across window manager/transition coordinators/layout objects. It is not a single whole-system reconcile pass.
* The best test design is pure layout output: `Layout.frameAssignments` returns assignment objects rather than directly mutating windows (`Layout/Layout.swift:57-69`).
* `WindowType` and `ScreenType` are protocols, and tests implement fake windows/screens (`AmethystTests/Model/TestWindow.swift:13-108`; `AmethystTests/Model/TestScreen.swift:13-60`). Tests total 6,354 physical Swift lines. Inference: layout algorithms are testable without a real Mac; AX/event integration is much less so.

## 12. Best idea, worst problem, irrelevant pieces

* Best idea worth stealing: **pure frame-assignment calculation separated from frame application** (`Layout/Layout.swift:57-69`; `Layout/ReflowOperation.swift:60-70`). This makes layout logic easy to test.
* Also useful: retry observer/window tracking with bounded quadratic backoff (`ApplicationObservation.swift:200-227`; `WindowManager.swift:495-532`).
* Worst design problem: **synchronous main-thread AX writes from background operations** (`ScreenManager.swift:46-53`; `ReflowOperation.swift:212-235`) with no Amethyst-visible AX timeout. Inference: one hung app can freeze the whole app.
* Second problem: every active-Space change re-enumerates all running applications’ windows and reflows every screen (`WindowManager.swift:187-214`).
* Irrelevant for the target user: many layout variants, custom JavaScript layouts, preferences UI/menu/status item, mouse resize/swap/focus-follows-mouse, HUDs, Sparkle updates, login-item management, floating-window title regex complexity, window-limit minimization.

## Critical implementation gap

Amethyst’s move-to-Space implementation is not auditable from this checkout: `AXWindow.move(toSpaceAtIndex:)` simply delegates to `super.move(toSpace:)` (`Model/Window.swift:403-405`), while `move(toSpace spaceID:)` is empty (`Model/Window.swift:407-408`). The dependency is pinned externally (`Package.resolved:77-84`) but not vendored. Therefore no claim can be made here about whether it uses CGS, AppleEvents, or another mechanism.

---

# Cross-project design conclusion for a small macOS 27.2.1 arm64 SIP-enabled WM

## Code facts

* yabai’s robust numbered-Space operations are SA/SIP-dependent (`space_manager.c:1041-1075`; `doc/yabai.asciidoc:299-329`), and SIP-enabled switching falls back to synthesized gestures (`space_manager.c:927-1012`).
* AeroSpace avoids native Spaces entirely and implements instant virtual workspaces by parking windows off-screen (`docs/guide.adoc:440-448`), at the cost of 1-pixel artifacts (`docs/guide.adoc:449-453`).
* Amethyst depends on native Spaces but provides no workspace creation/switching primitive comparable to the target need (`Screens.swift:23-63`; `WindowTransitionCoordinator.swift:169-201`).
* All three use AX writes in the broad size/position family; AeroSpace and yabai independently converge on size → position → size (`AeroSpace/Sources/AppBundle/tree/MacApp.swift:540-548`; `yabai/src/window_manager.c:750-763`).

## Inference / recommendation

1. **Use AeroSpace-style virtual workspaces**, not native Spaces, if instant 0-9 switching and back-and-forth are hard requirements with SIP enabled.
2. **Do not copy AeroSpace’s refresh-per-event architecture.** Use yabai’s serialized event-queue idea, targeted invalidation, and a periodic reconciliation safety net.
3. **Use per-app or bounded asynchronous AX execution**, not Amethyst’s synchronous main-thread writes. A small app could use one serial AX worker plus per-pid cancellation/timeouts rather than one thread per app.
4. **Keep frame mutation simple:** disable `AXEnhancedUserInterface`, write size → position → size, and verify only for focused/problematic windows rather than adding global retry complexity.
5. **Use Carbon hotkeys**, accept that secure input disables them, and show a tiny warning only if desired.
6. **The irreducible private API need is small** if virtual workspaces are chosen: `_AXUIElementGetWindow` for AX↔CGWindow identity. Everything beyond that is a danger budget, not a requirement.
7. **Accept the 1-pixel artifact or redesign parking.** On a single built-in display, bottom-corner parking is simple; with multiple displays later, AeroSpace’s corner-scoring logic is worth copying.