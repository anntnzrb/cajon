# Keep the settings in the source

Accepted on 2026-12-29. [0010](0010-change-settings-with-commands.md) replaces it.

## Context

A configuration file needs a format, a parser, errors, and reloading.

## Decision

Keep the shortcuts and the rules in Swift tables, as dwm does.

## Consequences

A mistake does not compile. A change needs a rebuild, and other people need a fork. Commands such as `rule` can be added later, because the tables are only data.

Notes: [15-control-and-recovery.md](../research/15-control-and-recovery.md)
