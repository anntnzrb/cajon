# Change the settings with commands

Accepted on 2026-12-29. Replaces [0005](0005-settings-in-the-source.md).

## Context

A change of a shortcut or a rule needed a rebuild, and other people needed a fork. An agent could control the windows but not what happens by itself.

## Decision

`cajon rule` and `cajon bind` change the settings while the program runs, as in bspwm. The program checks each change, applies it, and saves all of them in `settings.json`. The tables in the source are only the first values.

- The commands write the file. It is not a format for people, so it has no comments, documentation, or reloading.
- A shortcut without Control, Option, or Command is refused, because it would take a key away from every app.
- When macOS refuses a shortcut or the file cannot be written, the old settings stay.

## Consequences

After the first change, new values in the source no longer reach that Mac. Delete `settings.json` and restart to return to them. The settings are not declared in Nix. Someone who wants that can run the commands at login.
