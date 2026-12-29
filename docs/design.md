# Design

This page describes how Cajón works now. The reasons are in [decisions/](decisions/).

## Parts

```text
CajonClient ---- CajonProtocol ---- CajonMac ---- macOS
 the commands     requests and       the server
                  replies                |
                                     CajonCore
                                     old state -> new state + actions
```

The server is `cajon run`. It owns the windows. Every other command is a client: it sends one HTTP request through a Unix socket, and prints the reply. `CajonClient` cannot import `CajonMac`, so a client knows only what the protocol says.

| Target | Contents |
| --- | --- |
| `CajonCore` | Workspaces, windows, rules, commands, and geometry. It imports nothing, so its tests need no display |
| `CajonProtocol` | What both sides share: requests, replies, events, HTTP, JSON, the OpenAPI description, the version, and the address of the socket |
| `CajonClient` | Sends a request, prints the reply, and gives the exit status |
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
| **Active** | The workspace on screen. There is always one |
| **Focused** | The window with the keyboard. There is one or none |
| **Parked** | Moved almost off screen, because its workspace is not active |
| **Set aside** | Minimized, in native fullscreen, a tab behind another one, or in a hidden app. The manager leaves it alone |
| **Stranded** | Off screen without a record of where it was |

A Space, with a capital S, is the native feature of macOS. Cajón does not use it.

## A switch

1. The core decides which windows arrive, leave, and get the focus.
2. The arriving windows return to their frames.
3. The window used last in that workspace gets the focus. If the workspace is empty, Finder does.
4. The frames of the leaving windows go to a file.
5. The leaving windows move to a corner. A strip one point wide stays visible, because macOS moves a window back when nothing is.
6. The menu bar and the clients get the news.

Windows arrive before others leave, so the screen is never empty on the way. Only the position changes, never the size.

## Windows

- Only standard windows and dialogs of apps with a Dock icon are managed.
- A rule applies once, when a window first appears. A window that you send stays where you sent it.
- A window without a rule joins the active workspace. A dialog joins the workspace of its app's last window.
- A new window that a rule sends away does not change the workspace. If it takes the keyboard in its first 2 seconds, the focus goes back.
- Each native tab is a window with its own number, and macOS lists only the front one. A tab that appears exactly where another disappeared takes its workspace.
- When you focus a parked window from the Dock or with Command + Tab, its workspace becomes active. For 400 ms after a change this is ignored, because macOS can still report the old focus.

## When something fails

| Failure | Response |
| --- | --- |
| A window is not where it must be | Corrected at most twice, 300 ms after each change. Then `doctor` reports it |
| macOS did not report a change | Everything is read again after a wake or a display change |
| An app does not answer in 250 ms | It is left alone for 1 second, then longer each time, up to 30 |
| macOS does not allow control of an app | Its windows are left alone, and `doctor` lists it |
| The program crashes or is killed | `launchd` starts it again. The file says where each parked window returns to |
| The program freezes for 10 seconds | An alarm ends it, and `launchd` starts it again |
| Three crashes in a minute | Every window returns, and it stops managing until it is started again |
| The file is damaged | A copy is kept, and stranded windows are centered |
| Another window manager starts | Every window returns, and Cajón waits until the other one quits |

Two problems have no repair in software, so `doctor` and the menu bar show them: the missing permission, and Secure Input, which blocks shortcuts that use only Option and Shift.

## Files

All in `~/Library/Application Support/Cajon`, readable only by the user:

| File | Contents |
| --- | --- |
| `state.json` | Workspaces, and the frames of parked windows |
| `journal.jsonl` | What the manager did and why, up to 1 MB plus one older file. It has no window titles |
| `control.sock` | The socket |

## Limits

- All displays share one active workspace.
- It has no tiling, resizing, gaps, borders, animations, sticky windows, scripting, or configuration file.
- Zoom keeps its parked window fully off screen, because it moves back otherwise.
