# Source audit: six macOS window managers

Scope: read-only inspection of the shallow checkouts under `work`. I did not build or run any project. Citations are `project/path:line`; line ranges mean the cited behavior is visible across that opened span. “Code shows” means exactly that; anything extrapolated is marked **inference**.

LOC method: counted newline-bearing non-test `.swift`/`.rs` files with a script, excluding `.git`, `target`, `.build`, and test trees. The split is approximate because architecture and directory boundaries do not perfectly match “core WM” versus extras.

## Executive conclusion for the target WM

For workspaces 0-9, instant switching, per-window assignment, floating by default, and a few tiled apps, the best source model is a much smaller hybrid of **rift** and **komorebi-for-mac**:

- Use virtual workspaces backed by off-screen parking, not native Spaces and not whole-app hiding. rift and komorebi both park windows with a 1-pixel sliver at a bottom corner; rift has the best multi-display placement logic, while komorebi has the crucial atomic screen update batch (`SLSDisableUpdate`/`SLSReenableUpdate`) (`rift/src/model/hidden_window_placement.rs:123`, `komorebi-for-mac/komorebi/src/skylight.rs:35`).
- Copy rift’s separate crash-recovery process. It is the only design here that explicitly survives SIGKILL (`rift/src/sys/window_recovery.rs:1`, `rift/src/sys/window_recovery.rs:16`).
- Copy glide/rift’s actor shape, not OmniWM’s scale: one ordered state/reconcile actor plus one AX thread per application. glide documents the coherence role of its reactor (`glide/src/actor/reactor.rs:4`) and rift spawns a user-interactive thread per app (`rift/src/actor/app.rs:616`).
- Use private SkyLight only where AX cannot do the job: window-server ID mapping, atomic compositing suppression, and focus make-key. rift’s own README claims no SIP disabling is required (`rift/README.md:39`), but no source in this audit can prove those private symbols will keep working on macOS 27.2.1.
- Do not copy FlashSpace’s whole-app hiding if Firefox windows must live independently on two workspaces: assignment is application-granular, so Firefox is either shown or hidden as one app (`FlashSpace/FlashSpace/Features/Workspaces/WorkspaceManager.swift:198`).

---

# 1. OmniWM

## 1. Size, language, license, minimum macOS

- Swift package; the package explicitly targets macOS 27 (`OmniWM/Package.swift:12`), and the app plist says `LSMinimumSystemVersion` 27.0 (`OmniWM/Info.plist`, plist dump inspected; no stable source-line numbering in the XML output).
- License: GPL-2.0-only. Source files carry that SPDX header (`OmniWM/Sources/OmniWM/Core/Layout/SideHiding.swift:1`) and the license file is GPLv2 (`OmniWM/LICENSE:1`).
- Non-test LOC, approximate:
  - `Sources/OmniWM`: 361,804 Swift LOC.
  - Within that, `Core` 285,289; `UI` 55,774; root files 8,793; QuakeTerminal 6,054; IPC 3,570; App 2,324.
  - Inside `Core`, the biggest buckets are Shell 69,073, Controller 63,959, Layout 30,933, Config 25,564, AX 14,057, Overview 10,711, Diagnostics 10,269, Input 9,373, Workspace 9,113.
  - Separate non-test extras: IPC 8,958, ctl 3,513, shell core 2,234, automation 1,756, external claims 913, catalog 654.
- **Inference:** this is not a small WM; it is a full desktop environment. Only Controller/Layout/Workspace/AX/Input/Reconcile/SkyLight are directly relevant to the target, roughly 120k LOC before narrowing further.

## 2. Workspace mechanism and recovery

- Workspaces are virtual and inactive windows are parked off-screen, not hidden by alpha or native Spaces. Horizontal parking uses the side edge: left x is `visibleFrame.minX - width + reveal`; right x is `visibleFrame.maxX - reveal`, preserving the orthogonal origin (`OmniWM/Sources/OmniWM/Core/Layout/SideHiding.swift:223`). Vertical orientation parks above/below with the analogous y formulas (`OmniWM/Sources/OmniWM/Core/Layout/SideHiding.swift:243`).
- Any positive base reveal becomes exactly one pixel (`SideHiding.swift:106`).
- OmniWM does not blindly choose a corner. It evaluates the requested edge, alternate edge, orthogonal positions, outer displays, and external obstacles using overlap area as cost (`SideHiding.swift:123`, `SideHiding.swift:259`).
- Before hiding it stores proportional position, reference monitor, and hide reason in `HiddenState` (`OmniWM/Sources/OmniWM/Core/Controller/LayoutRefreshController+WindowHiding.swift:73`).
- On ordinary stop/quit it builds restoration targets for windows parked by OmniWM or already off-screen, groups them by pid, first reveals the owning application, then restores each window asynchronously (`OmniWM/Sources/OmniWM/Core/Controller/ServiceLifecycleManager+WindowRecovery.swift:23`, `ServiceLifecycleManager+WindowRecovery.swift:58`).
- **Inference:** crash recovery is weaker than rift’s. This restoration path depends on the service getting a chance to stop cleanly, although it does detect some windows by geometry as well as recorded hidden state (`ServiceLifecycleManager+WindowRecovery.swift:33`).

## 3. Discovery and events

- Per-application AX observers are installed on dedicated per-app runloops: one window observer plus a focused-window observer (`OmniWM/Sources/OmniWM/Core/Ax/AppAXContext+Creation.swift:54`, `AppAXContext+Creation.swift:105`).
- OmniWM supplements AX with undocumented CGS/SkyLight notifications for space-window create/destroy, move, resize, ordering, ordered-in/out, and close (`OmniWM/Sources/OmniWM/Core/SkyLight/CGSEventObserver.swift:21`, `CGSEventObserver.swift:69`).
- CGS payloads are decoded into created/destroyed/frame/closed/order/visibility events and posted into normal event intake (`CGSEventObserver.swift:168`).
- `AXManager` can query SkyLight window info during full rescans (`OmniWM/Sources/OmniWM/Core/Ax/AXManager.swift:34`).
- Missed/duplicate-event handling is spread across generationed callbacks, full rescans, frame ledgers, and reconciliation rather than one simple purge. The reducer explicitly separates event domains and produces an `ActionPlan` (`OmniWM/Sources/OmniWM/Core/Reconcile/StateReducer.swift:14`).

## 4. Threading and hangs

- AX work is primarily one dedicated runloop thread per application, named `OmniWM-AX-<bundle>` and started at user-initiated QoS (`AppAXContext+Creation.swift:54`, `AppAXContext+Creation.swift:99`).
- Observers are added to that thread’s runloop (`AppAXContext+Creation.swift:114`).
- System-wide/per-app AX timeout constant is 0.5 seconds (`OmniWM/Sources/OmniWM/Core/Ax/AXManager.swift:11`).
- **Inference:** a hung application should mostly poison its own mailbox/thread rather than the whole WM. The main controller still coordinates state, so this is not complete isolation.

## 5. Moving windows

- Write ordering is deliberate: no current-frame hint means size then position; growth in either dimension means position then size; otherwise size then position (`OmniWM/Sources/OmniWM/Core/Ax/AXWindowService+FrameWrites.swift:21`).
- Writes use `AXSize` and `AXPosition` in exactly that selected order (`AXWindowService+FrameWrites.swift:152`).
- Readback verification is built into result classification: if setters succeed but the observed frame differs, failure is `verificationMismatch`; if readback fails, failure is `readbackFailed` (`AXWindowService+FrameWrites.swift:133`).
- Enhanced UI is acquired/disabled around frame batches and restored immediately or later depending on batch policy (`OmniWM/Sources/OmniWM/Core/Ax/AppAXFrameBatchWriter.swift:41`; `OmniWM/Sources/OmniWM/Core/Ax/AppAXEnhancedUIWriteScope.swift:76`).
- Minimum-size handling is not a separate clamp in this low-level writer. Accepted reality is discovered by readback and reconciled upstream (`AXWindowService+FrameWrites.swift:145`).

## 6. Focus and focus-loop prevention

- Private focus imports: `_SLPSSetFrontProcessWithOptions`, `SLPSPostEventRecordTo`, `GetProcessForPID`, and `_AXUIElementGetWindow` (`OmniWM/Sources/OmniWM/Core/PrivateAPIs.swift:16`).
- `focusWindow` resolves the PSN, calls `_SLPSSetFrontProcessWithOptions(..., kCPSUserGenerated)`, then posts synthetic key-window press/release records (`PrivateAPIs.swift:121`, `PrivateAPIs.swift:134`).
- Same-app focus handoff uses another private event-record format before the front-process and key-window operations (`PrivateAPIs.swift:80`, `PrivateAPIs.swift:162`).
- Live focus sequencing also activates the `NSRunningApplication`, performs `AXRaise`, and optionally orders windows through SkyLight (`OmniWM/Sources/OmniWM/Core/Controller/WindowFocusOperations.swift:62`).
- Focus-loop prevention is authority/intent based. External focus observations are suppressed when neither the active managed request nor recent mouse intent authorizes them (`OmniWM/Sources/OmniWM/Core/Controller/AXEventHandler+FocusObservation.swift:69`, `AXEventHandler+FocusObservation.swift:133`).

## 7. Hotkeys and secure input

- Primary hotkeys are Carbon hotkeys: `RegisterEventHotKey` plus press/release event handlers (`OmniWM/Sources/OmniWM/Core/Input/CarbonHotkeyRegistration.swift:56`, `CarbonHotkeyRegistration.swift:89`).
- A separate input-tap path exists for mouse/gesture input, but keyboard command hotkeys are not primarily a CGEventTap design (`CarbonHotkeyRegistration.swift:56`).
- Secure input is tracked with CGS events 752/753 and `IsSecureEventInputEnabled` (`OmniWM/Sources/OmniWM/Core/Input/SecureInputMonitor.swift:24`, `SecureInputMonitor.swift:140`).
- When secure input activates, OmniWM resets workspace-bar reveal and refreshes secure-input presentation (`OmniWM/Sources/OmniWM/Core/Controller/ServiceLifecycleManager.swift:222`); bootstrap treats secure input or lock screen as input-blocking state (`OmniWM/Sources/OmniWM/Core/Controller/WMController+Bootstrap.swift:36`).

## 8. Private symbols and SIP

Core/private examples actually opened:

- `_SLPSSetFrontProcessWithOptions`, `SLPSPostEventRecordTo`, `GetProcessForPID`, `_AXUIElementGetWindow` (`PrivateAPIs.swift:16`).
- `SLSRegisterConnectionNotifyProc`, `SLSRemoveConnectionNotifyProc`, `SLSRequestNotificationsForWindows`, `SLSRegisterNotifyProc`, `SLSRemoveNotifyProc` (`OmniWM/Sources/OmniWM/Core/SkyLight/SkyLightNotificationFunctions.swift:43`).
- Window query/iteration symbols such as `SLSWindowQueryWindows`, `SLSWindowIteratorGetCount`, `SLSWindowIteratorGetWindowID`, `SLSWindowIteratorGetPID`, tags, bounds, parent, and attributes (`OmniWM/Sources/OmniWM/Core/SkyLight/SkyLightQueryFunctions.swift:81`).
- Space symbols including `SLSCopyManagedDisplaySpaces`, `SLSGetActiveSpace`, `SLSCopySpacesForWindows`, and `SLSCopyWindowsWithOptionsAndTags` (`OmniWM/Sources/OmniWM/Core/SkyLight/SkyLightSpaceFunctions.swift:37`).
- Many more symbols exist for surfaces, borders, transactions, capture, appearance, window routing, menu-bar behavior, and compositing. They are irrelevant to the target feature set.
- No source found saying SIP must be disabled. The package targets macOS 27 (`OmniWM/Package.swift:12`). **Inference:** optional dynamic resolution is designed for symbol churn, but this audit cannot prove runtime success on macOS 27.2.1.

## 9. macOS 26/27-specific behavior

- Minimum target is macOS 27 (`OmniWM/Package.swift:12`).
- The app requires “Displays have separate Spaces”; bootstrap tells the user management stays paused until it is enabled (`OmniWM/Sources/OmniWM/Core/Controller/WMController+Bootstrap.swift:215`).
- Secure-input events and modern WindowServer behavior are treated as live inputs rather than compile-time-only compatibility (`SecureInputMonitor.swift:24`).

## 10. Special windows and system transitions

- Window facts include role, subrole, fullscreen button, minimize button, and fullscreen attribute collection (`OmniWM/Sources/OmniWM/Core/Ax/AXWindowService+Facts.swift:16`, `AXWindowService+Facts.swift:79`).
- Native fullscreen has explicit token remapping and lifecycle records (`OmniWM/Sources/OmniWM/Core/Workspace/WorkspaceManager+NativeFullscreen.swift:9`).
- Minimized state is tracked and committed as state rather than treated as destruction (`OmniWM/Sources/OmniWM/Core/Workspace/WorkspaceManager+WindowMinimization.swift:18`).
- **Not fully audited:** exact dialog/popup admission rules, native tab semantics, and sleep/wake recovery details beyond the secure-input/lock-screen path.

## 11. State model and testability

- OmniWM uses reducer-style reconciliation: a `WMEvent`, existing window state, current snapshot, monitors, and identity evidence produce an `ActionPlan` (`OmniWM/Sources/OmniWM/Core/Reconcile/StateReducer.swift:7`).
- Restore intent is derived rather than randomly mutated, including workspace, preferred monitor fingerprint, floating frame, normalized origin, tiling placement, and rescue eligibility (`StateReducer.swift:49`).
- This is highly testable in principle because reduction is pure-ish and trace replay exists (`StateReducer.swift:93`).
- **Inference:** architecture is good; scale is not. The reducer is embedded in a huge control plane with shell/UI/diagnostics side effects.

## 12. Best, worst, irrelevant

- **Best idea:** obstacle-aware parking geometry plus proportional hidden-state restoration. It is much better than the simplistic bottom-right park-and-pray implementations (`SideHiding.swift:123`, `LayoutRefreshController+WindowHiding.swift:73`).
- **Worst design problem:** enormous scope and accidental complexity. The WM core directory alone is 285k LOC, with Shell and Config bigger than most complete WMs in this audit.
- **Irrelevant for target:** shell, launcher, clipboard, borders, animations, scripting/catalog/automation, tab rail, overview, theming, menu UI, diagnostics.

## OmniWM extra: SkyLight replacement for AX polling and SIP/macOS 27

- The clearest polling replacement is CGS event notification for window creation/destruction, movement, resizing, ordering, visibility, and close (`CGSEventObserver.swift:21`). It covers events AX observers often miss, but AX is still needed for attributes and writes.
- Registration success/failure is tracked, and fallback firing is recorded when registration fails (`CGSEventObserver.swift:49`). That is the right defensive shape.
- **Code shown:** these are private SkyLight/CGS events, dynamically resolved and registered.
- **Not proven:** that all registrations succeed on macOS 27.2.1 with SIP enabled. Nothing in source proves runtime behavior, and the checkout was not executed. The absence of a SIP-disable instruction is evidence of intent, not proof.

---

# 2. rift

## 1. Size, language, license, minimum macOS

- Rust 2024 (`rift/Cargo.toml:1`), Apache-2.0 (`rift/LICENSE:1`).
- README says it works on macOS 13 Ventura and above and does not require disabling SIP (`rift/README.md:39`, `rift/README.md:46`).
- Non-test LOC, approximate:
  - core-ish actor 44,301 + layout engine 18,436 + sys 11,203 + model 8,092 + common 4,728 = 86,760.
  - UI 21,462; bin 1,574; IPC/root extras about 2k.
- **Inference:** the real small-WM core is still large because gestures, mission control, animations, native-space compatibility, and multi-display topology are substantial.

## 2. Workspace mechanism and recovery

- Virtual workspaces are first-class. `WorkspaceStore` owns topology while window membership is single-source-of-truth in `WindowStore` (`rift/src/model/virtual_workspace.rs:417`).
- Inactive workspace windows are parked off-screen with a 1-pixel sliver. Bottom-left x is `screen.minX - width + 1`; bottom-right x is `screen.maxX - 1`; y is `screen.maxY - 1` (`rift/src/model/hidden_window_placement.rs:127`, `hidden_window_placement.rs:130`).
- Rift evaluates four candidates (bottom/top-aligned variants and both corners), scoring overlap with other displays and choosing the minimum-overlap placement (`hidden_window_placement.rs:153`).
- Crash recovery is the standout: a separate `--recover-windows` process is installed before parking can happen because destructors and signal handlers do not run after SIGKILL (`rift/src/sys/window_recovery.rs:1`, `window_recovery.rs:16`).
- The helper detects daemon death through stdin EOF, scans running apps, finds frames hidden on every display, skips minimized/fullscreen windows, disables enhanced UI, and cascades windows back onto their nearest display (`window_recovery.rs:37`, `window_recovery.rs:54`, `window_recovery.rs:100`).
- It uses a 1-second AX timeout in the helper and a 60-second overall self-kill guard (`window_recovery.rs:43`, `window_recovery.rs:61`).

## 3. Discovery and events

- AX observers run in per-app actors; windows are discovered initially and rediscovered with bounded retry delays of 50/150/400/1000 ms (`rift/src/actor/app.rs:616`, `app.rs:642`).
- CGS/SkyLight events are central. Known IDs include window close 804, move 806, resize 807, reorder 808, unhide/hide 815/816, space-window create/destroy 1325/1326, space create/destroy 1327/1328, current-space change 1329, front-connection events 1334/1335, capabilities 1340, membership update 1342, and workspace change 1401 (`rift/src/sys/skylight.rs:159`).
- Event routing distinguishes create/destroy/space lifecycle/membership/window events and forwards them to the reactor (`rift/src/sys/window_notify.rs:135`, `rift/src/actor/window_notify.rs:202`).
- Duplicate windows and ordering hazards are handled in reactor/model logic; the source has explicit duplicate-window tests (`rift/src/actor/reactor/tests.rs:2612` found during inspection).
- Windows on other native Spaces are tracked through SkyLight space/membership/window events rather than relying only on visible AX windows (`rift/src/sys/skylight.rs:170`).

## 4. Threading and hangs

- One dedicated thread per application, named after the bundle/pid, marked user-interactive, with process-exit watching (`rift/src/actor/app.rs:616`).
- System-wide AX messaging timeout is set to 1.0 second in the daemon (`rift/src/bin/rift.rs:380`).
- The recovery helper separately uses 1.0 second and never mutates the daemon’s timeout (`rift/src/sys/window_recovery.rs:59`).
- **Inference:** a hung app blocks its own app actor and causes `CannotComplete` behavior rather than freezing all applications, but shared reactor ordering still matters.

## 5. Moving windows

- Frame writing chooses ordering based on growth/shrink: moving before growing avoids screen-edge clamping; shrinking first avoids the opposite. Mixed grow/shrink first writes an intermediate shrunk size (`rift/src/actor/app.rs:866`).
- A free-right-edge shrink gets special treatment because slow AX resizing can pull the right edge inward (`app.rs:852`).
- After writes, rift prefers a WindowServer/CGS frame fast path when it already matches; otherwise it performs AX readback (`app.rs:924`).
- It repairs confirmed mismatches with a second targeted write, re-reads, and uses observed size rather than requested size because Terminal cells and application minima can alter the accepted result (`app.rs:984`, `app.rs:1000`).
- Enhanced UI is batch-managed around writes; the exact helper is in the surrounding app actor code inspected, but the strongest opened evidence is the recovery helper’s acquire/release usage (`rift/src/sys/window_recovery.rs:87`).

## 6. Focus and focus-loop prevention

- Focus first sets `AXMain` so activation does not resurrect a window on another display (`rift/src/actor/app.rs:2283`).
- It then invokes native make-key using the window-server ID, with cancellation/authority checks before and after (`app.rs:2291`).
- If native-first activation is enough it returns `NativeOnly`; otherwise it performs `AXRaise`, with special tolerance for failure after make-key (`app.rs:2303`, `app.rs:2308`).
- Focus operations are guarded by revocable `FocusAuthority`; stale focus work is cancelled before each mutation (`app.rs:2264`).
- **Inference:** this authority model is more robust than a simple timestamp-only loop suppressor because it can cancel in-flight focus mutations.

## 7. Hotkeys and secure input

- Input is a HID event tap with a Session keyboard fallback for remote-injected/off-console events (`rift/src/actor/input.rs:1`).
- The tap handles keyboard, mouse, and native gestures and maintains two tap slots (`input.rs:101`).
- Accessibility and input-monitoring permission are checked through both `AXIsProcessTrustedWithOptions` and `IOHIDCheckAccess` (`rift/src/sys/accessibility.rs:103`).
- Secure-input-specific suppression was **not found** in the inspected input path. rift does read secure input indirectly for permissions/session state elsewhere, but no behavior equivalent to OmniWM/glide’s secure-input warning was established.

## 8. Private symbols and SIP

Opened private declarations/usages include:

- `_AXUIElementGetWindow` through AX/window-server identity mapping (`rift/src/sys/skylight.rs` and window actor usage inspected).
- `_SLPSSetFrontProcessWithOptions` and `SLPSPostEventRecordTo` (`rift/src/sys/skylight.rs:343` and focus path `rift/src/actor/app.rs:2291`).
- CGS/SLS space/window query and notification functions in `src/sys/skylight.rs`, including event registration and window/space iteration (`rift/src/sys/skylight.rs:159`).
- Synthetic native-space switching uses CGEvent/IOHID internals and has a macOS 27-specific implementation (`rift/src/sys/space_switch.rs:170`).
- README explicitly claims SIP does not need disabling (`rift/README.md:39`). **Inference:** private APIs are required for full functionality, but some focus behavior has AX fallback (`rift/src/actor/app.rs:2314`).

## 9. macOS 26/27-specific behavior

- macOS 27 native-space switching uses different gesture construction/sign and augmented session-event posting (`rift/src/sys/space_switch.rs:64`, `space_switch.rs:170`, `space_switch.rs:199`).
- macOS 27.3 changes accessibility permission targeting. rift dynamically resolves `kAXTrustedCheckOptionTargetBundleIdentifier` and `kAXTrustedCheckTargetAllApplications` only on 27.3+ (`rift/src/sys/accessibility.rs:34`, `accessibility.rs:45`).
- For the target macOS 27.2.1, that exact 27.3 branch should not activate (`accessibility.rs:36`).
- There is also a pre/post-Tahoe window-level response distinction in `src/sys/mach.rs`, seen at `rift/src/sys/mach.rs:457` during inspection.

## 10. Special windows and transitions

- README claims native macOS tabs are handled (`rift/README.md:40`).
- Window tags expose fullscreen, minimized, modal, floating, sticky, and other WindowServer properties (`rift/src/sys/skylight.rs:27`), so rift can classify much more than AX role/subrole alone.
- Display topology is deeply integrated in parking and workspace ownership (`hidden_window_placement.rs:153`, `rift/src/model/virtual_workspace.rs:623`).
- Sleep/wake specifics were **not fully established** in the opened core paths.
- Native fullscreen/minimized windows are skipped by crash recovery (`rift/src/sys/window_recovery.rs:73`, `window_recovery.rs:79`).

## 11. State model and testability

- Workspace topology is serializable and explicit; membership deliberately lives in `WindowStore` rather than duplicated inside each workspace (`rift/src/model/virtual_workspace.rs:417`).
- Layout engines are separate from actors and have extensive unit tests; hidden-window placement itself is pure geometry with tests in the same file (`rift/src/model/hidden_window_placement.rs:123`, `hidden_window_placement.rs:260`).
- Actor/reactor events are testable without driving a real Mac in many layout/model paths, though full end-to-end behavior still depends on macOS.

## 12. Best, worst, irrelevant

- **Best idea:** the separate crash-recovery process. This is exactly what a parking-based WM needs (`rift/src/sys/window_recovery.rs:1`).
- **Worst design problem:** feature breadth. Native gestures, mission control, animations, multi-layout engines, native-space synthesis, and multi-display topology make the actual complexity far beyond a small numbered-workspace WM.
- **Irrelevant for target:** mission control UI, gesture recognizers, animation polish, menus/settings UI, plugin IPC.

## rift extra: SkyLight replacement for AX polling and SIP/macOS 27

- rift is the strongest example of replacing AX polling: it subscribes to CGS events for window lifecycle, movement, visibility, ordering, space membership/capability, and workspace change (`rift/src/sys/skylight.rs:159`).
- It still uses AX observers and AX for writes/attributes; SkyLight is augmentation, not a total replacement.
- README says no SIP disablement is required (`rift/README.md:39`).
- **Not proven by source:** runtime success of every event registration on macOS 27.2.1. The 27-specific space-switch implementation proves the authors are tracking macOS 27 behavior (`rift/src/sys/space_switch.rs:170`), not that the OS guarantees these private events.

---

# 3. glide

## 1. Size, language, license, minimum macOS

- Rust 2024; license is Apache-2.0 OR MIT (`glide/Cargo.toml:5`, `glide/Cargo.toml:10`).
- Explicit minimum macOS version: **not found** in README/Cargo/source grep.
- Non-test LOC, approximate:
  - core-ish actor 16,229 + model 6,141 + sys 5,789 = 28,159.
  - testing 4,981; UI 1,981; bin 764; config 256; root/support 1,313.
- This is the smallest serious tiling WM implementation in the audit.

## 2. Workspace mechanism and recovery

- glide does **not** implement numbered virtual workspaces. It integrates with native macOS Spaces and lets the user enable management per Space (`glide/README.md:11`, `glide/src/actor/space_manager.rs:4`).
- Disabled spaces are filtered out before events reach the reactor (`space_manager.rs:4`).
- Native fullscreen spaces are excluded from management (`glide/src/actor/window_server.rs:201`).
- There is no off-screen parking problem because there is no virtual workspace hiding. Recovery is instead saved layout plus enabled-space state, restored only in the same login session (`glide/README.md:67`, `README.md:80`).

## 3. Discovery and events

- Per-app AX observers subscribe to application activation/deactivation/main-window/window-created events and window destroy/move/resize/minimize/deminimize/title events (`glide/src/actor/app.rs:219`).
- Initial windows are read only after observer registration, reducing the create-window race (`app.rs:438`).
- Duplicate window-created notifications are ignored if the window is already registered (`app.rs:731`).
- macOS Sequoia sometimes fails to send `AXUIElementDestroyed`; glide compensates by registering windows with a WindowServer watcher (`glide/src/actor/window_server.rs:69`).
- Windows on screen are obtained with `CGWindowListCopyWindowInfo` using on-screen-only/exclude-desktop options (`glide/src/sys/window_server.rs:149`).
- Active native Space IDs come from private CGS display-space APIs (`glide/src/sys/screen.rs:132`).

## 4. Threading and hangs

- One thread per application is spawned (`glide/src/actor/app.rs:162`).
- AX messaging timeout configuration: **not found**.
- Observer registration retries with exponential backoff for 2 seconds normally, 60 seconds for known slow applications such as Xcode/JetBrains/Emacs (`app.rs:478`).
- Raise sequencing has a 250 ms timeout; timed-out raises are cancelled so a hung raise cannot block all future raises forever (`glide/src/actor/raise.rs:86`, `raise.rs:195`).
- **Inference:** an unresponsive app can still stall its own app thread, but the global raise manager prevents queue-wide death by cancelling and moving on.

## 5. Moving windows

- Non-animated writes are always `AXSize` then `AXPosition` (`glide/src/actor/app.rs:1338`).
- Writes are retried up to 3 times with a 5 ms sleep, reading the frame after each write and stopping when observed matches requested (`app.rs:1335`, `app.rs:1344`).
- Enhanced UI is disabled around a write and restored afterward if it was originally enabled (`app.rs:535`).
- Animation frames are coalesced per window so stale intermediate positions do not pile up behind a slow AX application (`app.rs:90`).
- Minimum sizes are not specially clamped before write; mismatch is accepted after retry and reported through observed frame (`app.rs:1375`).

## 6. Focus and focus-loop prevention

- Focus/raise uses private `make_key_window`: `_SLPSSetFrontProcessWithOptions`, then two `SLPSPostEventRecordTo` records encoding key-window press/release (`glide/src/sys/window_server.rs:384`, `window_server.rs:409`).
- After make-key and activation waiting, it performs AX raise on each requested window (`glide/src/actor/app.rs:876`, `app.rs:920`).
- It reads back the main window instead of trusting potentially stale events (`app.rs:998`).
- Focus-loop prevention combines cancellation tokens, a cross-app raise lock, activation attribution windows, and `Quiet` markers so synthetic raises do not rewrite user selection (`app.rs:133`, `app.rs:845`).
- The raise manager drops duplicate queued requests and sequences the focus window last (`glide/src/actor/raise.rs:153`, `raise.rs:243`).

## 7. Hotkeys and secure input

- Hotkeys use an active session `CGEventTap` for key-down on a dedicated thread; matching keys are consumed (`glide/src/sys/hotkey.rs:290`, `hotkey.rs:303`).
- It requires accessibility permission as described in the README (`glide/README.md:31`).
- Secure input is explicitly supported: `IsSecureEventInputEnabled`, secure-input owner PID from the session dictionary, and CGS events 752/753 (`glide/src/sys/session.rs:95`, `session.rs:123`).
- The status actor watches secure-input changes and shows a warning when hotkeys are configured (`glide/src/actor/status.rs:91`, `status.rs:122`).

## 8. Private symbols and SIP

Opened declarations include:

- `_AXUIElementGetWindow` in ApplicationServices/AX glue (`glide/src/sys/window_server.rs:348`).
- `_SLPSSetFrontProcessWithOptions`, `SLPSPostEventRecordTo`, `_SLPSGetFrontProcess`, `SLPSGetKeyFocusProcess` in SkyLight (`window_server.rs:418`).
- `SLSMainConnectionID`, `SLSDefaultConnectionForThread`, `SLSCopyWindowsWithOptionsAndTags`, SLS connection/global notification registration, and `SLSRequestNotificationsForWindows` (`window_server.rs:435`).
- CGS space/display functions: `CGSMainConnectionID`, `CGSGetActiveSpace`, `CGSCopySpaces`, `CGSCopyManagedDisplays`, `CGSCopyManagedDisplaySpaces`, `CGSManagedDisplayGetCurrentSpace`, `CGSSpaceGetType`, `CGSCopyBestManagedDisplayForRect`, `CGSCopySpacesForWindows` (`glide/src/sys/screen.rs:392`).
- `IsSecureEventInputEnabled` from Carbon (`glide/src/sys/session.rs:141`).
- No disabled-SIP requirement found. **Inference:** these private APIs are necessary for correct multi-space/focus behavior; AX fallback would be degraded.

## 9. macOS 26/27-specific behavior

- macOS 27 WindowManager posts some notifications instead of Dock (`glide/src/actor/dock.rs:51` found during inspection).
- Secure-input events 752/753 were empirically found on macOS 26 (`glide/src/sys/session.rs:123`).
- UI has macOS 26 Liquid Glass handling (`glide/src/ui/group_bar.rs:417` found during inspection).
- No macOS 27.3 permission special-case comparable to rift was found.

## 10. Special windows and transitions

- XPC processes are filtered because some report fake standard windows (`glide/src/actor/app.rs:1280`).
- Only layers normal/floating/status are considered early; overlays/status-bar noise is filtered (`glide/src/actor/window_server.rs:23`).
- Native fullscreen spaces are not managed (`window_server.rs:201`).
- Minimize/deminimize notifications are tracked as visibility changes (`glide/src/actor/app.rs:771`).
- Screen configuration duplicates are dropped; inconsistent NS/CG screen lists are ignored and retried at 100/250 ms and further bounded delays (`window_server.rs:219`, `window_server.rs:257`).
- Loginwindow activation triggers a space refresh (`glide/src/actor/space_manager.rs:203`); Expo/ Mission Control activation suppresses trust in visible-window snapshots and forces refresh afterward (`space_manager.rs:212`).

## 11. State model and testability

- The reactor is explicitly responsible for coherence between system and model state (`glide/src/actor/reactor.rs:4`).
- Layout is a real tree, with windows/containers/selection in `LayoutTree` (`glide/src/model/layout_tree.rs:19`).
- Events are serializable and replayable; replay reconstructs a reactor and feeds recorded events (`glide/src/actor/reactor/replay.rs:21`).
- There are testing/simulation hooks and snapshot-restore tests (`glide/src/actor/reactor/testing.rs:25`, `glide/src/actor/reactor/restore_snapshots.rs:38`).

## 12. Best, worst, irrelevant

- **Best idea:** small actor architecture plus event replay. This is the most stealable engineering shape (`glide/src/actor/reactor.rs:4`).
- **Worst design problem for this target:** workspaces are native Spaces, so glide fundamentally does not solve instant numbered virtual workspaces or moving windows between logical workspaces (`glide/README.md:11`).
- **Irrelevant for target:** layout groups, mouse dragging, focus-follows-mouse, group bars, animations, update/service machinery.

---

# 4. glazewm macOS side

## 1. Size, language, license, minimum macOS

- Rust workspace; GPL-3.0 (`glazewm/LICENSE.md:1`).
- Explicit macOS minimum: **not found**.
- Non-test LOC, approximate:
  - core WM package `wm` 11,716 plus macOS/Windows platform abstraction `wm-platform` 10,514 = 22,230.
  - common 1,513; macros 1,759; watcher 181; CLI 123; IPC client 85.
- **Inference:** the macOS implementation is real but clearly a port inside a cross-platform, Windows-first codebase; many Windows branches and concepts remain.

## 2. Workspace mechanism and recovery

- On macOS the default hide method is `PlaceInCorner` (`glazewm/packages/wm-common/src/parsed_config.rs:101`).
- Hidden windows keep a 1-pixel sliver at the monitor bottom. y is `bottom - 1`; bottom-left x is `left + 1 - width`; bottom-right x is `right - 1` (`glazewm/packages/wm/src/commands/general/platform_sync.rs:351`).
- It uses `set_frame` rather than `reposition` because reposition sometimes produced incorrect positions on macOS (`platform_sync.rs:374`).
- There is no watcher on macOS because the code comments claim hidden windows are always accessible (`glazewm/packages/wm/src/main.rs:133`).
- Explicit quit/crash restoration for macOS parked windows: **not found**. **Inference:** ordinary quit may be safe because windows remain AX-accessible and can be re-managed on next start, but a crash leaves them parked until another WM/user moves them.

## 3. Discovery and events

- AX application notifications are focused-window changed and window created (`glazewm/packages/wm-platform/src/platform_impl/macos/application_observer.rs:19`).
- Window notifications are title changed, destroyed, moved, resized, deminiaturized, miniaturized (`application_observer.rs:23`).
- Observers are registered on the current runloop, and existing windows are enumerated after observer creation (`application_observer.rs:96`, `application_observer.rs:108`).
- No CGS/SkyLight window-lifecycle event stream comparable to rift/glide was found.
- Windows on other native Spaces: no complete solution found. **Inference:** because workspaces are virtual and windows remain AX-accessible even off-screen, ordinary virtual workspace members can still be manipulated, but windows in unrelated native Spaces are not robustly modeled.

## 4. Threading and hangs

- AX objects are wrapped in `ThreadBound`; all access/destruction is marshalled back to the single event-loop thread (`glazewm/packages/wm-platform/src/thread_bound.rs:9`, `thread_bound.rs:130`).
- This is not a thread-per-app design.
- AX messaging timeout: **not found**.
- **Inference:** one hung or slow application can block the shared event loop because AX calls execute synchronously there. This is the biggest architectural mismatch with rift/glide/OmniWM.

## 5. Moving windows

- `set_frame` writes `AXSize`, then `AXPosition`, then `AXSize` again (`glazewm/packages/wm-platform/src/platform_impl/macos/native_window.rs:170`).
- Enhanced UI is disabled only if originally enabled and restored afterward (`native_window.rs:258`).
- No retry loop or readback verification was found.
- Minimum-size handling is not visible in the macOS writer. **Inference:** the second size write is a workaround for apps that reflow after position, not verification.

## 6. Focus and focus-loop prevention

- Focus sequence is `_SLPSSetFrontProcessWithOptions`, then two `SLPSPostEventRecordTo` key-window records, then `AXRaise` (`native_window.rs:228`, `native_window.rs:334`, `native_window.rs:356`).
- The event records use the same Hammerspoon-derived byte layout seen in glide/rift/OmniWM (`native_window.rs:360`).
- Focus-loop prevention ignores focus events for windows currently being hidden (`glazewm/packages/wm/src/events/handle_window_focused.rs:44`).
- After close/minimize, OS/application-chosen focus is overridden for 100 ms so focus returns to the WM’s target (`handle_window_focused.rs:33`, `handle_window_focused.rs:107`).
- Hidden/off-screen windows that somehow receive focus cause activation of their owning workspace (`handle_window_focused.rs:71`).

## 7. Hotkeys and secure input

- Hotkeys use a session `CGEventTap` for key down/up (`glazewm/packages/wm-platform/src/platform_impl/macos/keyboard_hook.rs:129`).
- Tap creation failure explicitly mentions accessibility permissions (`keyboard_hook.rs:146`).
- Secure-input-specific behavior: **not found**.

## 8. Private symbols and SIP

Opened macOS private usage includes:

- `_SLPSSetFrontProcessWithOptions` and `SLPSPostEventRecordTo` in the macOS FFI layer (`glazewm/packages/wm-platform/src/platform_impl/macos/native_window.rs:334`).
- Deprecated Process Serial Number APIs, still used because they work (`glazewm/packages/wm-platform/src/platform_impl/macos/ffi.rs:41` seen during inspection).
- AX private `_AXUIElementGetWindow`: not established in the opened macOS files; window identity appears to use `WindowId` obtained elsewhere. **Not found** in the targeted files.
- No SIP-disable requirement found.

## 9. macOS 26/27-specific behavior

- No macOS 26/27-specific code or comments were found in targeted grep beyond general platform support. **Not found.**
- There is a sleep/wake/display workaround, but it is not explicitly versioned (`glazewm/packages/wm-platform/src/platform_impl/macos/display_listener.rs:82`).

## 10. Special windows and transitions

- Only role `AXWindow` and subrole `AXStandardWindow` are managed on macOS; dialogs/popups/sheets are therefore mostly excluded (`glazewm/packages/wm/src/commands/window/manage_window.rs:98`).
- Native fullscreen maximization writes `AXFullScreen` (`glazewm/packages/wm-platform/src/platform_impl/macos/native_window.rs:220`).
- Miniaturize/deminiaturize events are observed (`application_observer.rs:29`).
- Display notifications after sleep/wake are coalesced for five seconds because macOS emits several notifications and displays take 1-2 seconds to appear online (`display_listener.rs:82`).
- Native tabs: no explicit handling found in the targeted macOS implementation.

## 11. State model and testability

- State is a container tree: root -> monitors -> workspaces -> split containers/windows (`glazewm/packages/wm/src/wm_state.rs:30`).
- Mutations queue a `PendingSync`; `platform_sync` then applies focus, redraws containers/workspaces, cursor jumps, effects, and clears the queue (`glazewm/packages/wm/src/commands/general/platform_sync.rs:21`).
- This is a single reconcile/redraw pass in shape, though event handlers mutate the tree first.
- Testability without a real Mac is limited in the macOS platform layer because `ThreadBound`, AX elements, and runloops are concrete; some model/command logic can still be tested.

## 12. Best, worst, irrelevant

- **Best idea:** the `PendingSync` + `platform_sync` boundary. It is simple and easy to reason about (`platform_sync.rs:21`).
- **Worst design problem:** synchronous AX on one event-loop thread. A slow app can stall everything (`thread_bound.rs:130`).
- **Irrelevant for target:** Windows-specific watcher/cloak/z-order/effects, tray, broad cross-platform abstraction, borders/opacity.

---

# 5. komorebi-for-mac

## 1. Size, language, license, minimum macOS

- Rust workspace; license is custom Komorebi License 2.0.0 (`komorebi-for-mac/LICENSE.md:1`). It permits personal/research/hobby use “without any anticipated commercial application,” so it is not a normal permissive or copyleft license (`LICENSE.md:42`).
- Explicit minimum macOS version: **not found**.
- Non-test LOC, approximate:
  - main `komorebi` crate 25,294.
  - bar 7,597; komorebic CLI 2,536.
  - Within the main crate, root files dominate at 21,444; accessibility 666; core support 1,045; border manager 1,037; animation 933.
- **Inference:** the core is medium-sized but tangled because much logic sits in large root modules and global statics.

## 2. Workspace mechanism and recovery

- Virtual workspaces use off-screen parking. Bottom-left x is `screen.x - (width - 1)`, bottom-right x is `screen.x + screen.width - 1`, and y is bottom minus 1 (`komorebi-for-mac/komorebi/src/lib.rs:327`, `lib.rs:335`).
- Original frames are stored in global `WINDOW_RESTORE_POSITIONS` (`komorebi-for-mac/komorebi/src/lib.rs:114`).
- Hiding writes position then size to the hidden frame after saving the original frame once (`komorebi-for-mac/komorebi/src/window.rs:507`).
- Restore writes the stored position then size and removes the restore entry (`komorebi-for-mac/komorebi/src/window.rs:558`).
- Switching workspace hides all nonfocused workspaces, restores the focused one, and holds screen compositing in `BatchedUpdates` so the user does not see both workspaces mixed during slow per-window operations (`komorebi-for-mac/komorebi/src/monitor.rs:241`).
- `BatchedUpdates` uses private `SLSDisableUpdate` and `SLSReenableUpdate`; dropping the guard re-enables compositing even on early return (`komorebi-for-mac/komorebi/src/skylight.rs:16`, `komorebi-for-mac/komorebi/src/skylight.rs:35`).
- Ctrl-C/controlled shutdown exits the runloop and calls `restore_all_windows(false)` before process exit (`komorebi-for-mac/komorebi/src/main.rs:283`, `komorebi-for-mac/komorebi/src/main.rs:330`). `restore_all_windows` iterates every monitor/workspace/container/window and calls `restore` (`komorebi-for-mac/komorebi/src/window_manager.rs:1251`).
- Crash recovery: **not found**. The restore map is process memory, so SIGKILL loses it. **Inference:** windows remain parked off-screen after a hard crash.

## 3. Discovery and events

- AX observers are registered for applications on the main CFRunLoop; observer registration retries five times with 100 ms sleeps because Chromium apps are flaky (`komorebi-for-mac/komorebi/src/application.rs:130`).
- Events are sent into a bounded crossbeam channel of 20; when full, notifications are dropped (`komorebi-for-mac/komorebi/src/window_manager_event_listener.rs:6`, `komorebi-for-mac/komorebi/src/window_manager_event_listener.rs:21`).
- A separate event-processing thread locks one global `Arc<Mutex<WindowManager>>` for every event (`komorebi-for-mac/komorebi/src/process_event.rs:66`).
- A passive HID `CGEventTap` observes left-mouse-up/key-up only to synthesize missing move/resize end and tab-drag window discovery events (`komorebi-for-mac/komorebi/src/input_event_listener.rs:26`, `komorebi-for-mac/komorebi/src/input_event_listener.rs:84`).
- A reaper thread handles invalid windows and mouse/key-up recovery; a workspace reconciler handles cross-workspace focus drift with a cooldown. Those files/lines were inspected (`komorebi-for-mac/komorebi/src/reaper.rs:40`; `komorebi-for-mac/komorebi/src/workspace_reconciliator.rs:23`).
- Windows on other native Spaces: native space changes mostly destroy/update borders and return early rather than managing across spaces (`komorebi-for-mac/komorebi/src/process_event.rs:110`).

## 4. Threading and hangs

- AX observers run on the main CFRunLoop, but event mutation happens on one worker thread behind a single global mutex (`komorebi-for-mac/komorebi/src/process_event.rs:66`).
- There is no thread per app.
- AX messaging timeout: **not found**.
- **Inference:** a hung app can block the single event-processing thread while it holds the global WM mutex, effectively freezing management. The reaper mitigates stale windows, not synchronous AX hangs.

## 5. Moving windows

- Direct positioning writes position first, then size (`komorebi-for-mac/komorebi/src/window.rs:679`).
- Hiding/restoring also writes point then size (`komorebi-for-mac/komorebi/src/window.rs:538`, `komorebi-for-mac/komorebi/src/window.rs:568`).
- Animations temporarily remove move/resize AX notifications to prevent self-feedback, then restore them; direct fallback occurs if animation setup fails (`komorebi-for-mac/komorebi/src/window.rs:690`, `komorebi-for-mac/komorebi/src/window.rs:727`).
- No systematic retry or readback verification was found.
- Enhanced UI handling: **not found** in the targeted files.
- Minimum-size behavior is not clamped by the writer; accepted size is whatever the application permits.

## 6. Focus and focus-loop prevention

- Focus first tries dynamically resolved private `_SLPSSetFrontProcessWithOptions` as user-generated (`komorebi-for-mac/komorebi/src/window.rs:738`; dynamic loading in `komorebi-for-mac/komorebi/src/skylight.rs:80`).
- If that fails, it falls back to `NSRunningApplication.activateWithOptions`, then sets `AXMain` (`komorebi-for-mac/komorebi/src/window.rs:743`, `komorebi-for-mac/komorebi/src/window.rs:786`).
- Tabbed applications use the current main window when the stored element is invalid, avoiding stale tab elements (`komorebi-for-mac/komorebi/src/window.rs:762`).
- After three consecutive private front-process failures, komorebi stops trying the private API and activates applications the normal way (`komorebi-for-mac/komorebi/src/skylight.rs:172`, `komorebi-for-mac/komorebi/src/skylight.rs:181`).
- Focus-loop prevention is not a single authority mechanism. It is scattered across already-moved handles, workspace reconciliation cooldowns, and event ordering. **Inference:** this is weaker than glide/rift.

## 7. Hotkeys and secure input

- komorebi itself does not implement command hotkey interception in the inspected source. The CLI tells users to use skhd (`komorebi-for-mac/komorebic/src/main.rs:1542` seen during inspection).
- Its own `CGEventTap` is passive/default for left-mouse-up/key-up recovery, not general hotkeys (`komorebi-for-mac/komorebi/src/input_event_listener.rs:84`).
- Secure-input behavior: **not found**.

## 8. Private symbols and SIP

Opened private symbols include:

- `_AXUIElementGetWindow` (`komorebi-for-mac/komorebi/src/accessibility/private.rs:12` inspected).
- `CGSMainConnectionID`, `CGSGetActiveSpace`, `SLSDisableUpdate`, `SLSReenableUpdate` (`komorebi-for-mac/komorebi/src/skylight.rs:16`).
- Optional dynamically resolved `GetProcessForPID` and `_SLPSSetFrontProcessWithOptions` (`komorebi-for-mac/komorebi/src/skylight.rs:80`, `komorebi-for-mac/komorebi/src/skylight.rs:120` inspected).
- No SIP-disable requirement found.
- The private focus API is explicitly optional: dynamic symbol lookup failure must not prevent startup (`komorebi-for-mac/komorebi/src/skylight.rs:7` seen during inspection).

## 9. macOS 26/27-specific behavior

- The main runloop explicitly processes NSApplication events because display reconfiguration callbacks work on Tahoe that way (`komorebi-for-mac/komorebi/src/main.rs:311`). Tahoe is macOS 26 naming/context; the source does not state a version number there.
- No macOS 27-specific permission or WindowManager workaround was found in targeted grep.

## 10. Special windows and transitions

- Native tabs receive substantial special logic: tabbed apps compare window IDs/frames, detect first-tab destruction, update stored elements, and avoid treating same-geometry separate windows as tabs (`komorebi-for-mac/komorebi/src/process_event.rs:211`, `komorebi-for-mac/komorebi/src/process_event.rs:232`).
- Screen lock pauses when `loginwindow` activates and unpauses when it deactivates (`komorebi-for-mac/komorebi/src/process_event.rs:89`).
- Native Space changes only update/destroy borders and then return early (`komorebi-for-mac/komorebi/src/process_event.rs:110`).
- Minimized windows are extracted into `minimized_windows` and restored from there on deminimization (`komorebi-for-mac/komorebi/src/window_manager.rs:83`; `komorebi-for-mac/komorebi/src/process_event.rs:796` seen during inspection).
- Display add/remove/resize callbacks feed monitor reconciliation (`komorebi-for-mac/komorebi/src/display_reconfiguration_listener.rs:13`).
- Dialog/popup admission rules were not fully isolated in this pass; the code has application/window matching rules rather than one simple standard-window-only filter.

## 11. State model and testability

- State is a nested ring/tree: `WindowManager` -> monitors -> workspaces -> containers -> windows, plus global maps for minimized and known windows (`komorebi-for-mac/komorebi/src/window_manager.rs:70`).
- Mutation is scattered across large `process_event`/command methods behind one global mutex, not a reducer or single pure reconcile pass.
- Many pure helpers are testable, and `BatchedUpdates` has test-only counting (`komorebi-for-mac/komorebi/src/skylight.rs:28`), but full behavior is tightly coupled to macOS concrete AX objects and global statics.

## 12. Best, worst, irrelevant

- **Best idea:** `SLSDisableUpdate`/`SLSReenableUpdate` around workspace switching. This is the difference between “instant” and visibly cascading windows (`komorebi-for-mac/komorebi/src/skylight.rs:35`).
- **Worst design problem:** bounded channel drops events when full, while a single global mutex processes everything (`komorebi-for-mac/komorebi/src/window_manager_event_listener.rs:21`; `komorebi-for-mac/komorebi/src/process_event.rs:66`). Dropped lifecycle events plus global serialization are a bad combination.
- **Irrelevant for target:** bar, animations, borders, layouts far beyond simple tiling/floating, extensive application-rule machinery.

---

# 6. FlashSpace

## 1. Size, language, license, minimum macOS

- Swift/SwiftUI app; GPL-3.0 (`FlashSpace/LICENSE:1`).
- README requirement is macOS 14.0 or later (`FlashSpace/README.md:15`).
- Non-test LOC, approximate:
  - Features 11,184; CLI feature code 952 inside Features plus separate FlashSpaceCLI package about 1,193.
  - Accessibility helpers 398; UI 235; Extensions 530; App 351; Utils 316.
  - Within Features: Settings 3,734, Workspaces 1,387, SpaceControl 871, WorkspaceSwitcher 704, MainScreen 687, HotKeys 562, FocusManager 437, PiP 430, Gestures 287.
- **Inference:** the actual workspace mechanism is tiny; most of the app is settings/UI/CLI/profiles.

## 2. Workspace mechanism and recovery

- FlashSpace workspaces are application-assignment lists, not per-window virtual workspaces. Activation shows/raises apps assigned to the workspace, then hides regular running apps not assigned to it (`FlashSpace/FlashSpace/Features/Workspaces/WorkspaceManager.swift:152`, `WorkspaceManager.swift:198`).
- Hiding is whole-app `.hide()` unless PiP/corner-hidden special handling applies (`WorkspaceManager.swift:217`).
- Activation sequence is: remember hidden state, update active workspace, deactivate replaced workspaces, open apps, show apps, hide apps, run integration, then schedule a second hide pass after 0.2 seconds because some apps do not hide properly (`WorkspaceManager.swift:425`, `WorkspaceManager.swift:441`).
- PiP/corner hiding is different from workspace hiding. It stores original frames, moves non-PiP windows to a screen corner, and restores the original position later (`FlashSpace/FlashSpace/Features/PictureInPicture/PictureInPictureManager.swift:104`, `PictureInPictureManager.swift:119`).
- Corner selection prefers bottom-right in window coordinates, falling back to bottom-left if screen topology makes the right corner visible on another display (`PictureInPictureManager.swift:141`).
- PiP/corner windows are restored on SIGTERM/SIGINT and ordinary app termination (`PictureInPictureManager.swift:191`; `FlashSpace/FlashSpace/App/AppDelegate.swift:47`).
- Crash recovery: **not found**. Signal handlers do not help SIGKILL/panic, and normal app-hide state is owned by the applications anyway.

## 3. Discovery and events

- Primary tracking is `NSWorkspace.didActivateApplicationNotification`, not a full AX window-event system (`WorkspaceManager.swift:105`).
- AX is used narrowly for window frames/focus/PiP detection. PiP focus observation registers `AXFocusedWindowChanged` for one app (`PictureInPictureManager.swift:200`).
- Screen parameter changes clear active/most-recent workspace mappings (`WorkspaceManager.swift:87`).
- Missed hide operations are handled by the delayed second hide pass (`WorkspaceManager.swift:441`).
- Windows on other Spaces/workspaces are not individually modeled; app membership is the entire model.

## 4. Threading and hangs

- Most work runs on the main app/RunLoop through Combine publishers and `NSRunningApplication` synchronous convenience methods (`WorkspaceManager.swift:72`).
- AX messaging timeout: **not found**.
- **Inference:** because AX use is narrow and mostly not continuous tiling, hang exposure is lower than in a tiling WM; still, synchronous AX frame reads/writes on the main thread can freeze UI.

## 5. Moving windows

- FlashSpace is not a tiling window manager and does not normally write frames for workspace switching.
- PiP/corner hiding writes only position, after capturing the previous frame (`PictureInPictureManager.swift:128`).
- Restore writes only the original position (`PictureInPictureManager.swift:104`).
- No size/position ordering policy, retries, enhanced UI handling, readback verification, or minimum-size logic was found for these writes.

## 6. Focus and focus-loop prevention

- Workspace focus is application-level `NSRunningApplication.activate()` after raising candidate apps; no private SLPS sequence is used (`WorkspaceManager.swift:176`, `WorkspaceManager.swift:187`).
- Directional focus chooses a visible window by frame geometry, calls AX focus on the window, then activates the app (`FlashSpace/FlashSpace/Features/FocusManager/FocusManager.swift:191`, `FocusManager.swift:213`).
- Focus churn is suppressed by stopping the focus observer while programmatically showing/hiding and by refreshing `lastWorkspaceActivation` after activation; delayed system focus notifications are ignored based on that timestamp (`WorkspaceManager.swift:163`, `WorkspaceManager.swift:436`).
- **Inference:** this is adequate for app-level switching but not precise multi-window focus.

## 7. Hotkeys and secure input

- Keyboard shortcuts use the external `KeyboardShortcuts` package. FlashSpace registers key-down handlers through `KeyboardShortcuts.onKeyDown` (`FlashSpace/FlashSpace/Features/HotKeys/HotKeysManager.swift:11`, `HotKeysManager.swift:48`).
- The checkout does not include the implementation of that package, so Carbon versus CGEventTap cannot be proven here. **Not found.**
- Gestures use an active/default `CGEventTap` at HID level and re-enable it after timeout/user disable (`FlashSpace/FlashSpace/Features/Gestures/SwipeManager.swift:50`, `SwipeManager.swift:107`).
- Secure-input behavior: **not found**.

## 8. Private symbols and SIP

- No private SkyLight/SLPS/CGS symbols were found in the inspected workspace/hotkey/PiP paths.
- FlashSpace mostly uses public AppKit/AX. No SIP-disable requirement found.
- **Not fully audited:** implementation internals of the external `KeyboardShortcuts` dependency.

## 9. macOS 26/27-specific behavior

- Some UI code has `#available(macOS 26.0)` branches, e.g. the workspace switcher (`FlashSpace/FlashSpace/Features/WorkspaceSwitcher/WorkspaceSwitcher.swift:194` found during inspection).
- README mentions macOS 15 window move/resize features (`FlashSpace/README.md:326` found during inspection).
- No macOS 27-specific WM workaround was found.

## 10. Special windows and transitions

- Minimized apps are raised during show if necessary (`WorkspaceManager.swift:179`).
- PiP windows are special-cased so non-PiP windows can be corner-hidden while the PiP remains visible (`PictureInPictureManager.swift:58`).
- Multi-display PiP is unsupported in static/display-specific configurations (`PictureInPictureManager.swift:66`).
- Screen parameter changes reset workspace-display mappings (`WorkspaceManager.swift:87`).
- Native fullscreen, native tabs, dialogs/popups, sleep/wake: no comprehensive handling found in the inspected core.

## 11. State model and testability

- State is simple profile/workspace arrays plus mutable dictionaries in `WorkspaceManager`; workspace assignment is app objects, not windows (`FlashSpace/FlashSpace/Features/Workspaces/WorkspaceRepository.swift:12`, `WorkspaceManager.swift:29`).
- Mutations are scattered across managers and publishers; there is no single reconcile pass.
- This is easy to understand but hard to prove correct under asynchronous activation/hide ordering. Much of it can be unit-tested with mocked workspace repositories, but actual behavior depends on macOS app hiding.

## 12. Best, worst, irrelevant

- **Best idea:** extreme simplicity. If whole-app workspaces are acceptable, `NSWorkspace` activation/hiding avoids most private API risk.
- **Worst design problem:** whole-app hiding is the wrong granularity for real window workspaces and causes visible/focus side effects; the delayed second hide is evidence of fighting the OS (`WorkspaceManager.swift:441`).
- **Irrelevant for target:** profiles, menu UI, workspace switcher UI, SpaceControl, integrations, floating-app UI, PiP feature.

## FlashSpace extra: app-hide cost/breakage vs off-screen parking for the target user

Target scenario: mostly one app per workspace, but Firefox windows on two workspaces.

- **Code shown:** assignment is by `MacApp` bundle identity and workspace activation computes running regular apps to show/hide (`WorkspaceManager.swift:152`, `WorkspaceManager.swift:198`). There is no per-window workspace membership in `WorkspaceRepository`; `apps` are the unit (`WorkspaceRepository.swift:77`).
- Therefore Firefox cannot have one window visible on workspace 1 and another on workspace 2 through FlashSpace’s normal mechanism. Switching to either workspace shows/raises Firefox as an app; switching away hides the whole Firefox app.
- **Inference:** even in the mostly-one-app case, app hiding is semantically cheaper than parking because there are no hundreds of AX frame writes and no off-screen crash litter. But it is not instant or clean: macOS app hide/show is animated/asynchronous, apps can refuse/delay, and FlashSpace itself compensates with a second hide after 0.2 seconds (`WorkspaceManager.swift:441`).
- For the target user, off-screen parking is the correct mechanism despite higher implementation cost. Per-window parking can put Firefox window A in workspace 1 and window B in workspace 2; app hide fundamentally cannot.

---

# Cross-project answers that matter for design

## Parking coordinates worth copying

- rift: bottom-left `(screen.minX - width + 1, screen.maxY - 1)`; bottom-right `(screen.maxX - 1, screen.maxY - 1)`, plus alternate top-aligned side parking to avoid lower displays (`rift/src/model/hidden_window_placement.rs:130`).
- komorebi: same basic bottom-corner formulas (`komorebi-for-mac/komorebi/src/lib.rs:327`).
- glazewm: same 1-pixel bottom-corner idea (`glazewm/packages/wm/src/commands/general/platform_sync.rs:351`).
- OmniWM: side-edge parking with obstacle-aware cost rather than fixed corners (`OmniWM/Sources/OmniWM/Core/Layout/SideHiding.swift:223`).
- For one built-in display today, the simple bottom-right formula is enough. Keep the candidate-scoring seam for future monitors.

## Atomicity

- komorebi is the only audited project with an explicit compositing batch around workspace switching (`komorebi-for-mac/komorebi/src/skylight.rs:35`). Steal this.
- OmniWM has transaction/private surface machinery, but its scale makes it harder to extract confidently.
- rift without batching still mitigates slow applications through frame-write ordering/reconciliation, but visible tearing is conceptually possible.

## Crash recovery

- rift is the only design that survives SIGKILL by construction (`rift/src/sys/window_recovery.rs:1`).
- komorebi handles controlled Ctrl-C/quit only (`komorebi-for-mac/komorebi/src/main.rs:330`).
- OmniWM handles service stop/quit, not hard crash as robustly (`OmniWM/Sources/OmniWM/Core/Controller/ServiceLifecycleManager+WindowRecovery.swift:58`).
- glazewm has no macOS watcher because it assumes hidden windows remain accessible (`glazewm/packages/wm/src/main.rs:133`).
- FlashSpace restores only its corner-hidden windows on signals/ordinary termination (`FlashSpace/FlashSpace/Features/PictureInPicture/PictureInPictureManager.swift:191`).

## Threading

- Best: one AX thread per app (rift, glide, OmniWM). This isolates slow apps.
- Acceptable for a tiny first version: one AX worker thread plus strict timeouts, but know that one app can stall it.
- Worst: synchronous AX on the single main event loop (glazewm) or main app thread (FlashSpace), though FlashSpace does little AX work.

## Frame writes

- Most sophisticated: rift. It accounts for grow/shrink direction, mixed-axis changes, edge clamping, application minima, WindowServer fast-path verification, and repair (`rift/src/actor/app.rs:866`).
- Simplest useful baseline: glide’s size-then-position, 3 retries, 5 ms apart, with readback (`glide/src/actor/app.rs:1335`).
- OmniWM’s direction-sensitive ordering is also good (`OmniWM/Sources/OmniWM/Core/Ax/AXWindowService+FrameWrites.swift:21`).
- komorebi/glazewm are weaker because they lack systematic verification/retry.

## Focus

- The reliable private sequence is broadly consistent across glide/rift/glazewm/OmniWM: make the target main/key via `_SLPSSetFrontProcessWithOptions` plus two `SLPSPostEventRecordTo` records, then conditionally `AXRaise` (`glide/src/sys/window_server.rs:384`; `rift/src/actor/app.rs:2283`; `glazewm/packages/wm-platform/src/platform_impl/macos/native_window.rs:228`; `OmniWM/Sources/OmniWM/Core/PrivateAPIs.swift:134`).
- Set `AXMain` before activation when you need the exact window, as rift does (`rift/src/actor/app.rs:2283`).
- Use revocable authority/generation, not just timestamps, if implementing focus commands.

## Hotkeys

- Carbon `RegisterEventHotKey` is simpler and less invasive, used by OmniWM (`OmniWM/Sources/OmniWM/Core/Input/CarbonHotkeyRegistration.swift:89`).
- CGEventTap is more flexible and can consume keys, used by glide/rift/glazewm, but it has input permission, secure-input, and reliability consequences.
- For target hotkeys that do not need key-up/chords, Carbon is probably enough. If secure input is active, hotkeys should be expected not to arrive; surface that state rather than pretending commands are broken.

## Fit against target needs

| Project | Workspaces 0-9/per-window | Move window to workspace | Floating default + few tiled | Complexity fit |
|---|---:|---:|---:|---:|
| OmniWM | yes, but huge | yes | yes | terrible |
| rift | yes | yes | yes | too large but best reference |
| glide | no virtual numbered workspaces | not the target model | yes tiling-native | excellent architecture, wrong workspace model |
| glazewm macOS | yes | yes | yes | small-ish but threading/recovery weak |
| komorebi-for-mac | yes | yes | yes | good mechanisms, tangled implementation |
| FlashSpace | no, app-granular | app only | no tiling | wrong primitive |

## Recommended steal list

1. rift’s crash-recovery helper (`rift/src/sys/window_recovery.rs:16`).
2. komorebi’s `BatchedUpdates` workspace switch (`komorebi-for-mac/komorebi/src/skylight.rs:35`).
3. rift/glide’s per-app AX threads (`rift/src/actor/app.rs:616`; `glide/src/actor/app.rs:162`).
4. glide’s reactor/event replay shape (`glide/src/actor/reactor.rs:4`).
5. rift’s frame reconciliation (`rift/src/actor/app.rs:866`).
6. rift’s `AXMain` before private make-key (`rift/src/actor/app.rs:2283`).
7. OmniWM/glide’s secure-input visibility (`OmniWM/Sources/OmniWM/Core/Input/SecureInputMonitor.swift:24`; `glide/src/sys/session.rs:123`).

## Recommended avoid list

1. Whole-app hiding as the workspace primitive (FlashSpace).
2. Synchronous AX on the main/shared event-loop thread (glazewm).
3. Dropping events when a bounded channel fills without a resync protocol (komorebi).
4. OmniWM’s total scope; steal ideas, not architecture wholesale.
5. Depending on undocumented SkyLight for everything. Use it only where it buys correctness AX cannot provide, and dynamically degrade.
