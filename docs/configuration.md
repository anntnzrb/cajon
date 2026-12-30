# Configuration

cajon has two kinds of settings: *rules*, which choose the workspace for the new windows of an app, and *shortcuts*. There is nothing else to configure.

You can set them in three ways. Choose one:

| Way | For whom |
| --- | --- |
| [Commands](#commands) | Most people. cajon checks each change, applies it at once, and saves it |
| [The settings file](#the-settings-file) | You want to see everything in one place, or copy it to another Mac |
| [A Nix module](install.md#rules-and-shortcuts) | Your Mac is configured with Nix |

[The manual](manual.md) explains what rules and shortcuts are good for.

## Commands

```bash
cajon settings                                # show everything
cajon rule org.mozilla.firefox web            # add or replace a rule
cajon rule org.mozilla.firefox --remove       # remove it
cajon bind option+b workspace web             # add or replace a shortcut
cajon bind option+b --remove                  # remove it
```

If cajon refuses a change, the old settings stay.

## Rules

A rule has the ID of an app and the name of a workspace.

| Part | What is valid |
| --- | --- |
| App | The bundle ID, such as `org.mozilla.firefox`. Letters, digits, dots, hyphens, and underscores. Capital letters make no difference |
| Workspace | 1 to 32 lowercase letters, digits, or hyphens. It does not start with a hyphen, and is not `previous` |

`cajon state` shows the ID of each open app. Each app has at most one rule. [The manual](manual.md#send-apps-to-a-workspace-by-themselves) explains when a rule applies.

## Shortcuts

A shortcut is one key after one or more modifiers, joined with `+`, such as `option+shift+b`.

| Part | What is valid |
| --- | --- |
| Modifiers | `control`, `option`, `shift`, `command`, in any order |
| Letters and digits | `a` to `z`, `0` to `9` |
| Function keys | `f1` to `f20` |
| Arrows and movement | `left`, `right`, `up`, `down`, `home`, `end`, `pageup`, `pagedown` |
| Other keys | `tab`, `space`, `return`, `escape`, `delete` |
| Punctuation | `minus`, `equal`, `leftbracket`, `rightbracket`, `semicolon`, `quote`, `comma`, `period`, `slash`, `backslash`, `grave` |

- A shortcut needs `control`, `option`, or `command`. Only a function key works alone or with only `shift`, because any other key would stop typing in every app.
- A name means the place of the key on a US keyboard. On another layout, `semicolon` is the key at that place, whatever is printed on it.
- The number pad, the Globe key, and Caps Lock are not available. Left and right modifiers are the same.
- macOS refuses a shortcut that another app registered for itself. cajon then answers `shortcut_refused`.

A shortcut can run one of these commands:

| Command | What it does |
| --- | --- |
| `workspace <name>` | Opens a workspace. `10` is the one of [the second display](manual.md#several-displays) |
| `workspace previous` | Opens the workspace that was open before |
| `send <name>` | Sends the focused window to a workspace, and stays |

`send <name> --window <id>` and `focus <id>` are valid too, but the number of a window changes each time it opens. A shortcut cannot start a program.

## The settings file

The commands save everything in one JSON file:

```text
~/Library/Application Support/cajon/settings.json
```

The file does not exist until you change something. To create it from what you have now:

```bash
cajon settings --json | jq '{rules, shortcuts}' > /tmp/cajon-settings.json
mv /tmp/cajon-settings.json ~/Library/"Application Support"/cajon/settings.json
```

To edit it by hand:

1. Edit the file. **Open Settings File** in the menu bar opens it.
2. Check it. No output means that it is valid:

   ```bash
   cajon check-settings ~/Library/"Application Support"/cajon/settings.json
   ```

3. Tell cajon to read it again, or choose **Reload Settings** in the menu bar:

   ```bash
   cajon reload
   ```

cajon reads the file only when it starts and when you reload it. If you use `cajon rule` or `cajon bind` before that, cajon writes over your edit.

Know these details:

- The file is complete. A shortcut that is not in it does not exist, also if it is a standard one. To remove a shortcut, delete its line.
- `rules` and `shortcuts` must both be there. Write `{}` for an empty one.
- JSON has no comments, and no comma after the last entry.
- `cajon reload` refuses a file with a mistake, and the old settings stay. When cajon starts, it skips an entry that is not valid instead. If it cannot read the file at all, it then moves the file to `settings.damaged.json` and uses the standard settings.
- If the file is a link, for example to a folder with your dotfiles, cajon writes to its target. If the target is read-only, cajon refuses changes with `not_saved`.

To return to the standard settings, delete the file and run `cajon reload`.

### The standard settings

This is the file with the settings that cajon starts with:

<!-- generated: standard settings -->

```json
{
  "rules": {

  },
  "shortcuts": {
    "option+0": "workspace 0",
    "option+1": "workspace 1",
    "option+2": "workspace 2",
    "option+3": "workspace 3",
    "option+4": "workspace 4",
    "option+5": "workspace 5",
    "option+6": "workspace 6",
    "option+7": "workspace 7",
    "option+8": "workspace 8",
    "option+9": "workspace 9",
    "option+minus": "workspace 10",
    "option+shift+0": "send 0",
    "option+shift+1": "send 1",
    "option+shift+2": "send 2",
    "option+shift+3": "send 3",
    "option+shift+4": "send 4",
    "option+shift+5": "send 5",
    "option+shift+6": "send 6",
    "option+shift+7": "send 7",
    "option+shift+8": "send 8",
    "option+shift+9": "send 9",
    "option+shift+minus": "send 10",
    "option+tab": "workspace previous"
  }
}
```

<!-- end -->

## Examples

Each example is a complete settings file.

### Named workspaces

Each workspace has a purpose, and its first letter opens it:

```json
{
  "rules": {
    "com.apple.mail": "mail",
    "com.apple.terminal": "code",
    "org.mozilla.firefox": "web"
  },
  "shortcuts": {
    "option+c": "workspace code",
    "option+m": "workspace mail",
    "option+w": "workspace web",
    "option+shift+c": "send code",
    "option+shift+m": "send mail",
    "option+shift+w": "send web",
    "option+tab": "workspace previous"
  }
}
```

### Without Option

For a keyboard that types characters with Option. All of these use Control + Option:

```json
{
  "rules": {},
  "shortcuts": {
    "control+option+1": "workspace 1",
    "control+option+2": "workspace 2",
    "control+option+3": "workspace 3",
    "control+option+4": "workspace 4",
    "control+option+shift+1": "send 1",
    "control+option+shift+2": "send 2",
    "control+option+shift+3": "send 3",
    "control+option+shift+4": "send 4",
    "control+option+tab": "workspace previous"
  }
}
```

### Function keys

One key without modifiers. Turn on **Use F1, F2, etc. keys as standard function keys** in the keyboard settings of macOS, or hold Fn:

```json
{
  "rules": {},
  "shortcuts": {
    "f1": "workspace 1",
    "f2": "workspace 2",
    "f3": "workspace 3",
    "f4": "workspace previous",
    "shift+f1": "send 1",
    "shift+f2": "send 2",
    "shift+f3": "send 3"
  }
}
```

## Settings from another place

`cajon run --settings <file>` starts cajon with a file of your choice. The Nix modules use it, and it is for other tools that generate a configuration. It is different from `settings.json`:

| | `settings.json` | `--settings <file>` |
| --- | --- | --- |
| Standard shortcuts | Only those in the file | All, plus those in the file. `null` instead of a command removes one |
| A mistake | Skips the entry | Does not start |
| `cajon rule` and `cajon bind` | Saved | Work until the next restart or `cajon reload` |

`cajon settings` says so while such a file is in use, and cajon ignores `settings.json`. For example, this adds a shortcut and removes a standard one:

```json
{
  "rules": {},
  "shortcuts": {
    "option+b": "workspace web",
    "option+tab": null
  }
}
```

`check-settings` accepts `null`, because it checks for `--settings`. In `settings.json`, `null` makes the file unreadable, so delete the line instead.
