# AGENTS.md

A workspace manager for macOS in Swift. The repository is public.

- Read `docs/design.md` before changing behavior, and update it in the same change. Use its words.
- Load the skill in `.agents/skills/swift/` before writing Swift.
- `CajonCore` decides and imports nothing. `CajonMac` acts. Nix refuses an import in the core.
- Every call to macOS that returns a status goes through `check` in `Accessibility.swift`, and every call to another app goes through `Manager.call`, which limits and records it.
- Save the frame of a window before moving it off screen. Losing a window is the worst bug here.
- A new feature needs a time when it was missed. Tiling, resizing, and a configuration file are out.
- Record a decision that changes an older one as a new file in `docs/decisions/`. Do not edit `docs/research/`, which is history.

## Checks

- `nix flake check` runs what CI runs: format, core imports, tests, build, and scripts. Nix ignores untracked files, so run `git add` on new ones first.
- `swift run window-tests` moves real windows of its own for about a minute. Run it after changing `CajonMac`. It needs a desktop session, and no permission.
- Control of other apps needs the permission of the user. Never change that permission. Say what you could not run.
- Only `nix run .#install` or a rebuild of nix-darwin or Home Manager may touch the running copy, and only when the user asks.
