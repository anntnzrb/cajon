# Remember positions for each set of displays

Accepted on 2026-12-29. [Give each display its own workspace](0017-give-each-display-a-workspace.md) replaces the shared workspace.

## Context

macOS already remembers where each window was for each set of displays. When a display returns, it puts the windows back. This also applies to parked windows. A window that was parked with two displays, and shown with one, goes back to the corner when the second display returns. A window that was shown and then parked appears again. Every manager that moves windows off screen has this problem.

A saved position alone is not enough. It means nothing after the displays move, and a position read during the change is wrong.

## Decision

- A position belongs to a set of displays: their UUIDs, places, and sizes. cajon keeps the last 8 sets.
- In an unknown set, a window keeps its display and its distance from the edges, in proportion to the free space. If its display is gone, it goes to the main one.
- cajon waits for the reports to stop, corrects the windows, and checks again.
- Visible windows are left to macOS, unless they are out of reach.
- All displays share one active workspace. A workspace for each display would have to move when its display disconnects, which is where other managers lose windows.

Hiding whole apps would avoid the corner, but all windows of an app would hide together. Minimizing has an animation and fills the Dock. The private calls need System Integrity Protection turned off, or can stop working in an update.

## Consequences

You cannot show different workspaces on two displays. A window that you drag just before you unplug can return to its place before the drag, if nothing else happened in between.

The tests connect virtual displays with a private class of Core Graphics. They run in CI, because they rearrange the screens of the Mac.

Notes: [20-displays.md](../research/20-displays.md)
