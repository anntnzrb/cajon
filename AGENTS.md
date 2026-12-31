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
- Run `nix flake check` before you finish any change, also to documents. Only its optimized build catches some errors, such as an object that is freed too early.

## Architecture

One program is both the server and the client. `cajon run` is the server, in `CajonMac`. Every other command goes through `CajonClient`, which sends an HTTP request to the Unix socket and prints the reply, as text for people or as JSON with `--json`. They share only `CajonProtocol`, and `CajonClient` stays free of `CajonMac`.

A change goes through these steps, all on the main thread:

1. A shortcut, a client, or a report from macOS reaches `Manager`.
2. `State` in `CajonCore` turns it into a new state and a list of actions, such as `park` and `restore`. It only decides, and Nix refuses any import in that target.
3. `Manager` carries out the actions through the Accessibility API, saves the state, and records the change in the journal.
4. `Runner` updates the menu bar and sends the journal entry to the clients that follow `events`.

Which window goes where belongs in `CajonCore`, with a test in `CajonCoreTests`. How macOS does it belongs in `CajonMac`, with a test in `window-tests`. A test that draws something, or asks macOS for the clipboard or the keyboard layout, belongs there too. Nix runs the other tests without a desktop session, where these calls can wait forever.

For a new command, start with a case in `CommandName` in the protocol. The compiler and the tests then ask for the rest, except its behavior in `State` and `Runner.answer`.

## Keep everything current

A change is finished when the program, the help, the guide, and the documents say the same. Do these steps in the same change:

1. Write facts once, in the code. The help and the parts of `docs/` between `<!-- generated: name -->` and `<!-- end -->` come from it. Write them again with:

   ```bash
   UPDATE_DOCS=1 swift test --disable-xctest --filter CajonClientTests
   ```

   This also writes the man page and the completions in `packaging/`.

2. Read what you changed in the program, and correct the prose about it. No test understands prose. Search `README.md`, `docs/`, `Guide.swift`, `OpenAPI.swift`, and `nix/module.nix` for the old words, names, and numbers. This table says where to look first:

   | You change | Read |
   | --- | --- |
   | What a command or a shortcut does | `docs/manual.md`, `docs/cli.md`, `Guide.swift` |
   | Which windows are managed, or where they go | `docs/manual.md` from "What happens to each kind of window", `docs/design.md` |
   | What a command prints | `docs/cli.md`, `docs/manual.md`, `docs/install.md`, and the scripts and workflows that read it |
   | A time, a limit, a file, or a use of the network | `docs/design.md`, `docs/configuration.md` |
   | Rules, shortcuts, or `settings.json` | `docs/configuration.md`, `docs/install.md`, `nix/module.nix` |
   | Installing, signing, or removing | `docs/install.md`, `docs/release.md`, `packaging/cajon.rb`, `scripts/uninstall.sh` |
   | A call to macOS, or what works on which macOS | `docs/macos-updates.md` |
   | The status or the requirements | `README.md`, `docs/install.md` |

3. Delete what the change replaces: code, tests, options, and text.
4. Run `nix flake check`. It fails when a generated part is old, a command, a refusal, a problem, or a field of a reply has no description, an example is not valid, a link is broken, or a Nix option, a target, or a decision is not listed.
5. In your report, name the documents that you read and did not have to change.

If a document was wrong and no check noticed, add the check to `DocumentationTests` or `nix/documentation.nix` when a program can decide it.

## Rules

- Read `docs/design.md` before changing behavior, and update it in the same change. Use its words.
- Save the frame of a window before moving it off screen. Losing a window is the worst bug here.
- Pass every call to macOS that returns a status through `check` in `Accessibility.swift`, and every call to another app through `Manager.call`, which limits and records it.
- Keep the scope to workspaces. Add a feature only after someone missed it in real use. Tiling, resizing, and a configuration language were rejected. For anything else, a person has `init`.
- `cajon diagnostics` also has to explain a manager that cannot start. When you add a file, or a way for the start to fail, add it to `StoppedManager`, which only reads, and to its tests.
- Keep `cajon guide` enough for an agent that knows nothing else. After changing a command, update `Guide.swift` and try the command on `window-tests serve`.
- Never write over a settings file with something that would be lost, such as a comment. A program of a person never gets the permission to control windows, and no client can leave one behind.
- `docs/manual.md`, `docs/configuration.md`, and `docs/cli.md` are for people. Tests run their examples, so write commands in `bash` blocks and settings files in `json` blocks.
- In these pages and in `README.md`, write the keys to press as `<kbd>⌥</kbd> <kbd>1</kbd>`, and name each symbol once per page. In a command or a file, write `option+1`, because that is what cajon reads.
- A command prints text for people, and `--json` prints the stable reply for programs. Read JSON in every script, workflow, and example with a pipe.
- An error goes to standard error, names the wrong word, and says what to do. Add the words to `Mistake.swift`.
- `docs/` says what is true now. Record a decision in `docs/decisions/`, and correct or delete the ones that it changes, as its README says. Do not link to an old commit of this repository, or name something that is gone. Only `docs/research/` is history: each page has its date, and nobody updates it.

## When macOS changes

Follow `docs/macos-updates.md` when a new macOS or a beta comes out, for an issue with the label `macos`, or when someone says that an update broke cajon.

## The user's Mac

- Only the user changes the macOS permission to control windows. Controlling other apps needs it, so report what you could not run.
- Install or restart the running copy only when the user asks, with `nix run .#install` or a rebuild of nix-darwin or Home Manager.
- Ask before running `bench aerospace` or `bench cajon`, because they switch the user's workspaces.

- Leave Homebrew alone on this Mac. `scripts/test-homebrew.sh` and `scripts/import-certificate.sh` change permissions and keychains, so they run only in CI.

## Installing

- The app goes to one place: `/Applications` with the cask, or `~/Applications` with a module or `nix run .#install`. `scripts/check-owner.sh` stops when another way owns it.
- `packaging/cajon.rb` is the cask. `release.yml` fills it in and pushes it to `anntnzrb/homebrew-tap`. A new version in `Version.swift` on `main` is a release. `docs/release.md` explains it.
- Sign every copy that should keep the permission. macOS ties the permission to the certificate.
- Whatever cajon writes outside the repository must also be removed by `scripts/uninstall.sh` and by `zap` in the cask.

## Commits

Use Conventional Commits with the area as the scope: `core`, `mac`, `protocol`, `cli`, `nix`, or `bench`. For example, `fix(mac): keep the manager alive in release builds`. Mark a change that breaks the commands or their JSON with `!`.
