> Report of a research agent from 2026-12-30, as it was written. [Footprint](../22-footprint.md) says what was checked.

# T3 Code performance review for cajon

Repo: t3code, shallow clone at d41e64f2 (2026-12-30). The clone has one commit, so history came from GitHub search/commit API (read-only, `gh api`): 2,143 commits match "perf" in the message. Everything below is **read** unless marked **measured** (nothing was executed against cajon or t3code) or **reasoned** (marked `[?!]`).

## Findings, by expected gain for cajon

### F1. Demand-gated, power-aware timers; event first, poll only as fallback

Technique: never sample on a fixed timer when nobody needs the data, slow or stop sampling when the host is locked, asleep, on battery, thermally constrained, or low power, and resume on events.

Evidence:
- `t3code/apps/server/src/resourceTelemetry/NativeTelemetryClient.ts:41-45` — intervals: live 1 s, idle 0 (sample only on request), battery 5 s, constrained 15 s.
- `NativeTelemetryClient.ts:400-418` — `resolveNativeSampleIntervalMs`: 0 subscribers => 0 (no timer at all); suspended/locked/lowPower/thermal => 15 s; battery => 5 s; else 1 s. Comment: "Without a live subscriber the sidecar does not sample on a timer, so an idle server never walks the process table."
- `NativeTelemetryClient.ts:970-990` — streaming and interval are pushed to the native sidecar only when subscriber count or power state changes.
- `t3code/native/resource-monitor/src/main.rs:12-13, 1252-1276, 1303-1315, 1349-1361` — sample interval clamped to 250 ms..60 s; `sample_interval = 0` sets `next_sample_at = None` (blocked in `recv_timeout(60 s)`, zero timer wakeups); `SampleNow` samples on demand.
- `t3code/apps/server/src/resourceTelemetry/HostResources.ts:43-47` — `pressure: Stream "Changes only; samples while someone listens"`.
- `t3code/apps/desktop/src/telemetry/DesktopTelemetryPublisher.ts:31-33, 125-148, 197-204` — 1 s/5 s/15 s intervals, idle vs active host intervals (30 s / 2-5 min), pause on lock/suspend/idle, all driven by Electron `powerMonitor` events, not polling.
- `t3code/packages/shared/src/backgroundActivitySettings.ts:24-57` — profiles: Performance/Balanced/Battery saver change fetch/health/telemetry intervals and `pauseWhenHostLocked`, `pauseWhenHostLowPower`, `pauseWhenOnBattery`.
- `t3code/apps/server/src/background/BackgroundPolicy.ts:133-146` — work skipped when host locked/low power/on battery.
- `t3code/native/mac-modifier-pair/main.c:60-62, 93-97, 146-216, 235-251` — listen-only CGEventTap first; 20 ms polling started only when the tap cannot be created (no Input Monitoring/Accessibility permission), 2 ms leeway, retry tap every 250 ticks (5 s), tear down tap and fall back when macOS disables it; parent exit watched with `DISPATCH_SOURCE_TYPE_PROC`. Commit: https://github.com/pingdotgg/t3code/commit/6e1094d3 (replaced an osascript poller).
- Backoff instead of fixed retry: commit https://github.com/pingdotgg/t3code/commit/88726669 — AgentAwarenessRelay retries an unlinked environment at 5 s doubling to 60 s, and a `Queue.dropping(1)` event ends the wait early ("Holds at most one pending wake, so a burst of requests costs one retry").
- Heartbeat only after idle: `t3code/apps/server/src/socketHeartbeat.ts:16-42` — timer re-armed by real writes; no ping while traffic flows.

Applies to cajon:
- `Sources/CajonMac/Runner.swift:88-96` — 5 s repeating `Timer` (tolerance 2) calls `checkStatus()` (`Runner.swift:101-108`): `manager.evaluate()` (permission check + `otherManager()` process scan), `System.isLocked()`, `manager.noteWindows()`, `updateScreen()`, and `updates.checkIfDue`. It runs while locked, asleep, and on battery.
- cajon already receives `NSWorkspace` wake, unlock, app launch/terminate/activate/hide/unhide and screen-parameter notifications (`Runner.swift:209-237`), so the event-first half is already there; the timer is for permission, Secure Input, unlock and bundle-less window managers.
- Demand gate: while locked/asleep, skip `noteWindows()` (already gated by `canSeeWindows`, `Manager.swift:600-601`), skip the process scan, and stop the cover refresh when `parkedStrips()` is empty. On battery/low power, back the timer off (e.g. 30-60 s) and restore 5 s on AC via power-source notification. Use `CGPreflightListenEventAccess`-style preflight to avoid extra work when a permission is absent (as T3 does).
- `Sources/CajonMac/PermissionWindow.swift:116-121, 148-149` already stops its 1 s timer when the window hides — matches T3's "poll only while needed".
- `Manager.swift:286-290` — a one-shot 60 s timer after start; T3 would fold this into an event/idle mechanism, minor.

Expected gain: removes nearly all idle wakeups and most idle CPU while locked, asleep or on battery, and shortens the remaining tick. Measure: wakeups/sec from `getrusage` `ru_nvcsw + ru_nivcsw` (T3's own method, `scripts/metrics/server/server-metrics.ts:423-431`; on macOS also `proc_pid_rusage` `ri_*switch`), CPU% via `ps -o time`, footprint via `proc_pid_rusage(RUSAGE_INFO_V2).ri_phys_footprint` (T3's C helper, `native/resource-monitor/src/process_identities.c:7-12`), over a 10-minute idle window, plus an A/A baseline. Compare locked vs unlocked and battery vs AC.

Cost/risk: `docs/design.md` documents latencies ("another window manager within about 5 seconds", "within about 10 seconds after you unlock", "drags within about 5 seconds"). Backing off the timer changes those guarantees unless notifications cover them; `NSWorkspace.didLaunch/didTerminate` covers bundled managers, not raw CLI binaries (yabai, etc.) — keep the 5 s scan for those or document a slower bound. Secure Input and permission changes have no notification, so a slower heartbeat is the floor.

### F2. Bounded, batched, serialized disk writes; retention by size/count/age

Technique: buffer log writes for ~1 s or until a threshold, cap the buffer with a dropped counter, serialize the writer, rotate by size/count, enforce total-size and age retention on a coarse interval, and drop idle file handles on the retention sweep.

Evidence:
- `t3code/apps/server/src/provider/EventNdjsonLogger.ts:31-42` — 10 MiB per file, 10 files, 1 s batch window, 512 MiB total, 14 days, retention check every 5 min, flush thresholds 512 records / 1 MiB, buffer cap 2x thresholds.
- `EventNdjsonLogger.ts:700-795` — one semaphore-serialized writer; enqueue appends to a pending batch; flushes at threshold or after `batchWindowMs`; overflow increments `dropped` instead of growing memory.
- `EventNdjsonLogger.ts:609-616` — sinks idle for a whole retention interval are closed and reopened from disk, so retention can delete their files.
- `docs/internals/16_performance-regressions.md:30-33` — "Seek indexes for cursors and recovery. Serialize log writes asynchronously. Coalesce background work per thread and ignore output deltas."

Applies to cajon:
- `Sources/CajonMac/Journal.swift:41-70` — every `append` calls `write`: `FileHandle(forWritingTo:)`, `seekToEnd`, `write`, `close` on each entry (plus a newline/rotation check). The journal already caps size at 1 MB with one `.old` file and keeps 1,000 entries (the in-memory part is already a known finding).
- `Sources/CajonMac/SavedState.swift:153-157` — every `save()` writes atomically (temp file, rename, chmod); called per work batch (`Manager.swift:1184`). T3 would keep the restore state synchronous (cajon's design rule: save frames before parking), but the journal is diagnostic and can take a long-lived `FileHandle` and/or a small write buffer flushed on idle (~1 s), on quit/signal and before rotation, matching T3's batch window.

Expected gain: fewer open/write/close syscalls and disk operations per switch/action (not idle CPU). Measure: `fs_usage -w cajon` write/open counts and bytes for 100 switches (or `bench` processor time before/after); check journal line count unchanged.

Cost/risk: a crash can lose the last buffered journal lines (they are diagnostic; state.json remains the crash-safety record). Keep state.json atomic and synchronous. cajon's 1 MB rotation already matches T3's bounded-file idea; no age retention needed.

### F3. One-syscall process snapshot instead of per-pid calls; refresh details only for tracked processes

Technique: read all process identities in one kernel snapshot (macOS `sysctl KERN_PROC_ALL` with extra padding and retry on `ENOMEM`), then fetch expensive per-process details only for tracked pids; use a direct /proc read on Linux where the generic library is ~3x more CPU.

Evidence:
- `t3code/native/resource-monitor/src/process_identities.c:16-42` — one `sysctl(CTL_KERN, KERN_PROC, KERN_PROC_ALL)`, `len += 32 * sizeof(kinfo_proc)` for forks between calls, retries on `ENOMEM`, yields pid/ppid/pgid/starttime/comm from one snapshot; `:7-12` footprint via `proc_pid_rusage(RUSAGE_INFO_V2).ri_phys_footprint`.
- `native/resource-monitor/src/main.rs:586-599` — discovery refreshes all pids with a minimal refresh kind; `:748-775` — two-stage refresh: details fetched only for tracked pids with `without_cpu()`, and command data/OS handles dropped after each sample.
- `main.rs:657-680` — Linux fast path reads only `/proc/<pid>/stat` because "sysinfo also opens /proc/<pid>/status and builds a full record per process, ~3x the CPU".
- `main.rs:610-645` — separate `System` preserves CPU baselines; `MINIMUM_CPU_UPDATE_INTERVAL` guard.

Applies to cajon:
- `Sources/CajonMac/System.swift:103-110` `processNames()`, called from `otherManager()` (`System.swift:83-101`) on every 5 s tick when no known bundle id is running: `proc_listallpids(nil, 0)` (size), `proc_listallpids(&ids, size)` (list), then `proc_name` per pid — about 300+ syscalls for 300+ processes. T3's helper shows a single `KERN_PROC_ALL` `sysctl` returning `p_comm` for every process in ~2 syscalls, with +32 padding and ENOMEM retry. (The scan itself is already a known finding; this is the cheap native replacement.)
- Note `p_comm` is capped at `MAXCOMLEN` (16 chars); every name in cajon's list fits ("spaceman-agent" = 14). Use `proc_pidpath`/bundle id only for candidates if needed.

Expected gain: removes ~300 syscalls per 5 s tick from kernel time. Measure: `sample cajon` or `ps -o time` delta over 60 s; syscall count with `sudo dtrace` or `fs_usage`; A/A runs.

Cost/risk: low; `KERN_PROC_ALL` is public KIP. Truncation limit must be respected for any longer future names.

### F4. Idle-TTL and liveness-bounded caches; copy out of large buffers before caching

Technique: expire expensive caches by idle time (not just size), measure idleness from last use, evict at a multiple of the TTL, close idle file handles; bound maps with oldest-entry eviction; copy small derived strings so a cache does not pin a large source string.

Evidence:
- `t3code/apps/server/src/workspace/WorkspaceSearchIndex.ts:75` (`WORKSPACE_INDEX_IDLE_TTL = "15 minutes"`), `:3113` (`idleTimeToLive`).
- `t3code/apps/server/src/workspace/WorkspaceEntries.ts:171, 243-290` — idle measured from last search, not last refresh; passive refresh only inside a 2-minute active window; entries pruned at 2x TTL.
- `t3code/apps/server/src/orchestration-v2/CommandOutputHub.ts:86-103, 155, 171` — `setBounded` LRU maps: 64 live commands, 16 finished tails.
- `t3code/apps/server/src/orchestration-v2/ShellStream.ts:925, 1000` — `MAX_TRACKED_SHELL_THREADS = 2_048`, oldest evicted.
- Commit https://github.com/pingdotgg/t3code/commit/3327719b — source-control cache copied diff headers out of the patch string because "V8 slices keep their whole source string alive", so cached small paths were pinning whole patches.
- `t3code/apps/server/src/provider/EventNdjsonLogger.ts:609-616` — idle sinks dropped on retention sweep.

Applies to cajon:
- `Sources/CajonMac/Manager.swift:396, 692, 1251` — `remembered` is loaded from `saved.windows`, removed only when that window appears, and saved back as `windows + remembered.values`. Entries for windows that never reappear (app closed at quit, or never reopened) are rewritten forever and grow `state.json` slowly across restarts. [?!] reasoned from those lines; not measured. T3's idle/liveness eviction suggests pruning to running apps at save or capping the list — but a login-time app can launch later, so pruning only by liveness would drop its remembered workspace; a cap (e.g. keep the most recent N, as focusOrder already is) or age is safer. Low gain; verify by checking `state.json` window count after restarts.
- cajon's other caches are already bounded: places = last 8 display sets (design.md), apps removed on quit (`Manager.swift:532`), journal 1,000 entries (known), clients capped (`ControlSocket.swift:84-85`).
- Swift's `Substring` is not stored in cajon state (only used transiently in `Updates.swift:141`), so the V8 slice lesson has no current target.

### F5. Coalesce bursts and drop superseded work (cajon mostly already does this)

Technique: debounce bursts of filesystem events (100 ms) because one save emits several; coalesce concurrent requests into one pending wake; replace, don't queue, when a consumer falls behind; keep only the latest event per key.

Evidence:
- `t3code/apps/server/src/serverSettings.ts:1974-1979` — `Stream.debounce(100 ms)` for `fs.watch` events ("Saves emit multiple events; fs.watch may fire before content is flushed").
- `CommandOutputHub.ts:30-38, 124-140, 252-270` — 100 ms frame interval, 500 ms replace interval, 16 KiB append cap; a lagging subscriber gets the whole tail instead of an unbounded append queue.
- `ShellStream.ts:722-742` — `coalesceShellApplicationEvents`: latest event per aggregate/thread, re-sorted by sequence.
- `serverSettings.ts:1466`, `AgentAwarenessRelay.ts` (commit 88726669) — `Queue.sliding(1)` / `Queue.dropping(1)` to hold at most one pending wake.

Applies to cajon:
- Already good: `Manager.appChanged` (`Manager.swift:543-553`) coalesces several reports into one async `checkChangedApps`; `Runner.checkSoon` (`Runner.swift:244-255`) uses a generation counter so superseded wake/display checks are dropped; `ControlClient` closes a slow client at 4 MB queued output and caps input at 16 KB (`ControlSocket.swift:84-85, 144-147`).
- Nothing new to add here; avoid stacking another debounce on app/window reports.

### F6. Lazy loading, idle-time preload, deferred imports — and tests that enforce it

Technique: keep startup work to what the first screen needs; lazy-load dialogs/panels; preload on idle or on mouse approach; defer heavy modules on cold boot; enforce with a startup budget test (count of eager chunks) and a test that cheap commands never load heavy modules.

Evidence:
- `t3code/apps/web/scripts/verify-eager-chunks.ts:11-14, 60-91` — fails the build when the startup chunk graph exceeds 24 chunks ("a stray import() once made it 30"); budget is a **count**, easy to reason about, run in CI (`.github/workflows/ci.yml:359-366`).
- React.lazy examples: `apps/web/src/components/settings/SettingsSidebarNav.tsx:93-98`, `apps/web/src/components/chat/ChatComposer.tsx:693`, `apps/web/src/components/LazyRootDialogs.tsx:8-11`.
- `apps/web/src/components/chat/ProviderModelPicker.tsx:216-250` — `requestIdleCallback` preload on first visible composer, or on pointer approach; cancelled on leave.
- `t3code/apps/server/src/cli/deferredImports.test.ts:15-89` — asserts `--version`/`--help`/`thread --help` do not load auth, server, DB maintenance, etc.
- Commit https://github.com/pingdotgg/t3code/commit/109b4f4f — lazily load migrations, CLI subcommands, markdown, YAML, Intl on cold boot.
- `apps/desktop/scripts/verify-preload-bundle.mjs:16-60` — preload bundle must be self-contained (no dynamic import/require) and is executed in a sandbox to check the exposed API.

Applies to cajon:
- A single static Swift binary has no chunk graph, so React.lazy/chunk splitting do not map. What does map:
  - `Sources/CajonMac/Shortcuts.swift:7-46` — `Shortcut.keyCodes` is a ~80-entry static dictionary built on first access (when registering shortcuts at startup); a switch/table or lazy build only when shortcuts exist would save a small startup allocation. [?!] reasoned; not measured.
  - `Updates.swift:35-77` already defers `URLSessionConfiguration` until a check is due, and `Runner.swift:17-22` makes `PermissionWindow` and `Reopening` lazy — keep that.
  - The transferable control is T3's budget test: add a check in `nix flake check`/`Tests` that the stripped release binary stays under a byte cap (e.g. current ~1.06 MB) and that `cajon --version`/`guide` doesn't grow startup footprint. T3 does not gate native binary bytes at all; its budgets are counts (eager chunks, Windows payload file count, agent-context size).

Expected gain: small startup memory (keyCodes table) plus regression prevention. Measure: `swift build -c release`, `strip`, `stat -f%z`; `footprint cajon` / `vmmap --summary` right after start; compare with a test threshold.

Cost/risk: a byte budget can block legitimate features; T3 only raises its budget with a label/comment. Keep the cap generous and comment why.

### F7. Regression measurement with A/A noise floors, bootstrap CI, and CI budgets

Technique: measure CPU%, wakeups/sec, RSS peak, heap, loop delay over windows; calibrate per-metric absolute floors from A/A runs; only gate when the 95% bootstrap CI of the median difference clears both a relative threshold and the floor; mark noisy metrics informational; run 2+ runs per side; post budget reports on PRs; put byte/row ceilings in benchmark tests.

Evidence:
- `t3code/scripts/metrics/server/server-metrics.ts:2, 423-431, 948-984` — measures CPU, wakeups/sec (from `process.resourceUsage()` voluntary+involuntary context switches), RSS peak, heap after GC, event-loop delay, GC count/pause; macOS/Windows probes included.
- `t3code/scripts/metrics/server/report.ts:253-334` — `NOISE_RULES` with absolute floors per metric, calibrated from A/A runs (e.g. `rest.cpuPct` floor 1, `rest/quiet.wakeupsPerSec` floor 12, `rssMB` floor 4, `rssPeakMB` floor 16), and `gate: false` informational rules for metrics A/A moves too much.
- `t3code/scripts/metrics/core/report.ts:41-59, 186-241` — 95% bootstrap interval of median(B)-median(A), default 10% threshold plus floor, exits 1 on regression; one run per side is shown, not gated.
- `t3code/docs/internals/16_performance-regressions.md:1-11` — `ab <checkoutA> <checkoutB>` workflow; `--renders` compared separately; 2 independent runs per side.
- Budgets in CI: eager chunks (`verify-eager-chunks.ts`, `.github/workflows/ci.yml:359-366`); transfer budgets (`apps/server/benchmarks/TransferBudgetReport.integration.ts:108-190` — bytes and rows ceilings with "about 15% above observed" comments, run uncached in CI `ci.yml:787-870` and reported in PR comments via `thread-transfer-report.yml`); agent context budget (`.github/workflows/agent-context-budget.yml` — compares against main's value and fails on growth without a label); Windows payload file count (`scripts/build-desktop-artifact.ts:3955-3975`).
- Web client metrics: `scripts/metrics/web/probes.ts:1-120` (React render probe), `client-metrics.ts:2022-2036` (same bootstrap/threshold gate, exits 1).

Applies to cajon:
- `Bench/Main.swift` + `docs/benchmark.md` measure switch latency, CPU per 100 switches and footprint only; no idle wakeups, no A/A floors, no CI gate on footprint or binary size. `nix flake check` runs tests/docs, not a footprint budget.
- Add a small `bench idle` (or script) that samples over 10 min: `ps` CPU time, wakeups from `getrusage`/ `proc_pid_rusage`, footprint from `ri_phys_footprint` (the exact C call is in T3's `process_identities.c:7-12`), and calibrate A/A floors before gating; keep the gate to a few metrics (wakeups, footprint, binary size) and mark the rest informational. Add the stripped-binary-size cap to `nix flake check`.

Expected gain: no runtime gain; makes F1-F6 provable and stops regressions.

Cost/risk: shared-runner noise; T3 needed absolute floors and informational rules to avoid flakes — start with only high-signal metrics and require 2+ runs per side.

### F8. Native macOS/Swift code in T3: tiny out-of-process helpers, event-driven, minimal frameworks

Evidence:
- `native/mac-modifier-pair/main.c` (285 lines C): CGEventTap listen-only, permission preflight `CGPreflightListenEventAccess() || AXIsProcessTrusted()` (`:93-95`), poll fallback only when tap unavailable, `DISPATCH_SOURCE_TYPE_PROC` parent watch, `_exit(0)` when stdout closes (`:85-87`); built by `apps/desktop/scripts/build-mac-modifier-pair.ts:60-82` with `clang -std=c11 -O2` and only ApplicationServices/CoreFoundation/CoreGraphics (no Swift runtime).
- `native/apple-speech/AppleSpeech.swift` (49 lines) + `AppleSpeechEngine.swift` (98 lines): optional Speech framework work lives in a separate Swift CLI, built with `swiftc -O -swift-version 5` and `lipo` (`apps/desktop/scripts/build-apple-speech.mjs:55-70`), so the Electron main process never links/loads Speech; `available`/`prepare`/`transcribe` commands, JSON on stdout, exit codes for failures.
- `native/resource-monitor/Cargo.toml`: release profile `codegen-units = 1`, `lto = "thin"`, `panic = "abort"`, `strip = true` — same family as cajon's `-Osize` + strip (already found).

Applies to cajon:
- cajon's shortcuts are Carbon hotkeys (event-driven, no poll, no permission): `Sources/CajonMac/Shortcuts.swift:49-...` — already better than a helper; do not add an event tap.
- cajon already watches child processes with `DispatchSource.makeProcessSource` (`Sources/CajonMac/Programs.swift:31, 57`), matching T3's parent-death pattern.
- Transferable only if cajon ever adds an optional heavy framework (Speech, Vision, etc.): put it in a tiny out-of-process CLI, as T3 does for Apple Speech. No current gain.
- T3's Swift helper uses `-O`, not `-Osize`, and the C helper `-O2` without strip; cajon's existing `-Osize` + strip is already tighter.

## What famous techniques do NOT apply

- **Web/Electron/V8**: React.lazy route/dialog splitting, `requestIdleCallback`, IntersectionObserver, `backgroundThrottling` holds (`apps/desktop/src/window/backgroundThrottling.ts`), GPU-animation avoidance, React Compiler closure retention (`docs/internals/10_web-ui.md:50-64`), V8 sliced-string retention, `verify-eager-chunks` chunk counting as such. cajon is one Swift/AppKit process with no JS heap.
- **Network/protocol**: wire/transfer byte budgets, WebSocket heartbeat/ping interval, shell-stream diff coalescing, slow-client replace (cajon's local Unix-socket `ControlClient` already bounds output at 4 MB and input at 16 KB and closes slow clients, `ControlSocket.swift:84-85, 144-147`).
- **Electron power APIs**: `powerMonitor`, `powerSaveBlocker`, KeepAwake scripts — cajon has no long-running agent work to keep awake; the AppKit equivalent is `NSWorkspace`/session notifications, which cajon already observes (`Runner.swift:209-237`).
- **Process/DB-heavy server machinery**: SQLite freelist caching, PR diff caches, 2,048-thread shell maps, resource-monitor's per-process sampling itself, per-thread commit batching — cajon manages windows, not threads or a database.
- **GC/allocator tuning**: no GC in Swift; T3's heap-after-GC metric has no analog.
- **Out-of-process helper for shortcuts**: T3 needed it because Electron cannot register modifier-pair hotkeys; cajon's Carbon `RegisterEventHotKey` already gets events without polling or permission.
- **`-Osize`/strip/LTO**: already found for cajon; T3's Rust release profile adds nothing new.

## Notes on cajon already-good patterns (read, to avoid re-suggesting)

- Coalescing app reports: `Manager.swift:543-553`.
- Generation-counter cancellation of wake/display checks: `Runner.swift:244-255`.
- Window titles read only when the Windows menu opens: design.md ("The menu is a normal menu ... built each time that it opens").
- Permission window timer only while visible: `PermissionWindow.swift:116-121, 148-149`.
- Lazy `PermissionWindow`/`Reopening`/`URLSession`: `Runner.swift:17-22`, `Updates.swift:35-77`.
- Bounded client buffers: `ControlSocket.swift:84-85`.
- Bounded places (8 display sets) and journal 1 MB x2: design.md, `Journal.swift:12-14`.

## Relevant upstream perf commits (GitHub API, clone is shallow)

- https://github.com/pingdotgg/t3code/commit/6e1094d3 — replace macOS SnapShot osascript poller with native CGEventTap helper.
- https://github.com/pingdotgg/t3code/commit/88726669 — cut idle wakeups from Connect relay and session reaper (backoff 5 s -> 60 s, dropping queue(1), exclude stopped rows in SQL).
- https://github.com/pingdotgg/t3code/commit/75fff253 — cut idle socket traffic to save battery (foreground-only reporting, no wakeup on inactive, configurable ping interval).
- https://github.com/pingdotgg/t3code/commit/ff176101 — stop hidden previews draining battery.
- https://github.com/pingdotgg/t3code/commit/f1288038 — closed terminals give their memory back.
- https://github.com/pingdotgg/t3code/commit/3327719b — stop cached PR revisions retaining large diff hunks (copy slices out).
- https://github.com/pingdotgg/t3code/commit/9e4fcfe6 — background turns no longer keep handoff history in memory.
- https://github.com/pingdotgg/t3code/commit/109b4f4f — lazily load migrations, CLI subcommands, markdown, YAML, Intl on cold boot.
- https://github.com/pingdotgg/t3code/commit/4de76bff — defer snooze menus until sidebar row interaction.
- https://github.com/pingdotgg/t3code/commit/6ddfc7eb — lazy-load CommandPalette on first open.
- https://github.com/pingdotgg/t3code/commit/a7ec0c04 — lazy-load ConnectOnboardingDialog behind cloud config.
- https://github.com/pingdotgg/t3code/commit/84a68cf2 — cache SQLite freelist pages while reclaiming a backlog.
- https://github.com/pingdotgg/t3code/commit/0ec5275a — extract PR snapshot storage to keep PR detail out of startup.
- https://github.com/pingdotgg/t3code/commit/43e8cb73 — startup no longer scans every thread for old subagent ids.
- https://github.com/pingdotgg/t3code/commit/a9a96552 — size streaming text incrementally and reuse verified prefixes.
- https://github.com/pingdotgg/t3code/commit/093a9553 — skip counting code points when the text already fits.
- https://github.com/pingdotgg/t3code/commit/d02aa59d — reuse ASCII cell strings in Android terminal snapshots.

## Method limits

- Read only: no builds, no runs of cajon/t3code; no measurements were taken. "Expected gain" is reasoned from code and the cajon measurements in the brief.
- The t3code clone has depth 1; commit bodies/diffs came from GitHub API.
- Line numbers are from the clone at d41e64f2 (2026-12-30) and cajon at the current working tree.
