# Run programs instead of a configuration language

Accepted on 2026-12-30.

## Context

Two flat tables cannot say "only on the Mac at work" or "by the title of the window". Other window managers answer in three ways. OmniWM and Hyprland have a language inside. AeroSpace has more and more keys for callbacks. bspwm, herbstluftwm, and river start a program of the person, which uses the same commands as everyone else.

cajon already has the commands, the JSON, and the events, so the third way needs the least and allows the most.

## Decision

- `init`, beside the settings file, is an executable in any language. It starts when cajon begins to manage windows, and again with `cajon reload`.
- What `init` changes is never saved. Otherwise a line that was deleted from it would stay in the settings forever. cajon knows its requests by the process group, so a program needs no special option.
- A shortcut in the settings file can start a program with `run`.
- No command can create such a shortcut. The socket lets every program of the person control the windows. It must not let one leave a program behind that starts with a key.
- cajon never waits for a program. `cajon reload` and a quit stop `init` with everything that it started. `cajon doctor` reports a failure, and the log has the error output.
- A program does not get the permission of cajon to control windows. macOS counts a program as part of the one that starts it, so cajon starts it with `responsibility_spawnattrs_setdisclaim`. This is the second private call. Chromium uses it too. The test of the Homebrew package checks the result on a real Mac.
- `open` and `close` in the events say which window is new and which one is gone. With them, a script can do what a callback does.

## Consequences

After a crash of cajon, `init` starts again, and the one from before can still run. A program that follows `cajon events` ends by itself, because the connection closes.

At login, a program gets only the folders of macOS in its `PATH`, and the one with `cajon`.
