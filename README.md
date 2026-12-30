# cajon

Workspaces for macOS, in the style of dwm and i3, without tiling. Each window lives in a drawer, and you open one drawer at a time.

**cajon** is pronounced /ˈka.xon/, roughly "KAH-hon". It comes from the Spanish *cajón*, "drawer", without the accent, so the stress moves to the first syllable.

- Press Option + 1 to go to workspace 1, and Option + Shift + 1 to send a window there.
- Send apps to their workspace when they open.
- See and open every workspace from the menu bar.
- Control everything from the command line, and follow every change. Add `--json` for scripts and agents.
- Configure it with commands, with a small file, or with a program in any language.
- Give each display its own workspace. The main one switches, and the others stay.
- Keep every window, even when the program crashes.

It leaves your windows where you put them. It resizes one only when it filled a display and goes to another one. It does not use the native Spaces of macOS, and it does not need System Integrity Protection turned off.

## Status

cajon is new, and a new version can change the commands and the settings. The logic, the files, the socket, and the control of real windows are tested, but few people have used it for daily work. Keep your current window manager at hand, and [report](https://github.com/anntnzrb/cajon/issues) what goes wrong.

It needs macOS 27.2 or later on Apple silicon, and the permission to control windows.

## Install

With Homebrew:

```bash
brew install anntnzrb/tap/cajon
open -a cajon
```

With Nix, enable the module for [nix-darwin or Home Manager](docs/install.md#nix-darwin-or-home-manager), or run `nix run github:anntnzrb/cajon#install`. Both need a signing certificate, which is free.

[docs/install.md](docs/install.md) explains each way, the permission, updates, and how to remove everything.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| Option + 0 to 9 | Switch to that workspace |
| Option + Shift + 0 to 9 | Send the focused window there, and stay |
| Option + - and Option + Shift + - | The same for workspace 10, which is on the second display |
| Option + Tab | Return to the previous workspace |

A workspace is a name, not a slot, so there is no fixed number of them. The ones without a shortcut are reachable from the command line.

Change a shortcut or the workspace of an app while it runs. The change stays after a restart, unless [a Nix module](docs/install.md#rules-and-shortcuts) sets them:

```bash
cajon bind option+b workspace web
cajon rule org.mozilla.firefox web
```

There are no rules until you add one. The same settings can be in `~/.config/cajon/settings.json`, with comments, where a shortcut can also start a program. An executable `~/.config/cajon/init`, in any language, can do the rest. [Configuration](docs/configuration.md) describes both.

## Command line

```bash
cajon state                   # every workspace and window
cajon workspace web           # switch
cajon send web --window 6011  # send a window without changing the focus
cajon events --debug          # follow every change and every call to macOS
cajon doctor                  # say what is wrong and how to fix it
cajon diagnostics             # print everything that a bug report needs
cajon guide                   # everything an agent needs to use it
cajon api openapi             # describe the HTTP API for other programs
```

## Documentation

- [The manual](docs/manual.md) teaches cajon from the first shortcut to scripts. Start here.
- [Configuration](docs/configuration.md) lists every setting, with complete examples.
- [Command line](docs/cli.md) describes every command, its reply, and the HTTP API.
- [Install cajon](docs/install.md) covers installing, updating, and removing.

## Develop

```bash
nix develop -c swift build
nix develop -c swift test --disable-xctest
swift run window-tests        # opens real windows for a minute
nix flake check               # what CI runs
```

- [docs/design.md](docs/design.md) explains how it works.
- [docs/release.md](docs/release.md) explains how to publish a version.
- [docs/macos-updates.md](docs/macos-updates.md) explains what to do when a new macOS comes out, or when one broke cajon.
- [docs/benchmark.md](docs/benchmark.md) compares it with other window managers.
- [docs/decisions/](docs/decisions/) records why it is this way.
- [docs/research/](docs/research/README.md) holds the notes from before the first line of code.

## License

[AGPL-3.0-or-later](COPYING)
