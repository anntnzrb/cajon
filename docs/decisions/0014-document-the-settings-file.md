# Document the settings file

Accepted on 2026-12-29. It changes the first point of [0010](0010-change-settings-with-commands.md). Replaced by [0019](0019-keep-the-settings-in-one-file-of-the-person.md).

## Context

[0010](0010-change-settings-with-commands.md) kept `settings.json` out of the documentation, because the commands write it. Some people prefer to read and edit one file, and to copy it to another Mac. The file already allowed that, but nothing said how.

## Decision

- [Configuration](../configuration.md) describes the file, with the standard settings and complete examples.
- `cajon check-settings` checks it, with the parser that already checks the file of a Nix module.
- cajon still reads the file only when it starts. It has no comments, and cajon does not watch it.

## Consequences

The names in the file are now an interface, so a change to them breaks the settings of people. The commands stay the main way, because they check a change and apply it at once.

An edit is lost if a command changes the settings before the next start. The documentation warns about it.
