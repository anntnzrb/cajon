# Stack, Nix and CI plan

**Status:** research only. No flake, workflow, repository or code has been created. Each part waits for an explicit go from the user.

## Stack

| Part | Proposed | State |
|---|---|---|
| Language | Swift. See [17-agent-experience.md](17-agent-experience.md) | Settled on 2026-12-29 |
| Platform | macOS 27, Apple silicon only | Decided by the user |
| macOS calls | Accessibility, Carbon shortcuts, AppKit for the menu bar item, `launchd` | Proposed |
| Private macOS calls | `_AXUIElementGetWindow` only | Proposed |
| Command line | Unix socket, plain text in, JSON out | Proposed |
| Settings | Table in the source | Proposed |
| Build and development shell | Nix flake with Swift from nixpkgs. See [19-nix-swift.md](19-nix-swift.md) | Flake decided by the user. Tested outside the project |
| CI | GitHub Actions, one macOS job | Proposed |

## Blood with Nix
Three projects were found. None is official.

| | [grisetio/blood-nix](https://github.com/grisetio/blood-nix) | [polyvariant/blood-nix](https://github.com/polyvariant/blood-nix) | [sakompella/blood.nix](https://github.com/sakompella/blood.nix) |
|---|---|---|---|
| Commit read | b4b672b | fde5e68 | 5c08498 |
| Compiler | Official release, 0.0.19 to 0.0.26 | Official release | Built from source, 0.0.22 |
| Reads the version the project pins | Yes, from `package.blood` | No | No |
| Dependencies | From `package.lock`, no Nix hash | One hash to update by hand | From `package.lock`, no Nix hash |
| Extra cache to trust | None | Optional Cachix | Cachix, or a 10 to 20 minute build |
| Development shell and lint | Both | Shell only | Shell only |
| GitHub stars, 2026-12-29 | 35 | 14 | 5 |

**Recommended: grisetio.** It has the exact compiler that was tested here, one place to pin the version, and no cache to trust. The input is locked to a commit by `flake.lock`. All three projects are about a week old, so the risk is that one is abandoned. The part used is small enough to replace.

**Planned flake:** `aarch64-darwin` only, with one package, one development shell, and checks. `buildBloodPackage` runs `blood check`, `blood test` and, with `doLint = true`, `blood lint`.

**To test at setup:** programs built by Blood target macOS 15 by default, and `MACOSX_DEPLOYMENT_TARGET` changes that (`blood/docs/blood-defaults.md:85`). Whether the Nix build keeps the value is not tested.

## What others do in CI

| Project | macOS runner | Runs |
|---|---|---|
| yashiki | `macos-latest` | Test, format, lint |
| paneru | `macos-latest` | Release build only |
| OmniWM | Paid macOS 27, and `xcode-27` | Build and tests, with caches |
| komorebi-for-mac | Its own machine | `nix flake check`, `nix build` |
| blood-computer-use | `macos-15`, `macos-26` | Check, test, build, **then real control of other apps** |
| yabai, tatami, HyprMac, dwm, sowm, bspwm | None | No workflow files |

## What Anomaly does
Workflow files were read in part for 13 of its repositories, chosen for being in Blood or for macOS.

- **Fixed commits for actions.** Nearly all use a full commit hash. `rune` is the exception, with version tags.
- **Least permission:** `contents: read` by default, and `persist-credentials: false` on checkout.
- **A time limit on jobs,** and new pushes cancel old runs.
- **A pinned compiler,** checked by hash (`blood-watch`), then check, lint and test.
- **Few macOS minutes.** Spaceman runs macOS checks only for tags or by hand, "because macOS minutes bill at 10x" on private repositories.
- **Signing kept apart** from building, in a separate job with its own credentials (`switchblade`).
- **Nix:** `opencode` checks its flake with `nixbuild/nix-quick-install-action`.

## Planned CI
One workflow and one job, on pushes to the main branch, pull requests, and by hand.

1. Runner `xcode-27`. Despite the name, it is macOS 27.0.1 on Apple silicon (image 20261216).
2. Check out the code, install Nix, and run `nix flake check`.
3. Run the built program once.

| Action | Version | Commit |
|---|---|---|
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `nixbuild/nix-quick-install-action` | v36 | `e0ea8f6061c766e5c1d927cea8be769a1c5108a9` |

Copied from Anomaly: fixed commits, read-only permission, a time limit, and cancelling old runs. Left out: release, signing and deploy jobs, build matrices, extra caches and paid runners. A flake can be installed directly from the repository, so no release job is needed at first.

**Conflict to settle:** the user's minimum is 27.2.1, and the runner has 27.0.1. Proposed: build with minimum 27.0, so CI can run the program, and support only 27.2.1 and later.

## Real window tests without the user's Mac
`blood-computer-use` controls other apps on GitHub's Macs. Its workflow says "The Macs of GitHub let what runs here use other apps", and its CI run on 2026-12-23 passed on macOS 15 and 26.

So most of the gate in [07-design.md](07-design.md) could run there, with no Accessibility permission on the user's Mac: move, focus, watch, and the release build. Whether `xcode-27` allows the same is **not tested**. A real key press and keeping permission after a rebuild still need the user's Mac.

## Name ideas
None of these is a Homebrew formula or cask as of 2026-12-29. GitHub was searched by name only. Trademarks were not checked.

| Name | Meaning | Existing use on GitHub |
|---|---|---|
| **gaveta** (recommended) | "Drawer" in Spanish. A workspace is a drawer: each window is in one | Small projects only, 3 stars at most |
| **diez** | "Ten" in Spanish: ten workspaces | `diez/diez`, a design token framework, 1,238 stars |
| **cajon** | "Drawer", and a drum | `requirejs/cajon`, 118 stars |
| **tansu** | Japanese chest of drawers | `AmadeusITGroup/tansu`, 101 stars |

## Settled on 2026-12-29
- Name: **Cajón**, with `cajon` for the command and the repository.
- Public repository, with the research included. See [15-control-and-recovery.md](15-control-and-recovery.md).

## Needed from the user
An explicit go. The Blood parts of this file are history. [19-nix-swift.md](19-nix-swift.md) replaces them.
