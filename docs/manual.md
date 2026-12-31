# The cajon manual

This manual teaches cajon to a person who uses it with the keyboard. Start with [Your first five minutes](#your-first-five-minutes), and read the rest when you need it.

Two other pages complete it:

- [Configuration](configuration.md) lists every rule and shortcut that you can set, with complete examples.
- [Command line](cli.md) describes every command, its reply, and its errors.

To install or remove cajon, see [Install cajon](install.md).

## Contents

- [Your first five minutes](#your-first-five-minutes)
- [Workspaces](#workspaces)
- [Move windows](#move-windows)
- [Send apps to a workspace by themselves](#send-apps-to-a-workspace-by-themselves)
- [Change the shortcuts](#change-the-shortcuts)
- [The menu bar](#the-menu-bar)
- [What happens to each kind of window](#what-happens-to-each-kind-of-window)
- [Several displays](#several-displays)
- [Together with macOS](#together-with-macos)
- [Recipes](#recipes)
- [Coming from another window manager](#coming-from-another-window-manager)
- [When something is wrong](#when-something-is-wrong)

## Your first five minutes

Think of a chest of drawers. Each window is in one drawer, and one drawer is open at a time. cajon calls a drawer a *workspace*.

1. Open cajon, and check that it is ready:

   ```bash
   cajon doctor
   ```

   It answers `cajon works`. Otherwise, it lists each problem and how to fix it.

2. Look at the menu bar. It shows `1`, the workspace on your screen. All your windows are in it.
3. Click a window, and press <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>2</kbd>, which is Option, Shift, and 2. The window disappears, because it is now in workspace 2. You are still in workspace 1.
4. Press <kbd>⌥</kbd> <kbd>2</kbd>. The window is there, in the same place and with the same size.
5. Press <kbd>⌥</kbd> <kbd>Tab</kbd> to return to workspace 1. Press it again to go back to 2.

You now know all the standard shortcuts. <kbd>⌥</kbd> is Option, <kbd>⇧</kbd> is Shift, and <kbd>⌘</kbd> is Command:

| Shortcut | What it does |
| --- | --- |
| <kbd>⌥</kbd> <kbd>0</kbd> … <kbd>9</kbd> | Opens that workspace |
| <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>0</kbd> … <kbd>9</kbd> | Sends the focused window there. You stay where you are |
| <kbd>⌥</kbd> <kbd>-</kbd> (the key after 0) | Opens workspace 10, which is the one of [a second display](#several-displays) |
| <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>-</kbd> | Sends the focused window to workspace 10 |
| <kbd>⌥</kbd> <kbd>Tab</kbd> | Opens the previous workspace |

> [!TIP]
> To stop, choose **Quit** in the menu bar. Every window returns to the screen, so you can try it without risk.

## Workspaces

A workspace is only a name. The standard shortcuts use the names `0` to `9`, but `web`, `mail`, or `client-a` work too:

```bash
cajon workspace web
```

You never create or delete a workspace. It exists while it is on screen or has windows, so there is no limit to how many you can have.

A name has 1 to 32 lowercase letters, digits, or hyphens, and does not start with a hyphen. The name `previous` is taken, because it means the workspace that was open before:

```bash
cajon workspace previous
```

When you open a workspace, the window that you used last in it gets the keyboard. If the workspace is empty, you see the desktop, and Finder gets the keyboard.

cajon remembers the workspace of each window when you restart cajon. After you restart the Mac, the apps open new windows, and your [rules](#send-apps-to-a-workspace-by-themselves) place them.

## Move windows

With the keyboard, <kbd>⌥</kbd> <kbd>⇧</kbd> and a digit sends the window that you are using. The command does the same for any name:

```bash
cajon send web
```

> [!NOTE]
> In a terminal, this sends the terminal itself, because it is the window with the keyboard.

To send another window, find its number first:

```bash
cajon state
```

```text
Workspace 1 is on screen.

DISPLAY                  WORKSPACE  SIZE
Built-in Retina Display  1          1470 x 956, main

ID    WORKSPACE  STATE    APP       APP ID              TITLE
5840  1          focused  Terminal  com.apple.Terminal  zsh
6011  1          visible  Safari    com.apple.Safari    Apple
5702  2          parked   Mail      com.apple.mail      Inbox
```

Then use the number:

```bash
cajon send web --window 6011
```

Sending never switches the workspace. To go to a window wherever it is, use `focus`. It opens the workspace of that window if needed:

```bash
cajon focus 6011
```

The Dock and <kbd>⌘</kbd> <kbd>Tab</kbd> work the same way. When you choose an app whose window is in another workspace, cajon opens that workspace.

## Send apps to a workspace by themselves

A *rule* says where the new windows of an app go. cajon has no rules until you add one.

An app is known by its ID, such as `com.apple.mail`. `cajon state` shows the ID of the apps that are open. For any other app:

```bash
mdls -name kMDItemCFBundleIdentifier -raw /Applications/Firefox.app
```

Then add the rule:

```bash
cajon rule org.mozilla.firefox web
cajon rule com.apple.mail mail
```

To remove it:

```bash
cajon rule com.apple.mail --remove
```

Know these details:

- A rule applies when a window appears. It does not move the windows that are already open, so use `cajon send` for those.
- A rule applies once per window. If you send the window somewhere else, it stays there.
- A rule does not switch the workspace. If you open Firefox from workspace 1, its window goes to `web`, and you stay in 1.
- A rule is for the whole app. To look at the title of a window, use [a script](#choose-the-workspace-by-the-title).
- A dialog follows the last window that you used of its app, not the rule.

A window of an app without a rule stays where it opens, in the workspace of that display.

## Change the shortcuts

`cajon bind` takes a shortcut and what it does. This gives the workspace `web` its own keys:

```bash
cajon bind option+b workspace web
cajon bind option+shift+b send web
```

To remove a shortcut, so that the keys go back to the apps:

```bash
cajon bind option+2 --remove
```

To see what you have:

```bash
cajon settings
```

A change applies at once, and stays after a restart. If you edit [the settings file](configuration.md#the-settings-file) yourself, run `cajon reload`. In that file, a shortcut can also [start a program](configuration.md#programs). [Configuration](configuration.md) lists the keys, the commands that a shortcut can run, and how to write comments.

### Option types characters on some keyboards

While a shortcut exists, its keys no longer type anything. This matters if your keyboard needs Option for common characters. For example, <kbd>⌥</kbd> <kbd>2</kbd> types `@` on a Spanish keyboard.

Two ways out:

- Remove only the shortcuts that you need for typing, as above.
- Use other modifiers for all of them. [Configuration](configuration.md#without-option) has a complete example with <kbd>⌃</kbd> <kbd>⌥</kbd>.

## The menu bar

The item in the menu bar shows the workspace of each display, the main one first:

| You see | Meaning |
| --- | --- |
| `web` | The workspace on screen |
| `3 │ 10` | The main display shows 3, and the second one 10. The one without the keyboard is dimmed |
| `web ⚠︎` | cajon works, and something needs your attention |
| `– ⚠︎` | cajon is waiting, and does not manage windows. The menu says why. Without the permission, **Show the Steps…** helps you to allow it |

Click it to open the menu:

| Part of the menu | What it does |
| --- | --- |
| A problem, with a triangle | Says what is wrong and how to fix it, as `cajon doctor` does |
| The workspaces | Opens the one that you choose. Each one shows its apps and its shortcut. With several displays, they are grouped by display. A check mark means that the workspace has the keyboard, and a dash that another display shows it |
| **Send Window To** | Sends the window that you were using to a workspace, and you stay |
| **Windows** | Lists every window by workspace, with its title. Choose one to go to it. This is the fastest way to find a lost window |
| **Reload Settings** | Reads the settings file again and starts `init` again, as `cajon reload` does. If the file has a mistake, the old settings stay and `⚠︎` appears |
| **Open Settings File** | Opens the [settings file](configuration.md#the-settings-file) in your editor, and creates it if there is none. With a Nix module, it opens the file of the module, which you cannot change there |
| **Copy Diagnostics** | Copies everything that a [bug report](#when-something-is-wrong) needs, as `cajon diagnostics` does |
| **Manual** | Opens this page, for your version |
| **Update Available** | Appears when there is a newer version, and says how to get it. cajon asks GitHub once a day, and [you can turn that off](configuration.md#updates) |
| **Version** | The version, and the commit that it was built from |
| **Quit** | Returns every window to the screen, and stops cajon |

The list has every workspace that is on screen, has windows, or has a shortcut.

## What happens to each kind of window

cajon manages the normal windows and dialogs of the apps with a Dock icon. It ignores menu bar apps, panels, and pop-ups.

A window in a closed workspace is *parked*: cajon moves it to a corner of the screen, almost completely outside. It does not minimize or hide it, and the app keeps running. macOS requires a strip one point wide to stay on screen. cajon covers it with a black one, so that apps can stop drawing what you do not see. You can notice the strip in the corner, also in a screenshot.

| Window | What cajon does |
| --- | --- |
| Normal window | Parks it and returns it to the same place. It changes the size only when the window filled a display and [goes to another one](#several-displays) |
| Dialog | Puts it in the workspace of the last window of its app |
| Minimized | Leaves it alone. It has a workspace, but does not appear when you open that workspace. When you restore it, it goes to its workspace |
| In a hidden app (<kbd>⌘</kbd> <kbd>H</kbd>) | The same as minimized |
| In fullscreen (the green button) | Leaves it alone, because macOS gives it a Space of its own. When it leaves fullscreen, it goes to its workspace |
| Native tabs | Keeps the tabs of a window in the same workspace |
| In another macOS Space | Leaves it alone |

## Several displays

Each display shows its own workspace. The *main* display is the one that switches, and every other display keeps one workspace of its own:

| Display | Workspace |
| --- | --- |
| The main one | The one that you open, such as `1` or `web` |
| The second one | Always `10` |
| The third one | Always `11`, and so on |

So with a monitor as the main display, <kbd>⌥</kbd> <kbd>0</kbd> … <kbd>9</kbd> changes the monitor, and the laptop does not move. macOS decides which display is the main one, in **System Settings > Displays**.

- To put a window on the second display, drag it there, or press <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>-</kbd>. It is then in workspace 10.
- To take it back, drag it, or send it to any other workspace, for example with <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>3</kbd>.
- <kbd>⌥</kbd> <kbd>-</kbd> gives the keyboard to the second display.
- A window that filled its display fills the new one. Any other window keeps its size.

When you connect a monitor and it becomes the main display, your workspaces go to it, and the laptop shows workspace 10. When you disconnect it:

- Your workspaces return to the laptop, with each window where it was before.
- The windows of workspace 10 stay together in workspace 10. Press <kbd>⌥</kbd> <kbd>-</kbd> to see them, or choose one with <kbd>⌘</kbd> <kbd>Tab</kbd>.
- The workspace that you were using stays on screen, also when it is 10.

When you connect it again, everything returns to its place. cajon remembers the last 8 combinations of displays. [Design](design.md#displays) describes each case in detail.

## Together with macOS

| Feature | With cajon |
| --- | --- |
| Spaces | Not used. Keep all windows in one Space, and use workspaces instead |
| <kbd>⌘</kbd> <kbd>Tab</kbd> and the Dock | Work, and open the workspace of the window |
| Tiling at the screen edges | Works. A tiled window keeps its place, and its size on the same display |
| Stage Manager | Turn it off. It moves the same windows |
| Another window manager | cajon waits until the other one quits, because two of them would fight over the windows |
| Password fields | While one has the keyboard, macOS can block shortcuts that use only Option and Shift. The commands still work |

cajon does not tile. To arrange windows, use the tiling of macOS.

## Recipes

These examples are for the terminal, for scripts, and for tools that run a command, such as a launcher or the Shortcuts app.

A script reads the replies with `--json`, because the text for people can change. `jq` comes with macOS and takes values out of JSON.

### Send a window and go with it

```bash
cajon send web && cajon workspace web
```

To do both with one shortcut, write it in [the settings file](configuration.md#programs) as `"option+control+b": "run cajon send web && cajon workspace web"`.

### Go to an app wherever it is

```bash
open -a Mail
```

macOS brings the app to the front, and cajon opens its workspace.

### Gather every window of an app

```bash
for id in $(cajon state --json | jq '.windows[] | select(.app_id == "org.mozilla.firefox") | .id'); do
  cajon send web --window "$id"
done
```

### Empty a workspace into another one

```bash
for id in $(cajon state --json | jq '.windows[] | select(.workspace == "2") | .id'); do
  cajon send 1 --window "$id"
done
```

### See what is in each workspace

```bash
cajon state --json | jq -r '.windows | group_by(.workspace)[] | "\(.[0].workspace): \(map(.app) | unique | join(", "))"'
```

```text
1: Terminal
mail: Mail
web: Firefox, Safari
```

### Show the workspace in another bar

`cajon events` prints one line for each change, without asking again and again:

```bash
cajon events --json | jq --unbuffered -r .active | while read -r workspace; do
  echo "Now in $workspace"
done
```

Replace `echo` with the command of your bar.

### Choose the workspace by the title

An event says `open 6011` when a window appears. This script sends the windows of a project to their own workspace:

```bash
cajon events --json | jq --unbuffered -r '.actions[]? | select(startswith("open ")) | .[5:]' | while read -r id; do
  title="$(cajon state --json | jq -r ".windows[] | select(.id == $id) | .title")"
  case "$title" in
    *client-a*) cajon send client-a --window "$id" ;;
  esac
done
```

Put it in [`init`](configuration.md#init), after the line `#!/bin/sh`, and it starts with cajon.

### Set everything up with a script

This is the style of bspwm: a script with one command per line. As [`init`](configuration.md#init), it runs each time that cajon starts, in any language, and it can decide something for each Mac:

```bash
cajon rule org.mozilla.firefox web
cajon rule com.apple.mail mail
cajon bind option+b workspace web
cajon bind option+m workspace mail
```

### Find out why something moved

```bash
cajon events --last 20
```

```text
2026-12-29 18:04:11  shortcut  option+4  (workspace 4, 21.4 ms)  park 1159, restore 6011
```

After the time comes who asked: `shortcut`, `client` for a command, `macos` for the Dock, an app, or a display, `menu` for the menu bar, and `manager` for cajon itself.

## Coming from another window manager

cajon does only the part about workspaces. This is the same action in each one:

| Action | cajon | i3 and Sway | AeroSpace |
| --- | --- | --- | --- |
| Open a workspace | `workspace web` | `workspace web` | `workspace web` |
| Open the previous one | `workspace previous` | `workspace back_and_forth` | `workspace-back-and-forth` |
| Send a window | `send web` | `move container to workspace web` | `move-node-to-workspace web` |
| Place new windows of an app | `cajon rule` | `assign` | `on-window-detected` |
| Set a shortcut | `cajon bind` | `bindsym` | `[mode.main.binding]` |

| Action | cajon | bspwm | yabai |
| --- | --- | --- | --- |
| Open a workspace | `cajon workspace web` | `bspc desktop --focus web` | `yabai -m space --focus web` |
| Send a window | `cajon send web` | `bspc node --to-desktop web` | `yabai -m window --space web` |
| Place new windows of an app | `cajon rule` | `bspc rule --add` | `yabai -m rule --add` |
| Set a shortcut | `cajon bind` | sxhkd | skhd |

These things are different:

- There is no tiling, no layout, and no gaps. Your windows stay where you put them.
- There are no binding modes. A shortcut can [start a program](configuration.md#programs).
- Only the main display switches workspaces. The other displays keep one each, like the workspaces that i3 assigns to an output.
- The settings are commands or a small [JSON file](configuration.md#the-settings-file). For anything that needs a language, [`init`](configuration.md#init) is a program in the language that you like, as in bspwm and river.

If you want tiling, use one of the others. cajon does not plan to add it.

## When something is wrong

Start here. It checks everything that cajon knows can fail, and says how to fix it:

```bash
cajon doctor
```

| What you see | What to do |
| --- | --- |
| The windows of the laptop disappeared when you disconnected the monitor | They are in workspace 10. Press <kbd>⌥</kbd> <kbd>-</kbd> |
| A window disappeared | Choose it under **Windows** in the menu bar. In a terminal, find it in `cajon state`, and go to it with `cajon focus` and its number. It is probably in another workspace because of a rule |
| You want every window back | Quit cajon from the menu bar |
| A shortcut does nothing | Run `cajon doctor`. Another app can own the shortcut, or a password field can block it |
| A shortcut no longer types a character | [Remove it](#change-the-shortcuts), or use other modifiers |
| A rule does nothing | Check the ID with `cajon state`. The rule applies only to windows that open after you add it |
| A command says that cajon is not running | Run `open -a cajon`. If it still does not answer, `cajon diagnostics` shows the end of the log, which says why it cannot start |
| You forgot how to write a command | Add `--help`, for example `cajon bind --help` |
| Your changes disappear after a restart | cajon did not save them, for example because it would erase the comments in your file. `cajon settings` says why |
| `init` or a shortcut does not start your program | `cajon doctor` says how it ended, and `~/Library/Logs/cajon.log` has what it wrote. At login, a program finds only the commands of macOS and `cajon`, so write full paths |

[Install cajon](install.md#problems) covers the permission. To report a bug, open an issue in the [repository](https://github.com/anntnzrb/cajon/issues) and paste what **Copy Diagnostics** in the menu copies. In a terminal, `cajon diagnostics` prints the same. It has the versions, the problems, your settings, the displays, where each window is and must be, the last changes with each call to macOS, and the end of the log. cajon leaves the window titles out. It does show the names of your workspaces, the IDs of the apps that you open, what your shortcuts run, and what your own programs wrote to the log, so read it first.
