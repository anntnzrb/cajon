# Command line

This page describes every command. [The manual](manual.md) shows how to use them together, and [Configuration](configuration.md) covers the rules and the shortcuts.

`cajon` talks to the running manager through an [HTTP API](#http-api) on a Unix socket. Every command except `run`, `check-settings`, `guide`, and `unregister` prints JSON, one object per line. Add `| jq` to read it more easily.

| To | Use |
| --- | --- |
| Look at the windows | [`state`](#cajon-state), [`events`](#cajon-events) |
| Move between workspaces and windows | [`workspace`](#cajon-workspace), [`send`](#cajon-send), [`focus`](#cajon-focus) |
| Change the settings | [`settings`](#cajon-settings), [`rule`](#cajon-rule), [`bind`](#cajon-bind), [`check-settings`](#cajon-check-settings) |
| Get help | [`doctor`](#cajon-doctor), [`guide`](#cajon-guide), `cajon --help`, `cajon --version` |
| Start, connect, and remove | [`run`](#cajon-run), [`api`](#cajon-api), [`unregister`](#cajon-unregister) |

In the descriptions, replace the words in `<angle brackets>`. The parts in `[square brackets]` are optional.

A workspace name has 1 to 32 lowercase letters, digits, or hyphens, and does not start with a hyphen. `previous` is not a name.

## Commands

### cajon state

```text
cajon state
```

Shows the workspaces, the windows, and the displays. [State](#state) describes the reply. Use it to find the number of a window or the ID of an app:

```bash
cajon state | jq -r '.windows[] | "\(.id)  \(.workspace)  \(.app_id)  \(.title)"'
```

### cajon workspace

```text
cajon workspace <name>
cajon workspace previous
```

Opens a workspace, or the one that was open before. The window that you used last there gets the keyboard. If the workspace is already open, nothing changes. It prints the new [state](#state).

```bash
cajon workspace web
cajon workspace previous
```

`previous` is refused with `no_previous_workspace` until you have opened a second workspace.

### cajon send

```text
cajon send <name> [--window <id>]
```

Sends the focused window to a workspace, and does not open that workspace. If the window leaves the screen, the window that you used before it gets the keyboard. It prints the new [state](#state).

With `--window`, it sends the window with that number, and leaves the focus alone if it is on another one. In a terminal you need it, because the focused window is the terminal.

```bash
cajon send web
cajon send web --window 6011
```

It is refused with `no_focused_window` when no managed window has the keyboard, for example on the desktop.

### cajon focus

```text
cajon focus <id>
```

Gives the keyboard to a window, and opens its workspace if needed. It prints the new [state](#state).

```bash
cajon focus 6011
```

### cajon events

```text
cajon events [--debug]
cajon events --last <n> [--debug]
```

Without `--last`, it prints the state, then a line for each change, until you press Control + C. With `--last`, it prints that many past changes and ends. `--debug` adds each call to macOS. [Events](#events) describes the lines.

```bash
cajon events
cajon events --last 20 --debug
```

### cajon settings

```text
cajon settings
```

Shows the rules, the shortcuts, and whether a change stays after a restart. [Settings](#settings) describes the reply.

### cajon rule

```text
cajon rule <app-id> <workspace>
cajon rule <app-id> --remove
```

Chooses the workspace for the new windows of an app, or removes that choice. The windows that are already open stay where they are. It prints the new [settings](#settings).

```bash
cajon rule org.mozilla.firefox web
cajon rule org.mozilla.firefox --remove
```

### cajon bind

```text
cajon bind <shortcut> <command>
cajon bind <shortcut> --remove
```

Chooses what a shortcut does, or gives its keys back to the apps. It replaces what the shortcut did before. The command is `workspace`, `send`, or `focus`, with its arguments. It prints the new [settings](#settings).

```bash
cajon bind option+b workspace web
cajon bind option+shift+b send web
cajon bind option+b --remove
```

[Configuration](configuration.md#shortcuts) lists the keys and the modifiers. When macOS refuses the shortcut, the reply is `shortcut_refused` and the old settings stay.

### cajon check-settings

```text
cajon check-settings <file>
```

Checks a file for `cajon run --settings`, or [`settings.json`](configuration.md#the-settings-file) after you edit it. It prints nothing and exits with 0 when the file is valid. Otherwise it names the first mistake and exits with 2. It works without the manager.

```bash
cajon check-settings ~/Library/"Application Support"/cajon/settings.json
```

### cajon doctor

```text
cajon doctor
```

Says what is wrong and how to fix it. It also works when the manager is not running:

```json
{
  "ok": false,
  "version": "0.1.0",
  "status": "managing",
  "problems": [
    {
      "code": "stage_manager",
      "message": "Stage Manager is on, and it moves the same windows as cajon.",
      "fix": "Turn it off in System Settings, Desktop & Dock."
    }
  ],
  "windows": 7
}
```

`status` is `managing`, `standby` when it runs but does not manage windows, or `stopped`. `last_crash` appears after a crash. It is the time when the run that crashed had started.

| `code` | Meaning |
| --- | --- |
| `not_running` | The manager is not running |
| `no_permission` | macOS does not let cajon control windows |
| `other_manager` | Another window manager runs, so cajon waits |
| `repeated_crashes` | It crashed three times in a minute, so it returned every window and stopped |
| `secure_input` | An app blocks the shortcuts that use only Option and Shift, usually for a password field |
| `shortcuts_refused` | macOS refused some shortcuts, usually because another app has them |
| `stage_manager` | Stage Manager is on |
| `not_saved` | cajon cannot write its files, so it leaves windows on screen |
| `apps_not_allowed` | macOS does not let cajon control some apps |
| `apps_not_answering` | Some apps are frozen. cajon tries again by itself |
| `windows_misplaced` | Some windows did not move where they had to |

### cajon guide

```text
cajon guide
```

Prints a short text with everything that an agent needs to use cajon. It works without the manager.

### cajon api

```text
cajon api <operation> [--data <json>] [--param <name>=<value>]
cajon api <method> <path> [--data <json>] [--param <name>=<value>]
```

Calls the [HTTP API](#http-api) directly. You can repeat `--param`.

```bash
cajon api openapi
cajon api send --data '{"workspace": "web"}'
```

### cajon run

```text
cajon run [--settings <file>]
```

Manages windows until you quit it. You need it only to [try cajon without installing it](install.md#try-it-without-installing), because the app starts the manager by itself. With `--settings`, it uses the rules and the shortcuts of a [file](configuration.md#settings-from-another-place).

### cajon unregister

```text
cajon unregister
```

Removes the login item and the permission of the app. The uninstallers use it before they delete the app, so you need it only when you [delete the app by hand](install.md#remove).

## Exit status

| Status | Meaning |
| --- | --- |
| 0 | It worked. For `doctor`, nothing is wrong |
| 1 | It was refused, the manager is not running, or `doctor` found a problem |
| 2 | The command is not valid |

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
| `no_reply` | The manager stopped before it answered |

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

`persistent` is `false` when a Nix module or `cajon run --settings` owns the settings. A change then lasts until the next restart.

A change applies at once, also in standby. [Configuration](configuration.md) describes the valid rules and shortcuts, and the file that keeps them.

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
