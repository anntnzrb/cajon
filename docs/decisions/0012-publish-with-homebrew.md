# Publish with Homebrew

Accepted on 2026-12-29.

## Context

cajon could only be built with Nix, and every user needed a signing certificate of their own. Other people should be able to use it without either.

macOS ties the permission to control windows to the signature. An app without a stable certificate loses the permission with each update. An app that Apple has not notarized is refused when it was downloaded, and notarization needs an account that costs 99 dollars a year.

## Decision

- A cask in `anntnzrb/homebrew-tap` installs a build that is signed with one self-signed certificate. The cask removes the quarantine mark.
- Three ways to install are supported: the cask, the Nix modules, and `nix run`. They use the same app and the same login item or service.
- There is no shell installer. It would repeat what Homebrew does: updates, removal, and checksums.
- The login item is inside the app, through `SMAppService`. A file in `~/Library/LaunchAgents` would stay behind when someone deletes the app.
- The cask quits the app instead of stopping it with `launchctl`, because Homebrew also runs that line in an upgrade, and would then not open the app again.
- Each release first goes through the whole life cycle on a test Mac: install, allow, update, uninstall, and uninstall with everything.

## Consequences

Users trust the certificate of this project instead of Apple. If the certificate is lost, everyone has to allow cajon again.

A plain download is not supported, because macOS refuses to open it. A Developer ID and notarization would change that.
