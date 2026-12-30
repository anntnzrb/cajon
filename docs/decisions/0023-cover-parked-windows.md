# Cover parked windows, and limit what an app takes of a switch

Accepted on 2026-12-30.

## Context

One point of a parked window stays on screen, so macOS tells its app that it is visible. In the [measurements](../research/21-hiding.md), Chrome kept drawing 59 to 67 frames a second in the corner. No public call hides one window of another app, and no private one was found that works with System Integrity Protection on.

Everything runs one step at a time, so a slow app holds up a switch. A call ends after 250 ms, but an app that always answers just before that could take a second or more, and nothing stopped it.

## Decision

- Cover the strips with an opaque black window. With it, Chrome drew 1 to 6 frames a second.
- Let one app take 500 ms of a switch. Then continue without it, and return to it after 1 second.
- Read the frame of a leaving window from the window server, and not from the app.

The limit of a call is still 250 ms, the number that other window managers use. The limit of a switch comes from a journal with 538 switches on an Apple M4. The slowest app took 119 ms of one, so 500 ms is about 4 times that. It is a limit and not a wait, so a fast Mac never notices it. There is no setting for it.

## Not included

- **To minimize or hide.** Minimizing asks the app and fills the Dock, and hiding takes every window of an app.
- **A virtual display.** Its windows still count as visible, and connecting it moves other windows.
- **A curtain over the whole screen.** When a window gets the focus, the other ones of its app jump in front of the curtain.
- **A thread for each app.** Then a frozen app would hold up nothing. But every step now relies on the one before, so it needs a different design. Look at it again when the journal shows switches that a slow or frozen app held up.

## Consequences

A black strip one point wide can appear in screenshots. Apps that draw without asking whether they are visible continue to do so.

On a much slower Mac, a healthy app can reach the limit. Its windows then arrive about a second late, and the journal says `over_limit`.
