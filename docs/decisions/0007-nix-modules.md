# Offer modules for nix-darwin and Home Manager

Accepted on 2026-12-29.

## Context

A Mac managed with Nix should start Cajón from its configuration. Some people use nix-darwin, and others use only Home Manager. AeroSpace has a module in each. Cajón runs only on macOS, so a NixOS module has no use.

The app cannot start from the Nix store. Each build there has another signature, and macOS would drop the permission to control windows.

## Decision

Export `darwinModules.default` and `homeModules.default`. Both have the options `enable`, `package`, and `signingIdentity` under `services.cajon`, from one shared file.

Only one can be enabled. The Home Manager module reads the nix-darwin configuration around it and stops the build if both are on.

The launchd agent signs a copy in `~/Applications` when the build changes, and then starts it. Signing does not happen during activation, because activation can run without access to the login keychain.

## Consequences

Home Manager cannot see a nix-darwin configuration that is built apart from it. In that case the second copy finds the socket of the first one and quits.

nix-darwin and Home Manager are not inputs of the flake, so CI builds the scripts but does not evaluate the modules in a full system. The shortcuts and the rules stay in the source, as [0005](0005-settings-in-the-source.md) says: another set needs another `package`.
