# Swift with Nix flakes

**Status:** researched and tested in a temporary folder on 2026-12-29. Nothing of cajon was created. This replaces the Blood parts of [14-stack-nix-ci.md](14-stack-nix-ci.md).

## Recommendation
Use **nixpkgs itself**, with no community input. `nixpkgs-unstable` at `dc6ea02` (2026-12-26) has Swift, SwiftPM and `swift-format` 6.4.2, and the macOS 27.0 SDK. There is no `buildSwiftPackage` function. Adding `swiftpm` to a normal derivation supplies the build, test and install steps ([manual](https://github.com/NixOS/nixpkgs/blob/nixpkgs-unstable/doc/languages-frameworks/swift.section.md)).

| Option | Version | Result |
|---|---|---|
| **nixpkgs** | 6.4.2 | **Recommended.** Everything needed came from the official cache |
| [swiftix](https://github.com/stillwind-ai/swiftix) | 6.3.3 | Older. 3 stars. Its table stops before 6.4 |
| [swift-overlay](https://github.com/Comamoca/swift-overlay) | 6.3.3 in the part read | Older. 2 stars |
| [swiftpm-nix](https://github.com/nhooey/swiftpm-nix) | Uses nixpkgs | Fetches Swift packages without a hash. cajon has no packages, so it is not needed |
| Apple's tools outside Nix | 6.4.4 on this Mac | Has the 27.3 SDK, but the version depends on each Mac. Useful as a second check |

## Projects read

| Project | How it uses Nix | Useful idea |
|---|---|---|
| [teacup](https://github.com/sam-tee/teacup) (990631f) | nixpkgs Swift, SDK 27, tests, app bundle, nix-darwin module, CI | **Almost the same case:** a window manager for macOS in Swift. Signs outside Nix, and checks that the core imports no Apple framework |
| [tidemark](https://github.com/Sciencentistguy/tidemark) | nixpkgs Swift, SDK 27, menu bar app | Corrects the SDK version written in the program |
| [munin](https://github.com/kradalby/munin) | nixpkgs Swift | Checks that the tests really ran |
| [secure-enclave-key](https://github.com/x-ryoppippi/secure-enclave-key) | nixpkgs `swiftc` without SwiftPM | Avoids SwiftPM because it was not always cached |
| [OmniWM](https://github.com/OmniNull/OmniWM) | Tools only | Builds the app with Xcode, not with Nix |
| [HyprMac](https://github.com/zacharytgray/HyprMac) | Packages the finished release | Does not compile with Nix |

teacup has no license file, so take ideas from it, not code. It is two weeks old.

## Tested here
The template of the [Swift skill](https://github.com/anntnzrb/cajon/blob/74b8e02e019be820a9a55d59f52d5b473fe9514b/.agents/skills/swift/SKILL.md), which calls AppKit and Accessibility. Files and log: `evidence/nix-swift/`.

| Check | Result |
|---|---|
| First build and tests, including the download | 102 s, then failed at the install step. The package declared no product. Fixed by adding `products` |
| Next build, with format check, tests and app bundle | 28 s |
| Download | 74 paths, 6.1 GiB on disk. All 74 are in `cache.nixos.org` |
| Result | 65.6 KiB, with no dependency on other Nix packages |
| `nix develop`, then `swift build` | Works |
| `nix develop`, then `swift test` | Fails, asking for Xcode. `swift test --disable-xctest` works |
| `nix flake check` | Passes |
| Build with the Nix sandbox on | Builds and passes, but the result is not identical byte for byte |

## Problems to plan for
1. **SDK 27.0, not 27.3.** The new constants for per-app permission are missing. Options: wait for nixpkgs, or look the symbol up while running. Decide when `doctor` is written.
2. **Wrong SDK label.** The program says it was built with SDK 14.4, although it was compiled with 27.0. macOS can use that label to choose old behavior. `vtool` corrects it, and the app must be signed afterwards. Tested.
3. **Signing.** The Nix build gives only an ad hoc signature. macOS ties the Accessibility permission to the signature, so each rebuild could lose it. This Mac has **no** signing identity.
4. **Linker warnings** about the minimum version. They are harmless: the program records 27.0 as its minimum.

## Signing
Sign outside Nix, because the store is readable by everyone and must not hold a private key. The steps: build with Nix, copy the app to a fixed folder, sign it, start it.

| Identity | Cost | Enough for |
|---|---|---|
| **Self-signed certificate (recommended to start)** | Free, created once in Keychain Access | The user's Mac. AeroSpace documents this (`dev-docs/development.md:27`) |
| Apple Development | Free Apple ID and Xcode | The user's Mac. teacup uses it |
| Developer ID and notarization | Paid Apple program | Other people installing a download without warnings |

Whether the permission survives a rebuild with a self-signed certificate on macOS 27 is **not tested**. It is already the sixth check in [07-design.md](07-design.md).

## Planned setup
- `flake.nix`: one input (nixpkgs), one system (`aarch64-darwin`), one package, one shell, one check.
- `package.nix`: format check, core import check, build, tests, app bundle.
- A `run` script that signs and starts a development copy.
- CI on the `xcode-27` runner: install Nix, `nix flake check`, run the program once. teacup's CI says the toolchain needs macOS 26 or later.
- Later: a nix-darwin module, for the user's own machine configuration.
