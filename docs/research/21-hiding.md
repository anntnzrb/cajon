# Hiding windows

*Snapshot of 2026-12-30.*

Is there a better way to hide a window of another app than to park it in a corner, and how does a slow app hold up a switch? The survey comes from research agents that read the source of other managers and Apple's documents. What is under "Measured" was run for this page.

## Measured: what an app notices

On the machines of GitHub with macOS 27.0.1 and System Integrity Protection off. Chrome showed a page that counts its frames.

| Method | Frames a second in Chrome | Notes |
| --- | --- | --- |
| Visible | 59 to 60 | |
| Parked in a corner | 59 to 67 | macOS says that the window is visible |
| Parked, with an opaque window over the strip | 1 to 6 | The processor time of Chrome fell from 11 to 13% to 1 to 2%. After the return, the first new frame came in 57 to 73 ms |
| Behind a window that covers the screen | 0 | The other windows of an app jump in front when one gets the focus. To repair that took 20 to 70 ms |
| On a virtual display | Not measured | macOS says that the windows are visible, and connecting it moved windows |

- The cover worked at the floating level and at the normal one, and with each collection behavior that was tried.
- A test app that draws with a display link continued under the cover. Only hiding or minimizing stopped it.
- `SLSMoveWindow` on a window of another app returned success and did nothing.
- An app stopped with SIGSTOP and with 3 windows took 0.83 to 0.92 seconds without a pause between the calls.

## Measured: how long apps take

From the journal of cajon 0.2.2 on an Apple M4, about 19 hours with 538 switches by shortcut. No call failed in them.

| | Median | 95% | 99% | Longest |
| --- | --- | --- | --- | --- |
| Whole switch | 51 ms | 81 ms | 103 ms | 135 ms |
| All calls to one app in a switch | 10 ms | 29 ms | 50 ms | 119 ms |

The longest for each app: a chat app 119 ms, a browser 57 ms, a terminal 50 ms, Finder 42 ms, an Electron app 35 ms. So Electron was not the slow one. In the slowest switches, most of the time went into asking for the frames of the leaving windows.

Outside switches, 5 of the calls reached the limit of 250 ms, 4 of them when the chat app listed its windows. The list of Finder took up to 251 ms. So a limit for a switch must not count the calls that look for windows.

## Read in other projects

| Method | Who | Why not |
| --- | --- | --- |
| A corner | AeroSpace and others | This is what cajon does |
| A cover over the strip | AeroSpace-Alpha, a fork | It is the idea that cajon takes |
| Native Spaces with private calls | yabai | It changes the Dock, which needs System Integrity Protection partly off. macOS 27.3 refuses the other ways |
| To carry a window to another Space with the mouse | Several tools | It works on 27.3 `[?!]`, but it is visible, and takes 300 to 400 ms |
| To minimize without an animation | | About 100 ms `[?!]`, and it asks the app, which can be frozen |

Apple gives no sign of a public call for this.

The limit for one call is 250 ms in Tatami and Paneru, 500 ms in Spaceman, and 1 second in AeroSpace, yabai, and Rift. macOS waits 6 seconds without one.

## Not tested

- The cover with apps other than Chrome, and on macOS 27.2 or 27.3. By their source, Blender, WezTerm, and the web apps of Chrome can continue to draw `[?!]`.
- Whether the strip stays out of Mission Control and fullscreen `[?!]`.
- A slow Mac.
