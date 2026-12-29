# AGENTS.md

This file provides guidance to coding agents when working with code in this repository.

cajon is a workspace manager for macOS in Swift. It shows and hides windows, and leaves their size and layout alone. The repository is public.

## Commands

Swift comes from the dev shell. Run `nix develop`, or put `nix develop -c` before each `swift` and `swift-format` command.

```bash
swift build
swift test --disable-xctest                                 # core logic and files, no display needed
swift test --disable-xctest --filter FrameTests             # one suite
swift test --disable-xctest --filter 'StateTests/<test>'    # one test
swift run window-tests                                      # real windows, about a minute
swift run window-tests aMinimizedWindowIsLeftAlone          # one window test, by part of its name
swift run window-tests displays                             # connects virtual displays, so prefer CI
swift run window-tests --part 2/4                           # one of four parts, which can run at the same time
CFFIXED_USER_HOME=/tmp/cajon-demo swift run window-tests serve  # a manager with three windows of its own
swift-format format --in-place --recursive Bench Sources Tests Package.swift
nix fmt                                                     # Nix files
nix flake check                                             # what CI runs, except the window tests
```

- Run `git add` on new files before any `nix` command, because a flake sees only tracked files.
- Run `window-tests` after changing `CajonMac`. A desktop session is enough.
- Run `nix flake check` before you finish a change to Swift, Nix, or scripts. Only its optimized build catches some errors, such as an object that is freed too early.

## Architecture

One program is both the server and the client. `cajon run` is the server, in `CajonMac`. Every other command goes through `CajonClient`, which sends an HTTP request to the Unix socket and prints the JSON reply. They share only `CajonProtocol`, and `CajonClient` stays free of `CajonMac`.

A change goes through these steps, all on the main thread:

1. A shortcut, a client, or a report from macOS reaches `Manager`.
2. `State` in `CajonCore` turns it into a new state and a list of actions, such as `park` and `restore`. It only decides, and Nix refuses any import in that target.
3. `Manager` carries out the actions through the Accessibility API, saves the state, and records the change in the journal.
4. `Runner` updates the menu bar and sends the journal entry to the clients that follow `events`.

Which window goes where belongs in `CajonCore`, with a test in `CajonCoreTests`. How macOS does it belongs in `CajonMac`, with a test in `window-tests`.

A new command touches `State` in the core, `Request`, `Operation`, and `OpenAPI` in the protocol, the usage text in `Sources/cajon/Main.swift`, `Guide.swift`, and `docs/cli.md`. If people use it, it also touches `docs/manual.md`. A new kind of reply also touches `Runner.answer`.

## Rules

- Read `docs/design.md` before changing behavior, and update it in the same change. Use its words.
- Load the skill in `.agents/skills/swift/` before writing Swift.
- Save the frame of a window before moving it off screen. Losing a window is the worst bug here.
- Pass every call to macOS that returns a status through `check` in `Accessibility.swift`, and every call to another app through `Manager.call`, which limits and records it.
- Keep the scope to workspaces. Add a feature only after someone missed it in real use. Tiling, resizing, and a configuration language were rejected.
- Keep `cajon guide` enough for an agent that knows nothing else. After changing a command, update `Guide.swift` and try the command on `window-tests serve`.
- `docs/manual.md`, `docs/configuration.md`, and `docs/cli.md` are for people. `DocumentationTests` runs their commands and settings files through the parser, so write commands in `bash` blocks, and forms with placeholders in `text` blocks.
- Record a decision that changes an older one as a new file in `docs/decisions/`. Leave `docs/research/` as it is, because it is history.

## The user's Mac

- Only the user changes the macOS permission to control windows. Controlling other apps needs it, so report what you could not run.
- Install or restart the running copy only when the user asks, with `nix run .#install` or a rebuild of nix-darwin or Home Manager.
- Ask before running `bench aerospace` or `bench cajon`, because they switch the user's workspaces.

- Leave Homebrew alone on this Mac. `scripts/test-homebrew.sh` and `scripts/import-certificate.sh` change permissions and keychains, so they run only in CI.

## Installing

- The app goes to one place: `/Applications` with the cask, or `~/Applications` with a module or `nix run .#install`. `scripts/check-owner.sh` stops when another way owns it.
- `packaging/cajon.rb` is the cask. `release.yml` fills it in and pushes it to `anntnzrb/homebrew-tap`. `docs/release.md` explains a release.
- Sign every copy that should keep the permission. macOS ties the permission to the certificate.
- Whatever cajon writes outside the repository must also be removed by `scripts/uninstall.sh` and by `zap` in the cask.

## Commits

Use Conventional Commits with the area as the scope: `core`, `mac`, `protocol`, `cli`, `nix`, or `bench`. For example, `fix(mac): keep the manager alive in release builds`. Mark a change that breaks the commands or their JSON with `!`.
