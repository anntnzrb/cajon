# Offer a nix-darwin module

Accepted on 2026-12-29.

## Context

A Mac managed with Nix should start Cajón from its configuration. Cajón runs only on macOS, so a NixOS module has no use. nix-darwin has modules for AeroSpace and yabai, named `services.<name>`. Home Manager has one for AeroSpace too.

The app cannot start from the Nix store. Each build there has another signature, and macOS would drop the permission to control windows.

## Decision

Export one module, `darwinModules.default`, with the options `enable`, `package`, and `signingIdentity` under `services.cajon`. Its launchd agent signs a copy in `~/Applications` when the build changes, and then starts it.

Signing happens in the agent and not during activation, because activation can run without access to the login keychain.

## Consequences

nix-darwin is not an input of the flake, so CI builds the scripts but does not evaluate the module in a full system. The shortcuts and the rules stay in the source, as [0005](0005-settings-in-the-source.md) says: another set needs another `package`. A Home Manager module can follow when someone without nix-darwin needs it.
