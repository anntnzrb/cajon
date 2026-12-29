# Emulate workspaces instead of using Spaces

Accepted on 2026-12-29.

## Context

macOS has no public way to move a window to another Space, and a beta of macOS 27.3 refuses the private one while System Integrity Protection is on. Tags, as in dwm, let a window be in two places, which a position on screen cannot show.

## Decision

Keep one Space and move the windows of other workspaces to a corner. Each window has exactly one workspace. A workspace is a name, so there is no fixed number.

## Consequences

One point of each parked window stays visible. A crash can leave windows in the corner, so their frames are saved before they move.

Notes: [02-tags-vs-workspaces.md](../research/02-tags-vs-workspaces.md)
