# Lessons from suckless

*Snapshot of 2026-12-29.*

Sources: the full site repository (`https://git.suckless.org/sites`, 53a97d6, 2026-12-27), dwm ab7a337, dmenu bfb0716, slstatus 675c839. Patch pages and diffs were read, not applied or run. Only patches relevant to this project were opened.

## What the project says
- "The more code lines you have removed, the more progress you have made." (`suckless.org/philosophy`)
- dwm is customized by editing its source. It reads no configuration file. (`dwm.suckless.org`)
- dwm has "no remote control" on purpose. This project needs one, so it departs from dwm here.

## The patch directory is a map of what people miss
There are 359 patch directories. The core stays at 2,175 lines because each wish lives outside it.

| Patch | What it shows | Decision |
|---|---|---|
| `workspaces` (2026-04-11) | Someone added real workspaces to dwm: "Every client belongs to exactly one workspace" | Supports choosing workspaces over tags |
| `ipc` | Unix socket, JSON, commands, events, and a `dwm-msg` client: the same idea as this CLI | Copy the idea, **avoid the size**: it adds 2,471 non-blank lines, more than all of dwm.c (2,175) |
| `dwmfifo` | Control by writing one plain command per line. Its page says callers must sleep between commands | Copy plain commands. A socket with a reply avoids the sleeping |
| `preserveonrestart` | Without it, "all clients will lose it's current tag" when dwm restarts | **Required here**, see below |
| `switchtotags` | A rule that also jumps to the workspace when the app opens | Leave out. It would pull the user away when an agent opens an app |
| `runrules` | Applies rules again to open windows | Leave out until needed |
| `sticky`, `scratchpad`, `swallow`, `pertag` | Popular extras | Leave out |

dwm's own example rule sends Firefox to tag 9 (`config.def.h`, `rules[]`). App rules are core behavior there, matched when a window appears (`applyrules`, dwm.c:278).

## Three changes to the proposed design

### 1. Remember workspaces across restarts
Rules in the source mean a rebuild and restart for each change. Without saved state, every window would lose its workspace. Save window ID, workspace and original frame to one small file, and read it at startup. The crash rescue helper needs the same data, so one file serves both.

### 2. Drop JSON-RPC
The dwm IPC patch shows how a protocol can outgrow its manager. The CLI needs five commands, so:
- **Request:** one line of plain text, such as `send 4 6011`.
- **Reply:** one line of JSON.
- **`events`:** the same connection stays open and prints one JSON line per change.

No request IDs, method registry or protocol version. It is still a request and a reply over a private Unix socket.

### 3. Keep other tools outside
dmenu (808 lines in dmenu.c) and slstatus are separate programs that dwm does not contain. Here Tinycast already fills the launcher role and also handles placement. The menu bar item shows the active workspace and nothing else.
