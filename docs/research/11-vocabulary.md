# Vocabulary

**Status:** proposed. These words apply to the code, the command line, the JSON output and the documents. Each thing has one name. The reasons are in [12-why-these-names.md](12-why-these-names.md).

## Things

| Word | Meaning | Do not use |
|---|---|---|
| **window** | One macOS window that the manager tracks. It has an ID, an app, a workspace and a frame | client, node, leaf, container, tile |
| **app** | The program that owns one or more windows. An **app ID** is its bundle ID, such as `net.whatsapp.WhatsApp` | class, client |
| **workspace** | A named set of windows. Numbers are names too, and there is no fixed count. Each window belongs to exactly one | tag, group, desktop, virtual desktop, space |
| **display** | One physical screen | monitor, screen, output |
| **frame** | The position and size of a window: `x`, `y`, `width`, `height` | geometry, rect, bounds |
| **rule** | One line that assigns an app ID to a workspace | assignment, match |
| **shortcut** | A key combination that runs a command | hotkey, binding, keybind |
| **command** | One request to the manager, such as `send 4` | message, dispatcher, action |
| **event** | A report that something changed | notification, signal, hook |
| **manager** | The program that keeps running | daemon, server, agent |
| **Space** | The native macOS feature, always with a capital S. The manager never uses it | |

"Agent" means an AI agent that calls the command line. It never means the manager.

## States

| Word | Applies to | Meaning |
|---|---|---|
| **active** | Workspace | The workspace on screen. There is always exactly one |
| **previous** | Workspace | The workspace that was active before this one |
| **focused** | Window | The window that receives the keyboard. There is one or none |
| **parked** | Window | Moved almost off screen by the manager because its workspace is not active |
| **stranded** | Window | Left off screen with no manager in control of it, for example after a crash |
| **minimized** | Window | Sent to the Dock by the user. This is the macOS meaning |
| **fullscreen** | Window | In macOS native fullscreen, which has its own Space. The manager leaves it alone |
| **hidden** | App | Hidden with Command + H. This is the macOS meaning. The manager never does it |

"Active" is only for workspaces and "focused" is only for windows. "Current" is not used.

## Actions

| Word | Meaning | Changes the active workspace? | Changes focus? |
|---|---|---|---|
| **switch** | Make another workspace active: `wm workspace 4` | Yes | Yes |
| **send** | Assign a window to another workspace: `wm send 4` | No | Only if the focused window leaves |
| **focus** | Give a window the keyboard: `wm focus 6011` | Yes, if the window is parked | Yes |
| **park** | Move a window almost off screen, leaving one pixel | No | No |
| **restore** | Return a parked window to its saved frame | No | No |
| **rescue** | Bring a stranded window back on screen | No | No |

"Move" is only for a change of position. A window is **sent** to a workspace, never moved to it.

## Example
> The user **switches** to workspace 2. The manager **restores** Tern, **focuses** it, and **parks** Firefox. Firefox still belongs to workspace 1, and its **frame** is saved.
