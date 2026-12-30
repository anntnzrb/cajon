# Expert terms for this project

*Snapshot of 2026-12-29.*

This page follows the [reframe](https://github.com/cursor/plugins/blob/main/pstack/skills/reframe/SKILL.md) method. [11-vocabulary.md](11-vocabulary.md) says what to call things in the program. This page gives the wider terms for describing the design to engineers and agents. Every link was opened on 2026-12-29 and uses the term as described.

## Which problem is it?

| The request could mean | Its name | Sign |
|---|---|---|
| Arrange windows automatically | **Tiling window manager** | Opening a window resizes others |
| Let programs control the desktop | **Desktop automation** | The main feature is clicking and typing inside apps |
| Keep windows in numbered sets and change sets instantly | **Workspace manager** | The main keys are "go to 4" and "send to 4" |

It is a **workspace manager**. Of 31 shortcuts, 20 are "go" or "send", all windows float, and Tinycast handles placement. Agents are a second way to drive it, not a different product.

## Terms, by how much they change the design

| | Term | Meaning | Part of the request it names | Used by | What to ask an agent for |
|---|---|---|---|---|---|
| 1 | **Emulated workspaces** | Workspaces made by moving windows off screen instead of using macOS Spaces | "Don't use native Spaces" | [AeroSpace guide](https://nikitabobko.github.io/AeroSpace/guide), "Emulation of virtual workspaces" | "Emulate workspaces inside one Space" |
| 2 | **Stacking**, or floating, window manager | Windows overlap freely and nothing arranges them | "I don't really use tiling" | [Arch Wiki](https://wiki.archlinux.org/title/Window_manager) | "Stacking only. No layout tree" |
| 3 | **Functional core, imperative shell** | Pure code decides, and a thin layer performs the effects | "Small and simple" | [Destroy All Software](https://www.destroyallsoftware.com/screencasts/catalog/functional-core-imperative-shell) | "Put the switch logic in the core and test it without a display" |
| 4 | **Desired state and reconciliation** | Compare what should be with what is, and correct only the difference | "AeroSpace is not optimal" | [Kubernetes controllers](https://kubernetes.io/docs/concepts/architecture/controller/) | "Reconcile only windows that differ" |
| 5 | **Focus stealing prevention** | Stop an app from taking the keyboard without the user asking | "Agents will use it live" | [KWin settings](https://docs.kde.org/stable5/en/kwin/kcontrol/windowbehaviour/index.html) | "No command except `focus` and `workspace` may change workspace" |
| 6 | **Snapshot, then watch** | Read the full state once, then follow numbered changes from that point | "Notifications and requests live" | [Kubernetes API](https://kubernetes.io/docs/reference/using-api/api-concepts/) | "Start `events` with a snapshot, and number each event" |
| 7 | **Write-ahead logging** | Record a change on disk before making it | "Never lose a window" | [PostgreSQL](https://www.postgresql.org/docs/current/wal-intro.html) | "Save the frame before you park the window" |
| 8 | **Crash-only software** | Startup and crash recovery are the same code | Not mentioned | [Candea and Fox, 2003](https://www.usenix.org/conference/hotos-ix/crash-only-software) | "Every start runs recovery" |
| 9 | **Idempotent command** | Running it twice has the same effect as running it once | "Used mostly by agents" | [RFC 9110, section 9.2.2](https://www.rfc-editor.org/rfc/rfc9110.html#section-9.2.2) | "Make `workspace 4` and `send 4` safe to retry" |
| 10 | **Circuit breaker** | Stop calling something that keeps failing, and try again later | Not mentioned | [Martin Fowler](https://martinfowler.com/bliki/CircuitBreaker.html) | "Skip an app for a while after it times out" |

## Fields that solved the same problem

| Field | What carries over | Where it breaks | Terms to bring back |
|---|---|---|---|
| **Kubernetes controllers** | Wanted state, observed state, and small corrections. Clients read once, then watch | Users drag windows by hand. A visible window's new position is a decision to accept, not an error to correct | Desired state, reconcile, snapshot, watch |
| **Databases** | Write the intention first, then act, so a crash can be repaired | A database owns its data. macOS and the apps can move or close windows at any time, so the saved file can be out of date | Write-ahead log, recovery |
| **Erlang supervision** | One process restarts another when it fails ([Supervision principles](https://www.erlang.org/doc/system/sup_princ.html)). `launchd` does this on macOS | A restart alone does not bring windows back. Recovery still has to run | Supervisor |

## Not mentioned, but important
1. **`workspace previous` is not idempotent.** An agent that retries it goes back where it started. Agents should use numbers.
2. **Native fullscreen creates a Space.** The green button takes a window out of the shared Space. The manager should leave that window alone and continue when it returns. Tinycast's maximize avoids this.
3. **Permission depends on the signature.** An unsigned rebuild may lose Accessibility permission `[?!]`. Use one stable signing identity.
4. **Secure Input blocks every Option shortcut** while it is on. See [05-macos-27.md](05-macos-27.md).
5. **Two managers cannot run together.** AeroSpace must be off during any real test.

## The request, rewritten
> A stacking workspace manager for macOS 27.2.1 or later, on Apple silicon only. It emulates ten workspaces, 0 to 9, inside one Space by parking windows. Each window belongs to exactly one workspace, and rules assign new windows by app ID. A functional core decides and an imperative shell moves only the windows that differ. Frames are saved before parking, and every start runs recovery. People use 21 shortcuts and a menu bar number. Agents use five commands and a snapshot-then-watch event stream, with focus stealing prevention. It does not tile, place or resize windows.
