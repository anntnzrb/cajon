<div align="center">

<img src="docs/assets/logo.svg" width="128" alt="cajon">

<h1>cajon</h1>

**Your windows live in drawers. Open one at a time.**

Workspaces for macOS, in the style of dwm and i3, without tiling.

[![CI](https://github.com/anntnzrb/cajon/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/anntnzrb/cajon/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/anntnzrb/cajon?color=D98E4A)](https://github.com/anntnzrb/cajon/releases)
[![macOS 27.2 or later](https://img.shields.io/badge/macOS-27.2%2B-000000?logo=apple&logoColor=white)](docs/install.md)
[![Built with Nix](https://img.shields.io/badge/built_with-Nix-5277C3?logo=nixos&logoColor=white)](https://builtwithnix.org)
[![Homebrew](https://img.shields.io/badge/brew-anntnzrb%2Ftap-FBB040?logo=homebrew&logoColor=white)](#install)
[![Written with Claude](https://img.shields.io/badge/written_with-Claude-D97757?logo=claude&logoColor=white)](docs/decisions/README.md)

[**Install**](#install) · [**Manual**](docs/manual.md) · [**Configuration**](docs/configuration.md) · [**Command line**](docs/cli.md)

<img src="docs/assets/demo.svg" width="760" alt="Option and a number show the windows of another workspace">

</div>

## Why cajon

<table>
<tr><td>🗄️ <b>Nothing to arrange</b></td><td>It leaves your windows where you put them, and brings them back to the same place</td></tr>
<tr><td>⌨️ <b>One shortcut away</b></td><td><kbd>⌥</kbd> <kbd>1</kbd> opens workspace 1. Change any shortcut, or remove it</td></tr>
<tr><td>🧲 <b>Apps know their place</b></td><td>Send an app to its workspace when it opens</td></tr>
<tr><td>🖥️ <b>More than one display</b></td><td>Each display has its own workspace. The main one switches, and the others stay</td></tr>
<tr><td>🤖 <b>Made for scripts and agents</b></td><td>Every command has <code>--json</code>, and <code>cajon events</code> follows every change</td></tr>
<tr><td>🛟 <b>Hard to lose a window</b></td><td>It saves where each window was before it moves one, so they come back after a crash</td></tr>
</table>

It does not use the native Spaces of macOS, and it does not need System Integrity Protection turned off.

> [!NOTE]
> cajon is new, and a new version can change the commands and the settings. Few people have used it for daily work, so keep your current window manager at hand, and [report](https://github.com/anntnzrb/cajon/issues) what goes wrong.

## Install

You need macOS 27.2 or later on Apple silicon.

```bash
brew install anntnzrb/tap/cajon
open -a cajon
```

Then allow it to control windows. cajon shows you the steps.

<details>
<summary><b>With Nix</b></summary>
<br>

Enable the module for [nix-darwin or Home Manager](docs/install.md#nix-darwin-or-home-manager), or run:

```bash
nix run github:anntnzrb/cajon#install
```

Both need a signing certificate, which is free.

</details>

[Install cajon](docs/install.md) explains each way, the permission, updates, and how to remove everything.

## Shortcuts

<kbd>⌥</kbd> is the Option key, and <kbd>⇧</kbd> is Shift.

| Press | To |
| --- | --- |
| <kbd>⌥</kbd> <kbd>0</kbd> … <kbd>9</kbd> | Open that workspace |
| <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>0</kbd> … <kbd>9</kbd> | Send the window there, and stay |
| <kbd>⌥</kbd> <kbd>Tab</kbd> | Go back to the previous workspace |
| <kbd>⌥</kbd> <kbd>-</kbd> | Open workspace 10, on the second display |
| <kbd>⌥</kbd> <kbd>⇧</kbd> <kbd>-</kbd> | Send the window to workspace 10 |

These are only the standard ones. Make them yours while cajon runs:

```bash
cajon bind option+b workspace web      # a shortcut
cajon rule org.mozilla.firefox web     # where an app opens
```

> [!TIP]
> A workspace is a name and not a slot, so you can have as many as you want. Prefer a file? [Configuration](docs/configuration.md) has `settings.json`, and `init` for a program in any language.

## Command line

```bash
cajon state                   # every workspace and window
cajon workspace web           # switch
cajon send web --window 6011  # send a window without changing the focus
cajon events --debug          # follow every change and every call to macOS
cajon doctor                  # say what is wrong and how to fix it
cajon guide                   # everything an agent needs to use it
```

## Documentation

| Read | For |
| --- | --- |
| 📖 [**The manual**](docs/manual.md) | From the first shortcut to scripts. Start here |
| ⚙️ [**Configuration**](docs/configuration.md) | Every setting, with complete examples |
| 💻 [**Command line**](docs/cli.md) | Every command, its reply, and the HTTP API |
| 📦 [**Install cajon**](docs/install.md) | Installing, updating, and removing |

<details>
<summary><b>For developers</b></summary>
<br>

```bash
nix develop -c swift build
nix develop -c swift test --disable-xctest
swift run window-tests        # opens real windows for a minute
nix flake check               # what CI runs
```

- [Design](docs/design.md): how it works.
- [Decisions](docs/decisions/) and [research](docs/research/README.md): why it is this way.
- [Release](docs/release.md): how to publish a version.
- [macOS updates](docs/macos-updates.md): what to do when a new macOS comes out.
- [Benchmark](docs/benchmark.md): how to compare it with other window managers.
- [Contributing](CONTRIBUTING.md) and [security](SECURITY.md): how to send a change, and how to report a hole.

</details>

---

<div align="center">

**cajon** is pronounced /ˈka.xon/, roughly "KAH-hon". It comes from the Spanish *cajón*, "drawer".

[AGPL-3.0-or-later](COPYING)

</div>
