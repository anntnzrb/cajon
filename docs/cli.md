# Command line

This page describes every command. [The manual](manual.md) shows how to use them together, and [Configuration](configuration.md) covers the rules and the shortcuts.

`cajon` talks to the running manager through an [HTTP API](#http-api) on a Unix socket. The commands print text for people. With `--json`, they print JSON for scripts and agents, one object per line. The JSON is stable, and the text can change. [JSON](#json) describes it.

`cajon <command> --help` explains one command, `cajon --version` or `cajon -V` prints the version.

Homebrew and the Nix modules also install a man page, which `man cajon` opens, and completions for bash, zsh, and fish. Write `cajon `, press <kbd>Tab</kbd>, and the shell shows the commands.

<!-- generated: commands -->

| Command | Effect |
| --- | --- |
| [`cajon state`](#cajon-state) | Show the workspaces, the windows, and the displays |
| [`cajon workspace <name>`](#cajon-workspace) | Open a workspace |
| [`cajon workspace previous`](#cajon-workspace) | Open the workspace that was open before |
| [`cajon send <name> [--window <id>]`](#cajon-send) | Send a window, or the focused one, to a workspace |
| [`cajon focus <id>`](#cajon-focus) | Focus a window, and open its workspace |
| [`cajon events [--debug]`](#cajon-events) | Follow the changes until stopped |
| [`cajon events --last <n> [--debug]`](#cajon-events) | Print only the last changes |
| [`cajon settings`](#cajon-settings) | Show the rules and the shortcuts |
| [`cajon rule <app-id> <workspace>`](#cajon-rule) | Choose the workspace for the new windows of an app |
| [`cajon rule <app-id> --remove`](#cajon-rule) | Remove that choice |
| [`cajon bind <shortcut> <command>`](#cajon-bind) | Choose what a shortcut does, such as option+b |
| [`cajon bind <shortcut> --remove`](#cajon-bind) | Remove a shortcut |
| [`cajon reload`](#cajon-reload) | Read the settings file again, and start `init` again |
| [`cajon check-settings <file>`](#cajon-check-settings) | Check a file with settings |
| [`cajon doctor`](#cajon-doctor) | Say what is wrong and how to fix it |
| [`cajon diagnostics`](#cajon-diagnostics) | Print everything that helps to find a bug |
| [`cajon guide`](#cajon-guide) | Explain to an agent how to use it, with examples |
| [`cajon api <operation> [--data <json>] [--param <name>=<value>]`](#cajon-api) | Call the HTTP API. `api openapi` describes it |
| [`cajon api <method> <path> [--data <json>] [--param <name>=<value>]`](#cajon-api) | The same, by method and path |
| [`cajon run [--settings <file>] [--init <file>]`](#cajon-run) | Manage windows until told to quit |
| [`cajon unregister`](#cajon-unregister) | Remove the login item and the permission, before you delete the app |

<!-- end -->

In the descriptions, replace the words in `<angle brackets>`. The parts in `[square brackets]` are optional.

A workspace name has 1 to 32 lowercase letters, digits, or hyphens, and does not start with a hyphen. `previous` is not a name.

## Commands

### cajon state

<!-- generated: cajon state -->

```text
cajon state
```

<!-- end -->

Shows the workspaces, the windows, and the displays. Use it to find the number of a window or the ID of an app:

```text
Workspace 1 has the keyboard. Also on screen: 10.

DISPLAY                  WORKSPACE  SIZE
LG ULTRAGEAR             1          2560 x 1440, main
Built-in Retina Display  10         1470 x 956

ID    WORKSPACE  STATE    APP       APP ID              TITLE
5840  1          focused  Terminal  com.apple.Terminal  zsh
5702  2          parked   Mail      com.apple.mail      Inbox
```

With one display, the first line is `Workspace 1 is on screen.` The windows are sorted by workspace, and then by last use. `STATE` is one of these:

| `STATE` | Meaning |
| --- | --- |
| `focused` | It has the keyboard |
| `visible` | It is in a workspace on screen |
| `parked` | It is off screen, because no display shows its workspace |
| `set aside` | It is minimized, in native fullscreen, a tab behind another one, or in a hidden app |

With `--json`, it prints the [state](#state).

### cajon workspace

<!-- generated: cajon workspace -->

```text
cajon workspace <name>
cajon workspace previous
```

<!-- end -->

Opens a workspace, or the one that was open before. The window that you used last there gets the keyboard. If a display already shows the workspace, only the keyboard goes there. [Several displays](manual.md#several-displays) explains which one shows it. It prints nothing when it worked. With `--json`, it prints the new [state](#state).

```bash
cajon workspace web
cajon workspace previous
```

`previous` is refused with `no_previous_workspace` until you have opened a second workspace.

### cajon send

<!-- generated: cajon send -->

```text
cajon send <name> [--window <id>]
```

<!-- end -->

Sends the focused window to a workspace, and does not open that workspace. If another display shows it, the window moves there. The window that you used before it gets the keyboard. It prints nothing when it worked. With `--json`, it prints the new [state](#state).

With `--window`, it sends the window with that number, and leaves the focus alone if it is on another one. In a terminal you need it, because the focused window is the terminal.

```bash
cajon send web
cajon send web --window 6011
```

It is refused with `no_focused_window` when no managed window has the keyboard, for example on the desktop.

### cajon focus

<!-- generated: cajon focus -->

```text
cajon focus <id>
```

<!-- end -->

Gives the keyboard to a window, and opens its workspace if needed. It prints nothing when it worked. With `--json`, it prints the new [state](#state).

```bash
cajon focus 6011
```

### cajon events

<!-- generated: cajon events -->

```text
cajon events [--debug]
cajon events --last <n> [--debug]
```

<!-- end -->

Without `--last`, it prints the workspaces on screen, then a line for each change, until you press <kbd>⌃</kbd> <kbd>C</kbd> (Control and C). With `--last`, it prints that many past changes and ends. `--debug` adds each call to macOS. With `--json`, each line is an [event](#events).

```bash
cajon events
cajon events --last 20 --debug
```

### cajon settings

<!-- generated: cajon settings -->

```text
cajon settings
```

<!-- end -->

Shows the rules and the shortcuts, the path of the settings file, and why a change does not stay after a restart when it does not. With `--json`, it prints the [settings](#settings).

### cajon rule

<!-- generated: cajon rule -->

```text
cajon rule <app-id> <workspace>
cajon rule <app-id> --remove
```

<!-- end -->

Chooses the workspace for the new windows of an app, or removes that choice. The windows that are already open stay where they are. It says what it did. When the change does not stay after a restart or reload, it says why, and works until then. With `--json`, it prints the new [settings](#settings).

```bash
cajon rule org.mozilla.firefox web
cajon rule org.mozilla.firefox --remove
```

### cajon bind

<!-- generated: cajon bind -->

```text
cajon bind <shortcut> <command>
cajon bind <shortcut> --remove
```

<!-- end -->

Chooses what a shortcut does, or gives its keys back to the apps. It replaces what the shortcut did before. The command is `workspace`, `send`, or `focus`, with its arguments. A client cannot make a shortcut start a program: only [the settings file](configuration.md#programs) can do that, with `run`, and `bind` refuses it with `program_not_allowed`. It says what it did. When the change does not stay after a restart or reload, it says why, and works until then. With `--json`, it prints the new [settings](#settings).

```bash
cajon bind option+b workspace web
cajon bind option+shift+b send web
cajon bind option+b --remove
```

[Configuration](configuration.md#shortcuts) lists the keys and the modifiers. When macOS refuses the shortcut, the old settings stay.

### cajon reload

<!-- generated: cajon reload -->

```text
cajon reload
```

<!-- end -->

Reads [the settings file](configuration.md#the-settings-file) again, so that you do not have to restart cajon after you edit it. It also stops the `init` from before, with everything that it started, and starts it again. It says how many rules and shortcuts there are. With `--json`, it prints the new [settings](#settings).

```bash
cajon reload
```

If the file has a mistake, cajon names the first one, refuses with `invalid_settings`, and keeps the settings from before. Without a file, the standard settings apply. When cajon uses `--settings` or a Nix module, it reads that file again, which also undoes the changes of `cajon rule` and `cajon bind`. A `cajon reload` from inside `init` reads the settings and does not start `init` again.

### cajon check-settings

<!-- generated: cajon check-settings -->

```text
cajon check-settings <file>
```

<!-- end -->

Checks a file for `cajon run --settings`, or [`settings.json`](configuration.md#the-settings-file) after you edit it. Both use the same format, JSON5 with `rules`, `shortcuts`, and `check_updates`. It prints nothing and exits with 0 when the file is valid. Otherwise it names the first mistake and exits with 2. It works without the manager.

```bash
cajon check-settings ~/.config/cajon/settings.json
```

### cajon doctor

<!-- generated: cajon doctor -->

```text
cajon doctor
```

<!-- end -->

Says what is wrong and how to fix it. It also works when the manager is not running:

```text
Stage Manager is on, and it moves the same windows as cajon.
  Fix: Turn it off in System Settings, Desktop & Dock.

cajon manages 7 windows.
Settings: ~/.config/cajon/settings.json
```

With `--json`:

```json
{
  "ok": false,
  "version": "0.2.0",
  "commit": "1b30a04",
  "status": "managing",
  "problems": [
    {
      "code": "stage_manager",
      "message": "Stage Manager is on, and it moves the same windows as cajon.",
      "fix": "Turn it off in System Settings, Desktop & Dock."
    }
  ],
  "windows": 7,
  "displays": 1,
  "settings_file": "/Users/you/.config/cajon/settings.json"
}
```

`status` is `managing`, `standby` when it runs but does not manage windows, or `stopped`. `last_crash` appears after a crash. It is the time when the run that crashed had started. `commit` is the commit that the running manager was built from, when the app knows it. `settings_file` is the path of the settings file, also when it does not exist yet. It is missing when no manager runs. `stopped` and `not_running` mean that the command could not connect. In a sandbox, cajon can still be running, and the `message` says so. The last line of the text is `Settings:` and the path, with `~` for your home folder.

With `invalid_settings`, cajon uses none of the settings file: at the start the standard settings apply, and on `cajon reload` the ones from before stay. `cajon doctor` and the menu say so. With `program_failed`, `init` or the program of a shortcut failed, and `~/Library/Logs/cajon.log` has what it wrote.

<!-- generated: problems -->

| `code` | Meaning |
| --- | --- |
| `not_running` | The manager is not running, or a sandbox blocks the connection |
| `no_permission` | macOS does not let cajon control windows |
| `other_manager` | Another window manager runs, so cajon waits |
| `repeated_crashes` | It crashed three times in a minute, so it returned every window and stopped |
| `secure_input` | An app blocks the shortcuts that use only Option and Shift, usually for a password field |
| `shortcuts_refused` | macOS refused some shortcuts, usually because another app has them |
| `stage_manager` | Stage Manager is on |
| `not_saved` | cajon cannot write its files, so it leaves windows on screen |
| `invalid_settings` | The settings file has a mistake, so cajon does not use it |
| `program_failed` | `init` or the program of a shortcut failed |
| `apps_not_allowed` | macOS does not let cajon control some apps |
| `apps_not_answering` | Some apps are frozen or very slow. cajon retries automatically |
| `windows_misplaced` | Some windows did not move where they had to |

<!-- end -->

### cajon diagnostics

<!-- generated: cajon diagnostics -->

```text
cajon diagnostics
```

<!-- end -->

Prints everything that helps to find a bug, as Markdown for a bug report: the versions, the problems, the settings, the displays, the windows without their titles, the settings of macOS, the last events with each call to macOS, and the end of the log. It is the same text that **Copy Diagnostics** in the menu bar copies.

```bash
cajon diagnostics
cajon diagnostics --json | jq -r .text
```

With `--json`, it prints the [diagnostics report](#diagnostics), with the Markdown in `text`.

When it cannot connect to a manager, it says so on standard error, exits with 1, and still prints a report, which it makes from the files and the settings of macOS. It changes nothing. The report says why the connection failed, what each file of cajon is, which windows were parked, the last 20 changes, and the end of the log, which has the reason when cajon could not start. With `--json`, it is the `text` of the [refusal](#refusals) `not_running`. `cajon api diagnostics` asks only the manager, so it has no report then.

### cajon guide

<!-- generated: cajon guide -->

```text
cajon guide
```

<!-- end -->

Prints a short text with everything that an agent needs to use cajon. It works without the manager.

### cajon api

<!-- generated: cajon api -->

```text
cajon api <operation> [--data <json>] [--param <name>=<value>]
cajon api <method> <path> [--data <json>] [--param <name>=<value>]
```

<!-- end -->

Calls the [HTTP API](#http-api) directly, and always prints JSON. You can repeat `--param`.

```bash
cajon api openapi
cajon api send --data '{"workspace": "web"}'
```

### cajon run

<!-- generated: cajon run -->

```text
cajon run [--settings <file>] [--init <file>]
```

<!-- end -->

Manages windows until you quit it. You need it only to [try cajon without installing it](install.md#try-it-without-installing), because the app starts the manager by itself. With `--settings`, it uses the rules and the shortcuts of a [file](configuration.md#settings-from-another-place), and `cajon rule` and `cajon bind` are not saved. With `--init`, it starts that program instead of [`~/.config/cajon/init`](configuration.md#init).

### cajon unregister

<!-- generated: cajon unregister -->

```text
cajon unregister
```

<!-- end -->

Removes the login item and the permission of the app. The uninstallers use it before they delete the app, so you need it only when you [delete the app by hand](install.md#remove).

## Exit status

| Status | Meaning |
| --- | --- |
| 0 | It worked. For `doctor`, nothing is wrong |
| 1 | It was refused, no manager answered, or `doctor` found a problem |
| 2 | The command is not valid |

## Mistakes

A message for people goes to standard error. When a command is not valid, it names the wrong word, and suggests a similar one or shows the usage. cajon never runs the suggestion:

```text
$ cajon dcotor
error: There is no command 'dcotor'. Did you mean 'doctor'?

$ cajon workspace
error: 'workspace' needs <name>.

usage:
  cajon workspace <name>
  cajon workspace previous
```

With `--json`, a mistake is a [refusal](#refusals) on standard output instead.

## JSON

Every command that prints a reply takes `--json`, in any position. `run`, `check-settings`, `guide`, and `unregister` do not have one, and `api` always prints JSON. The next sections describe the replies.

```bash
cajon state --json | jq -r '.windows[].app_id' | sort -u
```

## State

`state`, `workspace`, `send`, and `focus` print the state after the command:

```json
{
  "ok": true,
  "version": "0.2.0",
  "active": "4",
  "previous": "1",
  "focused": 6011,
  "workspaces": [
    {
      "name": "4",
      "display": "37D8832A-2D66-02CA-B9F7-8F30A301B230",
      "visible": true,
      "active": true,
      "windows": [6011]
    }
  ],
  "displays": [
    {
      "id": "37D8832A-2D66-02CA-B9F7-8F30A301B230",
      "name": "Built-in Retina Display",
      "main": true,
      "workspace": "4",
      "frame": { "x": 0, "y": 0, "width": 1470, "height": 956 },
      "usable": { "x": 0, "y": 34, "width": 1470, "height": 922 }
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
      "display": "37D8832A-2D66-02CA-B9F7-8F30A301B230",
      "focused": true,
      "parked": false,
      "set_aside": false,
      "frame": { "x": 245, "y": 37, "width": 980, "height": 915 }
    }
  ]
}
```

- `version` is the version of the running manager. `doctor`, `settings`, and `diagnostics` have it too. If it is not the version of the command, a warning goes to standard error.
- `active` is the workspace with the keyboard. With several displays, more workspaces are on screen, and `visible` in `workspaces` says which.
- `workspaces` has those with windows and those on a display, numbers first. `display` is the `id` of the display that shows the workspace, or that would show it. `windows` has the numbers of its windows, in the order of last use.
- `displays` starts with the main one. `workspace` is what it shows. The `id` stays the same when a display is connected again, and `name` is the one of macOS. `usable` is the part without the menu bar and the Dock. Mirrored displays count as one. Every size is in points, not pixels.
- The windows are in the order of last use.
- `parked` means that the window is off screen because no display shows its workspace. Its `frame` is where it returns to.
- `set_aside` means that the window is minimized, in native fullscreen, a tab behind another one, or in a hidden app.
- A value that does not exist is left out. For example, `focused` is missing when no managed window has the keyboard.

## Refusals

```json
{ "ok": false, "error": "window_not_found", "message": "No managed window has that number. Run `cajon state`." }
```

<!-- generated: refusals -->

| `error` | `message` | HTTP status |
| --- | --- | --- |
| `bad_command` | The command is not valid. Run `cajon --help`. | 400 |
| `bad_request` | The request is not valid. Run `cajon api openapi`. | 400 |
| `unknown_operation` | There is no such operation. Run `cajon api openapi`. | 404 |
| `invalid_workspace` | A workspace name has 1 to 32 lowercase letters, digits, or hyphens, and does not start with a hyphen. The name `previous` is taken. | 400 |
| `invalid_app` | The app is not a bundle ID such as org.mozilla.firefox. `cajon state` shows it as app_id. | 400 |
| `invalid_shortcut` | A shortcut is a key after control, option, or command, such as option+shift+b. Run `cajon guide`. | 400 |
| `program_not_allowed` | Only the settings file can make a shortcut start a program. `cajon settings` shows where it is. | 400 |
| `shortcut_refused` | macOS refused the shortcut, so nothing changed. Choose another one. | 409 |
| `invalid_settings` | The settings file is not valid, so nothing changed. Run `cajon check-settings`. | 400 |
| `not_saved` | The settings could not be saved, so nothing changed. | 500 |
| `window_not_found` | No managed window has that number. Run `cajon state`. | 404 |
| `no_focused_window` | No managed window has the keyboard. | 409 |
| `no_previous_workspace` | No other workspace has been active yet. | 409 |
| `standby` | cajon is not managing windows. Run `cajon doctor`. | 503 |
| `not_running` | cajon is not running. Open cajon.app, or run `open -a cajon`. | None |
| `no_reply` | cajon stopped before it answered. Run `cajon doctor`. | None |

<!-- end -->

When macOS does not let the client connect, for example inside a sandbox, `not_running` has another `message`, because cajon can still be running then. The `message` of `bad_command`, and of a value that is not valid, also names the wrong word when a command sends it. Use `error` in programs, because a `message` can change.

A refused command changes nothing. Only the refusal of `cajon diagnostics` has a `text` too, with [the report that it makes without a manager](#cajon-diagnostics).

## Settings

`settings`, `rule`, `bind`, and `reload` print the settings after the command:

```json
{
  "ok": true,
  "version": "0.2.0",
  "persistent": true,
  "rules": { "org.mozilla.firefox": "1" },
  "shortcuts": { "option+1": "workspace 1", "option+tab": "workspace previous" },
  "check_updates": true,
  "file": "/Users/you/.config/cajon/settings.json"
}
```

`persistent` says whether a change stays after a restart or `cajon reload`. When it is `false`, `unsaved` has [the reason](configuration.md#what-cajon-saves): `declared`, `comments`, `edited`, `read_only`, or `init`.

`file` is the path of the settings file, also when it does not exist yet. `check_updates` is `false` when cajon does not ask GitHub once a day for a newer version. `shortcuts` holds the command or program of each shortcut, such as `workspace 1` or `run ~/bin/my-script`.

A change applies at once, also in standby. [Configuration](configuration.md) describes the valid rules and shortcuts, and the file that keeps them.

## Diagnostics

`diagnostics` prints a report for a bug report:

```json
{
  "ok": true,
  "version": "0.2.0",
  "text": "# cajon 0.2.0 (1b30a04)\n\n..."
}
```

`text` is Markdown, ready to paste into an issue. It has the versions, the problems, the settings, the displays, the windows without their titles, the settings of macOS, the last events with each call to macOS, and the end of the log. cajon leaves the window titles out, but it shows the names of your workspaces, the IDs of the apps that you open, and what your own programs wrote to the log. So read it first.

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
  "displays": [
    { "id": "6B0C88AE-97D5-4910-A1D3-F60ED203258D", "workspace": "4" },
    { "id": "37D8832A-2D66-02CA-B9F7-8F30A301B230", "workspace": "10" }
  ],
  "actions": ["park 1159", "restore 6011"]
}
```

- `displays` says which workspace each display shows after the change, the main one first. The entries of version 0.1.0 do not have it.
- Each of the `actions` starts with what happened to a window, and has its number:

  | Action | Meaning |
  | --- | --- |
  | `park 1159` | It left the screen |
  | `restore 6011` | It returned to the screen |
  | `move 6011` | It moved to the display of its workspace, or to its size there |
  | `assign 6011 10` | A person dragged it to another display, so it joined that workspace |
  | `open 6011` | A window appeared, and cajon manages it |
  | `close 6011` | A window is gone |

- A change of the displays is always an event, with the trigger `displays changed`.
- `open` and `close` let a script follow the windows that appear and disappear.
- `cause` is `shortcut`, `client`, `menu`, `macos`, or `manager`.
- `seq` grows by one. If a number is missing, read the state again.
- `--debug` adds `calls`, with each call to macOS. `call` is what cajon asked, `window` and `pid` are the window and the app, `result` is `ok` or the error, and `ms` is the duration. `timeout` means that the app did not answer, and `over_limit` that it had used up its time for this switch, so cajon did not ask:

  ```json
  { "call": "move", "window": 1159, "pid": 812, "result": "ok", "ms": 0.8 }
  ```

- The manager keeps its changes in files, without window titles, and `--last` returns at most the last 1,000.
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
| `diagnostics` | `GET /diagnostics` | |
| `settings` | `GET /settings` | |
| `rule` | `POST /rule` | `{"app_id": "org.mozilla.firefox", "workspace": "web"}`. Without `workspace`, the rule is removed |
| `bind` | `POST /bind` | `{"shortcut": "option+b", "command": "workspace web"}`. Without `command`, the shortcut is removed. `run` is refused with `program_not_allowed` |
| `reload` | `POST /reload` | |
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

[Refusals](#refusals) lists the HTTP status of each refusal. `doctor` answers 200 even when it finds a problem. The connection closes after each response.
