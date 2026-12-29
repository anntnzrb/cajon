# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

Cajón is a workspace manager for macOS in Swift. It shows and hides windows, and leaves their size and layout alone. The repository is public.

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

- Run `git add` on new files before any `nix` command, because a flake sees only tracked files.
- Run `window-tests` after changing `CajonMac`. A desktop session is enough.
- Run `nix flake check` before you finish a change to Swift, Nix, or scripts. Only its optimized build catches some errors, such as an object that is freed too early.

## Architecture

One program is both the server and the client. `cajon run` manages the windows. Every other command sends one line to its Unix socket and prints the JSON reply.

A change goes through these steps, all on the main thread:

1. A shortcut, a client, or a report from macOS reaches `Manager` in `CajonMac`.
2. `State` in `CajonCore` turns it into a new state and a list of actions, such as `park` and `restore`. It only decides, and Nix refuses any import in that target.
3. `Manager` carries out the actions through the Accessibility API, saves the state, and records the change in the journal.
4. `Runner` updates the menu bar and sends the journal entry to the clients that follow `events`.

Which window goes where belongs in `CajonCore`, with a test in `CajonCoreTests`. How macOS does it belongs in `CajonMac`, with a test in `window-tests`.

A new command touches `Request` and `State` in the core, `Runner.answer`, the usage text in `CommandLineTool`, and `docs/cli.md`.

## Rules

- Read `docs/design.md` before changing behavior, and update it in the same change. Use its words.
- Load the skill in `.agents/skills/swift/` before writing Swift.
- Save the frame of a window before moving it off screen. Losing a window is the worst bug here.
- Pass every call to macOS that returns a status through `check` in `Accessibility.swift`, and every call to another app through `Manager.call`, which limits and records it.
- Keep the scope to workspaces. Add a feature only after someone missed it in real use. Tiling, resizing, and a configuration file were rejected.
- Change shortcuts and app rules in the Swift tables in `Shortcuts.swift` and `Settings.swift`.
- Record a decision that changes an older one as a new file in `docs/decisions/`. Leave `docs/research/` as it is, because it is history.

## The user's Mac

- Only the user changes the macOS permission to control windows. Controlling other apps needs it, so report what you could not run.
- Install or restart the running copy only when the user asks, with `nix run .#install` or a rebuild of nix-darwin or Home Manager.
- Ask before running `bench aerospace` or `bench cajon`, because they switch the user's workspaces.

## Commits

Use `type(scope): summary`, in the imperative and without a final period.

- Types: `feat`, `fix`, `docs`, `refactor`, `test`, `chore`.
- Scopes: `core` for `CajonCore`, `mac` for `CajonMac`, `cli` for the commands and their JSON, `nix` for the flake, modules, scripts, and CI, and `bench`. Use the main one, or none when no scope fits.
- Add `!` before the colon when a command or its JSON changes in a way that breaks clients.

Example: `fix(mac): keep the manager alive in release builds`
