# Tags, workspaces, groups and native Spaces

*Snapshot of 2026-12-29.*

| | Native macOS Spaces | Workspaces (i3, AeroSpace, sowm) | Tags (dwm, awesome, Yashiki) | Groups (cwm) |
|---|---|---|---|---|
| Who owns it | macOS | The window manager | The window manager | The window manager |
| A window belongs to | One Space, or all | Exactly one workspace | One or more tags | Zero or one group |
| What you see | One Space per display | One workspace per display | Any union of tags | Any set of groups |
| Data per window | None of yours | One number | A 32-bit mask | One pointer |
| Send a window with SIP on, macOS 27.3 | Broken, see 05-macos-27.md | Works | Works | Works |
| Switch cost | macOS animation | Only windows that enter or leave | Only windows whose visibility changes | Same |
| Extra commands | None | None | Toggle view, toggle membership | Toggle group |

## Where tags and workspaces actually differ
1. **One window in two places.** With tags, a chat window can be in 2 and 3. With workspaces, it has one home.
2. **Two groups on screen together.** dwm's `toggleview` flips one bit and shows tags 1 and 2 at once.
3. **Two displays.** In dwm each monitor has its own selected tags. A tag number is therefore not one global place.

If you only press "go to N" and "send to N", the two models give the same result on one display.

## dwm in three facts
- Visibility is one expression: `tags & selected tags` ([dwm.c:52](https://git.suckless.org/dwm/file/dwm.c.html#l52)).
- "Previous tag" is a two-slot array and one flipped bit (`view`, dwm.c:2064-2072).
- A window without a rule takes the currently viewed tags (`applyrules`, dwm.c:310).

## Recommendation: workspaces
- One number per window, one global pool of ten.
- The user had tags in Yashiki and never bound a tag-only feature.
- On macOS a window can only be in one position. A window tagged for two displays needs a tie-break rule, which is a complication without benefit here.
- Moving to tags later means replacing `window.group == active` with `window.mask & active_mask`. It does not need preparation now.
