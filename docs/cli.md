# Command line

`cajon` talks to the running manager through an [HTTP API](#http-api) on a Unix socket. Every command except `run`, `check-settings`, `guide`, and `unregister` prints JSON, one object per line.

| Command | Effect |
| --- | --- |
| `cajon run` | Manages windows until told to quit |
| `cajon run --settings <file>` | The same, with the rules and the shortcuts of a [file](#settings) |
| `cajon check-settings <file>` | Checks such a file |
| `cajon state` | Shows the workspaces and windows |
| `cajon workspace <name>` | Switches to a workspace |
| `cajon workspace previous` | Returns to the workspace that was active before |
| `cajon send <name>` | Sends the focused window to a workspace, and stays |
| `cajon send <name> --window <id>` | Sends that window, and leaves the focus alone if it is on another one |
| `cajon focus <id>` | Focuses a window, and switches to its workspace if needed |
| `cajon events [--debug]` | Follows the changes until you stop it |
| `cajon events --last <n> [--debug]` | Prints only the last changes, and ends |
| `cajon doctor` | Says what is wrong and how to fix it |
| `cajon guide` | Explains how to use the program, with examples. It works without the manager |
| `cajon settings` | Shows the rules and the shortcuts |
| `cajon rule <app-id> <workspace>` | Chooses the workspace for the new windows of an app. `--remove` instead of the workspace removes the rule |
| `cajon bind <shortcut> <command>` | Chooses what a shortcut does, such as `cajon bind option+b workspace web`. `--remove` instead of the command removes the shortcut |
| `cajon api <operation>` | Calls the [HTTP API](#http-api) |
| `cajon unregister` | Removes the login item and the permission. The uninstallers use it before they delete the app |

A workspace name has 1 to 32 lowercase letters, digits, or hyphens, and does not start with a hyphen. `previous` is not a name.

## Exit status

| Status | Meaning |
| --- | --- |
| 0 | It worked. For `doctor`, nothing is wrong |
| 1 | It was refused, the manager is not running, or `doctor` found a problem |
| 2 | The command is not valid |

`doctor` lists each problem with a `code`, a `message`, and a `fix`. It can also print `last_crash`. It is the time when the run that crashed had started.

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
  "displays": [
    {
      "id": "37D8832A-2D66-02CA-B9F7-8F30A301B230",
      "frame": { "x": 0, "y": 0, "width": 1470, "height": 956 }
    }
  ],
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
- `displays` starts with the main one. The `id` stays the same when a display is connected again. Mirrored displays count as one. Every size is in points, not pixels.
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
| `invalid_app` | The app is not a bundle ID |
| `invalid_shortcut` | The shortcut is not valid. `cajon guide` lists the keys |
| `shortcut_refused` | macOS refused the shortcut |
| `not_saved` | The settings file could not be written |
| `standby` | The manager runs but does not manage windows. `doctor` says why |
| `not_running` | The manager is not running |

A refused command changes nothing.

## Settings

`settings`, `rule`, and `bind` print the settings after the command:

```json
{
  "ok": true,
  "version": "0.1.0",
  "persistent": true,
  "rules": { "org.mozilla.firefox": "1" },
  "shortcuts": { "option+1": "workspace 1", "option+tab": "workspace previous" }
}
```

There are no rules at first. The standard shortcuts are Option + 0 to 9, Option + Shift + 0 to 9, and Option + Tab.

A change applies at once, also in standby, and stays after a restart if `persistent` is `true`. A rule applies to new windows only. A shortcut needs Control, Option, or Command, unless it uses a function key.

The Nix modules write their options to a file, and pass it to `cajon run --settings`:

```json
{
  "rules": { "org.mozilla.firefox": "web" },
  "shortcuts": { "option+b": "workspace web", "option+tab": null }
}
```

It adds to the standard settings, and `null` removes a standard shortcut. cajon refuses a file with a mistake. While it uses a file, it ignores `settings.json` and saves no change, so `persistent` is `false`.

## Events

`cajon events` prints the state and then follows the changes. `cajon events --last 20` prints only the last 20 changes, and ends. Each line is one thing that the manager did:

```json
{
  "seq": 812,
  "time": "2026-12-29T18:04:11Z",
  "cause": "shortcut",
  "trigger": "option+4",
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
- The manager keeps the last 1,000 in a file, without window titles.
- A client that stops reading is disconnected.

## HTTP API

The commands use HTTP over a Unix socket, `~/Library/Application Support/cajon/control.sock`. It is not on the network. Only programs of the same user can connect, and any of them can control the windows.

| Operation | Request | Body or query |
| --- | --- | --- |
| `state` | `GET /state` | |
| `workspace` | `POST /workspace` | `{"workspace": "web"}`, or `previous` as the name |
| `send` | `POST /send` | `{"workspace": "web", "window": 6011}`. Without `window`, the focused one |
| `focus` | `POST /focus` | `{"window": 6011}` |
| `events` | `GET /events` | `last=20`, `debug=true`. Without `last`, it does not end |
| `doctor` | `GET /doctor` | |
| `settings` | `GET /settings` | |
| `rule` | `POST /rule` | `{"app_id": "org.mozilla.firefox", "workspace": "web"}`. Without `workspace`, the rule is removed |
| `bind` | `POST /bind` | `{"shortcut": "option+b", "command": "workspace web"}`. Without `command`, the shortcut is removed |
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
curl --unix-socket ~/Library/Application\ Support/cajon/control.sock http://cajon/state
```

A refusal has the status 400 when the request is not valid, 404 when the operation or the window does not exist, 409 when there is no focused window or previous workspace, and 503 in standby. `doctor` answers 200 even when it finds a problem. The connection closes after each response.
