# Give each display its own workspace

Accepted on 2026-12-30. It replaces a part of [Remember positions for each set of displays](0011-remember-each-set-of-displays.md): the displays no longer share one workspace, and a window can change its size.

## Context

The first use with an external monitor showed two problems. The windows stayed on the laptop when the monitor became the main display, and a switch changed both displays. A person who works on the monitor wants it to switch, and the laptop to stay.

Other managers solve this in three ways:

| Way | Who |
| --- | --- |
| One pool of workspaces. Each one belongs to a display, and each display shows its own | i3, Sway, Hyprland, AeroSpace |
| Each display has its own set, and the keys act on the display in use | dwm, niri |
| Only the main display has workspaces | GNOME, as an option |

In AeroSpace, all workspaces belong to the main display until a person moves one, and each other display gets an empty one with the next free number. With the names 0 to 9 in use, that is `10`.

## Decision

- The main display shows the workspace that you open. Each other display always shows one: `10`, then `11`.
- The number of the display decides it, so nothing is stored, and nothing has to be moved back when a display returns.
- When a display disconnects, its workspace becomes a normal one, with the same name and windows. Option + - opens it.
- A window that a person drags to another display joins the workspace there.
- A window that filled a display fills the next one. Without this, a window from the laptop is small on the monitor, and a window from the monitor does not fit the laptop.

A set for each display has two workspaces called `3`, which must be merged when a display disconnects. Assigning any workspace to any display needs a command, a setting, and a memory of the original display. Nobody has needed it yet.

## Consequences

Only the main display switches. A display beside it has one workspace.

In the JSON, the entries of `workspaces` are objects instead of names. Windows and displays say more.
