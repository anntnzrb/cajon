# Declare rules and shortcuts in Nix

Accepted on 2026-12-29.

## Context

The rules in the source sent the apps of one person to fixed workspaces. For anyone else, a new window of such an app disappeared. Someone who configures the Mac with Nix wants the rules and the shortcuts there too.

## Decision

- The program has no rules of its own. The standard shortcuts stay.
- The modules have options for everything in [the settings file](0019-keep-the-settings-in-one-file-of-the-person.md). They add to the standard settings.
- The build checks them with the parser of the program, so Nix does not repeat the list of keys.
- When one of them is set, Nix owns the settings. Commands still change them, but only until the next restart. `persistent` in the reply says so.

Merging saved changes with the ones of Nix would keep an old command over a newer configuration, and nothing in Nix would show it.

## Consequences

Someone who sets nothing in Nix keeps the behavior of the commands.
