# Keep the footprint small, and check it

Accepted on 2026-12-30.

## Context

cajon used about 98 million instructions every 5 seconds when nothing happened, and 21 MB of memory. [Footprint](../research/22-footprint.md) says where they went. Most of the work was to list every window of the Mac, four times. Two of these lists came with version 0.3.0, and no check noticed.

## Decision

- Ask macOS only for the windows that cajon manages, by their number. Nothing in cajon lists all windows.
- Let macOS report when another app starts or quits, to notice another window manager. A timer looks for the few that macOS does not report, once a minute.
- Keep the journal on the disk, and read it when someone asks for it.
- Build for size, and publish the symbols beside the app instead of inside it.
- CI fails when the program, the app, the memory, or the idle work is above a limit. A limit is there to be raised on purpose, not to be met with worse code.

## Not included

- **One list of windows for each piece of work.** With the cheap call it saves almost nothing, and an old position could be saved as the place of a window.
- **To stop while the Mac is locked, and to notice the end of a drag at once.** Both need other reports of macOS, and one of them is not documented. Look at them again when the numbers ask for it.
- **Another language, builds without the checks of Swift, and more private calls.** The research has the reasons.

## Consequences

Version 0.3.2 against 0.3.1, on machines of GitHub:

| | 0.3.1 | 0.3.2 |
| --- | --- | --- |
| Processor time for each idle second, with 300 more windows on the Mac | 2.5 to 3.4 ms | 0.2 to 0.4 ms |
| The same with only 12 windows, after 200 switches | 1.7 to 2.9 ms | 0.8 to 1.3 ms |
| Memory after 200 switches | 12.7 MB | 12.2 MB |
| Program | 1.79 MB | 1.10 MB |

A build for size did not make a switch slower.

A window manager that does not use AppKit can run beside cajon for up to a minute before cajon returns every window.

A crash report shows only addresses until someone reads it with [the symbols of that release](../release.md).
