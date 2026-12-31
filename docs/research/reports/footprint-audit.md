> Report of a research agent from 2026-12-30, as it was written. [Footprint](../22-footprint.md) says what was checked.

# Work audit: cajon source (commit e8efd4b, cajon)

Scope: static read of Sources/, docs/design.md, tests. No cajon/window-tests/bench run, no measurement made by me.
Measured numbers quoted (332 windows, 3.8 ms per CGWindowListCopyWindowInfo, 0.21 ms per CGWindowListCreateDescriptionFromArray for 6 windows, ~50 ms switch) come from common.txt.
Legend: **[N]** needed · **[R]** repeated without need (same value already known in this tick/work) · **[E]** possible to replace by an event · **[C]** needed for correctness, keep with caveat.
Symbols: N tracked windows · V visible windows · P parked windows · A arriving windows in a switch · L leaving windows · E tracked apps · M_i windows of app i · D displays · m missing windows in one refresh.

Known findings from common.txt (not repeated as findings here, still listed in the paths): 5 s timer lists all windows 4×; process scan for other managers; journal keeps 1,000 decoded entries.

---

## 1. One tick of the 5 s timer, no changes

Timer: Runner.swift:88-95 (Timer 5 s, tolerance 2 s, RunLoop.main .common).

Ordered work:

1. `checkStatus()` (Runner.swift:101-108)
   1. `manager.evaluate()` (Manager.swift:294-314)
      - `AXIsProcessTrusted()` (Runner.swift:390) — 1. **[N]** no notification for a permission change (Runner.swift:86-87).
      - `System.otherManager()` (System.swift:83-100): `NSWorkspace.shared.runningApplications` ×1 (array of all apps) + `processNames()` (System.swift:103-114): `proc_listallpids(nil,0)`, `proc_listallpids(&ids,size)`, then `proc_name` per pid with a fresh 256-byte `[UInt8]` per pid. **[E]** for bundle apps only (NSWorkspace didLaunch/didTerminate already call evaluate, Runner.swift:211-217); plain processes (yabai, rift…) have no notification, so polling is needed. Already-known finding.
   2. `System.isLocked()` (Runner.swift:103) → `CGSessionCopyCurrentDictionary()` (System.swift:49-52) ×1. **[N]** no unlock notification (design.md:104, Runner.swift:86).
   3. `manager.noteWindows()` (Manager.swift:594-597)
      - `canSeeWindows` (600-602): `isLocked()` → `CGSessionCopyCurrentDictionary()` (2nd this tick, **[R]** pass the value) + `System.layout()` #1 (System.swift:9-30: `CGGetActiveDisplayList`, `NSScreen.screens`, per display `CGDisplayCreateUUIDFromDisplayID` + `CFUUIDCreateString` + `CGDisplayBounds` ×2 (frame, usable) + `localizedName`, plus `Layout.init` dedupe/sort). **[N]** once, **[R]** ×5 more below.
      - `work(cause:"macos", trigger:"windows changed")` (1159-1193):
        - reset `calls`/`moves`, `app.spent`, `before = state`, `knownWindows = Set(...)`, `parkedBefore`, `placesBefore`, `alarm(10)`.
        - `followDrags()` (799-819): `System.layout()` #2 **[R]**; on D=1 returns at the guard; on D>1 `System.windowFrames()` #1 **[C]** macOS does not report the end of a drag (design.md:98).
        - `rememberPlaces()` (1052-1064): `System.layout()` #3 **[R]**; `System.windowFrames()` #1/#2 **[C]** captures the person's last moves/resizes; allocates shown set + frame dictionary; `places.remember` copies layout tuple + frames dict.
        - body empty.
        - `rememberPlaces()` again (1180): `System.layout()` #4 **[R]**, `System.windowFrames()` #2/#3 **[R]** identical to the first when body moved nothing.
        - `alarm(0)`. `changed` false, `places == placesBefore` true (same layout, same frames) → no `save()`; `failed` false → no `record()`. No JSON, no file write.
        - `onChange()` → `Runner.updateScreen()` (Runner.swift:129-132):
          - `manager.menuTitle()` (Manager.swift:1273-1284): `System.layout()` #5 **[R]**; `System.secureInputHolder()` (System.swift:73-80): `IsSecureEventInputEnabled()` ×1 **[N]** (no notification), plus `CGSessionCopyCurrentDictionary` + `NSRunningApplication(pid)` only when Secure Input is on.
          - `MenuBar.show(title)` (MenuBar.swift:69-80): compares `Title`; equal → returns before touching AppKit. (Title + parts array + strings still allocated each tick.)
          - `manager.parkedStrips()` (Manager.swift:988-992): P==0 → returns []; P>0 → `System.windowFrames()` #3/#4 **[C]** (cover follows real positions, design.md:57-58) + `System.layout()` #6 **[R]**.
          - `ParkedCover.show(over:)` (ParkedCover.swift:11-23): `NSScreen.screens` ×1, frame compare, no window-server writes if unchanged.
2. `checkForUpdate()` (Runner.swift:110-112) → `Updates.checkIfDue` (Updates.swift:41): `!isAsking, now >= nextDue` → returns. Once a day (first at 30 s) it makes an HTTPS request to api.github.com.

Totals per quiet tick (D=1, P>0): layout ×6, windowFrames ×3 (D>1: ×4 — the known finding), CGSession ×2, `CGGetActiveDisplayList` ×6, `NSScreen.screens` ×7, UUID/CFUUID + CGDisplayBounds ×6×D, runningApplications ×1, proc_listallpids ×2 + proc_name ×#processes, AXIsProcessTrusted ×1, IsSecureEventInputEnabled ×1, alarm ×2. JSON encodes: 0. File writes: 0. If a call fails or `places` differs (e.g. a window was dragged since last work): state.json atomic write + journal entry.

Allocations: every layout() (arrays, dict, strings), every windowFrames() (332 NSDictionarys bridged + 332 CGRect conversions + 332-entry Swift dictionary), processNames buffers, two Places CoW copies/dicts, Set(state.windows.keys), menu Title parts, strips grouping.

---

## 2. One shortcut that switches workspace, including the 300 ms check

Trigger: Carbon hotkey → ShortcutListener.pressed (Shortcuts.swift:100-112) → Manager.pressed (Manager.swift:444-455) → `perform` (457-479).

### 2a. Shortcut work

1. `work(cause:"shortcut", isReported:true)` (1159-1193): reset, `before`, `knownWindows`, `parkedBefore`, `placesBefore`, `alarm(10)`.
   - `followDrags()`: layout #1 (+ windowFrames if D>1) **[R]** (state is about to change; drags only matter on the next work).
   - `rememberPlaces()`: layout #2 + windowFrames #1 **[C]** (leaving windows' frames come from window server, design.md:49-54).
2. `state.perform(.workspace(w))` → `State.activate` (State.swift:196-209): pure; returns arriving restores + focus + leaving parks. Allocations: 2× `focusOrder.filter`, shown array copy, actions array.
3. `carryOut(actions)` (829-865):
   - Per arriving window (A): `restore(id)` (913-942):
     - `System.layout()` **1 per arriving window [R]** (already have it).
     - target from `places.destination` (no call); if no record: `frame(of:)` = AX position + AX size (2 gets) **[C]**.
     - `places.frame(of:in:)` decides unplaced (size may change).
     - up to 2 tries: unplaced → `place(at:)` = 3 AX sets (position, size, position) (Accessibility.swift:125-136); else `move(to:)` = 1 AX set (115-123); then `frame(of:)` = 2 AX gets (position+size) (102-113) **[C]** read-back drives second try and `parked` removal. Typical: 3 AX calls/window (1 set + 2 gets).
   - Focus window (1): `focus(id)` (876-886): `makeMain` (AX set kAXMain), `raise` (AXUIElementPerformAction), `makeFrontmost` (AX set kAXFrontmost on app) = 3 AX calls, not charged to switch limit (880-882). **[C]** dropping one risks keyboard staying on leaving window / wrong window of same app [?! not tested].
   - If workspace empty or focus failed: `environment.leaveFocus()` → Finder activate (Runner.swift:394-397) **[N]** (design.md:45).
   - `park(leaving)` (944-978):
     - `System.layout()` #1 **[R]**; `System.windowFrames()` #1 **[C]** (must save leaving frames before moving).
     - per leaving window: `destination`, `places.remember([id: frame], in: layout)` — **one full dictionary copy of the layout's frames per window** (Layout.swift:163-176) **[R]** (batch once; pre-work rememberPlaces already captured these frames).
     - `save()` (1239-1254): builds SavedState (N windows + remembered + up to 8 layouts + starts) → `JSON.line` (JSONEncoder sortedKeys/snake_case/iso8601) → `Storage.save` → `Data.write(.atomic)` + `setAttributes(0o600)` (SavedState.swift:98-100, 153-158). **File write #1. [C]** must stay before the moves (comment 967; design.md:110).
     - per leaving window: `parkingSpot` + `move(to:)` = 1 AX set **[C]**.
   - `checkSoon()` (868-873): schedules 300 ms work.
4. Work end:
   - `rememberPlaces()`: layout + windowFrames #2 **[C]** (captures arriving windows' new frames).
   - `alarm(0)`.
   - `changed` true → `save()` **again**: JSON encode + atomic write **File write #2 [R-ish]** (park()'s save already had final active/shown/parked; second write adds post-switch places).
   - `record()` (1195-1214) because `isReported`: `shownWorkspaces()` calls `System.layout()` **#1 [R]**; Entry with every `CallRecord` (all AX calls above, each with ms) → `journal.append` (Journal.swift:41-70): JSON encode Entry, `FileHandle(forWritingTo:)` open + seekToEnd + write + close, rotate at 1 MB (rename to .old, recreate, chmod). **File write #3.** `onEntry` → `publish` → per events follower: encode Entry again (calls stripped unless `--debug`) and socket write. No followers normally.
   - `onChange()` → `updateScreen`: `menuTitle()` (layout #1 **[R]**, secureInputHolder); `MenuBar.show` (title changed → attributed string + accessibility label, AppKit redraw); `parkedStrips()` (P>0: windowFrames #3 **[C-lag]** + layout #1 **[R]**) → `cover.show` (NSScreen.screens, panel frame update).

### 2b. 300 ms check (checkSoon → work(cause:"macos", trigger:"check"))

1. Preamble: reset, `before`, `knownWindows`, `parkedBefore`, `placesBefore`, `alarm(10)`.
   - `followDrags()`: layout (+windowFrames if D>1) **[R]**.
   - `rememberPlaces()`: layout + windowFrames **[R]** (identical to post-work call; body hasn't run yet).
2. `settle()` (995-1021):
   - `System.layout()` **[R]** (already computed).
   - `misplaced(in: layout)` (1024-1039): `System.windowFrames()` **#1 [C]** (needed: after 300 ms the window server is current).
   - per misplaced window (usually 0): `show(id)` → `restore(id)` (layout per window, AX move/place + 2 AX gets) or `park([id])` (layout, windowFrames, save, AX move).
   - `let wrong = Set(misplaced(in: layout))` → `System.windowFrames()` **#2 [R]** — full listing even when the first returned nothing. Could re-check only corrected ids.
   - reset corrections; filter `unplaced`.
3. Post `rememberPlaces()`: layout + windowFrames **[C]** (captures any app corrections) — in the common case nothing moved, so duplicate of preamble **[R]**.
4. `alarm(0)`; no save/record unless changed/failed; `onChange()` → `menuTitle()` (layout **[R]**, title equal → no draw); `parkedStrips()` (windowFrames + layout if P>0 **[C]** — this is when the cover catches up with the parked positions; lag accepted, design.md:57-58).

### Totals per switch (typical, D=1, P>0, no misplaced windows)

- `System.windowFrames()`: **9 full listings** (shortcut work: rememberPlaces ×2, park ×1, parkedStrips ×1; check work: rememberPlaces ×2, misplaced ×2, parkedStrips ×1) — **11 with D>1** (followDrags ×2). At 3.8 ms measured each ≈ **34 ms of the ~50 ms switch** [?! arithmetic from given 3.8 ms]. Known finding covered the 5 s timer (4×), not this 9×.
- `System.layout()`: **12 + A** (shortcut: followDrags 1, rememberPlaces 1, restore A, park 1, shownWorkspaces 1, menuTitle 1, parkedStrips 1 = 6+A; check: followDrags 1, rememberPlaces 1, settle 1, post rememberPlaces 1, menuTitle 1, parkedStrips 1 = 6).
- AX calls: restore 3A (1 set + 2 gets each; unplaced: 3 sets + 2 gets; worst ×2 tries), focus 3, park L sets (+2 gets if unknown), settle 0 normally.
- JSON encodes: SavedState ×2, Entry ×1 (+1 per events follower). File writes: state.json atomic ×2 (+ chmod each), journal append ×1.
- Allocations: Places CoW + L dictionary copies in park; `Set(state.windows.keys)`; two focusOrder filters in State; menu title parts; Entry CallRecords; SavedState arrays/Data; windowFrames dictionaries ×9.

---

## 3. One report from an app that a window changed

Trigger: AXObserver notification (AppObserver appEvents/windowEvents, Accessibility.swift:184-212, 219-233) → `appChanged(pid)` (Manager.swift:543-551) → one `DispatchQueue.main.async` → `checkChangedApps()` (604-620). (NSWorkspace didActivate/didHide/didUnhide also call appChanged, Runner.swift:219-227; appStarted schedules extra appChanged at 1 s and 3 s, 522-529.)

Ordered work:

1. `checkChangedApps()` work #1 (608-611):
   - Preamble: reset, before/knownWindows/parkedBefore/placesBefore, alarm; `followDrags()` (layout + windowFrames if D>1); `rememberPlaces()` (layout + windowFrames).
   - per pid: `carryOut(refresh(pid))`:
     - `canSeeWindows`: isLocked (CGSession) + layout (per pid) **[R]**.
     - observer nil (first time for app): `AXObserverCreate`, CFRunLoopAddSource, 5× `AXObserverAddNotification` on app (Accessibility.swift:197-212).
     - `call("windows")`: AX copy kAXWindowsAttribute ×1 **[C]**.
     - `call("hidden")`: AX copy kAXHiddenAttribute ×1 **[C]**.
     - per window of app (M): `call("id")`: `_AXUIElementGetWindow` (private) ×1 **[C]**.
     - `replacedTabs` (673-684): only if gone non-empty and new non-empty → `System.windowFrames()` ×1 **[C]** (macOS lists only the front tab, design.md:82).
     - per listed window:
       - new: `call("kind")` AX copy kAXSubroleAttribute ×1; `open()` (686-711): `call("observe")` → 3× AXObserverAddNotification on the window; `System.layout()` **×1 per new window [R]**; if D>1 `frame(of:)` AX position+size ×2 **[C]** (which display it opens on); state.handle(.opened).
       - `updateVisibility` (713-732): `call("minimized")` AX kAXMinimizedAttribute ×1 + `call("fullscreen")` AX "AXFullScreen" ×1 per listed window **[C]** (also batched by `AXUIElementCopyMultipleAttributeValues`, see findings).
     - per missing window (m): `checkMissing` (735-752): direct `element.isMinimized()` AX call ×1 (**not via `call()`**: no switch-limit accounting, no pause gating, no CallRecord) + `System.windowFrames()` **×1 per missing window [R]** (hoist one per refresh) → `forget` or enteredFullscreen.
     - returns actions.
   - `carryOut(focusChange())` (767-788): `frontmostApplication` ×1 + `call("focused window")` AX copy kAXFocusedWindowAttribute ×1 + `call("id")` ×1 **[C]** (event does not carry the window id).
   - `carryOut(actions)`: restore/park/move/focus as path 2; `checkSoon()` schedules 300 ms settle work if actions non-empty.
   - Post `rememberPlaces()` (layout + windowFrames).
   - `alarm(0)`; changed (e.g. new window) → `save()` (JSON + state.json write); failed → record; changed || failed → `record()` (journal append, JSON Entry with calls) + publish; `onChange()` → menuTitle (layout + secureInput) + parkedStrips (layout + windowFrames if P>0).
2. 300 ms later work #2 (613-619):
   - Preamble followDrags + rememberPlaces (2 layout + 2 windowFrames).
   - `carryOut(refresh(pid))` **repeats every AX read above for all windows of the app** (comment: a new window can be incomplete when macOS reports it).
   - `settle()`: layout + `misplaced` ×2 (2 windowFrames) + corrections.
   - Post rememberPlaces (layout + windowFrames).
   - save/record/onChange as above (menuTitle layout; parkedStrips layout + windowFrames).
3. If work #1 had actions, `checkSoon()` also fires a separate 300 ms work #3: preamble/post rememberPlaces (2 layout + 2 windowFrames) + settle (layout + 2 windowFrames) + onChange (2 layout + 1 windowFrames) — two 300 ms work pieces for the same report.

Totals per report (new window, D=1, P>0, actions empty): layout **≈14 + 2×new**; windowFrames **≈10 + 2m** (work #1: rememberPlaces 2, replacedTabs 0/1, checkMissing m, parkedStrips 1; work #2: rememberPlaces 2, misplaced 2, checkMissing m, replacedTabs, parkedStrips 1); AX reads of every window of the app done twice (windows, hidden, id, minimized, fullscreen), plus kind/observe for new; JSON: SavedState ×1 if changed; Entry ×1 if changed/failed; state.json write ×1; journal write ×1.

Allocations: all AX CF values, CallRecords, Entry, SavedState, focusOrder filters/sets, Places copies, 10 windowFrames dicts, menu title.

---

## 4. One `cajon state` request

Client (Client.swift:10-34, 105-160): Request.state → HTTPRequest GET /state (Operation.swift:12-16; Request.http Operation.swift:108) → socket+connect (LocalSocket.swift:34-44) → write request → receive loop with a fresh 65,536-byte `[UInt8]` per read (LocalSocket.swift:88-97) → text via `Text.reply/state` (Text.swift:16-45, decodes StateReport with JSON.decoder) or raw JSON with `--json`.

Server:
1. ControlServer.accept (ControlSocket.swift:57-81): accept, getpeereid, fcntl, getsockopt(LOCAL_PEERPID), 2 DispatchSources per client.
2. ControlClient.read (161-189): allocates 16,384-byte buffer; `Darwin.read`; `HTTPRequest.read` (CFHTTPMessageCreateEmpty/AppendBytes, copy method/URL/body, URLComponents); `Request(http)`.
3. Runner.answer (285-354): `getpgid(process)` ×1 (301); `.state` branch: guard standby nil else Refusal JSON; `client.finish(encoded(manager.report()))`.
4. `manager.report()` (1333-1374):
   - `noteWindows()` (594-597): canSeeWindows (CGSession ×1 + layout #1) → work: preamble followDrags (layout #2, +windowFrames if D>1) + rememberPlaces (layout #3 + windowFrames #1); empty body; post rememberPlaces (layout #4 + windowFrames #2); alarm ×2; normally no save/record; onChange → menuTitle (layout #5 + secureInputHolder) + MenuBar.show (equal → no draw) + parkedStrips (if P>0: windowFrames #3 + layout #6) + cover.show.
   - `System.windowFrames()` #4 (D=1; #5 if P>0) — full listing.
   - `System.layout()` #7.
   - displays map (DisplayReport with frame/usable/name/id).
   - per window in state.focusOrder (N):
     - visible: `frame(of:)` AX position + AX size (2 AX gets) **[C]** fallback `actual[id]` (window server); parked: destination (no call).
     - title: `call("title")` AX copy kAXTitleAttribute (1 AX get) for every window (visible and parked) **[C]**.
     - `call()` appends a CallRecord to `manager.calls` — report runs outside `work()`, so these records accumulate until the next work resets them (minor memory, not journaled).
   - workspaces Set/sort + `windows.filter` per workspace (O(W×N)).
   - `encoded`: JSON.line StateReport (sortedKeys, snake_case) ×1; HTTPResponse.head + body; ControlClient.finish → output.append → flush → `write` ×1; close.
   - No file writes, no journal write (unless noteWindows work had a failed call or changed places → save()).

Totals (N, V, P>0, D=1): layout ×7, windowFrames ×4, CGSession ×1, IsSecureEventInputEnabled ×1, AX gets 2V + N (3N if all visible), JSON encode ×1, no file write. Client: socket syscalls, 64 KB buffer per read, JSON decode StateReport, table build.

---

## 5. Start until ready

1. Launch paths (Main.swift:16-37): Finder open → `LoginItem.keepLog()` (freopen log, LoginItem.swift:74-77), temp-copy check, `Runner.isRunning` (socket connect+close, Runner.swift:40-44), `LoginItem.start()` (plist stats ×2, SMAppService status/register, LoginItem.swift:25-42) then exit; launchd start (no args, ppid 1) → keepLog, temp check, isRunning, LoginItem.start, `Runner.shared.run()`. `cajon run`: `prepareForLaunchd()` (keepLog; leaveToModule only for Nix modules: unregister + up to 50× socket probe), optional declare files.
2. `Runner.init` → `Manager.init` (141-170):
   - `storage.readSettings()` → `Data(contentsOf: settings.json)` ×1 + SettingsFile.read (JSON5 decode, validate, apply).
   - `Journal(file:)` (Journal.swift:15-36): read journal.jsonl + .old (up to 2 MB total), split lines, decode up to 1,000 Entry (known memory finding).
   - `Element.setTimeout(0.25)` (Accessibility.swift:48-50): AXUIElementCreateSystemWide + AXUIElementSetMessagingTimeout ×1.
3. `Runner.run` (58-99):
   - `findCommandInPrograms` (setenv PATH), `storage.prepare()` (createDirectory 0o700).
   - `ControlServer`: open control.sock.lock, flock, lstat/unlink socket, socket, setsockopt, bind, listen, fcntl, DispatchSource (ControlSocket.swift:17-41).
   - NSApplication.shared, activation policy .accessory, delegate; `MenuBar` (status item + 2 NSMenus, MenuBar.swift:55-67); onEntry/onChange closures.
   - `quitOnSignals` (3 signals); willTerminate observer; `observeWorkspace` (9 notification observers, Runner.swift:209-238).
   - `manager.start()` (274-291):
     - `storage.load()` **#1** (state.json read+decode).
     - unfinishedStarts/lastCrash/repeatedCrashes; `updateSavedStarts` (363-372): `storage.load()` **#2** → `write` → JSON encode SavedState + atomic state.json write + chmod (**file write #1**).
     - `evaluate()`: AXIsProcessTrusted; otherManager (runningApplications + processNames); if trusted, no other, standby != nil:
       - `work(trigger:"start")`: preamble followDrags + rememberPlaces (2 layout, both return early); body `manage(from: storage.load())` (**load #3**):
         - `readWindows` (385-419): `System.layout()`; State from saved; `savedPlaces` rebuild (8 layouts); unplaced; `environment.applications()` (runningApplications ×1 + AppInfo array, sorted); per app E: `alarm(10)` + `add` → AXUIElementCreateApplication + `refresh` (isReading=true, so `carryOut` discards actions at 830):
           - canSeeWindows per app: CGSession + layout (E×);
           - AXObserverCreate + 5 notifications per app;
           - AX windows, AX hidden ×1 each per app; AX id per window; AX kind per new window; 3 window notifications per new window; **layout() per new window in open()**; AX frame (2 gets) per new window if D>1; AX minimized + fullscreen per window; checkMissing: direct AX isMinimized + windowFrames per missing; replacedTabs windowFrames if tabs.
         - `focusChange(ignoringDelay: true)`: frontmost + AX focused window + id ×1; mutates state, discards actions (design.md:91: takes focus from none).
         - `settle()`: layout + misplaced ×2 (2 windowFrames) + corrections (may park a new window opened while off → windowFrames + save + AX move).
         - `checkSoon()` (300 ms settle work later); `listen()` → ShortcutListener: InstallEventHandler + RegisterEventHotKey ×23 default shortcuts (Shortcuts.swift:38-98).
       - post rememberPlaces (layout + windowFrames) → changed true → `save()` JSON encode + atomic write (**file write #2**); record only if a call failed (Entry with all startup CallRecords); onChange → updateScreen: menuTitle (layout + secureInput), MenuBar.show first draw, parkedStrips (if P>0: windowFrames + layout), cover.show (creates NSPanel per strip, orderFrontRegardless).
       - `startInit()` (if standby nil): stat init; if exists posix_spawn (own pgroup, disclaim, chdir home, /dev/null stdio) + process source + waitid check.
   - `if standby == .noPermission`: AXIsProcessTrustedWithOptions(prompt) and, on macOS ≥27.3, PermissionWindow.show() → NSWindow + 1 s repeating Timer (each tick: checkStatus + diagnose/update). With permission: skipped.
   - `updateScreen()` (Runner.swift:85): **second** updateScreen right after work's onChange: menuTitle (layout + secureInput), MenuBar.show (same title → guard), parkedStrips (if P>0: windowFrames + layout), cover.show (no-op if same).
   - 5 s Timer created (tolerance 2) → `app.run()` (ready).
   - Later: 300 ms check work; 60 s `after` clears unfinishedStarts + `save()` (file write #3); first update check at 30 s.

Totals before ready (D=1, P>0): layout **8 + E + N** (preamble 2, readWindows 1, canSee per app E, open per new window N, settle 1, post remember 1, onChange menuTitle 1 + strips 1, final updateScreen menuTitle 1 + strips 1); windowFrames ≈5 + m (settle 2, post 1, strips 1, final strips 1, + replacedTabs/checkMissing). File reads: settings ×1, journal ×2, state.json ×3. File writes: state.json ×2 (atomic+chmod). JSON decodes: settings ×1, journal ≤1,000, state ×3. JSON encodes: state ×2, journal Entry 0/1. AX: setTimeout ×1; create app ×E; observer create ×E; notifications 5E + 3N; windows ×E; hidden ×E; id ×N; kind ×N; minimized+fullscreen ×2N; focused window+id ×1; alarms E+3; Carbon 1 + 23.

---

## Allocations that matter (by frequency × size)

- `System.windowFrames()` (System.swift:60-70): NSArray of 332 NSDictionarys bridged, `CGRect(dictionaryRepresentation:)` per window, 332-entry Swift dictionary. Called 3–4×/tick, 9–11×/switch, ~10×/report, ~5×/start.
- `System.layout()` (System.swift:9-30): 16-id buffer, NSScreen dict, Display array, CFUUID string + Swift String + 2 CGDisplayBounds per display, Layout dedupe/sort. 6×/tick, 12+A×/switch, 7×/state, 8+E+N×/start.
- `processNames()` (System.swift:103-114): 256-byte array per process + String per process, every tick (known).
- `Places` (Layout.swift:163-176): `places.remember([id: frame])` per parked window copies the layout's whole frames dictionary; every `rememberPlaces` copies layout array + dict; `let placesBefore = places` CoW + mutation per work.
- `calls: [CallRecord]`: appended per AX call (including successful ones and report() calls outside work); `knownWindows = Set(...)` per work; Entry/SavedState arrays and JSON Data per record/save.
- `ControlClient.read` 16 KB buffer per read, `LocalSocket.receive` 64 KB buffer per read.
- `MenuBar.show` builds NSAttributedString only when Title differs; `menuTitle()` still builds parts/strings each updateScreen.
- `ParkedCover.show` NSScreen.screens each call; `MenuBar.show` compares Title arrays.
- `StateReport`/`Text.state`: StateReport allocation + client-side decode + per-cell `clean` (state only).

## JSON encoding and file writes summary

- `JSON.line` (JSON.swift:21-32): one shared JSONEncoder, sortedKeys, snake_case, iso8601.
  - SavedState: every `save()` — switch ×2 (park + work end), changed work ×1, startup ×2, 60 s ×1, park in settle.
  - Entry: every reported work (shortcuts, client commands, menu, rule/bind/reload, failed calls) → journal file + per events follower (without calls unless debug).
  - StateReport: `.state` reply, `.command` reply, events stream start.
  - HTTPRequest body for POST commands (Operation.swift:133-139); empty for GET state.
- state.json write (SavedState.swift:153-158): `Data.write(.atomic)` (temp + rename) + `setAttributes(0o600)`.
- journal write (Journal.swift:52-70): open FileHandle + seekToEnd + write + close per entry; rotate at 1 MB (rename + recreate + chmod).
- log: stderr → ~/Library/Logs/cajon.log (freopen at launch) on failures only.
- settings.json: only rule/bind/Open Settings File (not in the 5 paths).

## Snapshot per piece of work

Everything runs on main thread, one piece at a time (design.md:35). Between work pieces macOS notifications/timers run; inside a work piece they do not. So:

Safe to snapshot once per work piece:
- **Layout**: pass one `Layout` into followDrags/rememberPlaces/restore/park/open/settle/menuTitle/parkedStrips/report/record/shownWorkspaces. Safe because no run-loop turn happens inside a work; display change notifications arrive between works (Runner.swift:234-237). Also safe to share across checkEverything's pre-work `layout` (Manager.swift:556) into its work body. NOT safe across the 300 ms `after` boundary or across ticks.
- **isLocked**: one `CGSessionCopyCurrentDictionary` per work/tick; pass into `canSeeWindows`. Stale wrong only if lock happens mid-work; then `checkMissing`'s forget path is the risk (see correctness).
- **windowFrames**: one listing per work can serve followDrags + pre-body rememberPlaces + first `misplaced` when nothing has moved yet. A fresh listing is required **after** windows move (restore/park/show): second `misplaced`, post-body rememberPlaces, parkedStrips/cover. After `carryOut` moves arriving windows, `park()` may reuse the pre-body listing for leaving windows only (they have not moved), but fresh is safer if an app moved a leaving window during the switch.
- **runningApplications** in readWindows/checkEverything: one snapshot per work.
- **places**: do not cache across mutation; `Places` is a value type and `remember` mutates (CoW). `placesBefore` is for diff only.

Where a stale snapshot would be wrong:
- After windows moved: window server lags the app (design.md:53-54). Using a pre-move windowFrames for `settle`'s second `misplaced` would double-count corrections (corrections reach 2, then cajon stops correcting and doctor reports windows_misplaced, design.md:120) or reset corrections wrongly and leave `unplaced` wrong. Using it for `parkedStrips` would see leaving windows still at their old full frames → no strips (cover not shown); must read after moves or from AX.
- For `restore` read-back and `report` frame: the app's AX frame is current immediately; window server is not. Test `aReplyHasTheNewFrameAtOnce` (WindowTests.swift:70-79) depends on it.
- For `followDrags`: must be pre-move (it classifies a person's drag by where the window is vs its workspace display); after a switch it would see windows mid-flight.
- Across works/ticks: display connect/disconnect, window open/close, focus change, lock, drags all happen between works; a cached layout across a display change would assign/move windows to the wrong display; a cached window list would leave closed windows tracked or miss new ones.
- Behind the lock screen / displays off: macOS does not say which windows exist (design.md:104). A window list that is empty/incomplete must never be used to `forget` a window (`checkMissing` currently checks AX isMinimized succeeded then `windowFrames()[id] != nil` → else `forget`, Manager.swift:735-752; `forget` calls `places.forget(id)` 759, erasing the saved frame of a parked window → window could be stranded). Guard `canSeeWindows` and a non-empty list before forgetting [?! reasoned from design.md:104].
- `bootSession`: window IDs mean nothing after reboot (SavedState.swift:35-36, Manager.swift:390); never reuse saved frames/window ids across boot.

## Correctness notes (what must not change)

- Save before park: park() inserts parked and calls save() before the moves; failure of save() undoes parked and leaves windows on screen (Manager.swift:964-971; design.md:110).
- Startup reads every window before moving any and takes focus from none: isReading discards carryOut actions (830), focusChange actions discarded (378); design.md:91.
- macOS facts not reported (design.md): end of a person's drag (98) → 5 s tick + next command; unlock/display wake (104) → 1 s + 4 s checks (Runner.swift:244-255); permission change (Runner.swift:86-87); Secure Input change (Runner.swift:86); closed windows sometimes missed (research/07-design.md "Missed events"); only the front tab is listed (design.md:82); old focus can be reported for 400 ms after a change (design.md:85, focusDelay); rule-sent window can take keyboard in first 2 s (design.md:79-82); window server lags app (53-54).
- A window is never forgotten from a doubtful window list; parked frame must exist in places before moving off screen (Frame.reachable/parked, design.md:46, 52).
- `call()` limits: 250 ms per call (AXUIElementSetMessagingTimeout), 500 ms per app per switch, 1–30 s pause; `checkMissing` currently bypasses `call()` for its isMinimized probe (Manager.swift:739).

## Findings (top 10, excluding the three known ones)

1. **Switch lists all 332 windows 9× (11× multi-display)** — Manager.swift:1176-1180, 948, 991, 997/1011/1027, 868-873. ~34 ms of the ~50 ms switch [?! from given 3.8 ms]. Snapshot windowFrames once per work (and once after moves), drop the second `misplaced` listing (recheck only corrected ids), and use `CGWindowListCreateDescriptionFromArray` for tracked ids (known API). Keep fresh post-move listing for settle and strips; keep save-before-park. Measure: journal ms + Instruments Time Profiler / counters; window-tests aHundredSwitchesLeaveEveryWindowInPlace.
2. **One app report costs ~10 window listings and two full refreshes** — Manager.swift:604-620, 868-873, 632-666, 995-1027. The 300 ms re-check repeats every AX read of every window of the app and duplicates checkSoon's settle work (two 300 ms works when actions happen). Merge into one 300 ms work; limit the re-read to new windows / apps with new windows. Risk: incomplete new window at report time (comment 612); keep one 300 ms refresh for opened windows. Measure: journal ms/call counts on a window open; Instruments.
3. **Batch AX attribute reads with `AXUIElementCopyMultipleAttributeValues`** (SDK AXUIElement.h:254) — replaces minimized+fullscreen (2→1) in refresh (Manager.swift:717-718), position+size (2→1) in frame() (Accessibility.swift:102-113), position+size+title (3→1) in report (Manager.swift:1351-1358). Cuts read IPC roundtrips ~50–67%; fewer 250 ms stalls on slow apps. Risk: per-attribute error/CFNull/kAXValueAXErrorType handling; keep optional() defaults; keep immediate AX frame (test aReplyHasTheNewFrameAtOnce).
4. **`System.layout()` once per work/tick** — 6/tick, 12+A/switch, 7/state, 8+E+N/start (System.swift:9-30; Manager.swift:600, 800, 914, 945, 996, 1053, 1218, 1275, 991; Runner.swift:129-131). Pass one Layout through the work; safe on main thread, stale only across works/display changes. Measure: call counter + Time Profiler.
5. **`cajon state` triggers a full work (noteWindows) + its own listing + 3N AX reads** — Manager.swift:1333-1374, 594-597, 1159-1192. Share one layout and one windowFrames between noteWindows/report/updateScreen; skip empty-work post rememberPlaces/updateScreen; batch AX (#3). Keep followDrags for multi-display. Measure: time `cajon state` and journal/counters.
6. **Startup decodes state.json 3×, writes it 2×, calls layout 8+E+N times** — Manager.swift:275, 310, 365-371, 283-285, 391, 700; Runner.swift:85. Pass loaded SavedState through; write starts once (before init/moves); pass layout into open(); drop second updateScreen at Runner.swift:85. Risk: keep crash-start counting before apps can stop it. Measure: time to ready, fs_usage/Instruments.
7. **`checkMissing` lists all windows per missing window and bypasses `call()`** — Manager.swift:735-752. Hoist one snapshot per refresh; route isMinimized through call(); never forget from a locked/empty listing (design.md:104). Gain: (m−1) listings; correctness. Risk: stale list within one refresh tiny; forgetting parked window loses frame.
8. **`park()` copies Places per window; `rememberPlaces` twice per work** — Manager.swift:958, 961, 1178, 1180; Layout.swift:163-176. Batch one `places.remember`; skip second remember when body moved nothing. Risk: keep post-body remember when windows moved. Measure: Instruments allocations / counters.
9. **`work()` always runs updateScreen: menuTitle (layout + secureInput) + parkedStrips (layout + windowFrames)** even when nothing changed (Manager.swift:1191, 1273-1284, 988-992; Runner.swift:129-132; MenuBar.swift:69-71). Skip when `!changed && places == placesBefore` and status flags unchanged; keep 5 s tick for Secure Input and cover-follow. Risk: cover follows a dragged parked window up to 5 s late; status changes in unreported works need onChange.
10. **Two full state.json writes per switch + layout() in record** — Manager.swift:968, 1184, 1239-1254, 1217-1221; SavedState.swift:98-100, 153-158. park()'s save is required before moves; the end-of-work save mainly adds post-switch places and can coalesce with the 300 ms check (or be skipped when places unchanged); pass layout to record instead of calling layout(). Risk: crash in the 300 ms window loses post-switch places only (parked list persisted). Measure: fs_usage/strace of state.json writes per switch.

## Famous techniques that do NOT apply

- Caching displays/window list/focus/lock across work pieces or ticks: macOS changes them asynchronously between works; stale layout after a display change moves windows to the wrong display; stale window list after moves misjudges placement (design.md:53-54, 98-108).
- Trusting the window server snapshot right after a move (replace AX read-back): window server lags app; breaks aReplyHasTheNewFrameAtOnce (WindowTests.swift:70-79) and second-try correction.
- Event-only (drop the 5 s poll / 1 s+4 s checks): macOS does not report end of drag (design.md:98), unlock (104), permission change (Runner.swift:86), Secure Input change (86), bundle-less other managers (System.swift:90), sometimes closed windows (research/07-design.md). AX moved/resized notifications exist (AXNotificationConstants.h:123,133) but fire continuously during drags and on cajon's own moves.
- Thread per app / parallel AX calls: design is one main thread, one piece at a time; ordering (arrive before leave, save before park, read before move at start) is load-bearing (design.md:35, 91; decision 0023).
- Batching AX writes: only reads have AXUIElementCopyMultipleAttributeValues; position/size/focus are separate sets/actions.
- Dropping save-before-park, the 250 ms timeout, 500 ms switch limit, or 10 s alarm: crash loses parked windows; frozen app hangs switch; freeze not restarted (design.md:110, 118, 126).
- Hiding apps / native Spaces: rejected in design (design.md limits; research 07).
- CGWindowListCreateDescriptionFromArray is the known alternative for listing only tracked windows (0.21 ms/6 vs 3.8 ms/332); it helps only once the number of listings per work is cut.
