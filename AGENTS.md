# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

Cajón is a workspace manager for macOS in Swift. It shows and hides windows, and never tiles or resizes them. The repository is public.

## Commands

Swift comes from the dev shell. Run `nix develop`, or put `nix develop -c` before each `swift` and `swift-format` command.

```bash
swift build
swift test --disable-xctest                                 # core logic and files, no display needed
swift test --disable-xctest --filter FrameTests             # one suite
swift test --disable-xctest --filter 'StateTests/<test>'    # one test
swift run window-tests                                      # real windows, about a minute
swift run window-tests aMinimizedWindowIsLeftAlone          # one window test, by part of its name
swift-format format --in-place --recursive Bench Sources Tests Package.swift
nix fmt                                                     # Nix files
nix flake check                                             # what CI runs, except the window tests
```

- Run `git add` on new files before any `nix` command. A flake does not see untracked files.
- Run `window-tests` after changing `CajonMac`. It needs a desktop session, and no permission.
- Run `nix flake check` before you finish a change to Swift, Nix, or scripts. Only its optimized build catches some errors, such as an object that is freed too early.

## Architecture

One program is both the server and the client. `cajon run` manages the windows. Every other command sends one line to its Unix socket and prints the JSON reply.

A change goes through these steps, all on the main thread:

1. A shortcut, a client, or a report from macOS reaches `Manager` in `CajonMac`.
2. `State` in `CajonCore` turns it into a new state and a list of actions, such as `park` and `restore`. It never acts, and Nix refuses any import in that target.
3. `Manager` carries out the actions through the Accessibility API, saves the state, and records the change in the journal.
4. `Runner` updates the menu bar and sends the journal entry to the clients that follow `events`.

So a question about which window goes where belongs in `CajonCore`, with a test in `CajonCoreTests`. How macOS does it belongs in `CajonMac`, with a test in `window-tests`.

A new command touches `Request` and `State` in the core, `Runner.answer`, the usage text in `CommandLineTool`, and `docs/cli.md`.

## Rules

- Read `docs/design.md` before changing behavior, and update it in the same change. Use its words.
- Load the skill in `.agents/skills/swift/` before writing Swift.
- Save the frame of a window before moving it off screen. Losing a window is the worst bug here.
- Pass every call to macOS that returns a status through `check` in `Accessibility.swift`, and every call to another app through `Manager.call`, which limits and records it.
- A new feature needs a time when it was missed. Tiling, resizing, and a configuration file are out. Shortcuts and app rules are Swift tables in `Shortcuts.swift` and `Settings.swift`.
- Record a decision that changes an older one as a new file in `docs/decisions/`. Do not edit `docs/research/`, which is history.

## Checks

- `nix flake check` runs what CI runs: format, core imports, tests, build, and scripts. Nix ignores untracked files, so run `git add` on new ones first.
- `swift run window-tests` moves real windows of its own for about a minute. Run it after changing `CajonMac`. It needs a desktop session, and no permission.
- Control of other apps needs the permission of the user. Never change that permission. Say what you could not run.
- Only `nix run .#install` or a rebuild of nix-darwin or Home Manager may touch the running copy, and only when the user asks.
