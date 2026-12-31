# Design

This page describes how cajon works now. The reasons are in [decisions/](decisions/).

## Parts

```mermaid
flowchart LR
    client["<b>CajonClient</b><br>the commands"] <-->|"<b>CajonProtocol</b><br>requests and replies"| mac["<b>CajonMac</b><br>the server"]
    mac <--> macos(["macOS"])
    mac -->|old state| core["<b>CajonCore</b><br>decides"]
    core -->|new state + actions| mac
```

The server is `cajon run`. It owns the windows. Every other command is a client: it sends one HTTP request through a Unix socket, and prints the reply as text, or as JSON with `--json`. The server knows only JSON. `CajonClient` cannot import `CajonMac`, so a client knows only what the protocol says. One command has a second source: when the client cannot connect, `cajon diagnostics` prints what `StoppedManager` in `CajonMac` reads from the files and from macOS. `Main` hands it over.

| Target | Contents |
| --- | --- |
| `CajonCore` | Workspaces, windows, rules, commands, and geometry. It imports nothing, so its tests need no display |
| `CajonProtocol` | What both sides share: requests, replies, events, HTTP, JSON, the list of commands with their help, the OpenAPI description, the version, and the address of the socket |
| `CajonClient` | Sends a request, prints the reply as text or as JSON, explains a mistake, and gives the exit status. It also has the guide |
| `CajonMac` | The server: the manager, Accessibility, shortcuts, menu bar, clients, files, the programs of the person, and the question for a newer version |
| `MacPrivate` | The two private calls. `_AXUIElementGetWindow` gives a window its number, and `responsibility_spawnattrs_setdisclaim` starts a program without the permission of cajon |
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

```mermaid
flowchart LR
    decide["Decide"] --> arrive["Windows return"] --> focus["Give the keyboard"] --> save["Save the frames"] --> park["Park the others"] --> cover["Cover the strip"]
```

1. The core decides which windows arrive, leave, and get the focus.
2. The arriving windows return to their frames.
3. The window used last in that workspace gets the focus. If the workspace is empty, Finder does.
4. The frames of the leaving windows go to a file.
5. The leaving windows move to a corner. A strip one point wide stays on screen, because macOS moves a window back when nothing is.
6. A black window of cajon [covers the strip](#the-cover).
7. The menu bar and the clients get the news.

Windows arrive before others leave, so the screen is never empty on the way. Only the position changes. The size changes only when a window goes [to another display](#displays).

The frame of a leaving window comes from the window server, which answers also when the app is slow. cajon asks the app only when the window server does not show the window on a display and there is no older frame. The window server learns a new frame a moment after the app, so a switch at the very moment of a move can keep the frame from before.

Only the main display switches. When you open the workspace of another display, only the keyboard moves.

## The cover

macOS tells an app when nobody can see its window, and many apps then stop drawing. One visible point is enough to keep them drawing, so cajon puts a small window over what is left in the corner. It is opaque, it ignores the mouse, and it never gets the keyboard. macOS shows it in your other Spaces too.

- There is one for each corner with parked windows, as large as all the strips there together.
- It covers only strips up to 4 points wide. When a window did not go to its corner, nothing covers it.
- It follows the real position of the windows, which it reads after each change and every 5 seconds. After a switch, it can take 300 ms to appear.
- It belongs to cajon, so it is gone when cajon ends.

## Windows

- Only standard windows and dialogs of apps with a Dock icon are managed.
- A rule applies once, when a window first appears. A window that you send stays where you sent it.
- A window without a rule joins the workspace of the display where it opens. A dialog joins the workspace of its app's last window.
- A new window that a rule sends away does not change the workspace. If it takes the keyboard in its first 2 seconds, the focus goes back. When another display shows the workspace of the rule, the window goes there and keeps the keyboard, because you can see it.
- Each native tab is a window with its own number, and macOS lists only the front one. A tab that appears exactly where another disappeared takes its workspace.
- When you focus a parked window from the Dock or with <kbd>⌘</kbd> <kbd>Tab</kbd> (Command and Tab), its workspace becomes active. For 400 ms after a change this is ignored, because macOS can still report the old focus.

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
| An app does not answer a call in 250 ms | It is left alone for 1 second, then longer each time, up to 30 |
| An app answers, but takes more than 500 ms of one switch | The switch continues without the rest of its windows, and the app is left alone for 1 second. Then its windows follow. The window that gets the keyboard gets it anyway. A call that started before the limit still finishes |
| macOS does not allow control of an app | Its windows are left alone, and `doctor` lists it |
| The program crashes or is killed | `launchd` starts it again. The file says where each parked window returns to |
| It cannot start, for example because something else is at `control.sock` | It leaves everything as it is, writes the reason to the log, and ends. `launchd` tries again. `cajon diagnostics` reports it without a manager |
| The program freezes for 10 seconds | An alarm ends it, and `launchd` starts it again |
| Three crashes in a minute | Every window returns, and it stops managing until it is started again |
| The file is damaged | A copy is kept, and stranded windows are centered |
| The frames cannot be saved, for example because the disk is full | Leaving windows stay on screen, and `doctor` reports it |
| Another window manager starts | macOS reports it, and every window returns. One that does not use AppKit is noticed within about a minute. cajon waits until the other one quits, and then continues at once or within about 5 seconds |
| The permission is taken away | Parked windows have to stay where they are. They return when the permission does |
| It crashed, and cannot manage at the next start | It only returns the windows that were left parked, and then waits |
| The settings file has a mistake | cajon uses none of it. The settings from before stay, or the standard ones when it starts. `doctor` and the menu bar report it |
| `init` or the program of a shortcut fails | `doctor` and the menu bar report how it ended. Everything else continues |
| It is opened twice | The second one quits. A lock on `control.sock.lock` decides |

The menu is a normal menu of macOS, built each time that it opens. `MenuContent` decides what it lists, and its items run the same commands as a client. The window titles are read only when the **Windows** part opens, because that asks every app.

Two problems have no repair in software, so `doctor` and the menu bar show them: the missing permission, and Secure Input, which blocks shortcuts that use only Option and Shift.

## The permission

cajon needs one permission, to control windows. Before macOS 27.3, macOS asks for it. Since then it shows nothing, so cajon opens a window with the steps when it starts without the permission.

| State | Response |
| --- | --- |
| The permission is missing at the start | The window opens, and stays above System Settings. It looks once a second, and closes when the permission is there |
| The person chose only some apps while the window was open | The window says so, and how to allow all of them. It never opens by itself for this, because it can be on purpose |
| The person closed the window | The menu bar shows `– ⚠︎`. The menu, or opening cajon again, brings the window back |
| An entry of a copy with another signature is in the list | macOS ignores it. The window says to remove it and to add cajon again. cajon does not reset it, because macOS can give a wrong answer for a moment, and a reset would delete a good permission |
| A terminal started cajon | The permission belongs to the terminal, so cajon says that there, without a window |
| macOS runs a downloaded copy from a temporary folder | cajon asks the person to move it, and ends without a login item, which would point to nothing later |

## Programs of the person

`init` starts when cajon begins to manage windows, and again on `cajon reload`. A shortcut in the settings file can start a program too. cajon starts both in the home folder and in a process group of their own, and never waits for them.

- cajon recognizes a request from `init` by that process group, and does not save what it changes. A reload that `init` asks for does not start it again.
- A reload and a quit end the whole group of `init`, first with SIGTERM and then with SIGKILL. On a reload it has 2 seconds for that, and cajon no longer answers it. The programs of shortcuts continue.
- They do not have the permission to control windows. They ask cajon.

## Files

The person owns `settings.json` and `init`, in `$XDG_CONFIG_HOME/cajon` or `~/.config/cajon`. [Configuration](configuration.md) describes them. cajon reads them when it starts and on `cajon reload`. It writes `settings.json` only for `cajon rule`, `cajon bind`, and **Open Settings File**, and [never over something that it would lose](configuration.md#what-cajon-saves). If the file is a link, it writes to the target.

The rest is in `~/Library/Application Support/cajon`, readable only by the user:

| File | Contents |
| --- | --- |
| `state.json` | The workspaces, which one the main display shows, and the frames of the windows for each set of displays |
| `journal.jsonl` | What the manager did and why, up to 1 MB plus one older file. It has no window titles |
| `control.sock` | The socket |
| `control.sock.lock` | Shows that a manager is running. Only one can hold it |

It writes problems to `~/Library/Logs/cajon.log`, with the error output of `init` and of the programs of shortcuts.

Once a day, cajon asks `api.github.com` for the last release. This is its only use of the network, and `check_updates` turns it off.

## The app

`Info.plist` says what macOS shows about cajon, and `LSUIElement` keeps it out of the Dock. The icon comes from `docs/assets/logo.svg` in each build. The app carries its license, its documents, its man page, and the completions of the shells, and Homebrew and the Nix modules link the last two to where the shells look.

## Starting and quitting

The app contains its own login item, so nothing stays behind when you delete the app. Opening the app registers it with macOS. `launchd` then runs it at login, and again after a crash. After a normal quit it stays closed until the next login.

With a Nix module, the module starts it, and the app removes its own login item.

A quit from the menu, a signal, a logout, and Homebrew all return every window first, also those of a slow app, without the limit for a switch. Only a kill or a crash cannot. The next start repairs that.

## Limits

- A display beside the main one shows one fixed workspace, and a workspace cannot be assigned to a display.
- One point of a parked window stays in a corner, under a black strip that you can notice there and in a screenshot. macOS has no public way to hide one window of another app.
- Some apps draw also when nobody can see them. The cover changes nothing for them.
- The windows of a frozen app stay where they are until it answers.
- It has no tiling, resizing by command, gaps, borders, animations, sticky windows, or language of its own. [`init`](configuration.md#init) can be a program in any language.
- Zoom keeps its parked window fully off screen, because it moves back otherwise.
