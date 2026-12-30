# Check the documents against the program

Accepted on 2026-12-29.

## Context

The same facts were in the parser, the help, the guide, the OpenAPI description, and three documents. Agents write most changes, and an agent does not know which copies exist. A rule that asks it to remember them is not enough.

Other projects write such facts once. uv generates its reference from the code, and its tool can also only check it. AeroSpace generates its help. Git fails when a command has no page.

## Decision

- Facts with a fixed form are written once, in the code. The commands, the refusals, the problems, and the standard settings are enumerations, so the compiler asks for the text of a new one.
- The help comes from them when it runs. Marked parts of the documents come from them when a test runs with `UPDATE_DOCS=1`. Otherwise the test fails when a part is old.
- Prose stays written by hand, because generated prose does not teach. Tests check what they can: that each command, field, and key is mentioned, and that each example is valid.
- `nix/documentation.nix` checks the links and what only the repository knows, such as the Nix options.
- `AGENTS.md` lists the prose to read for each kind of change.

Generating whole documents was rejected, because the manual explains in an order that the code does not have. So was a check that asks for a change in `docs/` with each change in `Sources/`, because an empty edit satisfies it.

## Consequences

No check knows whether a sentence about behavior is still true. That depends on the person or the agent that makes the change.

CI now runs for a change that touches only documents.
