# Build with nixpkgs alone

Accepted on 2026-12-29.

## Context

Community flakes package Swift, but they had older versions.

## Decision

Use Swift, SwiftPM, and the SDK from nixpkgs. Sign outside Nix, because everyone can read its store.

## Consequences

There is one input to update. nixpkgs has the SDK of macOS 27.0, so the check for permission by app, new in 27.3, uses the errors of each call instead.

Notes: [19-nix-swift.md](../research/19-nix-swift.md)
