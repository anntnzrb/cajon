# Declare rules and shortcuts in Nix

Accepted on 2026-12-29. It changes the last consequence of [0007](0007-nix-modules.md) and of [0010](0010-change-settings-with-commands.md).

## Context

The rules in the source sent the apps of one person to fixed workspaces. For anyone else, a new window of such an app disappeared. Someone who configures the Mac with Nix wants the rules and the shortcuts there too.

## Decision

- The program has no rules of its own. The standard shortcuts stay.
- The modules have the options `rules` and `shortcuts`. They add to the standard settings.
- The build checks them with the parser of the program, so Nix does not repeat the list of keys.
- When one of them is set, Nix owns the settings. Commands still change them, but only until the next restart. `persistent` in the reply says so.

Merging saved changes with the ones of Nix would keep an old command over a newer configuration, and nothing in Nix would show it.

## Consequences

Someone who sets nothing in Nix keeps the behavior of the commands. A `settings.json` from before is ignored while Nix owns the settings, and applies again afterwards.

The file is an interface for modules. It has no reloading, because a rebuild restarts the program.
