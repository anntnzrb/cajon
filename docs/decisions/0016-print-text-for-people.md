# Print text for people and JSON on request

Accepted on 2026-12-29. It changes the output of [0004](0004-one-line-in-json-out.md).

## Context

Every command printed JSON. A person who typed `cajon dcotor` read `{"error":"bad_command", ...}`, and the message did not say which word was wrong.

Other programs were tried or read before this decision:

| Question | What they do |
| --- | --- |
| Which output is the default | Text in niri, AeroSpace, tailscale, nix, gh, and npm |
| How to ask for JSON | `--json` in niri, AeroSpace, tailscale, nix, npm, and codex. A format option in uv and OrbStack |
| A command that does not exist | A message on standard error that names the word in git, gh, cargo, uv, nix, AeroSpace, and tailscale. gh, cargo, uv, and nix suggest a similar one, and none runs it |
| A missing or wrong argument | git, gh, cargo, uv, and tailscale show the usage |
| An error with JSON on | Text on standard error in gh, nix, uv, tailscale, OrbStack, and AeroSpace. JSON on standard output in npm and `gh api` |
| An action that worked | niri prints nothing |

swaymsg prints text in a terminal and JSON in a pipe.

## Decision

- Commands print text for people. `--json` prints the reply that the server sends, which did not change.
- A mistake goes to standard error, names the wrong word, and suggests a similar one or shows the usage. A suggestion is at most two letters away or starts with the word, as in gh.
- With `--json`, a refusal stays on standard output, as in npm, because agents read its `error`.
- `workspace`, `send`, and `focus` print nothing when they worked, because the person sees it. `rule` and `bind` say what they saved, because nothing on screen does.
- The output does not depend on whether it goes to a terminal. An agent and a person who run the same command see the same.

A choice of formats was rejected, because there are only two.

## Consequences

A script without `--json` breaks. No version was published yet.

The text can change at any time, and the JSON cannot. The HTTP API is the same.
