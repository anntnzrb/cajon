# Keep the settings in one file of the person

Accepted on 2026-12-30. It replaces [0014](0014-document-the-settings-file.md), and the first point of [0010](0010-change-settings-with-commands.md).

## Context

The settings file was in `~/Library/Application Support/cajon`, beside the state. People keep the files that they write in `~/.config`, where AeroSpace, FlashSpace, Karabiner, Ghostty, and the window managers of Linux also look. The file could not have comments, and it had to list every standard shortcut. The file of a Nix module had other rules, so there were two formats with one name.

These formats were compared:

| Format | Reader in Swift | Result |
| --- | --- | --- |
| JSON with comments | Foundation, as JSON5 | Chosen |
| TOML | A small library | Better to write by hand, but one more dependency for two flat tables |
| YAML | A mature library around a C one | Zellij left it, because a wrong indentation changes the meaning |
| KDL | One library without recent changes | Too risky |
| Dhall, Pkl | None, or one that needs another program | Both can write JSON |
| Lua | A runtime inside the app | OmniWM and Hyprland use it. It needs an interface that must never break |

## Decision

- The file is `$XDG_CONFIG_HOME/cajon/settings.json`, by default `~/.config/cajon/settings.json`. The state, the journal, and the socket stay where they are, because no person edits them.
- It is JSON5, and it has only what differs from the standard settings. `null` removes a standard shortcut. The Nix modules write the same format.
- A mistake refuses the whole file. The menu bar shows it, and the settings from before stay. A file that works in part hides the mistake.
- cajon never loses what a person wrote. It does not write over a file with comments, with changes that it has not read, or without permission. The change then works until the next restart, and the reply says why.
- The old file is not read any more. cajon is new, and one format is worth more than a migration.

## Consequences

Someone who writes comments edits the file, and someone who uses the commands has a file without comments. Home Manager writes the file to its normal place. nix-darwin has no files in the home folder, so it still passes its own with `--settings`.
