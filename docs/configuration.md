# Configuration

cajon has two kinds of settings: *rules*, which choose the workspace for the new windows of an app, and *shortcuts*. [The manual](manual.md) explains what rules and shortcuts are good for.

You can set them in three ways. Choose one:

| Way | For whom |
| --- | --- |
| [Commands](#commands) | Most people. cajon checks each change, applies it at once, and saves it |
| [The settings file](#the-settings-file) | You want to see everything in one place, or copy it to another Mac |
| [A Nix module](install.md#rules-and-shortcuts) | Your Mac is configured with Nix |

For everything that these cannot say, there is [`init`](#init), a program in any language.

## Commands

```bash
cajon settings                                # show everything
cajon rule org.mozilla.firefox web            # add or replace a rule
cajon rule org.mozilla.firefox --remove       # remove it
cajon bind option+b workspace web             # add or replace a shortcut
cajon bind option+b --remove                  # remove it
```

If cajon refuses a change, the old settings stay.

cajon saves the change in [the settings file](#the-settings-file). When it cannot, it [says why](#what-cajon-saves).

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
| `focus <id>` | Gives the keyboard to a window, and opens its workspace |

`send <name> --window <id>` is valid too, but the number of a window changes each time it opens.

### Programs

In the settings file, a shortcut can also start a program. Write `run` and the line for the shell:

```json
{
  "shortcuts": {
    "option+return": "run ~/bin/my-script"
  }
}
```

cajon gives the line to `/bin/sh -c`, in your home folder, and never waits for it. `cajon bind` cannot do this: it refuses with `program_not_allowed`, because only the settings file can make a shortcut start a program.

A program that a shortcut or [`init`](#init) starts gets a `PATH` with the folder of `cajon` and the `PATH` that `cajon` has. At login that `PATH` has only the folders of macOS, such as `/usr/bin` and `/bin`, without Homebrew or your own scripts. Use a full path such as `~/bin/my-script`, or start the program with `#!/bin/zsh -l` so that it reads your shell files.

## The settings file

cajon keeps your settings in one file:

```text
~/.config/cajon/settings.json
```

If `XDG_CONFIG_HOME` is set, the file is `$XDG_CONFIG_HOME/cajon/settings.json` instead. `cajon settings` shows the path that cajon uses.

The file holds only what differs from the standard settings. Everything else stays standard:

```json
{
  "rules": {
    "org.mozilla.firefox": "web"
  },
  "shortcuts": {
    "option+b": "workspace web",
    "option+tab": null
  },
  "check_updates": false
}
```

- All three keys are optional, and an unknown key is a mistake.
- `rules` has the workspace of each app.
- `shortcuts` has the command of each shortcut. `null` removes a standard one, and the standard ones that are not in the file stay.
- `check_updates` turns the [question for a newer version](#updates) off.
- The file is JSON5, so comments and a comma after the last entry are valid:

```json
{
  // The browser goes to web.
  "rules": {
    "org.mozilla.firefox": "web",
  },
  "shortcuts": {
    "option+b": "workspace web", // the same as above
  },
}
```

cajon reads the file when it starts and when you run `cajon reload`. To edit it by hand:

1. Edit the file. **Open Settings File** in the menu bar opens it, and creates it if there is none.
2. Check it. No output means that it is valid:

   ```bash
   cajon check-settings ~/.config/cajon/settings.json
   ```

3. Tell cajon to read it again, or choose **Reload Settings** in the menu bar:

   ```bash
   cajon reload
   ```

Know these details:

- With a mistake in the file, cajon uses none of it. At the start, the standard settings apply. On `cajon reload`, the ones from before stay. The menu bar shows `⚠︎`, and `cajon doctor` says what is wrong.
- If the file is a link, for example to a folder with your dotfiles, cajon writes to its target.
- To return to the standard settings, delete the file and run `cajon reload`.

### What cajon saves

`cajon rule` and `cajon bind` write the whole file again. They never write over something that you would lose. The change then works until cajon restarts or reloads, and cajon says why. With `--json`, `persistent` is `false`, and `unsaved` has the reason:

| `unsaved` | Why cajon does not save | How to keep the change |
| --- | --- | --- |
| `declared` | A Nix module or `--settings` has the settings | Write it there |
| `comments` | The file has comments, which cajon would erase | Write it in the file, then run `cajon reload` |
| `edited` | The file changed since cajon read it | Run `cajon reload`, then make the change again |
| `read_only` | cajon cannot write the file, for example because it is a link to the Nix store | Make the file writable, or change its source |
| `init` | The program `init` made the change | `init` makes it again each time |

> [!TIP]
> Choose one way. With comments, you edit the file. Without them, the commands can do it for you.

### Updates

cajon asks GitHub once a day whether there is a newer version, and says so only in the menu. It sends nothing about you, and it never installs anything. `"check_updates": false` turns this off.

### The standard settings

This is the file with the settings that cajon starts with:

<!-- generated: standard settings -->

```json
{
  "rules": {},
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

## init

`~/.config/cajon/init` is an optional program that sets up cajon when it starts. Write it in any language and make it executable:

```bash
chmod +x ~/.config/cajon/init
```

cajon starts it when it begins to manage windows, and on `cajon reload`. On reload, cajon first stops the `init` from before, with everything that it started. A `cajon reload` from inside `init` reads the settings and does not start `init` again.

Its `PATH` has `cajon` and [the folders of macOS](#programs). It can end, or stay and follow `cajon events`. The manual has [an example of that](manual.md#choose-the-workspace-by-the-title).

What `init` changes with `cajon rule` and `cajon bind` is never saved. If you delete a line from `init`, its effect ends with the next reload.

This one has a rule only for the Mac at work:

```sh
#!/bin/sh
cajon rule org.mozilla.firefox web
if [ "$(hostname -s)" = work ]; then
  cajon rule com.apple.mail mail
fi
```

In Python, every number opens a workspace with <kbd>⌃</kbd> <kbd>⌥</kbd>:

```python
#!/usr/bin/env python3
import subprocess

for number in range(10):
    shortcut = f"control+option+{number}"
    subprocess.run(["cajon", "bind", shortcut, f"workspace {number}"], check=True)
```

Its error output goes to `~/Library/Logs/cajon.log`. When `init` or the program of a shortcut fails, `cajon doctor` reports `program_failed`. `cajon run --init <file>` starts another file instead of `~/.config/cajon/init`.

## Examples

Each example is a whole settings file. The standard shortcuts stay unless the example removes them with `null`.

### Named workspaces

Each workspace has a purpose, and its first letter opens it. The digits still open the standard workspaces:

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
    "option+shift+w": "send web"
  }
}
```

### Without Option

For a keyboard that types characters with Option. All of these use <kbd>⌃</kbd> <kbd>⌥</kbd>, which are Control and Option, and `null` removes every standard shortcut, because each one uses Option:

```json
{
  "shortcuts": {
    "option+0": null,
    "option+1": null,
    "option+2": null,
    "option+3": null,
    "option+4": null,
    "option+5": null,
    "option+6": null,
    "option+7": null,
    "option+8": null,
    "option+9": null,
    "option+minus": null,
    "option+shift+0": null,
    "option+shift+1": null,
    "option+shift+2": null,
    "option+shift+3": null,
    "option+shift+4": null,
    "option+shift+5": null,
    "option+shift+6": null,
    "option+shift+7": null,
    "option+shift+8": null,
    "option+shift+9": null,
    "option+shift+minus": null,
    "option+tab": null,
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

`cajon run --settings <file>` starts cajon with a file of your choice. The module for nix-darwin uses it too. It has the same format as `settings.json`:

| | `settings.json` | `--settings <file>` |
| --- | --- | --- |
| Who reads it | The app, when it starts and on `cajon reload` | The manager that `cajon run` starts |
| `cajon rule` and `cajon bind` | Saved in `settings.json` | Work until the next restart or `cajon reload`, and `unsaved` says `declared` |
| A mistake | cajon uses none of it | cajon does not start |

The file has only what differs from the standard settings, and `null` removes a standard shortcut. For example, this adds a shortcut and removes a standard one:

```json
{
  "shortcuts": {
    "option+b": "workspace web",
    "option+tab": null
  }
}
```

cajon then ignores `settings.json`. `cajon check-settings` checks both. Home Manager needs none of this, because it writes `settings.json` itself.