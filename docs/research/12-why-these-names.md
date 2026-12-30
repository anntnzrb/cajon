# Why these names

*Snapshot of 2026-12-29.*

The definitions are in [11-vocabulary.md](11-vocabulary.md). This page explains the choices that were open.

## Window, not client, node or leaf
These words are not synonyms. Each one describes a window from a different point of view.

| Word | What it describes | Used by |
|---|---|---|
| **Client** | A relationship. In X11, programs are clients of the display server. dwm extends the word to each top-level window it manages (comment at the top of `dwm.c`) | dwm, sowm, cwm, awesome, and bspwm for the window's own data |
| **Node** | A place in a tree. It may contain a window or only split the screen | bspwm (`node_t`), AeroSpace (`TreeNode`) |
| **Leaf** | A node with no children. In bspwm, "each leaf node holds exactly one window" | bspwm |
| **Container** | A node that i3 uses for everything, from the whole screen to one window (`Con`) | i3 |
| **Window** | The thing itself | xmonad, qtile, Hyprland, ratpoison, StumpWM, Yashiki, Tatami, and macOS |

bspwm shows the difference well: its `node_t` holds the split and the parent, and points to a `client_t` that holds the window.

- **Node and leaf** need a tree. This manager has no tiling, so it has lists and no tree. The words would promise a structure that does not exist.
- **Client** needs a display server with clients. macOS does not use the word this way. It would also clash with the command line, which is a real client of the manager's socket.
- **Window** is what macOS, the user and the agents already say.

An invented word was considered and rejected. It would need an explanation every time and would describe nothing new. If tiling is ever added, "node" becomes correct for the tree, and "window" keeps its meaning.

## Workspace, not tag or virtual desktop
**Virtual desktop and workspace are the same idea with two names.** Linux standards say "desktop", and i3 and AeroSpace say "workspace". "Desktop" is the wrong choice here because macOS calls its own Spaces "Desktop 1" and "Desktop 2".

**Tags are a different idea.**

| | Workspace | Tag |
|---|---|---|
| Picture | A drawer: a window is in one | A label: a window can carry several |
| A window belongs to | Exactly one | One or more |
| On screen, per display | One workspace | Any mix of tags |
| Question it answers | Where is this window? | Which labels does this window have? |

The manager works with **workspaces**. The user goes to a number and sends a window to a number, and never used a tag-only feature in Yashiki. On one display, both models would behave the same for that use. The workspace model needs less code and fewer words. [02-tags-vs-workspaces.md](02-tags-vs-workspaces.md) has the full comparison.

## Workspace, not Space
A Space belongs to macOS. A workspace belongs to this manager. All workspaces live inside **one** Space, and changing workspace never changes Space. The user should keep a single Space on the display.

## Parked, not hidden
macOS already uses "hidden" for Command + H, which hides a whole app. Parking affects one window, and macOS still considers it visible. Spaceman and Tatami use the same word.
