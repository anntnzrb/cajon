# Publish each new version by itself

Accepted on 2026-12-30. It extends [0012](0012-publish-with-homebrew.md).

## Context

A release needed a tag by hand. Someone who forgets it leaves the Homebrew cask behind `main`, and nothing shows that. A build from `main` and a release also had the same version, so a report did not say which one it was about.

glide makes a pull request for each release, rift makes a tag when the version in its manifest changes, and T3 Code publishes a build each night. A release for each commit would ask everyone to update many times a day, and each update restarts the manager.

## Decision

- A new version in `Version.swift` on `main` is the release. After every check, also the ones with real windows, the workflow makes the tag, publishes, and updates the cask.
- Another job then installs cajon with Homebrew on a new machine, and fails when that is not the new version.
- The version has its commit, in the menu, in `--version`, and in the diagnostics. The documents are in the app, and the links to the source go to that commit.
- cajon asks GitHub once a day for the last release, and the menu says when there is a newer one. It sends nothing about the person, and `check_updates` turns it off.

## Not included

cajon does not install an update by itself. Nix owns the app in one half of the installations and Homebrew in the other half, and both would replace it again or refuse to.
