# List the workspaces in the menu bar

Accepted on 2026-12-30.

## Context

The menu had one problem and an item to quit. The first use with two displays needed more: to see which workspace each display shows, to find the windows of a display that is gone, and to reload the settings.

The menus and bars of 17 programs for macOS and 22 for Linux and Windows were compared in their source. AeroSpace, FlashSpace, rift, and paneru agree on a normal menu with the workspaces, the state of the permission, the settings, and Quit. OmniWM draws its own panel, and its users ask for the keyboard navigation that a normal menu already has. paneru stopped putting live views in the item, because they could block the event loop. On Linux, the workspace menu of GNOME marks the current one with a check, Openbox lists the windows by desktop, and Fluxbox and awesome have an entry that reads the configuration again.

## Decision

- The item shows text: the workspace of each display, dimmed when it has no keyboard, and a triangle when something is wrong.
- A click opens a normal menu: problems, workspaces by display, **Send Window To**, **Windows**, the settings, a report for bugs, the manual, and Quit.
- A workspace without windows is listed when it has a shortcut, because it is a known place.
- `cajon reload` does what **Reload Settings** does, and `cajon diagnostics` prints what **Copy Diagnostics** copies.

## Not included

- Scrolling, dragging, and a different right click. They are common in bars that are always visible, but few menus have them. They do not agree on the meaning, and nothing shows that they exist.
- A switch to pause. Quit already returns every window.
- Styles for the item. Nobody has asked yet.
