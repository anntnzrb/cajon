# Write it in Swift

Accepted on 2026-12-29.

## Context

The first idea was Blood. The same small part was written in Swift, Blood, and Rust.

## Decision

Use Swift.

## Consequences

Swift needed the least code and made the smallest program. It checks each call against Apple's headers, and most of this program is such calls. Idle memory was the same in all three. Blood caught one more planted mistake and used less processor time, but it was 17 days old.

Notes: [17-agent-experience.md](../research/17-agent-experience.md)
