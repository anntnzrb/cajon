# Design

This page describes how cajon works now. The reasons are in [decisions/](decisions/).

## Parts

```text
CajonClient ---- CajonProtocol ---- CajonMac ---- macOS
 the commands     requests and       the server
                  replies                |
                                     CajonCore
                                     old state -> new state + actions
```

The server is `cajon run`. It owns the windows. Every other command is a client: it sends one HTTP request through a Unix socket, and prints the reply as text, or as JSON with `--json`. The server knows only JSON. `CajonClient` cannot import `CajonMac`, so a client knows only what the protocol says.

| Target | Contents |
| --- | --- |
| `CajonCore` | Workspaces, windows, rules, commands, and geometry. It imports nothing, so its tests need no display |
| `CajonProtocol` | What both sides share: requests, replies, events, HTTP, JSON, the list of commands with their help, the OpenAPI description, the version, and the address of the socket |
| `CajonClient` | Sends a request, prints the reply as text or as JSON, explains a mistake, and gives the exit status. It also has the guide |
| `CajonMac` | The server: the manager, Accessibility, shortcuts, menu bar, clients, and files |
| `MacPrivate` | The declaration of the only private call, `_AXUIElementGetWindow`, which gives a window its number |
| `cajon` | The entry point. It starts the server or the client |
| `window-tests` | Moves real windows of its own. Not installed |
| `bench` | Measures any window manager. Not installed |

Everything runs on the main thread, one piece of work at a time.

## Words

| Word | Meaning |
| --- | --- |
| **Workspace** | A named set of windows. Each window is in one |
| **Main display** | The one that macOS puts the menu bar and the origin on. It is the only one that switches workspaces |
| **Active** | The workspace with the keyboard. There is always one, and a display shows it |
| **Focused** | The window with the keyboard. There is one or none |
| **Parked** | Moved almost off screen, because no display shows its workspace |
| **Set aside** | Minimized, in native fullscreen, a tab behind another one, or in a hidden app. The manager leaves it alone |
| **Stranded** | Off screen without a record of where it was |

A Space, with a capital S, is the native feature of macOS. cajon does not use it.

## A switch

1. The core decides which windows arrive, leave, and get the focus.
2. The arriving windows return to their frames.
3. The window used last in that workspace gets the focus. If the workspace is empty, Finder does.
4. The frames of the leaving windows go to a file.
5. The leaving windows move to a corner. A strip one point wide stays visible, because macOS moves a window back when nothing is.
6. The menu bar and the clients get the news.

Windows arrive before others leave, so the screen is never empty on the way. Only the position changes. The size changes only when a window goes [to another display](#displays).

Only the main display switches. When you open the workspace of another display, only the keyboard moves.

## Windows

- Only standard windows and dialogs of apps with a Dock icon are managed.
- A rule applies once, when a window first appears. A window that you send stays where you sent it.
- A window without a rule joins the workspace of the display where it opens. A dialog joins the workspace of its app's last window.
- A new window that a rule sends away does not change the workspace. If it takes the keyboard in its first 2 seconds, the focus goes back. When another display shows the workspace of the rule, the window goes there and keeps the keyboard, because you can see it.
- Each native tab is a window with its own number, and macOS lists only the front one. A tab that appears exactly where another disappeared takes its workspace.
- When you focus a parked window from the Dock or with Command + Tab, its workspace becomes active. For 400 ms after a change this is ignored, because macOS can still report the old focus.

- If you send a window without naming it, one must have the keyboard. On the desktop, the command is refused.
- While cajon starts, it reads every window before it moves one, and takes the focus from none.

## Displays

The main display shows the workspace that you open. Each other display has one fixed workspace: `10` for the first of them, then `11`. They are ordered by their UUID, so each one keeps its number. `10` is a normal workspace. Without a second display, the main one can open it like any other.

A window is on the display of its workspace. Connecting or disconnecting a display never changes the workspace of a window, only which ones are on screen.

| What happens | Response |
| --- | --- |
| A display connects | It shows its workspace. If it becomes the main one, the open workspace moves to it, and the parked windows go there when you open theirs |
| A display disconnects | Its workspace is parked. If it was the one with the keyboard, it stays on screen, and the one of the main display is parked |
| It connects again | Each window returns to where it was with these displays |
| The main display shows `10` when a second one connects | `10` goes to the second one, and the main one shows the workspace used before |
| A person drags a window to another display | It joins the workspace of that display. cajon notices it within about 5 seconds, or at the next command, because macOS does not report the end of a drag |
| An app does not let its window go to the right display | After two tries, the window stays, and joins the workspace of the display where it is |
| A window filled its display and goes to another one | It fills the new one, also when it filled only the width or the height. Up to 16 points of difference count as filled |
| The resolution or the scale changes | The same as a different set of displays. Positions are in points, so a change of pixels alone moves nothing |
| Displays are rearranged, or another one becomes the main one | The same as a different set of displays |
| Displays are mirrored | They count as one |
| Every display is off, or the Mac is locked | macOS does not say which windows exist, so cajon forgets none. It checks everything after the displays wake, and within about 10 seconds after you unlock |

cajon knows a display by its UUID, because its number changes with each connection. It remembers the positions for the last 8 sets of displays, also after a restart.

macOS reports a display change several times and moves windows during it. cajon waits until 1 second after the last report, corrects what is wrong, and checks once more at 4 seconds. Until then it does not note new positions or drags, because they can be temporary.

## Settings of macOS

| Setting | Effect |
| --- | --- |
| Displays have separate Spaces | Works on or off. When it is on, macOS shows a window on only one display, so a parked window cannot appear on the next one |
| Automatically rearrange Spaces | None, because all workspaces are in one Space |
| Windows in other Spaces | Left alone, like windows in fullscreen |
| Stage Manager | It moves the same windows, so `doctor` asks you to turn it off |
| Tiling at the screen edges | Works. A tiled window is parked and restored like any other |

## When something fails

| Failure | Response |
| --- | --- |
| A window is not where it must be | Corrected at most twice, 300 ms after each change. Then `doctor` reports it |
| macOS did not report a change | Everything is read again after a wake, an unlock, or a display change |
| macOS shows a parked window, or leaves a visible one in the corner | Corrected after the display change |
| An app does not answer in 250 ms | It is left alone for 1 second, then longer each time, up to 30 |
| macOS does not allow control of an app | Its windows are left alone, and `doctor` lists it |
| The program crashes or is killed | `launchd` starts it again. The file says where each parked window returns to |
| The program freezes for 10 seconds | An alarm ends it, and `launchd` starts it again |
| Three crashes in a minute | Every window returns, and it stops managing until it is started again |
| The file is damaged | A copy is kept, and stranded windows are centered |
| The frames cannot be saved, for example because the disk is full | Leaving windows stay on screen, and `doctor` reports it |
| Another window manager starts | Within about 5 seconds, every window returns. cajon waits until the other one quits |
| The permission is taken away | Parked windows have to stay where they are. They return when the permission does |
| It crashed, and cannot manage at the next start | It only returns the windows that were left parked, and then waits |
| It is opened twice | The second one quits. A lock on `control.sock.lock` decides |

The menu is a normal menu of macOS, built each time that it opens. `MenuContent` decides what it lists, and its items run the same commands as a client. The window titles are read only when the **Windows** part opens, because that asks every app.

Two problems have no repair in software, so `doctor` and the menu bar show them: the missing permission, and Secure Input, which blocks shortcuts that use only Option and Shift.

## Files

All in `~/Library/Application Support/cajon`, readable only by the user:

| File | Contents |
| --- | --- |
| `state.json` | The workspaces, which one the main display shows, and the frames of the windows for each set of displays |
| `settings.json` | The rules and the shortcuts, from the first time that a client changes one. A person can edit it, and cajon reads it when it starts and on `cajon reload`. It then replaces the standard ones. A Nix module that sets rules or shortcuts replaces both. If the file is a link, cajon writes to its target, and refuses a change when the target is read-only |
| `journal.jsonl` | What the manager did and why, up to 1 MB plus one older file. It has no window titles |
| `control.sock` | The socket |
| `control.sock.lock` | Shows that a manager is running. Only one can hold it |

It writes problems to `~/Library/Logs/cajon.log`.

## Starting and quitting

The app contains its own login item, so nothing stays behind when you delete the app. Opening the app registers it with macOS. `launchd` then runs it at login, and again after a crash. After a normal quit it stays closed until the next login.

With a Nix module, the module starts it, and the app removes its own login item.

A quit from the menu, a signal, a logout, and Homebrew all return every window first. Only a kill or a crash cannot. The next start repairs that.

## Limits

- A display beside the main one shows one fixed workspace, and a workspace cannot be assigned to a display.
- One point of a parked window stays visible in a corner. macOS has no public way to hide one window of another app.
- It has no tiling, resizing by command, gaps, borders, animations, sticky windows, or scripting, and its settings are only rules and shortcuts. [Configuration](configuration.md) describes them.
- Zoom keeps its parked window fully off screen, because it moves back otherwise.
