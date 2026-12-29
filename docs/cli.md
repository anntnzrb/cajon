# Command line

`cajon` talks to the running manager through an [HTTP API](#http-api) on a Unix socket. Every command except `run` prints JSON, one object per line.

| Command | Effect |
| --- | --- |
| `cajon run` | Manages windows until told to quit |
| `cajon state` | Shows the workspaces and windows |
| `cajon workspace <name>` | Switches to a workspace |
| `cajon workspace previous` | Returns to the workspace that was active before |
| `cajon send <name>` | Sends the focused window to a workspace, and stays |
| `cajon send <name> --window <id>` | Sends that window, and leaves the focus alone if it is on another one |
| `cajon focus <id>` | Focuses a window, and switches to its workspace if needed |
| `cajon events [--last <n>] [--debug]` | Follows the changes |
| `cajon doctor` | Says what is wrong and how to fix it |
| `cajon api <operation>` | Calls the [HTTP API](#http-api) |

A workspace name has 1 to 32 lowercase letters, digits, or hyphens. `previous` is not a name.

## Exit status

| Status | Meaning |
| --- | --- |
| 0 | It worked. For `doctor`, nothing is wrong |
| 1 | It was refused, the manager is not running, or `doctor` found a problem |
| 2 | The command is not valid |

`doctor` can print `last_crash`. It is the time when the run that crashed had started.

## State

`state`, `workspace`, `send`, and `focus` print the state after the command:

```json
{
  "ok": true,
  "version": "0.1.0",
  "active": "4",
  "previous": "1",
  "focused": 6011,
  "workspaces": ["1", "4"],
  "windows": [
    {
      "id": 6011,
      "app": "WhatsApp",
      "app_id": "net.whatsapp.WhatsApp",
      "title": "WhatsApp",
      "pid": 812,
      "workspace": "4",
      "focused": true,
      "parked": false,
      "set_aside": false,
      "frame": { "x": 245, "y": 37, "width": 980, "height": 915 }
    }
  ]
}
```

- `version` is the version of the running manager. `doctor` has it too. If it is not the version of the command, a warning goes to standard error.
- The windows are in the order of last use.
- `parked` means that the window is off screen because its workspace is not active. Its `frame` is where it returns to.
- `set_aside` means that the window is minimized, in native fullscreen, a tab behind another one, or in a hidden app.
- A value that does not exist is left out. For example, `focused` is missing when no managed window has the keyboard.

## Refusals

```json
{ "ok": false, "error": "window_not_found", "message": "No managed window has that number. Run `cajon state`." }
```

| `error` | Meaning |
| --- | --- |
| `bad_command` | The command is not valid |
| `bad_request` | The HTTP request is not valid |
| `unknown_operation` | The HTTP operation does not exist |
| `invalid_workspace` | The name is not valid |
| `window_not_found` | No managed window has that number |
| `no_focused_window` | No managed window has the keyboard |
| `no_previous_workspace` | No other workspace has been active yet |
| `standby` | The manager runs but does not manage windows. `doctor` says why |
| `not_running` | The manager is not running |

A refused command changes nothing.

## Events

The first line is the state. Then each line is one thing that the manager did:

```json
{
  "seq": 812,
  "time": "2026-12-29T18:04:11Z",
  "cause": "shortcut",
  "trigger": "Option+4",
  "result": "ok",
  "ms": 21.4,
  "active": "4",
  "previous": "1",
  "focused": 6011,
  "actions": ["park 1159", "restore 6011"]
}
```

- `cause` is `shortcut`, `client`, `macos`, or `manager`.
- `seq` grows by one. If a number is missing, read the state again.
- `--debug` adds `calls`: each call to macOS with its window, result, and duration.
- `--last 20` prints the last 20 entries first. The manager keeps the last 1,000 in a file, without window titles.
- A client that stops reading is disconnected.

## HTTP API

The commands use HTTP over a Unix socket, `~/Library/Application Support/Cajon/control.sock`. It is not on the network. Only programs of the same user can connect, and any of them can control the windows.

| Operation | Request | Body or query |
| --- | --- | --- |
| `state` | `GET /state` | |
| `workspace` | `POST /workspace` | `{"workspace": "web"}`, or `previous` as the name |
| `send` | `POST /send` | `{"workspace": "web", "window": 6011}`. Without `window`, the focused one |
| `focus` | `POST /focus` | `{"window": 6011}` |
| `events` | `GET /events` | `last=20`, `debug=true` |
| `doctor` | `GET /doctor` | |
| `openapi` | `GET /openapi.json` | |

`cajon api` calls an operation by its name, or by its method and path:

```bash
cajon api openapi                                  # the description of every operation
cajon api send --data '{"workspace": "web"}'
cajon api events --param last=20
cajon api GET /state
```

Another program can use any HTTP client that supports Unix sockets:

```bash
curl --unix-socket ~/Library/Application\ Support/Cajon/control.sock http://cajon/state
```

A refusal has the status 400 when the request is not valid, 404 when the operation or the window does not exist, 409 when there is no focused window or previous workspace, and 503 in standby. `doctor` answers 200 even when it finds a problem. The connection closes after each response.
