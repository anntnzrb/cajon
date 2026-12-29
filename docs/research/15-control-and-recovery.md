# Live control, debugging and recovery

**Status:** proposed on 2026-12-29. Nothing is built. Where this file and an older one disagree, this one wins.
`[?!]` means reasoned but not tested.

## The principle
Small in window features, generous in visibility. suckless keeps programs small by leaving out features. That is not a reason to leave out state, errors or recovery. dwm has no remote control. This manager needs one, because agents are its main users.

The 2,175 lines of `dwm.c` are now a warning sign for the window logic, not a limit for the whole program.

## Workspaces: any number
- A workspace is a **name**: `4`, `web` or `client-a`. Numbers are names too.
- It exists when a window is sent to it or when someone switches to it. It disappears when it is empty and not active. i3 works this way.
- There is no fixed maximum in the design.
- `previous` is reserved, because it is a command argument.
- Shortcuts are a table from a key combination to a command. The default table has 0 to 9. Another line adds another workspace.
- A workspace without a shortcut is still reachable by command, and by focusing one of its windows.

**Which combinations work:** one key plus any of Command, Option, Control and Shift. `RegisterEventHotKey` takes one key code and a set of modifiers (`CarbonEvents.h`). Sequences and two ordinary keys together would need more code, so they are out. Secure Input blocks combinations that use only Option, or Option and Shift.

## Communication

| Choice | Decision | Reason |
|---|---|---|
| Transport | Unix socket, mode 0600, with a user ID check | Local only. Tested in Blood |
| Request | One line of plain text: `send web --window 6011` | Easy to type and to write from any language |
| Reply | One line of JSON | Easy for agents to read |
| Live changes | The connection stays open, one JSON line per event | No polling |
| JSON-RPC, HTTP, MCP | None | Six commands do not need them. An agent can run the CLI |
| Order | People, agents and shortcuts share one queue | Two commands never run at the same time |
| Slow reader | Disconnected when its buffer is full | One stuck agent must not block the manager |

## Commands

| Command | Purpose |
|---|---|
| `cajon state` | Active and previous workspace, all workspaces, all windows |
| `cajon workspace <name>` | Switch. `previous` is accepted |
| `cajon send <name> [--window ID]` | Send a window |
| `cajon focus <ID>` | Focus a window |
| `cajon events [--last N] [--debug]` | Follow changes live, optionally starting with the last N |
| `cajon doctor` | Say what is wrong and how to fix it |

Every reply reports the result that was read back, not the result that was requested.

## Live debugging
`events --debug` adds the reason for each change and each macOS call, with its result and duration:

```json
{"seq":812,"cause":"shortcut","command":"workspace 4","result":"ok","ms":21}
{"seq":813,"parent":812,"call":"set_position","window":6011,"result":"timeout","ms":250}
```

- The manager always keeps a small journal on disk with a size limit, so a problem can be studied afterwards. Window titles are left out for privacy.
- The journal records what entered the decision code. Since that code is pure, a real failure can be replayed as a test. Glide does this (`glide/src/actor/reactor/replay.rs`).
- `doctor` reports: Accessibility permission, the app that holds Secure Input, shortcuts that failed to register, paused apps, windows that are not where they should be, and the last crash. Spaceman has a similar command (`spaceman/src/main.rs:164`).

## Recovery

| Failure | Detected by | Response |
|---|---|---|
| A window is not where it should be | Reading it back after a command, and a full check after wake, a display change or an app coming to the front | Correct it at most twice, then report it. Never fight an app forever |
| A missed macOS event | The same full check | Update the state from the real windows |
| An app hangs | 250 ms limit per call | Skip the app and retry later, waiting longer each time |
| The manager crashes | `launchd` | Restart, read the saved file, continue in the same workspace `[?!]` |
| The manager hangs | A system alarm set before each piece of work and cleared after it | The system ends the process and `launchd` restarts it `[?!]` |
| It crashes repeatedly | A count of recent starts in the saved file | Put every window back on screen, turn off switching, keep `doctor` working `[?!]` |
| A normal quit | Quit signal | Restore every window first |
| The saved file is damaged | Reading it at startup | Keep a copy, use the good entries, center the rest |

**Cannot be repaired by the program:** a missing Accessibility permission, and Secure Input. `doctor` names the problem.

**Left out:** Rift's second process, which restores windows after the manager dies (`rift/src/sys/window_recovery.rs:16`). `launchd` and the saved file should cover the same case with less code. Add the process if the forced-kill test loses a window.

## Settings
Shortcuts and app rules stay in a table in the source at first. A rebuild restarts the manager without losing workspaces, because state is saved.
The alternative is bspwm's model: commands such as `bind` and `rule` that work live, run by a script at startup. It suits a public program better, because nobody has to rebuild. It also adds two commands, removal, and conflict handling. The table can become live commands later without changing the rest.

## Research in a public repository
Decided by the user: the repository is public and includes the research.

| Example | Where |
|---|---|
| Nygard's original article on decision records | `doc/arch/adr-NNN.md`. Old decisions stay and are marked as superseded |
| GitHub Spec Kit | `specs/<feature>/research.md`, beside the plan |
| Tatami | `docs/DESIGN.md`, `docs/COMPLAINTS.md`, `docs/REX.md` |
| Tear (Anomaly) | `docs/plans/`, with `done` and `reviews` folders |

GitHub code search on 2026-12-29, Markdown files whose path contains each text: `docs/adr` 1,253,376, `docs/decisions` 670,720, `docs/research` 538,624, `.research` 8,288. The counts are approximate and measure files, not projects.

**Proposed:** visible folders, because a hidden one is easy to miss for people and for search tools.

```
docs/
  design.md      how it works now, kept up to date
  cli.md         commands and JSON
  decisions/     one short file per decision, never rewritten, only superseded
  research/      this folder, dated and frozen
```

Before publishing: remove local paths and machine details, and check that no copied third-party text breaks its license.

Sources: <https://www.cognitect.com/blog/2011/11/15/documenting-architecture-decisions>, <https://github.com/github/spec-kit/blob/main/spec-driven.md>.
