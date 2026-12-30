# Change the settings with commands

Accepted on 2026-12-29.

## Context

At first, the shortcuts and the rules were tables in the source, as in dwm. A change needed a rebuild, and other people needed a fork. An agent could control the windows but not what happens by itself.

## Decision

`cajon rule` and `cajon bind` change the settings while the program runs, as in bspwm. The program checks each change, applies it, and saves it in [the settings file](0019-keep-the-settings-in-one-file-of-the-person.md).

- A shortcut without Control, Option, or Command is refused, because it would take a key away from every app.
- When macOS refuses a shortcut, the old settings stay.

## Consequences

An agent can change what happens by itself, and the person sees it in `cajon settings`.
