# What the user needs

*Snapshot of 2026-12-29.*

## In their words
- Minimal use: separate groups, reached with Option + 0 to 9. Tiling is not the point.
- Background: dwm, i3 and that family.
- Wants to send windows between groups and see which group is active.

## What the machine shows

| Evidence | Finding |
|---|---|
| AeroSpace bindings | 31 bindings. 20 are "go to group N" or "send to group N" |
| Live windows, 2026-12-29 | 5 windows, 5 floating, 0 tiled |
| AeroSpace rules | Everything floats except Brave |
| Firefox windows | One in group 1, one in group 0. Groups hold windows, not whole apps |
| Old Yashiki config | Bound only `tag-view`, `tag-view-last` and `window-move-to-tag`. Never bound `tag-toggle` or `window-toggle-tag`, the features that make tags different from workspaces |
| Yashiki PR 176 | The user added the menu bar tag indicator, so the indicator is a real need |

Sources: `the user's AeroSpace and Yashiki configuration`, `aerospace config --get mode.main.binding --json`, `aerospace list-windows --all`, <https://github.com/typester/yashiki/pull/176>.

## Platform
- **Only macOS on Apple silicon** (`arm64`). The minimum is the user's version, macOS 27.2.1.
- No Intel, Windows or Linux build, and no older macOS. No compatibility layer for them either.
- Later macOS versions are intended to work, but each one is unsupported until it is tested.
- Native macOS Spaces are never used. All workspaces live inside one Space.
- The installed SDK is 27.3, newer than the system. The build must set 27.2 as its minimum version, and must not rely on functions that are new in 27.3.

## Requirements

**Must have**
1. Option + 0-9 switches to a workspace. Option + Shift + 0-9 sends the focused window there.
2. Option + Tab returns to the previous workspace.
3. Menu bar text with the active workspace.
4. App rules: Firefox and Brave to 1, terminals to 2. A rule applies when the window first appears, and a manual move wins afterwards.
5. Floating windows keep their position and size.
6. No window is ever lost after a crash, quit, or display change.

**Bound today, dropped on 2026-12-29 (the user approved the smaller set and named none to keep)**
- Option + h/j/k/l focus by direction, Option + Shift + f fullscreen, Option + Shift + Tab group to next display.

**Added by the user on 2026-12-29**
7. **Rules by app ID.** Each rule sends an app to a workspace, and nothing else. Examples given: browser to 1, terminal to 2, WhatsApp to 4.
8. ~~Window placement~~ **Dropped by the user on 2026-12-29.** Tinycast already does it. The manager must keep whatever size and position Tinycast sets.
9. **A rich CLI.** List live windows as JSON, including size and position. Send commands and receive events while the manager runs.
10. **Agents are the main users**, people second. See 09-cli-and-ipc.md.

11. **Any number of workspaces.** 0 to 9 are only the default shortcuts.
12. **Live control, live debugging and self-healing.** Being small must not make the program less useful.
13. **Benchmarks with real data.** Compare with other managers, separate our measurements from their claims, and use the results to justify decisions.
14. **Set and forget.** Stable, with updates only for bugs, security and macOS changes. The user uses only a few of AeroSpace's features and wants just that subset.

**Tiling, reinterpreted**
- The user described tiling mainly as rules that put apps where they belong. That needs rules, not an automatic layout engine.
- Brave, the only tiled app today, becomes a rule: workspace 1. Tinycast handles its size.
- Option + Shift + h/j/k/l moves tiled windows today. With no tiling, it can be dropped.

**Notes**
- The current AeroSpace config has no WhatsApp rule. It was removed on 2026-09-29. WhatsApp is on workspace 4 now because it was moved by hand or remembered.
- Tinycast's window commands run from its palette. No dedicated window shortcuts were found in its saved preferences.

**Design philosophy, in the user's words**
- "KISS and YAGNI. Keep shit small, no insane customization, just a few bindings and good defaults."
- Test for any new feature: name the time it was needed. No answer means it stays out.
- Proposed consequence: bindings and app rules are a short table in the source, as in dwm's `config.h`. No config file format, parser or live reload.

**Not needed**
- Window placement, resizing, automatic layout trees, embedded scripting, animations, borders, key modes, plugins. Agents script it through the CLI instead.
