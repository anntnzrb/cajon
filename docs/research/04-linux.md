# Lessons from Linux window managers

**Status:** complete. The relevant parts of all twelve managers were read directly, not the full source of each.

## The user's use has a name: a floating manager with numbered groups
The Arch Wiki divides managers into stacking, tiling and dynamic. The user's favorites are tiling or dynamic, but the actual use is **stacking plus virtual desktops**. That led to sowm and cwm, which were not on the original list.

| | Core size | Model | How it hides a window |
|---|---:|---|---|
| **sowm** (f4cb48d) | 289 lines in sowm.c | An array of 10 window lists | `XUnmapWindow` |
| **cwm** (a343cc9) | 378 lines for groups alone | Each window points to at most one group | Unmap, via `client_hide` |
| **dwm** (ab7a337) | 2,175 lines in dwm.c | A tag mask per window | **Moves it off-screen**: `x = WIDTH * -2` (`showhide`, dwm.c:1633) |

### sowm: closest to the target
- `ws_list[10]` is the whole workspace model (sowm.c:13).
- `ws_go` shows the new windows, hides the old ones, then focuses (sowm.c:179-196).
- `win_to_ws` moves the window to another list, hides it, and focuses the next (sowm.c:148-163).
- It has no "previous workspace", no app rules and no multiple displays.

### cwm: closest in features
- Numbered groups for floating windows, a remembered last group, and sticky windows visible everywhere (`group.c`).
- It saves and restores stacking order when showing a group (`group_restack`). **macOS lesson:** parked windows keep their order `[?!]`, but focus must return to the last used window.

### dwm: closest in mechanism
- dwm never unmaps on a switch. It moves windows off-screen, as every macOS manager must.
- One function decides everything: `arrange` calls `showhide`, then lays out. State changes first, and the screen follows.
- One focus list for each monitor, ordered by last use. The next focused window is the first *visible* one in that list (`focus`, dwm.c:792). No list per tag is needed.
- On exit it views all tags, so nothing stays hidden (`cleanup`, dwm.c:471).

### ratpoison and StumpWM: one good idea and one warning
Named by the user on 2026-12-29. StumpWM is the one configured in Common Lisp.

| | Size | Commands | In its own words |
|---|---:|---:|---|
| **ratpoison** (jcs mirror, 36e957e, 2018) | 20,988 lines of C | About 120 `add_command` calls | "no fat library dependencies, no fancy graphics" |
| **StumpWM** (7c65cfd, 2026-12-28) | 21,617 lines of Lisp in the repository | 192 `defcommand` forms | "everything-and-the-kitchen-sink"; *not* "Minimalist" |

- **Copy: the command line drives the running manager.** `ratpoison -c` sends a command to the live process, which returns a success flag and text (`send_command`, communications.c:108; `receive_command`, events.c:501). It is the same shape as the proposed CLI, with X11 properties in place of a socket.
- **Copy: previous group by last use.** Each group stores a counter when selected. "Previous" is the highest counter other than the current one (`group_last_group`, group.c:214).
- **Confirms the order of a switch.** StumpWM shows the new windows, hides the old, changes the current group, then restores focus (`switch-to-group`, group.lisp:183). sowm does the same.
- **Avoid: the customization.** Both are keyboard-minimal, not code-minimal. Each is about 70 times the size of sowm.
- **Skip: the prefix key.** Both use one to avoid shortcut clashes. Option + number already works for this user.

### xmonad, awesome and spectrwm
Read directly after the scout for report D failed on a rate limit. Only the parts about workspaces and hiding were read.

| | Size | Hides by | Lesson |
|---|---:|---|---|
| **xmonad** (4bf9500) | StackSet.hs is 589 lines | Unmap | **Copy.** The whole model is pure functions (`view`, `shiftWin`), and one function, `windows`, compares old and new and touches the screen (Operations.hs:158). The model has its own property tests |
| **awesome** (ce8dc65) | 22,408 lines of C, 58,760 of Lua | Unmap, or park for some clients | Shows windows first, then hides, "because some people disliked the short flicker" (banning.c:59). Its Lua library is over twice its core: the cost of customization |
| **spectrwm** (782b2a3) | 19,044 lines in one file | Unmap | Each display stores `ws_prior` (line 665). One pointer is enough for "previous workspace" |

- A window belongs to one workspace in xmonad and spectrwm. awesome uses tags.
- For "previous", keep one `previous` number as spectrwm does. It is simpler than ratpoison's counter.
- sowm, StumpWM, awesome and xmonad all show before they hide.

### i3, bspwm, qtile and Hyprland
Read directly after the scout for report E failed on a rate limit.

| | Size | Lesson |
|---|---:|---|
| **i3** (8a97b0f) | 28,555 lines | **Copy the order.** New windows are shown and focused *before* the old ones are hidden, or focus bounces (x.c:1204). `previous_workspace_name` is saved at each switch (workspace.c:477) |
| **bspwm** (e11eff4) | 12,852 lines | **Copy the command line.** `bspc` sends its arguments over a Unix socket, and prints the reply. A failure gives a non-zero exit code. It also shows before it hides (desktop.c:39). Shortcuts live in a separate program, which is one part too many here |
| **qtile** (621e266) | 44,962 lines | **Avoid its message format.** Its source warns that untrusted data "can result in arbitrary code execution" (ipc.py). It saves its groups across restarts (state.py) |
| **Hyprland** (70901dc) | 148,123 lines | It is the display server, so its switching does not transfer. `focus_on_activate` is off by default: an app cannot take focus by asking. Good default for windows that a rule sends away |

## What does not carry over to macOS

| On X11/Wayland | On macOS |
|---|---|
| The manager is told *before* a window appears (`MapRequest`), or owns the screen (Hyprland) | You are told *after*. A new window may flash in the wrong group |
| It can unmap a single window | No public way to do so for another app. Park it off-screen |
| Moves are quick messages to one server | Each move is a request to the target app, which can be slow, refuse, or hang |
| The manager decides focus | macOS and apps also change focus, for example through the Dock or Cmd-Tab |

That gap is why sowm needs 289 lines and macOS managers need thousands. The workspace logic is tiny. The code goes into apps that misbehave.

Wayland is even further away: there the manager and display server are one program, as in Hyprland. macOS does not allow that role. X11 is the better comparison.
