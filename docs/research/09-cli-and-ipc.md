# CLI and IPC for agents

*Snapshot of 2026-12-29.*

The reasons for the plain-text protocol are in [10-suckless.md](10-suckless.md). The command is now `cajon`. Workspaces are names, so `workspace` is text in the JSON, and `doctor` is a sixth command: see [15-control-and-recovery.md](15-control-and-recovery.md).

## IPC or RPC?
Both; they are different layers.
- **IPC** is how two programs on one machine talk. Use a Unix socket.
- **RPC** is the shape of the conversation: call a method, get a result. The request is one line of plain text, such as `send 4 6011`. The reply is one line of JSON. JSON-RPC 2.0 was considered first and dropped as more than five commands need.

The CLI is a thin client of that socket. An agent can use the CLI or connect directly.

## What others do

| | Transport | Window size and position in JSON | Live events |
|---|---|---|---|
| AeroSpace 0.23 | Unix socket | **No.** The format variables have no geometry | `subscribe`, 6 event types |
| Yashiki | IPC with a CLI | Yes: x, y, width, height | `subscribe`, optional starting snapshot |
| yabai | Unix socket, mode 0600 (`message.c:3031`) | Not checked | Not checked |

## Tested in Blood
`evidence/ipc-probe/`: a server and CLI in one 303 KB binary, using only the standard library.
- Socket created with mode 0600. The server read the caller's user ID correctly. The caller's process ID was not available in the one request logged.
- Request and reply encoded and decoded as JSON.

| 50 or more calls | Median | Worst |
|---|---:|---:|
| Direct socket | 0.01 ms | 0.05 ms |
| Blood CLI, one process per call | 2.5 ms | 3.4 ms |
| `aerospace list-windows --all --json` | 13 ms | 35 ms |

**Not a fair race:** the Blood server returned two hardcoded windows. AeroSpace returned live data. This shows only that the transport adds little.

## Commands
The first five:

| Purpose | Command |
|---|---|
| See everything: active workspace and all windows | `wm state` |
| Go to a workspace | `wm workspace 4`, `wm workspace previous` |
| Send a window | `wm send 4 [--window 6011]` |
| Focus | `wm focus 6011` |
| Follow changes | `wm events` |

Output is always JSON. Filtering is left to `jq`. Size and position are reported but never set: Tinycast owns placement.

A window in JSON:

```json
{"id":6011,"app_id":"net.whatsapp.WhatsApp","app":"WhatsApp","title":"WhatsApp","pid":812,
 "workspace":"4","parked":false,"focused":true,"display":1,
 "frame":{"x":245,"y":37,"width":980,"height":915}}
```

For a parked window, `frame` is where it returns to, not its off-screen position.

## Rules that agents need
1. **Never steal focus by accident.** With `--window`, a command does not change the user's focus or workspace. Only `focus` and `workspace` do.
2. **Report what happened, not what was asked.** `send` and `workspace` return the resulting state, because apps can refuse or delay a move.
3. **Stable errors.** A code such as `window_not_found`, a non-zero exit status, and one line of JSON.
4. **No missed changes.** `events` starts with a full snapshot and numbers every event. A gap in the numbers means "read the state again".
5. **One queue.** People and agents go through the same ordered commands.
6. **Only the same user can connect.** Mode 0600 plus a user ID check. Any program running as that user can still control windows, as with AeroSpace.

"Notifications" is read here as window events sent to agents. On-screen notifications are a different feature and are not included.

## Rules by app

| App ID | Workspace |
|---|---:|
| `org.mozilla.firefox` | 1 |
| `com.brave.Browser` | 1 |
| `so.stencil.tern` and other terminals | 2 |
| `net.whatsapp.WhatsApp` | 4 |

- A rule runs once, when a window first appears. Moving it by hand wins after that.
- App ID is the default match. Window title is a possible addition when one app needs two homes, but titles change.

## Placement: out of scope
The user dropped it on 2026-12-29 because Tinycast already does it. One requirement remains: when Tinycast moves or resizes a window, accept the new frame and restore exactly that frame after a workspace switch.

## Findings from report C to apply
Checked in source:
- **Rift** starts a second process that restores parked windows even if the manager is killed (`src/sys/window_recovery.rs:16`).
- **komorebi-for-mac** pauses screen updates while switching, so windows change together (`src/skylight.rs:35`). It uses a private call, so it must be optional.
